#!/usr/bin/env node
// Which setup step Jarvis offers while a command its setup needs is missing,
// shell/plugins/vgs.jarvis/SetupGate.js, under node: the value a setup reader
// publishes for its probe's value and the requirements capability's missing
// list, the value of a requirement's own Install row, and the readiness
// summary and steps from the daemon's answer, read by their tone,
// action and line count. The shipped account and service callbacks also
// determine the model action. No shell process, network or audio is used.
//
// The controls at the end edit a copy of the library, one rule at a time,
// and require this suite to fail an assertion on each copy.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const vm = require("node:vm");
const cp = require("node:child_process");
const { load: loadLibrary } = require("../bin/lib/qml-library.js");
const pageReference = loadLibrary(path.join(__dirname, "..", "shell", "Commons", "PageReference.js"));
const setupState = loadLibrary(path.join(__dirname, "..", "shell", "Commons", "SetupState.js"));
const timestamp = loadLibrary(path.join(__dirname, "..", "shell", "Commons", "Timestamp.js"));
// Node has no Qt; the suite reads a 24-hour locale.
timestamp.Qt = { locale: () => ({ timeFormat: () => "HH:mm" }) };
const load = file => loadLibrary(file, { "qs.Commons 1.0": { PageReference: pageReference, SetupState: setupState, Timestamp: timestamp } });
const judge = load(path.join(__dirname, "..", "shell", "Core", "PluginLogic.js"));
const settings = load(path.join(__dirname, "..", "shell", "plugins", "vgs.settings", "Steps.js"));
// Each setup step of STATUS with the actions its row offers while Jarvis is
// on, whichever group of Settings holds the row (Steps.lineButtons), and
// whether one of them needs the user (SetupState.setupProblems).
const stepRows = (status, requirements = []) => Array.from(status).filter(setupState.isStep).map(entry => actionRow(entry, requirements));
const needsUser = (status, requirements = []) => setupState.attentionCount(setupState.setupProblems(status, requirements, jarvisOn)) > 0;
const actionRow = (entry, requirements) => {
    const buttons = settings.lineButtons(entry, jarvisOn, requirements);
    return { key: entry.key, entry, button: buttons.action, aside: buttons.aside };
};
// The facts the Details tab draws of STATUS while Jarvis is on
// (Steps.detailEntries), each with the actions beside it.
const jarvisOn = { enabled: true, name: "Jarvis", startState: "running", failureExplanation: "" };
const detailActionRows = status => Array.from(settings.detailEntries(status, jarvisOn)).map(entry => actionRow(entry, []));

const protocol = load(path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "JarvisProtocol.js"));
const session = load(path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "Session.js"));
const widget = load(path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "WidgetView.js"));
// The libraries Service.qml imports beside SetupGate.js, for its functions
// run under node.
const keyNav = load(path.join(__dirname, "..", "shell", "Ui", "foundation", "KeyNavLogic.js"));
const SERVICE_IMPORTS = { StatusPublication: load(path.join(__dirname, "..", "shell/plugins/vgs.jarvis/StatusPublication.js")), View: widget,
    spelledTalk: null, driftShown: null, homeMessage: { homes: [], current: "" },
    ShortcutLabels: { shortcutText: key => keyNav.shortcutText(key, keyNav.symbolNames(judge.CAPTURE_KEY_NAMES)) },
    Providers: require(path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "AccountProviders.js")) };
// LocalTier's reading with no local voice model wanted or ready, as the
// service's publishSetup reads it (localTier.pickSize, wantedTier,
// readyTier).
const TIER_IDLE = Object.freeze({ pickSize: "", wantedTier: "", readyTier: null });

// A saved line's Settings row, as the core's own judge takes it: its act is
// the name over the rest, who receives it or where, so no word is lost and a
// narrow window cuts no receiver off. The act ends before the first path,
// and a path's own words never end it.
{
    // The service's own publication of GRANTS, as the status store holds it.
    const source = fs.readFileSync(path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "Service.qml"), "utf8");
    const publication = source.match(/^    function publishGrants\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publication, "the service publishes the saved lines");
    const service = (name, scope, ...args) => {
        const found = source.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(found, name);
        return vm.runInNewContext("(" + found[0] + ")", { Protocol: protocol, console, notice: message => assert.fail("no notice: " + message.title), ...scope })(...args);
    };
    const published = grants => {
        let held = null;
        const status = { set: (key, rows) => { held = JSON.parse(JSON.stringify([key, rows])); return "ok"; }, isOk: reply => reply === "ok" };
        vm.runInNewContext("(" + publication[0] + ")()", { Protocol: protocol, StatusPublication: SERVICE_IMPORTS.StatusPublication,
            shell: { settings: { alwaysAllow: grants }, status } });
        assert.equal(held[0], "alwaysAllow");
        return held[1];
    };
    const grant = "shell.line:exec:/home/user/project";
    const entry = JSON.parse(fs.readFileSync(path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "manifest.json"), "utf8")).status.alwaysAllow;
    const folder = "/home/user/Work in progress/";
    const deep = folder + "a".repeat(200 - "Write any text to ".length - folder.length);
    for (const [line, label, secondary] of [
        ["Send clipboard text to OpenAI and ElevenLabs", "Send clipboard text", "To OpenAI and ElevenLabs"],
        ["Close any window", "Close any window"],
        ["a".repeat(60), "a".repeat(60)],
        ["Send Jarvis answers and coding agent messages to GitHub Copilot and ElevenLabs", "Send Jarvis answers and coding agent messages", "To GitHub Copilot and ElevenLabs"],
        ["Send any request to your main computer, workstation:/home/user/Jarvis", "Send any request", "To your main computer, workstation:/home/user/Jarvis"],
        ["Run any command without protection in " + folder + "the old files", "Run any command without protection", "In " + folder + "the old files"],
        ["Start any Claude Code task with account work in " + folder + "x", "Start any Claude Code task with account work", "In " + folder + "x"],
        ["Write any text to " + deep, "Write any text", "To " + deep],
        ["Create a folder at " + folder + "at the office: new", "Create a folder", "At " + folder + "at the office: new"],
        ["Delete " + folder + "one file to remove: today.txt", "Delete", folder + "one file to remove: today.txt"],
        ["Move a file, from and to: " + folder + "a → " + folder + "b", "Move a file, from and to", folder + "a → " + folder + "b"],
        ["Delete, move and write any text to files: /home/user/a; /home/user/b; /home/user/c", "Delete, move and write any text to files", "/home/user/a; /home/user/b; /home/user/c"],
        ["Click and type anything in org.example.Editor.with.a.very.long.name.indeed", "Click and type anything", "In org.example.Editor.with.a.very.long.name.indeed"],
        // A hand-edited line: its words part where the name is full, one
        // word alone parts between two characters, and no part is empty.
        ["Words ".repeat(20).trim(), "Words ".repeat(10).trim(), "Words ".repeat(10).trim()],
        ["a".repeat(59) + "\u{1F600}" + "b".repeat(20), "a".repeat(59), "\u{1F600}" + "b".repeat(20)],
        ["a".repeat(60) + " ", "a".repeat(60), " "]
    ]) {
        const rows = published([{ grant, label: line }]);
        assert.deepEqual(rows, [{ id: grant, label, ...(secondary === undefined ? {} : { secondary, namedBySecondary: true }), actions: ["remove"] }], line);
        assert.equal(judge.statusRowFits(rows[0]), true, "the core takes the row: " + line);
        const drawn = settings.rowsView({ ...entry, action: null, report: "reported", value: judge.statusRowValue(entry, rows) }, jarvisOn).rows[0];
        assert.deepEqual([drawn.text, drawn.detail], [label, secondary ?? ""], "Settings draws the act over the rest");
        const words = text => text.replace(/[: ]/g, "").toLowerCase();
        assert.equal(words(drawn.remove.name), words("Remove " + line), "Remove names the whole line");
    }
    // A line past 200 units, which only a hand-edited file holds: its row
    // stays in Settings with its Remove, its middle cut and its end readable,
    // and says that Jarvis asks, since the daemon never hears its key.
    // It follows the lines in force, so it hides none of them.
    const long = { grant: "shell.line:exec:cwd=/home/user/deep", label: "Run any command in /home/user/" + "nested/".repeat(40) + "\u{1F600}".repeat(60) + "/Invoices" };
    const short = { grant, label: "Run any command in /home/user/project" };
    const both = published([long, short]);
    assert.deepEqual(both.map(row => [row.id, row.label, row.state]), [[grant, "Run any command", undefined],
        [long.grant, "Run any command", { tone: "warning", text: "Jarvis asks before each new request" }]], "the long line has a row");
    assert.ok(both.every(row => judge.statusRowFits(row)), "the core takes both rows");
    const rest = both[1].secondary;
    assert.ok(rest.startsWith("In /home/user/nested/") && rest.endsWith("\u{1F600}/Invoices") && rest.includes("…") && rest.isWellFormed()
        && (both[1].label + " " + rest).length <= 200, rest);
    const cutRow = settings.rowsView({ ...entry, action: null, report: "reported", value: judge.statusRowValue(entry, both) }, jarvisOn).rows[1];
    assert.equal(cutRow.remove.name, "Remove Run any command i" + rest.slice(1));
    assert.deepEqual(Array.from(protocol.grantList([long, short]), item => item.grant), [grant], "the daemon hears the short line's key alone");
    assert.equal(published(Array.from({ length: 64 }, (_, i) => ({ grant: "g" + i, label: "L" + i })).concat([long])).some(row => row.id === long.grant), false,
        "a full list shows every line in force");
    // Another row's Remove, and a new permission, keep the long line as the
    // file has it; its own Remove takes it out, and a Yes to the same request
    // takes its place.
    const write = (name, ...args) => {
        let value = null;
        service(name, { shell: { settings: { alwaysAllow: [long, short] }, configure: { set: (_key, next) => { value = JSON.parse(JSON.stringify(next)); return "ok"; } } } }, ...args);
        return value;
    };
    assert.deepEqual(write("removeGrant", grant), [long]);
    assert.deepEqual(write("removeGrant", long.grant), [short]);
    assert.deepEqual(write("saveGrant", { grant: "application:a", label: "Type any text in a" }), [short, long, { grant: "application:a", label: "Type any text in a" }]);
    assert.deepEqual(write("saveGrant", { grant: long.grant, label: "Run any command in /home/user/deep" }), [short, { grant: long.grant, label: "Run any command in /home/user/deep" }]);
}

function changedManifest(source, change) {
    const raw = JSON.parse(source);
    const before = JSON.stringify(raw);
    change(raw);
    const after = JSON.stringify(raw);
    assert.notEqual(after, before, "the manifest control changes its field");
    return after;
}
function withoutOption(options, value) {
    assert.equal(options.filter(option => option.value === value).length, 1, value + ": one option to remove");
    return options.filter(option => option.value !== value);
}
// RAW, a manifest, without the Voice provider option VALUE, which no field
// shown by the provider names either, so the judge accepts it.
function withoutProvider(raw, value) {
    raw.schema.voiceProvider.options = withoutOption(raw.schema.voiceProvider.options, value);
    for (const entry of Object.values(raw.schema))
        if (entry.shownWhen && entry.shownWhen.setting === "voiceProvider") entry.shownWhen.in = entry.shownWhen.in.filter(shown => shown !== value);
}


// This terminal only sends the request. It never owns capture or opens audio.
function verifyMicrophoneAction(script, root) {
    const library = path.join(root, "tui-lib"), command = path.join(root, "vgshell");
    fs.writeFileSync(library, 'vgs_tui_header() { printf "%s\\n" "$@"; }\nvgs_tui_error() { printf "%s\\n" "$*" >&2; }\n');
    fs.writeFileSync(command, '#!/bin/bash\n[[ $# == 6 && $1 == ipc && $2 == call && $3 == vgs.jarvis && $4 == invoke && $5 == check-microphone && -z $6 ]] || exit 2\nprintf "%s\\n" "$CHECK_REPLY"\n', { mode: 0o700 });
    for (const reply of ["ok", "refused: microphone-check=unavailable"]) {
        const result = cp.spawnSync("/bin/bash", [script], { encoding: "utf8",
            env: { PATH: root, VGS_TUI_LIB: library, CHECK_REPLY: reply } });
        assert.equal(result.status, reply === "ok" ? 0 : 1, "the action reports daemon refusal");
        if (reply !== "ok") assert.notEqual(result.stderr.trim(), "", "a refused check names its failure");
    }
}

// The Preview screen asks the service, and for a cloud voice asks the
// user first; it speaks nothing itself. Each refusal key shows its own
// message. A stub vgshell logs each invoke and answers from the scenario.
function runScreen(script, root, scenario) {
    const library = path.join(root, "tui-lib"), command = path.join(root, "vgshell"), log = path.join(root, "screen.log");
    fs.rmSync(log, { force: true });
    fs.writeFileSync(library, [
        'vgs_tui_header() { :; }', 'vgs_tui_success() { printf "success\\n" >> "$SCREEN_LOG"; }',
        'vgs_tui_error() { printf "%s\\n" "$*" >&2; }',
        'vgs_tui_confirm() { printf "confirm\\n" >> "$SCREEN_LOG"; [[ $CONFIRM == yes ]]; }',
        'vgs_tui_close_prompt() { printf "close %s\\n" "$1" >> "$SCREEN_LOG"; }', ""].join("\n"));
    fs.writeFileSync(command, '#!/bin/bash\n[[ $# == 6 && $1 == ipc && $2 == call && $3 == vgs.jarvis && $4 == invoke ]] || exit 2\n'
        + 'printf "%s %s\\n" "$5" "$6" >> "$SCREEN_LOG"\ncase $6 in kind) printf "%s\\n" "$KIND" ;; play) printf "%s\\n" "$PLAY" ;; *) printf "%s\\n" "$FILE" ;; esac\n', { mode: 0o700 });
    const result = cp.spawnSync("/bin/bash", [script], { encoding: "utf8",
        env: { PATH: root + ":/usr/bin:/bin", VGS_TUI_LIB: library, SCREEN_LOG: log, KIND: "", PLAY: "", FILE: "", CONFIRM: "", ...scenario } });
    return { status: result.status, stderr: result.stderr, log: fs.existsSync(log) ? fs.readFileSync(log, "utf8").trim().split("\n") : [] };
}
// Edit uses the shared production helper. Only IPC and editors are stand-ins;
// the close prompt records its status instead of waiting for a key.
function verifyEditAction(script, root) {
    const library = path.join(root, "edit-lib"), log = path.join(root, "edit.log");
    const realLibrary = path.join(__dirname, "..", "bin/lib/tui.sh");
    fs.writeFileSync(library, 'source "' + realLibrary + '"\nvgs_tui_close_prompt() { printf "close %s\\n" "$1" >> "$SCREEN_LOG"; }\n');
    fs.writeFileSync(path.join(root, "vgshell"), '#!/bin/bash\n[[ $# == 6 && $1 == ipc && $2 == call && $3 == vgs.jarvis && $4 == invoke && $5 == instructions-file && -z $6 ]] || exit 2\nprintf "instructions-file\\n" >> "$SCREEN_LOG"\nprintf "%s\\n" "$FILE"\n', { mode: 0o700 });
    for (const name of ["nvim", "nano", "code", "codium"])
        fs.writeFileSync(path.join(root, name), '#!/bin/bash\nprintf "' + name + ' %s\\n" "$*" >> "$SCREEN_LOG"\nprintf "editor: error=fixture\\n" >&2\nexit "$EDIT_STATUS"\n', { mode: 0o700 });
    const file = "/home/user/Jarvis/AGENTS.md";
    for (const [name, visual, editor, code, expected] of [
        ["visual", "nvim -R", "nano", 0, "nvim -R " + file],
        ["editor", "", "nano -w", 0, "nano -w " + file],
        ["code", "code --wait -w --reuse-window", "nano", 0, "code --reuse-window " + file],
        ["codium", "", "codium --wait", 0, "codium " + file],
        ["failed-editor", "nvim", "nano", 4, "nvim " + file],
        ["homeless", "nvim", "", 1, null]
    ]) {
        fs.rmSync(log, { force: true });
        const result = cp.spawnSync("/bin/bash", [script], { encoding: "utf8", timeout: 5000,
            env: { PATH: root, VGS_TUI_LIB: library, SCREEN_LOG: log,
                FILE: expected === null ? "refused: home=none" : file,
                VISUAL: visual, EDITOR: editor, EDIT_STATUS: String(code), VGS_TEST_RUN: "1" } });
        assert.equal(result.status, code, name + ": status");
        const calls = fs.readFileSync(log, "utf8").trim().split("\n");
        assert.deepEqual(calls, ["instructions-file", ...(expected ? [expected] : []), ...(code ? ["close " + code] : [])], name + ": calls");
        if (expected) assert.equal(result.stderr, "editor: error=fixture\n", name + ": real editor error");
        else assert.notEqual(result.stderr, "", name + ": missing home cause");
    }
}

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "SetupGate.js");
const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;

// Voice setup can be complete while its microphone check is still open.
// Only the daemon's missing model blocks chat in those readings.
{
    const gate = load(file);
    for (const [causes, check, expected] of [
        [["brain=unselected"], { kind: "ready" }, "setupModel"],
        [["brain=unselected"], { kind: "failed" }, "setupModel"],
        [["brain=unselected"], { kind: "recording" }, "setupModel"],
        [["speech=local-loading"], { kind: "ready" }, "setupVoice"],
        [["speech=local-not-set-up", "brain=unselected"], { kind: "ready" }, "setupVoice"]
    ]) {
        const values = gate.readiness({ kind: "answered", causes }, { kind: "empty" });
        values.setupVoice = gate.voiceCheck(values.setupVoice, check);
        const problems = setupState.setupProblems(judge.statusRows(manifest, values), [], jarvisOn);
        assert.equal(gate.consoleStep(values, problems).key, expected);
    }
    console.log("test-jarvis-setup-gate: console steps passed");
}

// The real Edit declaration must raise the installation notice when its
// picker is unavailable. Other Jarvis tools do not hold this file editor.
{
    const raw = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8"));
    function verifyEditRequirements(source) {
        const judged = judge.validateManifest(source, path.dirname(file));
        assert.equal(judged.ok, true);
        for (const [missing, expected] of [[[], []], [["gum"], ["gum"]], [["gio"], []], [["gio", "gum"], ["gum"]]]) {
            assert.deepEqual(Array.from(judge.tuiMissingRequirements(judged.manifest, "edit-instructions", missing)), expected);
            const request = judge.tuiRunFor(judged.manifest, true, "/snapshot", { launcher: "present", busy: [], run: "fixture" }, "edit-instructions", missing);
            assert.equal(request.ok, true);
            assert.equal(request.kind || "launch", expected.length ? "install" : "launch");
        }
    }
    verifyEditRequirements(raw);
    const withoutPicker = structuredClone(raw);
    withoutPicker.tui["edit-instructions"].requires = ["gio"];
    assert.throws(() => verifyEditRequirements(withoutPicker), assert.AssertionError);
    console.log("test-jarvis-setup-gate: control=edit-picker-requirement rejected=true");
}

// The page must show the download and memory before setup, and keep Remove
// reachable after a stop. Exercise the actual Settings projection: an extra
// can lose its text beside a button even when the status write succeeds.
function verifyLocalModel(gate) {
    const entry = manifest.status.localModel;
    assert.ok(entry, "Settings declares a local model step");
    assert.equal(manifest.requirements.find(row => row.name === "ollama").requestOnly, true);
    const ollama = "fixture-ollama";
    const model = "vgs-jarvis:bonsai-2-27b-f3c4f4208659";
    const selected = { brain: ollama, model };
    const ready = { tone: "ok", text: "Bonsai 2 27B is ready", action: "remove", model };
    const removed = { tone: "info", text: "Available", action: "setup", removed: [model] };
    // Only a refused save from this session can offer a settings-only retry.
    // A saved receipt alone or a later choice on another provider cannot.
    for (const [label, choice, failed, action] of [
        ["old receipt", selected, null, "setup"],
        ["removed selection", selected, [model], "retry"],
        ["removed backup", { fallbacks: [selected] }, [model], "retry"],
        ["new choice", { brain: ollama, model: "new" }, [model], "setup"],
        ["another provider", { brain: "other", model }, [model], "setup"]
    ]) {
        const localModel = plain(gate.localModelStep(removed, choice, ollama, failed));
        assert.equal(judge.statusWrite(manifest, {}, "localModel", localModel).ok, true, label);
        const press = judge.statusActionRequest(manifest, "vgs.jarvis", true, { localModel }, "localModel");
        assert.deepEqual([press.kind, press.action || press.name], action === "retry" ? ["handler", "retry"] : ["tui", "setup-model"], label);
        assert.equal(localModel.aside, undefined, label + ": no second removal");
        if (action === "retry") {
            const row = judge.statusRows(manifest, { localModel }).find(item => item.key === "localModel");
            const view = settings.stepView(row, String, jarvisOn, []);
            assert.ok(view.text.length <= CHIP_TITLE_MAX && view.hint.length > view.text.length, label + ": the failure fits beside its explanation");
        }
    }
    for (const [label, reading, choice, action, aside] of [
        ["offer", { tone: "info", text: "Bonsai 2 27B · 8.3 GB download · 11.7 GB of graphics memory", action: "setup" }, {}, "setup-model", null],
        ["no card", { tone: "info", text: "No card", action: false }, {}, null, null],
        ["small card", { tone: "info", text: "No model for this graphics card has passed the tests yet", action: false }, {}, null, null],
        ["checking", { tone: "info", text: "Ollama is checking Bonsai 2 27B", action: "check" }, {}, "check", null],
        ["running", { tone: "info", text: "Setting up" }, {}, null, null],
        ["removing", { tone: "info", text: "Removing the local model" }, {}, null, null],
        ["busy", { tone: "info", text: "The graphics card is busy. Close a game or another AI app and try again.", action: "setup" }, {}, "setup-model", null],
        ["failed", { tone: "warning", text: "Jarvis could not read the models in Ollama", action: "setup" }, {}, "setup-model", null],
        ["stopped", { tone: "warning", text: "Bonsai 2 27B is downloaded, but not tested yet", action: "setup", aside: true }, {}, "setup-model", "remove-model"],
        ["selected", ready, selected, "setup-model", "remove-model"],
        ["another choice", ready, { brain: "other", model }, "setup-model", "remove-model"],
        ["another model", ready, { brain: ollama, model: "other" }, "setup-model", "remove-model"],
        ["removed", removed, {}, "setup-model", null]
    ]) {
        const value = plain(gate.localModelStep(reading, choice, ollama));
        assert.equal(judge.statusWrite(manifest, {}, "localModel", value).ok, true, label + ": accepted status");
        const values = { localModel: value };
        const rows = judge.statusRows(manifest, values);
        const row = rows.find(item => item.key === "localModel");
        assert.equal(settings.besideRows(rows, []).find(item => item.key === row.key).group, "AI model", label);
        assert.equal(needsUser([row]), false, label + ": an extra never blocks setup");
        const view = settings.stepView(row, String, jarvisOn, []);
        const displayed = [view.text, view.hint, ...view.lines].filter(Boolean);
        assert.equal(displayed.filter(line => line === reading.text).length, 1, label + ": the full reading appears once");
        assert.ok(view.text.length <= CHIP_TITLE_MAX, label + ": the value or tag stays short");
        if (label === "offer") assert.equal(view.text, "", "the offer does not repeat beside its button");
        const buttons = actionRow(row, []);
        assert.equal(buttons.aside?.name ?? null, aside, label + ": second action");
        const press = judge.statusActionRequest(manifest, "vgs.jarvis", true, values, row.key);
        assert.equal(press.ok ? press.name || press.action : null, action, label + ": main action");
    }
}

// The core retains the previous run across shell restarts and while a new
// run is open. Only a fresh success can replace the user's model or backup.
function verifyLocalModelCompletion(gate) {
    const started = Date.parse("2026-12-31T12:00:00Z");
    const endedAt = "2026-12-31T12:00:01Z";
    const success = { running: false, endedAt, code: 0 };
    for (const [label, run, seen, expected] of [
        ["no run", null, null, false],
        ["first opening", { ...success, endedAt: "2026-12-31T11:59:59Z" }, null, false],
        ["still running", { ...success, running: true }, null, false],
        ["cancelled", { ...success, code: 130 }, null, false],
        ["failed", { ...success, code: 1 }, null, false],
        ["missing time", { ...success, endedAt: null }, null, false],
        ["invalid time", { ...success, endedAt: "?" }, null, false],
        ["fresh success", success, null, true],
        ["same success again", success, endedAt, false]
    ]) assert.equal(gate.localModelCompletion(run, started, seen), expected, label);
}

// An extra the user may add is a step on Settings, never a fact on Details:
// the installs and Instructions. Accounts and keys, and AI apps and models on
// this computer, are lists of their own on Settings, with Add API key and
// Find more under them.
{
    const lists = judge.statusRows(manifest, { providerKeys: [], apps: [] });
    assert.deepEqual(Array.from(settings.rowsEntries(lists, "Settings").filter(entry => ["providerKeys", "apps"].includes(entry.key)), entry => [entry.key, entry.label, entry.action.label]),
        [["providerKeys", "Accounts and keys", "Add API key"], ["apps", "AI apps and models on this computer", "Find more"]], "the key and app lists stand on Settings");
    assert.deepEqual(Array.from(settings.rowsEntries(lists, "Details"), entry => entry.key).filter(key => ["providerKeys", "apps"].includes(key)), [],
        "neither list is a Details reading");
    const OPTIONAL = [
        ["instructions", "Edit"],
        ["input", "Check"],
        ["browser", "Set up browser"],
        ["setupFleet", "Set up"]
    ];
    const values = Object.fromEntries(OPTIONAL.map(([key]) => [key, { tone: "warning", text: "Not set up", action: true }]));
    // The Agent fleet row names one of its declared routes (fleetRoute).
    values.setupFleet.action = "setup";
    values.setupVoice = { tone: "ok", text: "Ready", action: "check" };
    const status = judge.statusRows(manifest, values);
    const tuis = judge.listedTuis(manifest);
    const setup = stepRows(status);
    for (const [key, label] of OPTIONAL) {
        const step = setup.find(item => item.key === key);
        assert.ok(step, key + ": a step on Settings");
        assert.deepEqual([step.entry.setup, setupState.stepReading(step.entry, jarvisOn, []), step.button.label], ["optional", "todo", label], key + ": optional action");
        assert.equal(detailActionRows(status).some(row => row.key === key), false, key + ": no fact on Details");
    }
    const INSTALLED = ["shell", "browserDriver"];
    const lacking = Object.fromEntries(INSTALLED.map(key => [key, { tone: "warning", text: "Not installed", action: true }]));
    const lackingStatus = judge.statusRows(manifest, lacking);
    assert.deepEqual(Array.from(lackingStatus).filter(entry => INSTALLED.includes(entry.key) && entry.action !== null).map(entry => String(entry.key)), [],
        "tool facts declare no install action");
}

// Jarvis declares no `secrets`, so of its status only an extra may name a
// Settings field. The setup summary draws on no tab, and Sign in is the AI
// model step's action alone. Local voice is a Details reading: its setup is
// the Voice step's Set up local voice, which opens from that step alone.
// The Settings fields a status hint links, each one the manifest declares.
function settingLinks(hint) {
    const fields = [...hint.matchAll(/\(page:vgs\.jarvis\/Settings\/(\w+)\)/g)].map(match => match[1]);
    const declared = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")).settings;
    assert.deepEqual(fields.filter(field => !Object.prototype.hasOwnProperty.call(declared, field)), [], "a hint links only declared settings");
    return fields;
}
function localSetupManifest() {
    const raw = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8"));
    raw.status.localRuntime.action = { label: "Set up local voice", tui: "setup-local" };
    const judged = judge.validateManifest(raw, path.dirname(file));
    assert.equal(judged.ok, true, "the control's manifest passes the judge");
    return judged.manifest;
}
function verifyPlacement(gate, manifest) {
    assert.equal(manifest.secrets, undefined, "Jarvis declares no stored keys");
    assert.deepEqual(Object.keys(manifest.status).filter(key => manifest.status[key].setting !== undefined && manifest.status[key].setup !== "optional"), [],
        "only an extra stands under a Settings field");
    assert.equal(Object.prototype.hasOwnProperty.call(manifest.status, "setupSignIn"), false, "no Sign in row beside the AI model step");
    assert.equal(manifest.status.localRuntime.action === undefined && manifest.status.localRuntime.actions === undefined, true,
        "the Local voice reading declares no action");
    const values = { setup: { tone: "warning", text: "Not ready", hint: "Complete AI model" },
        setupVoice: { tone: "warning", text: "Not set up", action: "setup" },
        localRuntime: plain(gate.localVoiceStep({ tone: "warning", text: "Not set up", action: true }, "local", { tone: "ok", text: "Done" })) };
    const status = judge.statusRows(manifest, values);
    assert.equal(status.some(row => row.key === "setup"), false, "the setup summary draws on no tab");
    const setup = stepRows(status);
    const opening = setup.concat(detailActionRows(status)).filter(item => item.button !== null && item.button.name === "setup-local");
    assert.deepEqual(opening.map(item => String(item.key)), ["setupVoice"], "Set up local voice opens from the Voice step alone");
}
const ABSENT = { tone: "warning", text: "Not set up", action: true };
const READY = { tone: "ok", text: "Ready", action: false };
const INPUT_ABSENT = { tone: "warning", text: "Input tools unavailable", action: true };
const INPUT_READY = { tone: "ok", text: "Keys ready; pointer ready", action: true };
const LOCAL_ABSENT = { tone: "warning", text: "Not set up", action: true };
const LOCAL_READY = { tone: "ok", text: "Ready: small", action: false };
// Required steps in Settings and optional actions in Details:
// browser and input each offer their action once while it applies, and
// local voice only on the Voice step while that step offers it.
// Provider key actions belong beside their Account fields. [label, the
// voice the daemon runs, the daemon's causes, the local voice, browser
// and input readings, the rows that offer those three screens, the Local
// voice row's chip tone].
const ONCE = [
    ["partial under Local", "local", ["brain=unselected", "speech=local-not-set-up"], LOCAL_ABSENT, ABSENT, INPUT_ABSENT,
        { "setup-local": ["setupVoice"], "setup-browser": ["browser"], "setup-input": ["input"] }, "info"],
    ["local voice open under Local beside a done Voice step", "local", ["brain=unselected"], LOCAL_ABSENT, ABSENT, INPUT_ABSENT,
        { "setup-local": [], "setup-browser": ["browser"], "setup-input": ["input"] }, "warning"],
    ["dictation setup leaves local voice maintenance available", "local", ["speech=dictation-absent"], LOCAL_ABSENT, ABSENT, INPUT_ABSENT,
        { "setup-local": [], "setup-browser": ["browser"], "setup-input": ["input"] }, "warning"],
    ["done under Local", "local", [], LOCAL_READY, READY, INPUT_READY, { "setup-local": [], "setup-browser": [], "setup-input": ["input"] }, "success"],
    ["partial under Realtime", "realtime", ["brain=unselected"], LOCAL_ABSENT, ABSENT, INPUT_ABSENT,
        { "setup-local": [], "setup-browser": ["browser"], "setup-input": ["input"] }, "info"]
];
// One task, setting up the local voice, takes one open step in Settings
// (VGS-1508). Every pair of a Voice step and a Local voice reading under
// each voice: `voice` is [label, the daemon's answer the Voice step reads],
// `local` is [label, setup-local's reading, or the kind of a failed check
// (SetupGate.checkFailure)].
// The start causes of the jarvis-causes scenes whose Voice step reads Not
// checked: [label, the daemon's cause].
const FAILED_STARTS = [
    ["hello timeout", "jarvis: hello=timeout"],
    ["node too old", "jarvis: node=20.19.5 need=22"],
    ["daemon exit", "jarvis: daemon=exit code=1 status=0"],
    ["wire defect", "jarvis: protocol=identity"]];
const LOCAL_VOICE_TASK = {
    voice: [
        ["not set up", { kind: "answered", causes: ["speech=local-not-set-up"] }],
        ["checking", { kind: "checking" }],
        ["stopped", { kind: "stopped" }],
        ["a failed start", { kind: "problem", cause: "jarvis: hello=timeout" }],
        ["done", { kind: "answered", causes: [] }],
        ["did not start", { kind: "answered", causes: ["speech=local-not-ready"] }],
        ["timed out", { kind: "answered", causes: ["speech=local-ready-timeout"] }],
        ["loading", { kind: "answered", causes: ["speech=local-loading"] }],
        ["not enough memory", { kind: "answered", causes: ["speech=local-memory-insufficient"] }],
        ["dictation to set up", { kind: "answered", causes: ["speech=dictation-absent"] }],
        ["a cloud voice key to choose", { kind: "answered", causes: ["speech=live-key-required"] }]
    ],
    local: [
        ["not set up", LOCAL_ABSENT],
        ["setting up", { tone: "info", text: "Setting up", action: false }],
        ["ready", LOCAL_READY],
        ["needs verification", { tone: "warning", text: "Choose Set up to check it again", action: true }],
        ["check failed", "failed"],
        ["check unreadable", "unreadable"],
        ["check timed out", "timeout"]
    ],
    providers: ["local", "elevenlabs", "realtime", "gemini"]
};
// [label, probe value, requires, missing, null for the probe value itself or
// the commands the withheld value names].
const SETUP = [
    ["nothing required", ABSENT, [], ["agent-browser"], null],
    ["required and found", ABSENT, ["agent-browser"], [], null],
    ["another command missing", ABSENT, ["agent-browser"], ["bwrap", "uv"], null],
    ["ready with its command found", READY, ["agent-browser"], ["bwrap"], null],
    ["required and missing", ABSENT, ["agent-browser"], ["bwrap", "agent-browser"], ["agent-browser"]],
    ["ready yet missing", READY, ["agent-browser"], ["agent-browser"], ["agent-browser"]],
    ["two of three missing", ABSENT, ["node", "agent-browser", "chromium"], ["chromium", "node"], ["node", "chromium"]]
];
const oldModel = { engine: "parakeet", model: "parakeet-tdt-0.6b-v3", version: "voxtype 2.0.0", compiled: true, installed: false, migration: true };
const retiredModel = { ...oldModel, model: "parakeet-unified-en-0.6b", migration: false, retired: true };
const oldTool = { engine: "", model: "", version: "voxtype 1.4.5", compiled: false, installed: false, update: true };
const failedModel = { engine: "parakeet", model: "parakeet-tdt-0.6b-v3-Q8_0.gguf", version: "voxtype 2.0.0", compiled: true, installed: true, loadFailed: true };
// The local voice's dictation recording: [label, the voice, the lent state,
// the commands the scan misses, the cause the hello carries, the Voice
// step's value (the cause's DICTATION entry, the withheld form, LOADING or
// DONE as the Voice step carries them, with no action), whether it offers
// Set up dictation]. voxtype missing reads failed
// in the core. Set up dictation is offered where the core's setup applies;
// another voxtype or another microphone is the user's to change in Voice.
const DICTATION = [
    ["old speech model", "local", { daemon: "absent", setup: oldModel }, [], "speech=dictation-migration", "entry", false],
    ["retired speech model", "local", { daemon: "absent", setup: retiredModel }, [], "speech=dictation-retired", "entry", false],
    ["old voxtype", "local", { daemon: "absent", setup: oldTool }, [], "speech=dictation-update", "entry", false],
    ["failed model load", "local", { daemon: "failed", setup: failedModel }, [], "speech=dictation-load-failed", "entry", false],
    ["ElevenLabs hears through the old model", "elevenlabs", { daemon: "absent", setup: oldModel }, [], "speech=dictation-migration", "entry", false],
    ["another daemon holds the old model", "local", { daemon: "elsewhere", setup: oldModel }, [], "speech=dictation-elsewhere", "entry", false],
    ["Realtime ignores the old model", "realtime", { daemon: "absent", setup: oldModel }, [], "", "done", false],
    ["Gemini ignores the old tool", "gemini", { daemon: "absent", setup: oldTool }, [], "", "done", false],
    ["configured engine missing", "local", { daemon: "absent", device: "default", setup: { engine: "moonshine", model: "base", version: "voxtype 1.1.0", compiled: false, installed: true } }, [], "speech=dictation-absent", "named", true, ["moonshine"]],
    ["configured model missing", "local", { daemon: "absent", device: "default", setup: { engine: "moonshine", model: "base", version: "voxtype 1.1.0", compiled: true, installed: false } }, [], "speech=dictation-absent", "named", true, ["base"]],
    ["configured engine and model missing", "local", { daemon: "absent", device: "default", setup: { engine: "moonshine", model: "base", version: "voxtype 1.1.0", compiled: false, installed: false } }, [], "speech=dictation-absent", "named", true, ["moonshine", "base"]],
    ["voxtype missing", "local", { daemon: "failed", device: "" }, ["voxtype"], "speech=dictation-failed", "withheld", true],
    ["daemon absent", "local", { daemon: "absent", device: "" }, [], "speech=dictation-absent", "entry", true],
    ["daemon failed", "local", { daemon: "failed", device: "" }, [], "speech=dictation-failed", "entry", true],
    ["another voxtype", "local", { daemon: "elsewhere", device: "" }, [], "speech=dictation-elsewhere", "entry", false],
    ["another device", "local", { daemon: "ready", device: "alsa_input.usb-fixture" }, [], "speech=dictation-device", "entry", false],
    ["daemon starting", "local", { daemon: "starting", device: "" }, [], "speech=dictation-starting", "loading", false],
    ["ready on the default", "local", { daemon: "ready", device: "default" }, [], "", "done", false],
    ["Realtime voice", "realtime", { daemon: "failed", device: "" }, ["voxtype"], "", "done", false],
    ["ElevenLabs voice, which hears through dictation", "elevenlabs", { daemon: "failed", device: "" }, ["voxtype"], "speech=dictation-failed", "withheld", true],
    ["ElevenLabs voice on another device", "elevenlabs", { daemon: "ready", device: "alsa_input.usb-fixture" }, [], "speech=dictation-device", "entry", false],
    ["state unread", "local", null, [], "", "done", false]
];
// The Agent fleet row: [label, the home folder, the mail tool found in it,
// whether the row shows and offers setup].
const FLEET = [
    ["no home chosen", null, null, false, false],
    ["a home without the mail tool", "/h/Jarvis", null, true, true],
    ["a home with the mail tool", "/h/Jarvis", "/h/Jarvis/.agents/skills/mailbox/scripts/lane-mail", true, false]
];
// The Cloned voice setup row (VGS-1385, VGS-2735): [label, setup-local's
// clone status answer, the voice the daemon runs, [the Local voice model
// chosen with Auto resolved, "" before LocalTier's reading, and the model
// setup left ready, null for none], the published row's tone and action,
// whether it carries a hint of why, the TUI its press opens or null, the
// withheld reason of SetupGate's CLONE_WITHHELD it shows or null, whether
// it offers Set up local voice beside it]. Set up is withheld under a cloud
// voice, beside another chosen model, and beside a chosen Large that is not
// ready yet, which offers the step that readies it; Remove recording stays
// offered whatever the voice. The owner's report (VGS-2735, 22 November):
// home showed "Auto: Large" chosen while the row said Needs the Large
// model; the clone probe read the Large model not ready (comment of 28
// November), the "a chosen Large that is not set up" case. The row is an
// optional step in Settings. It never adds a Needs attention entry.
const CLONE_ANSWER = { tone: "info", text: "Not set up", action: "setup", recording: false, tierReady: true };
const CLONE_READY = { tone: "ok", text: "Ready", action: "remove", recording: true, tierReady: true };
const LARGE_READY = ["large", "large"];
const CLONED = [
    ["a resolved Local voice on the Large model offers setup", CLONE_ANSWER, "local", LARGE_READY, "info", "setup", false, "clone-voice", null, false],
    ["the Realtime voice withholds setup", CLONE_ANSWER, "realtime", LARGE_READY, "info", undefined, true, null, "provider", false],
    ["the ElevenLabs voice withholds setup", CLONE_ANSWER, "elevenlabs", LARGE_READY, "info", undefined, true, null, "provider", false],
    ["a smaller chosen model withholds setup", { ...CLONE_ANSWER, tierReady: false }, "local", ["small", "small"], "info", undefined, true, null, "tier", false],
    ["a chosen Large that is not set up says so and offers its setup", { ...CLONE_ANSWER, tierReady: false }, "local", ["large", null], "info", undefined, true, null, "notReady", true],
    ["Auto choosing Large while another model is ready", CLONE_ANSWER, "local", ["large", "small"], "info", undefined, true, null, "notReady", true],
    ["a chosen Large the clone probe reads not ready", { ...CLONE_ANSWER, tierReady: false }, "local", LARGE_READY, "info", undefined, true, null, "notReady", true],
    ["a smaller chosen model cannot borrow a ready Large", CLONE_ANSWER, "local", ["small", "large"], "info", undefined, true, null, "tier", false],
    ["before the model's reading no model is named", { ...CLONE_ANSWER, tierReady: false }, "local", ["", null], "info", undefined, false, null, "unread", false],
    ["a ready cloned voice offers Remove and says what the recording gives", CLONE_READY, "local", LARGE_READY, "ok", "remove", true, "clone-voice-remove", null, false],
    ["a recording keeps Remove under the Realtime voice", CLONE_READY, "realtime", LARGE_READY, "ok", "remove", true, "clone-voice-remove", "provider", false],
    ["a recording keeps Remove beside another model", { ...CLONE_READY, tone: "warning", tierReady: false }, "local", ["small", "small"], "info", "remove", true, "clone-voice-remove", "tier", false],
    ["a recording keeps Remove beside a chosen Large not ready", CLONE_READY, "local", ["large", null], "info", "remove", true, "clone-voice-remove", "notReady", true],
    ["a failed read offers setup", { tone: "warning", text: "Setup check failed", action: true }, "local", LARGE_READY, "info", "setup", false, "clone-voice", null, false],
    ["a timed-out read words its state", { tone: "warning", text: "Setup check timed out", hint: "Try again", action: true, lines: ["setup=probe-timeout"] },
        "local", LARGE_READY, "info", "setup", true, "clone-voice", null, false],
    ["a setup in progress offers nothing", { ...CLONE_ANSWER, text: "Setting up", action: false }, "local", LARGE_READY, "info", undefined, false, null, null, false],
];
// A hint's sentences and the copy rule are the manifest judge's
// (judge.hintSentences, judge.hintFits).
function oneSentence(text) {
    return judge.hintSentences(text).length === 1 && judge.hintFits(text);
}
function verifyClonedVoice(gate, judged) {
    for (const [label, answer, provider, [selected, ready], tone, action, reasoned, tui, reason, aside] of CLONED) {
        const value = plain(gate.clonedVoiceStep(answer, provider, selected, ready));
        assert.equal(judge.statusWrite(judged, {}, "clonedVoiceSetup", value).ok, true, label + ": the manifest judge accepts the row");
        assert.deepEqual([value.tone, value.action, value.hint !== undefined], [tone, action, reasoned], label);
        assert.deepEqual(keyedCauses(value, ["text", "hint", "lines"]), [], label + ": the row draws no keyed cause");
        const withheld = reason === null ? null : gate.CLONE_WITHHELD[reason];
        if (reason === null) assert.equal(Object.values(gate.CLONE_WITHHELD).some(row => row.hint !== undefined && row.hint === value.hint), false,
            label + ": the hint names no withheld reason");
        else assert.equal(value.hint, withheld.hint, label + ": the hint names " + reason);
        if (withheld !== null && (action === undefined || reason !== "provider")) assert.equal(value.text, withheld.text, label + ": the text names the reason");
        // The owner's report: a chosen Large never reads as a missing choice.
        if (provider === "local" && selected === "large") assert.notEqual(value.text, gate.CLONE_WITHHELD.tier.text, label + ": a chosen Large is never asked for");
        assert.equal(value.hint === gate.CLONE_READY_HINT, tone === "ok" && reason === null, label + ": only a ready row with nothing withheld takes the done hint");
        const row = judge.statusRows(judged, { clonedVoiceSetup: value }).find(entry => entry.key === "clonedVoiceSetup");
        assert.deepEqual([row.action.offered, row.action.tui || null], [tui !== null, tui], label + ": its press");
        assert.equal(needsUser([row]), false, label + ": the row alone opens no Setup needed");
        assert.equal(settings.detailEntries([row], jarvisOn).length, 0, label + ": no fact on Details");
        const steps = stepRows(judge.statusRows(judged,
            { setupVoice: { tone: "warning", text: "Not set up", action: "setup" }, clonedVoiceSetup: value })).filter(item => item.key === "clonedVoiceSetup");
        assert.equal(steps.length, 1, label + ": one extra on Settings");
        assert.equal(steps[0].entry.setup, "optional", label + ": the step never waits on the user");
        assert.equal(steps[0].button === null ? null : String(steps[0].button.name), tui, label + ": the step offers its action");
        assert.equal(steps[0].aside === null ? null : String(steps[0].aside.name), aside ? "setup-local" : null, label + ": the step that readies the Large model");
        const unavailable = reason !== null && action === undefined && !aside && reasoned;
        assert.equal(row.value.available, unavailable ? false : undefined, label + ": a link alone explains a withheld voice");
        if (unavailable) {
            const shown = settings.stepView(row, String, jarvisOn, []);
            assert.deepEqual([shown.text, shown.tone, shown.hint], ["", "", value.hint], label + ": one explanation under the label");
        }
        if (tui !== null)
            assert.deepEqual(plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { clonedVoiceSetup: value }, "clonedVoiceSetup")),
                { ok: true, kind: "tui", name: tui }, label + ": the press opens its TUI");
    }
    assert.notEqual(gate.CLONE_READY_HINT, judged.status.clonedVoiceSetup.hint, "the done hint is not the declared setup instruction");
    assert.equal(oneSentence(gate.CLONE_READY_HINT), true, "the ready hint is one sentence");
    assert.equal(oneSentence(judged.status.clonedVoiceSetup.hint), true, "the declared setup hint is one sentence");
    for (const [reason, field] of [["provider", "voiceProvider"], ["tier", "localTier"]])
        assert.deepEqual(settingLinks(gate.CLONE_WITHHELD[reason].hint), [field], "a withheld cloned voice links the setting it needs: " + reason);
    assert.equal(gate.CLONE_WITHHELD.notReady.aside, true, "a Large voice still to set up offers its setup beside the row");
    assert.equal(judged.tui["clone-voice"].requires.includes("pw-record"), true, "the setup TUI needs its recorder");
}

// A command with a floor: [label, missing, outdated, expected value]. Its
// row says whether it is missing, below its floor or found, and offers no
// action: the page's Requirements section installs or updates it.
const FLOORED = [
    ["found at its floor", ["bwrap"], ["pi"], { tone: "ok", text: "Installed" }],
    ["missing", ["agent-browser"], [], { tone: "warning", text: "Not installed" }],
    ["below its floor", [], ["pi", "agent-browser"], { tone: "warning", text: "Needs an update" }]
];

// The readiness summary from the daemon's answer: [label, answer, the summary's
// tone, the steps still to do, the steps to do that keep their declared
// hint, the AI model's named action while to do, "key" when left out, null
// for none]. A step to do is a warning with its action and, unless its action already
// says what it asks, a hint of its own; a done step is ok with neither.
// No value the summary or steps draw holds a keyed cause (area=cause): the
// summary says its state and hint, and each step words its own cause.
const READINESS = [
    ["ready", { kind: "answered", causes: [] }, "ok", [], []],
    ["nothing set up", { kind: "answered", causes: ["speech=local-not-set-up", "brain=unselected"] }, "warning", ["setupVoice", "setupModel"], ["setupVoice"]],
    ["local voice only", { kind: "answered", causes: ["speech=local-not-ready"] }, "warning", ["setupVoice"], []],
    ["local voice ready timeout", { kind: "answered", causes: ["speech=local-ready-timeout"] }, "warning", ["setupVoice"], []],
    ["probe timeout", { kind: "answered", causes: ["setup=probe-timeout"] }, "ok", [], []],
    ["probe timeout beside an AI model cause", { kind: "answered", causes: ["setup=probe-timeout", "brain=unselected"] }, "warning", ["setupModel"], []],
    ["the AI model only", { kind: "answered", causes: ["brain=account-unavailable"] }, "warning", ["setupModel"], []],
    // ChainedEngine's cause while no speech row exists has no hint of its own.
    ["a cause with no hint of its own", { kind: "answered", causes: ["speech=no-adapter"] }, "warning", ["setupVoice"], ["setupVoice"]],
    // A brain cause with no hint of its own takes the step's.
    ["a brain cause with no hint of its own", { kind: "answered", causes: ["brain=unnamed"] }, "warning", ["setupModel"], []],
    ["a signed-out AI model", { kind: "answered", causes: ["brain=signed-out"] }, "warning", ["setupModel"], [], "signIn"],
    ["a Pi older than the Pi brain's floor", { kind: "answered", causes: ["brain=pi-update"] }, "warning", ["setupModel"], [], null]
];
// Each step's action once done: the voice step's boolean; the AI model's
// manifest entry declares named actions, so its value carries none.
const DONE_ACTION = { setupVoice: false, setupModel: undefined };
// The home folder's causes: Home.js's and Guidance.js's. One without a hint
// of its own takes the step's.
const HOME_CAUSES = ["home=link", "home=path", "home=missing", "home=not-set-up", "home=text", "home=package", "guidance=home-skills-too-large"];
// The Home folder step's action for each cause of HOME_CAUSES that offers one.
const HOME_CAUSE_ACTIONS = { "home=text": "agents", "guidance=home-skills-too-large": "skills", "home=missing": "setup", "home=not-set-up": "setup" };
// Each brain cause asks for its own action.
const BRAIN_CAUSES = ["brain=unselected", "brain=account-unavailable", "brain=model-required", "brain=accounts-unreadable", "brain=signed-out",
    "brain=pi-update"];
// The TUI each of the AI model's named actions opens, from the manifest.
// The AI model step's Add API key runs in the plugin (route handler), so
// its button names no script; Sign in names its own.
const MODEL_TUI = { key: "", signIn: "sign-in" };
const plain = value => JSON.parse(JSON.stringify(value));
const readiness = (gate, answer) => gate.readiness(answer, { kind: "ready", path: "/home/user/Fixture" });
// The voice the daemon hears of: [label, the settings a user changed over the
// manifest's own, the stored cloud voice keys the account reader holds, the
// voice]. A fresh settings file holds only the manifest's values, and a saved
// choice keeps its value, whatever keys are stored.
const KEY = [{ value: "openai-1", label: "OpenAI / fixture", provider: "openai" }];
const GEMINI_KEY = [{ value: "gemini-1", label: "Gemini / fixture", provider: "gemini" }];
const ELEVEN_KEY = [{ value: "eleven-1", label: "ElevenLabs / fixture", provider: "elevenlabs" }];
const VOICE = [
    ["a fresh settings file with no key", {}, [], "local"],
    ["a fresh settings file beside a stored named key", { voiceAccount: "openai-1" }, KEY, "local"],
    ["Local chosen beside a stored key", { voiceProvider: "local", voiceAccount: "openai-1" }, KEY, "local"],
    ["Realtime saved with no key", { voiceProvider: "realtime" }, [], "realtime"],
    ["Realtime saved beside a stored named key", { voiceProvider: "realtime", voiceAccount: "openai-1" }, KEY, "realtime"],
    ["Gemini saved with no key", { voiceProvider: "gemini" }, [], "gemini"],
    ["Gemini saved beside a stored named key", { voiceProvider: "gemini", voiceAccount: "gemini-1" }, GEMINI_KEY, "gemini"],
    ["ElevenLabs saved with no key", { voiceProvider: "elevenlabs" }, [], "elevenlabs"],
    ["ElevenLabs saved beside a stored named key", { voiceProvider: "elevenlabs", voiceAccount: "eleven-1" }, ELEVEN_KEY, "elevenlabs"],
];
// The Voice key the account reader chooses: [label, the stored cloud voice
// keys or null for a failed read, the settings, the Voice key choices it
// publishes, the settings it writes]. Jarvis chooses the sole key of the
// selected cloud voice and never leaves another voice's key chosen (R27).
const VOICE_KEY_CHOICE = two => [
    ["no key", [], { voiceProvider: "realtime", voiceAccount: "" }, [], []],
    ["the sole key is chosen", KEY, { voiceProvider: "realtime", voiceAccount: "" }, ["openai-1"], [["voiceAccount", "openai-1"]]],
    ["a chosen key stays", KEY, { voiceProvider: "realtime", voiceAccount: "openai-1" }, ["openai-1"], []],
    ["keys unread", null, { voiceProvider: "realtime", voiceAccount: "openai-1" }, [], []],
    ["a change to a voice with no key unsets the other voice's key", KEY, { voiceProvider: "gemini", voiceAccount: "openai-1" }, [], [["voiceAccount", ""]]],
    ["a change to a voice with one key chooses it", [...KEY, ...GEMINI_KEY], { voiceProvider: "gemini", voiceAccount: "openai-1" }, ["gemini-1"], [["voiceAccount", "gemini-1"]]],
    ["a change to a voice with two keys unsets the other voice's key", [...KEY, ...two], { voiceProvider: "gemini", voiceAccount: "openai-1" }, ["gemini-1", "gemini-2"], [["voiceAccount", ""]]],
    ["two keys of the voice: none chosen for the user", two, { voiceProvider: "gemini", voiceAccount: "" }, ["gemini-1", "gemini-2"], []],
    ["Local keeps a chosen key", [...KEY, ...GEMINI_KEY], { voiceProvider: "local", voiceAccount: "gemini-1" }, [], []],
    ["Local, which shows no Voice key, offers and chooses none", KEY, { voiceProvider: "local", voiceAccount: "" }, [], []],
    ["the sole ElevenLabs key is chosen", [...KEY, ...ELEVEN_KEY], { voiceProvider: "elevenlabs", voiceAccount: "" }, ["eleven-1"], [["voiceAccount", "eleven-1"]]]
];
// The keyed start causes the service can publish before the first ready state.
// The widget and the Settings steps both read these words from SetupGate.
const START_CAUSES = [
    ["hello timeout", "jarvis: hello=timeout", "hello-timeout"],
    ["Node too old", "jarvis: node=20.19.5 need=22", "node-too-old"],
    ["Node exit", "jarvis: daemon=exit code=78 status=0", "node-too-old"],
    ["voice mute not saved", "jarvis: voice-mute=write-failed", "mute-not-saved"],
    ["daemon exit", "jarvis: daemon=exit code=1 status=0", "daemon-exit"],
    ["daemon ended", "jarvis: daemon=ended", "daemon-exit"],
    ["wire defect", "jarvis: protocol=identity", "wire-defect"],
    ["setting refused", "jarvis: setting=fallbacks label=Backup models", "setting-refused"],
    ["settings refused", "jarvis: settings=refused", "settings-refused"]
];
const ARBITRARY_STDERR = "SyntaxError: fixture";
// The widest start cause title the VGS-1228 sheets show whole in the Setup
// status chip at the Settings window's default width: "Jarvis did not
// answer in time" (tmp/landed-sheets/VGS-1228/r2/jarvis-setup-dark-1.png in
// the base checkout, After 55f0ab7e). The chip draws capitals in a fixed
// width font, so a title's characters measure its width.
const CHIP_TITLE_MAX = "Jarvis did not answer in time".length;
// The Local voice setting: [label, the setting, the pick, the ready tier or
// null, the run a change to the setting starts (null for none), the setting
// after a run ended with that ready tier (null to keep it)].
const TIERS = [
    ["auto on a fresh computer installs the pick", "auto", "large", null, [], null],
    ["a chosen tier on a fresh computer installs it", "medium", "large", null, ["medium"], null],
    ["auto while the pick is ready starts nothing", "auto", "large", "large", null, null],
    ["a chosen tier that is ready starts nothing", "medium", "large", "medium", null, null],
    ["auto beside another ready tier installs the pick", "auto", "large", "small", [], "small"],
    ["a chosen tier beside the ready pick installs it", "medium", "large", "large", ["medium"], "auto"],
    ["choosing the pick by name beside another tier installs it", "large", "large", "small", ["large"], "small"],
    ["a chosen tier beside a third ready tier", "medium", "large", "small", ["medium"], "small"],
    ["the pick by name while it is ready starts nothing", "large", "large", "large", null, null]
];

// The model and effort the Jarvis page offers and saves. Each list is the
// page's read for one sign-in, as its program's adapter narrows it: the
// program's own default first. Copilot's adapter names no effort level.
const LEVELS = ["low", "medium", "high", "xhigh", "max"];
const offer = (value, label, efforts = LEVELS, effort = "") => ({ value, label, efforts, effort });
const FABLE = offer("claude-fable-5-1", "Fable 5.1"), OPUS = offer("claude-opus-5-5[1m]", "Opus 5.5");
const HAIKU = offer("claude-haiku-4-5", "Haiku 4.5", []), SONNET = offer("claude-sonnet-5-5", "Sonnet 5.5", ["low", "high", "xhigh"]);
const CLAUDE = [OPUS, FABLE, HAIKU, SONNET];
const COPILOT = [offer("auto", "Auto", []), offer("claude-opus-5.5", "Claude Opus 5.5", []), offer("gpt-6.1-sol", "GPT-6.1-Sol", [])];
const CODEX = [offer("gpt-6.1-sol", "GPT-6.1-Sol", [...LEVELS, "ultra"], "low"), offer("gpt-6-luna", "GPT-6-Luna", LEVELS, "medium")];
// An Anthropic key's list, its row's own, each at the API's own default.
const ANTHROPIC_KEY = [offer("claude-opus-5-5", "Claude Opus 5.5", LEVELS, "medium"), offer("claude-sonnet-5-5", "Claude Sonnet 5.5", LEVELS, "high"),
    offer("claude-haiku-4-5", "Claude Haiku 4.5", [], "")];
const read = offers => ({ kind: "read", offers });
const CLAUDE_VALUES = ["claude-fable-5-1", "claude-opus-5-5[1m]", "claude-haiku-4-5", "claude-sonnet-5-5"];
const FAILED = { kind: "failed", reason: "harness-exit" };
// [label, the saved model and effort, the page's read, the model and effort
// the page saves and the model its model field shows, the page's model and
// effort choices by value, the sign-in's provider where the row needs one].
// What an unset model's field shows is AccountProviders.modelChoice's
// `shown`, whose comment holds the rule.
const CHOICE = [
    ["Claude Code and nothing saved", {}, read(CLAUDE), ["claude-fable-5-1", "high", "claude-fable-5-1"], CLAUDE_VALUES, ["high", "low", "medium", "xhigh", "max"], "claude"],
    ["Copilot, which offers Opus 5.5, no Fable and no effort level", { effort: "high" }, read(COPILOT), ["claude-opus-5.5", "", "auto"], ["claude-opus-5.5", "auto", "gpt-6.1-sol"], [], "copilot"],
    ["Claude Code without Fable", {}, read([OPUS, HAIKU, SONNET]), ["claude-opus-5-5[1m]", "high", ""], CLAUDE_VALUES.slice(1), ["high", "low", "medium", "xhigh", "max"], "claude"],
    ["a sign-in that offers neither, whose program names its effort", {}, read(CODEX), ["gpt-6.1-sol", "low", "gpt-6.1-sol"], ["gpt-6.1-sol", "gpt-6-luna"], ["low", "medium", "high", "xhigh", "max", "ultra"]],
    ["a preferred model that takes no high effort", {}, read([offer("claude-fable-5-1", "Fable 5.1", ["low", "medium"])]), ["claude-fable-5-1", "", "claude-fable-5-1"], ["claude-fable-5-1"], ["default", "low", "medium"]],
    ["a saved model and effort", { model: "claude-sonnet-5-5", effort: "low" }, read(CLAUDE), ["claude-sonnet-5-5", "low", "claude-sonnet-5-5"], CLAUDE_VALUES, ["default", "low", "high", "xhigh"]],
    ["a saved model whose program names no effort", { model: "claude-sonnet-5-5" }, read(CLAUDE), ["claude-sonnet-5-5", "", "claude-sonnet-5-5"], CLAUDE_VALUES, ["default", "low", "high", "xhigh"]],
    ["the second preferred model saved beside the first", { model: "claude-opus-5-5[1m]" }, read(CLAUDE), ["claude-opus-5-5[1m]", "high", "claude-opus-5-5[1m]"], CLAUDE_VALUES, ["high", "low", "medium", "xhigh", "max"]],
    ["a saved model the list does not name", { model: "gpt-6.1-sol", effort: "max" }, read(CLAUDE), ["gpt-6.1-sol", "max", "gpt-6.1-sol"], CLAUDE_VALUES, ["max"]],
    ["a saved effort the model does not offer", { model: "claude-fable-5-1", effort: "ultra" }, read(CLAUDE), ["claude-fable-5-1", "high", "claude-fable-5-1"], CLAUDE_VALUES, ["high", "low", "medium", "xhigh", "max"]],
    ["a saved model that takes no effort", { model: "claude-haiku-4-5", effort: "high" }, read(CLAUDE), ["claude-haiku-4-5", "", "claude-haiku-4-5"], CLAUDE_VALUES, []],
    ["a sign-in whose list is empty", { model: "claude-fable-5-1", effort: "high" }, read([]), ["claude-fable-5-1", "high", ""], [], []],
    ["no read, as while the page is closed", { model: "claude-fable-5-1", effort: "xhigh" }, { kind: "none" }, ["claude-fable-5-1", "xhigh", "claude-fable-5-1"], ["claude-fable-5-1"], ["xhigh"]],
    ["a read that has not answered and nothing saved", {}, { kind: "reading" }, ["", "", ""], [], [], "claude"],
    ["a read its program did not answer", { model: "claude-fable-5-1", effort: "high" }, FAILED, ["claude-fable-5-1", "high", "claude-fable-5-1"], ["claude-fable-5-1"], ["high"]],
    // Nothing saved and no list: the page shows what Jarvis runs, and saves nothing.
    ["a failed read and nothing saved, for Claude Code", {}, FAILED, ["", "", "claude-fable-5-1"], ["claude-fable-5-1"], ["high"], "claude"],
    ["a failed read and nothing saved, for a program that runs its own model", {}, FAILED, ["", "", "default"], ["default"], [], "codex"],
    ["an Anthropic key and nothing saved", {}, read(ANTHROPIC_KEY), ["claude-opus-5-5", "high", "claude-opus-5-5"],
        ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-4-5"], ["high", "low", "medium", "xhigh", "max"], "anthropic"],
    ["an Anthropic key and its model saved at the API's default", { model: "claude-sonnet-5-5", effort: "high" }, read(ANTHROPIC_KEY),
        ["claude-sonnet-5-5", "high", "claude-sonnet-5-5"], ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-4-5"], ["high", "low", "medium", "xhigh", "max"], "anthropic"],
    ["no read and nothing saved, for an Anthropic key", {}, FAILED, ["", "", "claude-opus-5-5"], ["claude-opus-5-5"], ["high"], "anthropic"]
];
// What the daemon gets with no list read. [label, the saved model and
// effort, the chosen sign-in's provider as the last account read names it,
// undefined before one, the model and effort in the hello].
const UNLISTED = [
    ["Claude Code and nothing saved", {}, "claude", ["claude-fable-5-1", "high"]],
    ["Claude Code and an effort saved alone", { effort: "max" }, "claude", ["claude-fable-5-1", "max"]],
    ["Claude Code and a saved model", { model: "claude-haiku-4-5" }, "claude", ["claude-haiku-4-5", ""]],
    ["Codex and nothing saved", {}, "codex", ["", ""]],
    ["Copilot and a saved model", { model: "auto" }, "copilot", ["auto", ""]],
    ["an Anthropic key and nothing saved", {}, "anthropic", ["claude-opus-5-5", "high"]],
    ["an Anthropic key and an effort saved alone", { effort: "max" }, "anthropic", ["claude-opus-5-5", "max"]],
    ["an Anthropic key and a saved model", { model: "claude-haiku-4-5" }, "anthropic", ["claude-haiku-4-5", ""]],
    ["an OpenAI key and nothing saved", {}, "openai", ["", ""]],
    ["no account read yet", {}, undefined, ["", ""]]
];

// The shipped choice rule against the manifest and the page's select model.
function verifyModelChoice(providers) {
    const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    try {
        for (const [label, saved, listed, want, models, efforts, provider] of CHOICE) {
            const settings = { ...plain(manifest.settings), brain: "claude-team", ...saved };
            const choice = providers.modelChoice(settings, listed, provider);
            assert.deepEqual([choice.model, choice.effort], want.slice(0, 2), label + ": the model and effort the page saves");
            assert.equal(choice.shown, want[2], label + ": the model field shows the model the setting runs");
            assert.deepEqual([choice.models.map(row => row.value), choice.efforts.map(row => row.value)], [models, efforts], label + ": the page's choices");
            const values = {};
            for (const [key, value] of [["models", choice.models], ["efforts", choice.efforts]]) {
                assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": accepted status " + key);
                values[key] = value;
            }
            // A field with nothing offered is not drawn, whatever is saved.
            const page = plain(judge.settingChoices(manifest, values, settings));
            assert.deepEqual([page.model.length === 0, page.effort.length === 0], [models.length === 0, efforts.length === 0], label + ": the fields the page draws");
            // A drawn Model field preserves every offer's real ID. The
            // placeholder carries an unset choice until the reader saves it.
            if (models.length > 0 && settings.model !== "") assert.equal(page.model.some(row => row.value === settings.model), true,
                label + ": the Model field shows what is saved");
        }
        const activationSource = fs.readFileSync(path.join(__dirname, "../shell/Ui/controls/SettingField.qml"), "utf8");
        const activated = [...activationSource.matchAll(/onActivated: index => \{\n                const row = rows\[index\];([\s\S]*?)\n            \}/g)];
        assert.equal(activated.length, 1);
        for (const [provider, ids] of [
            ["ollama", ["fixture-model"]], ["lm-studio", ["fixture-model", "fixture-other"]],
            ["llama-server", ["fixture-model"]], ["codex", ["default", "fixture-model"]]
        ]) {
            const local = provider !== "codex";
            const listed = read(ids.map(id => offer(id, id, [])));
            const choice = providers.modelChoice({ model: "", effort: "" }, listed, provider);
            assert.equal(choice.model, local ? "" : "default", provider + ": local choice is explicit and program default stays selected");
            assert.equal(choice.shown, local ? "" : "default", provider + ": an unset local model shows none");
            const saved = { ...manifest.settings, model: choice.model };
            const page = plain(judge.settingChoices(manifest, { models: choice.models }, saved)).model;
            assert.deepEqual(page.map(row => row.value), ids, provider + ": every offered ID reaches Settings");
            for (const [index, id] of ids.entries()) {
                const writes = [];
                const root = { value: saved.model, customChosen: false, apply: value => writes.push(value) };
                vm.runInNewContext("(index => {\n                const row = rows[index];" + activated[0][1]
                    + "\n})(" + index + ");", { root, rows: page, dynamic: true, shownIndex: -1, currentIndex: -1,
                    Qt: { binding: value => value } });
                assert.deepEqual(writes, id === saved.model ? [] : [id], provider + ": activation writes the offered ID");
            }
        }
        // Labels a user reads: a level by its word, the program's own by
        // name, a model with no list by its saved name, marked when its
        // list could not be read.
        const shown = providers.modelChoice({ model: "claude-sonnet-5-5", effort: "" }, read(CLAUDE)).efforts;
        assert.deepEqual(plain(shown), [{ label: "Model default", value: "default" }, { label: "Low", value: "low" }, { label: "High", value: "high" }, { label: "Extra high", value: "xhigh" }]);
        assert.deepEqual(plain(providers.modelChoice({ model: "claude-fable-5-1", effort: "xhigh" }, { kind: "none" }).models.concat(
            providers.modelChoice({ model: "claude-fable-5-1", effort: "xhigh" }, { kind: "failed" }).models,
            providers.modelChoice({ model: "claude-fable-5-1", effort: "xhigh" }, { kind: "none" }).efforts)),
            [{ label: "claude-fable-5-1", value: "claude-fable-5-1" }, { label: "claude-fable-5-1 (list not read)", value: "claude-fable-5-1" }, { label: "Extra high", value: "xhigh" }]);
    } catch (error) {
        if (error instanceof assert.AssertionError) error.check = "model-choice";
        throw error;
    }
}

// The shipped account reader's model list read, run as the page drives it:
// its bindings, its functions and its process's end, over a stand-in
// process. VIEWED is whether the Settings window shows the Jarvis page,
// and the reader's consoleShown whether the console is open.
// A call the reader queues with Qt.callLater runs at settle(), once per
// function, as the engine runs it back in the event loop. The engine's own
// order of a binding's update and its handlers is
// scripts/qml-tests/tst_jarvis_accounts.qml's to hold.
function listReader(accountsSource, providers, saved, viewed) {
    const binding = name => accountsSource.match(new RegExp("^    readonly property \\w+ " + name + ": (.*)$", "m"));
    const fn = name => accountsSource.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
    const changed = accountsSource.match(/^    onBrainChanged: (.*)$/m);
    const shows = accountsSource.match(/^    onWantedChanged: (.*)$/m);
    const ended = accountsSource.match(/^        id: lister\n[\s\S]*?^        onRunningChanged: \{\n([\s\S]*?)^        \}/m);
    const settings = { brain: "claude-team", model: "", effort: "", ...saved };
    const writes = [], warnings = [], values = {}, queued = [];
    const root = { program: "/fixture/accounts.js", listed: { brain: "", kind: "none" }, seenBrain: null, seenModel: null, providers: {}, consoleShown: false,
        lister: { running: false, again: false, output: "", command: [] },
        shell: { settings, status: { viewed, isOk: judge.statusReplyOk, set: (key, value) => { values[key] = value; return "ok"; } },
            configure: { set: (key, value) => { writes.push([key, value]); settings[key] = value; return "ok"; } } } };
    const globals = { root, Providers: providers, Quickshell: { shellDir: "/fixture/shell" }, console: { warn: text => warnings.push(text) },
        Qt: { callLater: call => { if (!queued.includes(call)) queued.push(call); } } };
    const run = text => vm.runInNewContext("(function() { with(root) { return (" + text + "); } })()", globals);
    for (const name of ["brain", "wanted", "list", "choice"]) {
        assert.ok(binding(name), "the reader binds " + name);
        Object.defineProperty(root, name, { get: () => run(binding(name)[1]) });
    }
    for (const name of ["save", "publishChoice", "readList", "forgetList", "listRead"]) {
        assert.ok(fn(name), "the reader holds " + name);
        root[name] = run(fn(name)[0]);
    }
    assert.ok(changed && shows && ended);
    return { root, settings, writes, warnings, values,
        brainChanged: () => { run(changed[1]); },
        wantedChanged: () => { run(shows[1]); },
        settle() { while (queued.length > 0) queued.shift()(); },
        // The choice's change handler, then the turn's queued calls.
        publish() { root.publishChoice(); this.settle(); },
        // The process ends: with OUTPUT on its stdout, or ended by readList.
        end(output) {
            root.lister.running = false;
            if (output !== undefined) root.lister.output = output;
            vm.runInNewContext("(function() { with(root.lister) { " + ended[1] + " } })()", globals);
        } };
}

function verifyListRead(providers, accountsSource) {
    try {
        // The shell starts with a saved choice and the page closed: no read
        // starts, the saved choice is published and nothing is written.
        const closed = listReader(accountsSource, providers, { model: "claude-fable-5-1", effort: "high" }, false);
        assert.equal(closed.root.wanted, "", "no list is wanted while the page is closed");
        closed.root.readList();
        closed.publish();
        assert.deepEqual(plain([closed.root.lister.running, closed.root.lister.command, closed.root.listed.kind, closed.values.models, closed.writes]),
            [false, [], "none", [{ label: "claude-fable-5-1", value: "claude-fable-5-1" }], []], "no read with the page closed");
        // A sign-in changed with the page closed keeps what is saved.
        closed.brainChanged();
        closed.settle();
        closed.settings.brain = "codex-team";
        closed.brainChanged();
        closed.settle();
        assert.deepEqual(closed.writes, [], "only a sign-in changed on the page drops the saved choice");
        // The page opens: one read for the chosen sign-in, and its list's
        // default is saved.
        const open = listReader(accountsSource, providers, {}, true);
        assert.equal(open.root.wanted, "claude-team");
        // A reader built while the page is open, as after a rescan, sees
        // the saved sign-in for the first time: no change, nothing dropped.
        const rebuilt = listReader(accountsSource, providers, { model: "claude-haiku-4-5" }, true);
        rebuilt.brainChanged();
        rebuilt.settle();
        assert.deepEqual(rebuilt.writes, [], "the first sight of the saved sign-in drops nothing");
        open.brainChanged();
        open.settle();
        open.root.readList();
        assert.deepEqual(plain([open.root.lister.running, open.root.lister.command.slice(-2), open.root.listed]),
            [true, ["models", "claude-team"], { brain: "claude-team", kind: "reading" }], "one read for the chosen sign-in");
        open.end(JSON.stringify(read(CLAUDE)));
        open.root.publishChoice();
        assert.deepEqual(open.writes, [], "a save waits for the turn's end");
        open.settle();
        assert.deepEqual(plain([open.values.models.map(row => row.value), open.values.efforts.map(row => row.value), open.writes]),
            [CLAUDE_VALUES, ["high", "low", "medium", "xhigh", "max"], [["model", "claude-fable-5-1"], ["effort", "high"]]],
            "a read list offers its models and efforts and saves its default");
        open.publish();
        assert.equal(open.writes.length, 2, "a saved choice is not written again");
        // The sign-in changes on the page while its read runs: the saved
        // choice is dropped, the running read runs to its end, its answer
        // stays its own sign-in's, and the new sign-in's read starts at that
        // end.
        open.settings.brain = "codex-team";
        open.brainChanged();
        open.publish();
        assert.deepEqual(open.writes.slice(2), [["model", ""], ["effort", ""]], "a sign-in changed on the page drops the saved model and effort");
        open.root.readList();
        assert.equal(open.root.lister.running, true);
        open.settings.brain = "copilot-team";
        open.root.readList();
        assert.deepEqual(plain([open.root.lister.running, open.root.lister.command.slice(-2)]), [true, ["models", "codex-team"]],
            "a changed sign-in leaves the running read to its end");
        open.end(JSON.stringify(read(CLAUDE)));
        assert.deepEqual(plain([open.root.listed, open.root.lister.running, open.root.lister.command.slice(-2)]),
            [{ brain: "copilot-team", kind: "reading" }, true, ["models", "copilot-team"]], "the next read starts at the ended read's end");
        // A list read for an earlier sign-in changes nothing.
        open.end(JSON.stringify(read(COPILOT)));
        open.settings.brain = "claude-team";
        open.publish();
        assert.deepEqual(plain([open.root.list, open.values.models, open.writes.slice(4)]), [{ kind: "none" }, [], []], "a list for another sign-in offers and saves nothing");
        // A read its program does not answer: the saved choice with its
        // note, the cause in the log, nothing written.
        const failed = listReader(accountsSource, providers, { model: "claude-fable-5-1", effort: "high" }, true);
        failed.root.readList();
        failed.end(JSON.stringify(FAILED));
        failed.publish();
        assert.deepEqual(plain([failed.values.models, failed.warnings, failed.writes]),
            [[{ label: "claude-fable-5-1 (list not read)", value: "claude-fable-5-1" }], ["jarvis-accounts: models=harness-exit"], []], "a failed read");
        // With nothing saved the page shows what Jarvis runs for the
        // sign-in's provider, and saves nothing without a read list.
        const unsaved = listReader(accountsSource, providers, {}, true);
        unsaved.root.providers = { "claude-team": "claude" };
        unsaved.root.readList();
        unsaved.end(JSON.stringify(FAILED));
        unsaved.publish();
        assert.deepEqual(plain([unsaved.values.models.map(row => row.value), unsaved.writes, unsaved.root.lister.running]), [["claude-fable-5-1"], [], false],
            "a failed read with nothing saved, whose end starts no read");
        // The page closes and the console opens: a show after a failed read
        // reads again, since its cause can have passed.
        unsaved.root.shell.status.viewed = false;
        unsaved.wantedChanged();
        unsaved.root.consoleShown = true;
        unsaved.wantedChanged();
        assert.equal(unsaved.root.lister.running, true, "a show after a failed read reads again");
        // A helper that prints no answer is a failed read, whatever an
        // earlier read printed. The page's show reads again.
        failed.root.readList(true);
        failed.end();
        assert.deepEqual(plain([failed.root.listed, failed.warnings.slice(1)]), [{ brain: "claude-team", kind: "failed", reason: "helper" }, ["jarvis-accounts: models=helper"]],
            "a helper that prints no answer");
        // The page closes: the running read runs to its end, its answer is
        // kept and none starts. The console's open reads nothing more, and
        // an accounts change drops the kept read, which the open console
        // reads again.
        failed.root.readList(true);
        failed.root.shell.status.viewed = false;
        failed.root.readList(false);
        assert.equal(failed.root.lister.running, true, "a closed page leaves the running read to its end");
        failed.end(JSON.stringify(read(CLAUDE)));
        assert.deepEqual(plain([failed.root.listed.kind, failed.root.lister.running]), ["read", false], "a closed page keeps the answer and starts no read");
        failed.root.consoleShown = true;
        failed.root.readList(false);
        assert.equal(failed.root.lister.running, false, "the console's open reuses the kept read");
        failed.root.forgetList();
        assert.deepEqual(plain([failed.root.listed, failed.root.lister.running]), [{ brain: "claude-team", kind: "reading" }, true],
            "an accounts change drops the kept read and the open console reads again");
        // A read the console alone started saves nothing, since a write
        // ends the conversation; a model the console changed after asking
        // takes its list's effort.
        const shown = listReader(accountsSource, providers, { model: "claude-fable-5-1", effort: "" }, false);
        shown.root.consoleShown = true;
        shown.root.readList(false);
        shown.end(JSON.stringify(read(CLAUDE)));
        shown.publish();
        assert.deepEqual(shown.writes, [], "a console read writes no effort");
        for (const [key, value] of [["effort", "max"], ["model", "claude-sonnet-5-5"]]) {
            shown.root.shell.configure.set(key, value);
            shown.publish();
        }
        assert.deepEqual(shown.writes, [["effort", "max"], ["model", "claude-sonnet-5-5"], ["effort", ""]],
            "a kept effort stays, and a changed model takes its list's effort");
    } catch (error) {
        if (error instanceof assert.AssertionError) error.check = "model-choice";
        throw error;
    }
}

// The Settings rows read the published status. The nested smoke and
// pictures check the rendered page.
const serviceFile = path.join(path.dirname(file), "Service.qml");
const accountsFile = path.join(path.dirname(file), "Accounts.qml");
const localRuntimeFile = path.join(path.dirname(file), "LocalRuntime.qml");
const providersFile = path.join(path.dirname(file), "AccountProviders.js");
const { cloudVoice } = require(providersFile);
const words = require(path.join(path.dirname(file), "AccountStatus.js"));
// A key row of Providers and keys draws Edit and Check as small buttons and
// Remove as the row's removing action; Check and Remove each ask first,
// the question naming the key (Jarvis decision, VGS-2335). [buttons,
// removing] for MANIFEST, a judged manifest, each action as [text, asks,
// what it does to the key].
function keyRowControls(judged) {
    const row = { id: "keyring:a", label: "OpenAI", secondary: "Used by AI model", state: { tone: "info", text: "Not checked yet" },
        actions: ["edit", "check", "remove"], choice: "openai",
        confirm: { check: "Jarvis asks OpenAI for its model list, then sends one short request. It can cost a small amount.", remove: "The key is deleted from your keyring." } };
    const entry = Array.from(judge.statusRows(judged, { providerKeys: [row] })).find(item => item.key === "providerKeys");
    const view = settings.rowsView(entry, jarvisOn).rows[0];
    const shape = button => [button.text, button.confirm, button.confirm ? button.name : ""];
    return plain([view.actions.map(shape), view.menu.concat(view.remove === null ? [] : [view.remove]).map(shape)]);
}
{
    assert.deepEqual(keyRowControls(manifest), [[["Edit", false, ""], ["Check", true, "Check OpenAI"]], [["Remove", true, "Remove OpenAI"]]],
        "a key row's controls");
    // Its control: Remove without its danger tone draws as a button, out of
    // the row's menu, and without confirm it asks nothing.
    const raw = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8"));
    delete raw.status.providerKeys.rowActions.remove.tone;
    delete raw.status.providerKeys.rowActions.remove.confirm;
    const plainRemove = judge.validateManifest(raw, path.dirname(file));
    assert.equal(plainRemove.ok, true, "the control's manifest is judged");
    assert.notDeepEqual(keyRowControls(plainRemove.manifest), keyRowControls(manifest), "control: a plain Remove draws apart");
}
const UNSELECTED = { kind: "answered", causes: ["brain=unselected"] };
const SIGNED_OUT = { kind: "answered", causes: ["brain=signed-out"] };

function verifyDiagnosticSeverity(source) {
    const read = source.match(/stderr: SplitParser \{\n[\s\S]*?onRead: (data => \{[\s\S]*?\n            \})\n        \}\n        onStarted/);
    assert.ok(read, "the production stderr handler is read");
    const logs = [], warnings = [], root = { errorTail: "", lastDiagnostic: "", broken: reason => assert.fail(reason) };
    const receive = vm.runInNewContext("(" + read[1] + ")", { root,
        Protocol: { feed: (_, data) => ({ tail: "", lines: [data] }) },
        console: { log: line => logs.push(line), warn: line => warnings.push(line) } });
    for (const line of ["jarvis: info capture=closed", "jarvis: info input=empty", "jarvis: info brain=turn-requested", "jarvis: info conversation=closed"]) {
        receive(line);
        assert.equal(root.lastDiagnostic, "", "informational input never becomes an exit cause");
    }
    assert.equal(warnings.length, 0);
    assert.equal(logs.length, 4);
    receive("jarvis: stdin=EIO");
    receive("jarvis: info capture=closed");
    assert.equal(root.lastDiagnostic, "jarvis: stdin=EIO", "capture statistics preserve the actual failure");
    receive("jarvis: info=unexpected");
    assert.equal(root.lastDiagnostic, "jarvis: info=unexpected", "a near-prefix remains a warning");
    assert.deepEqual(warnings, ["jarvis: stderr=jarvis: stdin=EIO", "jarvis: stderr=jarvis: info=unexpected"]);
    const node = "jarvis: node=21.0.0 need=22", time = "2026-11-17T05:30:41.893Z";
    receive(node + " time=" + time);
    assert.equal(load(file).startCause(root.lastDiagnostic).kind, "node-too-old",
        "diagnostic metadata cannot change the typed startup failure");
    assert.equal(root.lastDiagnostic, node, "the semantic consumer receives only the keyed payload");
    assert.equal(warnings.at(-1), "jarvis: stderr=" + node + " time=" + time, "the log retains its timestamp");
    receive("jarvis: info capture=closed time=" + time);
    assert.equal(root.lastDiagnostic, node, "a timestamped informational line preserves the actual failure");
    for (const line of [node + " time=2026-11-17T05:30:41Z", node + " time=" + time + " trailing"]) {
        receive(line);
        assert.equal(root.lastDiagnostic, line, "only the emitted terminal millisecond UTC field is metadata");
    }
    // A line the daemon goes on past (jarvisd.js diagnostic) is logged as a
    // warning and never becomes the end cause: a daemon that then ends with
    // no further line, as an outside SIGTERM or SIGKILL ends it, records its
    // exit, and a later keyed line still records itself.
    const exited = source.match(/onExited: (\(code, status\) => \{[\s\S]*?\n        \})\n/);
    assert.ok(exited, "the production exit handler is read");
    const replies = "jarvis: warn replies=unread cause=exit=1 key=dependency=mailbox-missing";
    for (const [name, lines, exit, cause] of [
        ["a replies line, then a quiet exit", [replies], [0, 0], "jarvis: daemon=exit code=0 status=0"],
        ["a drift line, then a kill", ["jarvis: warn drift=timeout cause=timeout stderr=\"\""], [9, 1], "jarvis: daemon=exit code=9 status=1"],
        ["an unreadable drift time, then a quiet exit", ["jarvis: warn home-drift=record-shape"], [0, 0], "jarvis: daemon=exit code=0 status=0"],
        ["a replies line, then a refusal", [replies, "jarvis: protocol=unterminated-line"], [65, 0], "jarvis: protocol=unterminated-line"]
    ]) {
        const daemon = { errorTail: "", lastDiagnostic: "", cause: "", broken: reason => assert.fail(reason) }, warned = [];
        const hear = vm.runInNewContext("(" + read[1] + ")", { root: daemon,
            Protocol: { feed: (_, data) => ({ tail: "", lines: [data] }) },
            console: { log: line => assert.fail(name + ": logged as information: " + line), warn: line => warned.push(line) } });
        for (const line of lines) hear(line + " time=" + time);
        vm.runInNewContext("(" + exited[1] + ")", { root: daemon })(...exit);
        assert.equal(daemon.cause, cause, name + ": the recorded end cause");
        assert.deepEqual(warned, lines.map(line => "jarvis: stderr=" + line + " time=" + time), name + ": each line is logged as a warning");
    }
}

// Config.writeUser produces the two refused replies. Execute the shipped
// shortcut and notice bodies, with only their capability endpoints supplied.
function verifyHomeSwitch(serviceSource) {
    const switchHome = serviceSource.match(/^    function switchHome\(item\) \{\n[\s\S]*?^    \}/m);
    const notice = serviceSource.match(/^    function notice\(options, done\) \{\n[\s\S]*?^    \}/m);
    assert.ok(switchHome && notice, "the home shortcut and notice helper are present");
    const id = "h0123456789ab", selected = "~/Other home", previous = "~/Current home";
    for (const [name, item, reply] of [
        ["saved", id, "ok"],
        ["unreadable", id, "refused: user-config=unreadable path=/fixture/shell.json"],
        ["read-only", id, "refused: user-config=unwritable path=/fixture/shell.json error=permission-denied"],
        ["unlisted", "h000000000000", "ok"]
    ]) {
        let saved = previous;
        const writes = [], notices = [], warnings = [];
        const shell = {
            configure: { set(key, value) { writes.push([key, value]); if (reply === "ok") saved = value; return reply; } },
            notify: { send(options) { notices.push(JSON.parse(JSON.stringify(options))); return "ok"; } }
        };
        const result = vm.runInNewContext(notice[0] + "\n" + switchHome[0] + "\nswitchHome(" + JSON.stringify(item) + ");",
            { shell, homeMessage: { homes: [{ id, value: selected }] }, console: { warn: text => warnings.push(text) } });
        const listed = item === id, refused = listed && reply !== "ok";
        assert.equal(result, listed ? reply : "refused: home=" + item + " reason=unlisted", name + ": the write result is retained");
        assert.deepEqual(writes, listed ? [["home", selected]] : [], name + ": only a listed home writes");
        assert.equal(saved, listed && !refused ? selected : previous, name + ": refused writes keep the home");
        assert.equal(notices.length, refused ? 1 : 0, name + ": only a refused write sends a notice");
        assert.deepEqual(warnings, refused ? ["jarvis: home-setting " + reply] : [], name + ": the refusal stays in the log");
        if (refused) {
            assert.equal(notices[0].tone, "danger");
            assert.equal(notices[0].icon, "folder");
            assert.ok(notices[0].title.length > 0 && notices[0].message.length > 0);
            assert.doesNotMatch(notices[0].message, /user-config=|permission-denied/, name + ": diagnostics stay out of the notice");
        }
    }
}
// want: the AI model step's tone and the named action it offers, undefined
// for none. An app is an account row of the helper's status: signIn is
// whether Sign in serves its signed-out account.
const MODEL = [
    { name: "unread catalog", keys: [{ value: "present" }], apps: [], want: ["warning", undefined],
        answer: { kind: "answered", causes: ["brain=key-models-unavailable"] } },
    { name: "key only before model discovery", keys: [{ value: "present" }], apps: [], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "signed-in app before model discovery", keys: [], apps: [{ source: "cli", state: "signed-in" }], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "verified app", keys: [], apps: [{ source: "cli", state: "verified" }], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "app verification pending", keys: [], apps: [{ source: "cli", state: "verifying" }], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "neither key nor app", keys: [], apps: [], answer: UNSELECTED, want: ["warning", "key"] },
    { name: "found app folder Sign in does not serve", keys: [], apps: [{ source: "cli", state: "found" }], answer: UNSELECTED, want: ["warning", "key"] },
    { name: "signed-out app folder", keys: [], apps: [{ source: "cli", state: "found", signIn: true }], answer: UNSELECTED, want: ["warning", "signIn"] },
    { name: "signed-out app beside a signed-in one", keys: [], apps: [{ source: "cli", state: "found", signIn: true }, { source: "cli", state: "signed-in" }],
        answer: UNSELECTED, want: ["warning", undefined] },
    { name: "signed-out app beside a key", keys: [{ value: "present" }], apps: [{ source: "cli", state: "found", signIn: true }], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "signed-out AI model chosen", keys: [{ value: "present" }], apps: [{ source: "cli", state: "signed-in" }], answer: SIGNED_OUT, want: ["warning", "signIn"] },
    { name: "unchecked app folder", keys: [], apps: [{ source: "cli", state: "unchecked" }], answer: UNSELECTED, want: ["warning", "key"] },
    { name: "locked key", keys: [{ value: "locked" }], apps: [], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "unavailable key reader", keys: [{ value: "unavailable" }], apps: [], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "key reader has not answered", keys: undefined, apps: [], answer: UNSELECTED, want: ["warning", undefined] },
    { name: "app reader failed", keys: [], apps: [], code: 1, answer: UNSELECTED, want: ["warning", undefined] },
    { name: "selected model", keys: [{ value: "present" }], apps: [], answer: { kind: "answered", causes: [] }, want: ["ok", undefined] },
    { name: "checking", keys: [], apps: [], answer: { kind: "checking" }, want: ["info", undefined] }
];

// Run both shipped publication functions. Accounts supplies typed sign-in
// facts; Service publishes the model row without relying on offered models.
function verifyModelConsumers(gate, serviceSource, accountsSource) {
    const publishAccounts = [accountsPublication(accountsSource)];
    const publishSetup = serviceSource.match(/^    function publishSetup\(answer\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publishAccounts && publishSetup);
    const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    for (const row of MODEL) {
        const values = row.keys === undefined ? {} : { keys: row.keys.map(key => ({ label: "Fixture key", ...key })) };
        if (row.keys !== undefined) assert.equal(judge.statusWrite(manifest, {}, "keys", values.keys).ok, true);
        const shell = { manifest, shortcut: { keys: null }, settings: { voiceProvider: "local", holdToTalk: true, voiceAccount: "" }, requirements: { missing: [] }, status: { values, isOk: judge.statusReplyOk, set: (key, value) => {
            const accepted = judge.statusWrite(manifest, values, key, value);
            assert.equal(accepted.ok, true, row.name + ": accepted status " + key);
            values[key] = value;
            return "ok";
        } } };
        const apps = row.apps.map((app, index) => ({ id: "app-" + index, label: "Fixture app", value: "present", plan: "", email: "", mismatch: false, signIn: false, ...app }));
        const root = { shell, modelAccess: { kind: "checking" }, pending: false, voiceCleared: false, keyList: undefined,
            completion: { kind: "exited", code: row.code ?? 0 }, diagnostic: { kind: "collected", text: "" },
            output: JSON.stringify({ accounts: apps, brains: [], voiceAccounts: [], keys: [], apps, search: { partial: "" } }), refreshed: () => {} };
        vm.runInNewContext(publishAccounts[0],
            { root, Gate: gate, Words: words, PageReference: pageReference, Providers: { cloudVoice, probeFailure: () => "jarvis-accounts: probe=failed" }, console: { warn: () => {} } });
        vm.runInNewContext("(" + publishSetup[0] + ")", { ...SERVICE_IMPORTS, Gate: gate, shell, homeRepair: { result: { kind: "unavailable" } }, homePathRead: { kind: "ready", path: "/home/user/Fixture" }, dictationState: null, voiceProvider: shell.settings.voiceProvider, accountReader: root, localRuntime: { setupCause: "", republish: () => true }, localTier: TIER_IDLE, voiceStep: null, sessionState: null, sessionStart: { result: null }, mainReach: null, shellSetupCauses: [], setupAnswer: { kind: "checking" } })(row.answer);
        try {
            assert.deepEqual([values.setupModel.tone, values.setupModel.action], row.want, row.name);
            const entry = judge.statusRows(manifest, values).find(item => item.key === "setupModel");
            assert.equal(entry.action.offered, row.want[1] !== undefined, row.name + ": the actual row action");
            const setupRow = stepRows(judge.statusRows(manifest, values))
                .find(item => item.entry.key === "setupModel");
            assert.equal(setupRow.button === null ? undefined : setupRow.button.name, MODEL_TUI[row.want[1]], row.name + ": Settings link");
            if (row.answer.causes?.includes("brain=key-models-unavailable")) {
                const hint = settings.statusView(setupRow.entry, String).hint;
                assert.match(hint, /could not choose a model/);
                assert.deepEqual(settingLinks(hint), ["brain"]);
            }
            // A signed-out app replaces the cause's hint with its own.
            if (row.answer === UNSELECTED) {
                const unselected = readiness(gate, UNSELECTED).setupModel.hint;
                const hint = settings.statusView(setupRow.entry, String).hint;
                if (row.want[1] !== "signIn")
                    assert.deepEqual(settingLinks(hint), ["brain"], row.name + ": Setup AI model hint");
                else assert.deepEqual([typeof hint, hint === unselected], ["string", false],
                    row.name + ": Setup signed-out hint replaces the unselected one");
            }
        } catch (error) {
            error.check = "setup-model-action";
            error.case = row.name;
            throw error;
        }
    }
}
// Run the shipped hello and the shipped account publication: the daemon's
// own protocol judge accepts each hello, whose voice is the row's, and the
// Voice group's key row offers Add key until a key is stored.
// The settings of the hello the shipped service writes for SETTINGS and
// READER, its account reader's last read.
function helloSettings(gate, serviceSource, providers, manifest, settings, reader, label) {
    const hello = serviceSource.match(/^    function hello\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(hello);
    const keys = Object.fromEntries(manifest.hyprland.binds.map(bind => [bind.shortcut, bind.key]));
    let wire = null;
    const root = { accountReader: reader, voiceProvider: settings.voiceProvider, shell: { settings, dictation: { state: null },
        shortcut: { keys }, manifest: { hyprland: manifest.hyprland, __revision: "a".repeat(64) } },
        child: { running: true, write: text => { wire = text; } }, cause: "", lifetime: { kind: "starting" }, sessionState: null, dictationCause: "",
        feedbackSounds: false, lockObservation: () => false, broken: reason => assert.fail(label + ": the daemon refuses the hello: " + reason),
        refuseStart: reason => assert.fail(label + ": the service refuses its hello: " + reason),
        localSetupRelease: "none", localSetupChild: -1, childSerial: 0 };
    vm.runInNewContext("(function() { with(root) { return (" + hello[0] + ").call(root); } })()", { root, Gate: gate, Protocol: protocol,
        Quickshell: { env: name => "/fixture/" + name }, Paths: { stateDir: "/fixture/state" }, Providers: { ...providers, runtimeDirectory: () => "/fixture/run" } });
    return JSON.parse(wire).settings;
}

// A duplex voice links the current Talk binding in both input modes.
function verifyConsoleTalk(consoleSource) {
    const speech = consoleSource.match(/^    function speechOnlyLine\(route, hold\) \{\n[\s\S]*?^    \}/m);
    assert.ok(speech, "the console's speech-only notice");
    const scope = {};
    vm.runInNewContext(speech[0], scope);
    const lines = [true, false].map(hold => scope.speechOnlyLine({ tone: "info", text: "Gemini Live" }, hold));
    assert.notEqual(lines[0], lines[1], "the two input modes have different instructions");
    for (const line of lines) {
        const links = pageReference.references(line).links.map(link => [link.page, link.tab]);
        assert.deepEqual(plain(links), [["vgs.jarvis", "Settings/Keys"]]);
    }
}

// The account reader's shipped publication as a script over `root`: publish
// and the voice publication it calls.
function accountsPublication(source) {
    const [publish, voice] = ["publish", "publishVoice"].map(name => source.match(new RegExp("^    function " + name + "\\([a-z]*\\) \\{\\n[\\s\\S]*?^    \\}", "m")));
    assert.ok(publish && voice, "the account reader's publication");
    return "(function() { with(root) { root.publishVoice = (" + voice[0] + "); return (" + publish[0] + ").call(root); } })()";
}

// The model and effort the daemon gets with no list read.
function verifyUnlisted(gate, providers, serviceSource) {
    const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    try {
        for (const [label, saved, provider, want] of UNLISTED) {
            const settings = { ...plain(manifest.settings), brain: "claude-team", ...saved };
            const sent = helloSettings(gate, serviceSource, providers, manifest, settings,
                { voiceKeys: [], providers: provider === undefined ? {} : { "claude-team": provider } }, label);
            assert.deepEqual([sent.model, sent.effort], want, label + ": the model and effort in the hello");
        }
    } catch (error) {
        if (error instanceof assert.AssertionError) error.check = "model-choice";
        throw error;
    }
}

function verifyVoice(gate, serviceSource, accountsSource) {
    const publishAccounts = [accountsPublication(accountsSource)];
    assert.ok(publishAccounts);
    const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    try {
        for (const [label, changed, offered, want] of VOICE) {
            const settings = { ...plain(manifest.settings), ...changed };
            assert.equal(helloSettings(gate, serviceSource, require(providersFile), manifest, settings, { voiceKeys: offered, providers: {} }, label).voiceProvider, want, label);
        }
        assert.equal(plain(readiness(gate, { kind: "answered", causes: [] })).setup.tone, "ok", "no cause, as a fresh install with its local voice set up: ready");
        // The Voice provider takes its four options and nothing else. A value
        // a settings file holds reads as it is after ConfigLogic migrates it.
        const provider = value => judge.settingRefusal(manifest, "voiceProvider", value);
        const options = "refused: setting=voiceProvider want=one-of:local|realtime|gemini|elevenlabs";
        assert.deepEqual(["local", "realtime", "gemini", "elevenlabs", "auto", "openai", "Gemini Live", "ElevenLabs"].map(provider),
            ["", "", "", "", options, options, options, options], "the Voice provider takes one of its options");
        for (const saved of ["realtime", "gemini", "elevenlabs"])
            assert.equal(judge.settingsFor({ version: 2, plugins: [{ id: "vgs.jarvis", voiceProvider: saved }] }, manifest).voiceProvider, saved,
                saved + ": a saved Voice provider reads unchanged");
        // The Voice key choices follow the selected cloud voice: a switch
        // from Realtime to Gemini offers the Gemini keys of the same read.
        const every = [...KEY, ...GEMINI_KEY, ...ELEVEN_KEY];
        for (const [voiceProvider, want] of [["realtime", ["openai-1"]], ["gemini", ["gemini-1"]], ["elevenlabs", ["eleven-1"]], ["local", []]])
            assert.deepEqual(plain(gate.voiceKeys(every, cloudVoice(voiceProvider))), want.map(value =>
                ({ value, label: every.find(key => key.value === value).label })), voiceProvider + ": the Voice key choices");
        // The shipped account publication over SETTINGS and OFFERED, the
        // read's cloud voice keys or null for a failed read: the Voice key
        // choices it publishes and the settings it writes, each write
        // landing in SETTINGS as the core's writer replaces `shell`.
        const publication = (label, settings, offered) => {
            const values = {}, writes = [];
            const shell = { manifest, settings: { ...plain(manifest.settings), ...settings },
                configure: { set: (key, value) => { writes.push([key, value]); shell.settings[key] = value; return "ok"; } },
                status: { values, isOk: judge.statusReplyOk, set: (key, value) => {
                    assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": accepted status " + key);
                    values[key] = value;
                    return "ok";
                } } };
            const root = { shell, modelAccess: { kind: "checking" }, voiceKeys: "unread", keyList: "unread", providers: "unread", pending: false, voiceCleared: false,
                completion: { kind: "exited", code: offered === null ? 1 : 0 }, diagnostic: { kind: "collected", text: "" }, refreshed: () => {},
                output: JSON.stringify({ accounts: [], brains: [], providers: { "claude-team": "claude" }, voiceAccounts: offered ?? [], keys: [], apps: [], search: { partial: "" } }) };
            const run = () => vm.runInNewContext(publishAccounts[0],
                { root, Gate: gate, Words: words, PageReference: pageReference, Providers: { cloudVoice, probeFailure: () => "jarvis-accounts: probe=failed" }, console: { warn: () => {} } });
            run();
            assert.deepEqual(plain({ keys: root.voiceKeys }), plain({ keys: offered ?? undefined }), label + ": the keys the reader hands the service");
            assert.deepEqual(plain(root.providers), offered === null ? {} : { "claude-team": "claude" }, label + ": the providers the reader hands the service");
            const first = writes.length;
            run();
            assert.equal(writes.length, first, label + ": a second read of the same keys writes nothing");
            return { choices: plain(values.voiceAccounts).map(choice => choice.value), writes: plain(writes) };
        };
        const GEMINI_TWO = [...GEMINI_KEY, { value: "gemini-2", label: "Gemini / second", provider: "gemini" }];
        for (const [label, offered, settings, choices, writes] of VOICE_KEY_CHOICE(GEMINI_TWO))
            assert.deepEqual(publication(label, settings, offered), { choices, writes }, label);
        // The API key field: no hint and no link (the hint rule); its list
        // ends with Add API key, which the plugin answers by opening the
        // key editor for the chosen cloud voice (KeyEditor.openVoice), no
        // terminal. No status row repeats the key or the preview.
        const field = manifest.schema.voiceAccount;
        assert.deepEqual([field.label, field.description, field.link, field.addChoice === undefined ? null : plain(field.addChoice)], ["API key", undefined, undefined, { label: "Add API key", handler: true }],
            "the API key field has no hint or link and ends with Add API key");
        assert.deepEqual(plain(judge.addChoiceRequest(manifest, "vgs.jarvis", true, "voiceAccount")),
            { ok: true, kind: "handler", key: "voiceAccount", action: "add", row: "" }, "Add API key is the plugin's own press");
        assert.deepEqual([manifest.schema.voice, manifest.schema.voiceProvider].map(entry => typeof entry.info === "string" && entry.info !== ""),
            [true, true], "each voice entry keeps its longer help behind the info button");
        assert.equal(manifest.schema.voice.preview, true, "the Voice list plays each voice");
        assert.deepEqual(["voiceKey", "voicePreview"].filter(key => Object.prototype.hasOwnProperty.call(manifest.status, key)), [],
            "no status row repeats the key or the preview");
    } catch (error) {
        error.check = "voice-default";
        throw error;
    }
}
function verifyVoiceConsumers(gate) {
    const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    for (const [provider, causes, expected] of [
        ["realtime", ["brain=unselected"], ["success", false]],
        ["local", ["brain=unselected", "speech=local-not-set-up"], ["warning", true]]
    ]) {
        const values = { ...plain(readiness(gate, { kind: "answered", causes })),
            localRuntime: { tone: "warning", text: "Not set up", action: true } };
        values.setupVoice = gate.voiceCheck(values.setupVoice, null);
        const row = { status: judge.statusRows(manifest, values) };
        const setupEntry = stepRows(row.status).find(item => item.entry.key === "setupVoice").entry;
        try {
            assert.deepEqual(plain([setupEntry.tone, setupEntry.action.offered]), expected);
            assert.equal(settings.detailEntries(row.status, jarvisOn).some(entry => entry.key === "setupVoice"), false, "the Voice step is no fact of Details");
        } catch (error) {
            error.check = "setup-voice-consumer-source";
            error.provider = provider;
            throw error;
        }
    }
}

// The keyed causes (area=cause, or jarvis: area=cause) among VALUE's FIELDS,
// as the readiness summary and steps draw them.
function keyedCauses(value, fields) {
    return fields.flatMap(field => value[field] === undefined ? [] : [].concat(value[field]))
        .filter(text => /(^|\s)(jarvis: )?[a-z-]+=[a-z0-9-]/.test(text));
}

function verifyReadiness(gate) {
    for (const [label, answer, tone, todo, declared, model] of READINESS) {
        const got = plain(readiness(gate, answer));
        assert.deepEqual(Object.keys(got).sort(), ["setup", "setupHome", "setupModel", "setupVoice"], label);
        assert.deepEqual([got.setupHome.tone, got.setupHome.text], ["ok", "Done"], label + ": the checked Home folder stays visible as Done");
        assert.equal(pageReference.file(pageReference.parse(got.setupHome.hint).page), "/home/user/Fixture/", label + ": the completed step opens the chosen folder");
        assert.equal(got.setup.tone, tone, label + ": the summary");
        assert.equal(got.setup.action, undefined, label + ": the summary offers no step");
        assert.deepEqual(keyedCauses(got.setup, ["text", "hint", "lines"]), [], label + ": the summary draws no keyed cause");
        for (const key of ["setupVoice", "setupModel"]) {
            const step = got[key];
            const open = todo.includes(key);
            const action = key === "setupModel" ? (model === null ? undefined : model ?? "key") : true;
            assert.deepEqual([step.tone, step.action, step.lines], open ? ["warning", action, undefined] : ["ok", DONE_ACTION[key], undefined], label + ": " + key);
            assert.deepEqual(keyedCauses(step, ["text", "hint", "lines"]), [], label + ": " + key + " words its cause");
            if (!open || declared.includes(key)) assert.equal(step.hint, undefined, label + ": " + key + " keeps its declared hint");
            else assert.equal(typeof step.hint === "string" && step.hint !== "" && !/=/.test(step.hint), true,
                label + ": a plain hint, no keyed cause on screen");
        }
    }
    const lines = BRAIN_CAUSES.map(cause => plain(readiness(gate, { kind: "answered", causes: [cause] })).setupModel.hint);
    const localNotReady = plain(readiness(gate, { kind: "answered", causes: ["speech=local-not-ready"] })).setupVoice;
    assert.equal(localNotReady.hint, "Set up the voice again", "local voice setup-broken words");
    const localReadyTimeout = plain(readiness(gate, { kind: "answered", causes: ["speech=local-ready-timeout"] })).setupVoice;
    assert.equal(gate.voiceCheck(localReadyTimeout, { kind: "ready" }).action, "setup", "local voice startup refusal keeps its setup action");
    const probeTimeout = plain(readiness(gate, { kind: "answered", causes: ["setup=probe-timeout"] }));
    assert.equal(typeof probeTimeout.setup.hint === "string" && probeTimeout.setup.hint !== "" && !/=/.test(probeTimeout.setup.hint), true,
        "probe timeout: the ready summary carries its caution");
    assert.deepEqual(probeTimeout.setupVoice, { tone: "ok", text: "Done", action: false }, "probe timeout: the voice step offers no setup");
    for (const cause of ["speech=local-memory-insufficient", "speech=local-memory-unavailable"]) {
        const got = plain(readiness(gate, { kind: "answered", causes: [cause] }));
        assert.deepEqual([got.setup.tone, got.setupVoice.tone, got.setupVoice.action, got.setupModel.tone],
            ["warning", "warning", false, "ok"], "memory refuses capture without reinstall action");
        assert.equal(got.setupVoice.lines, undefined, "recovery is no state badge");
        assert.equal(typeof got.setupVoice.hint, "string");
        assert.notEqual(got.setupVoice.hint.trim(), "", "memory refusal carries guidance");
    }
    assert.equal(new Set(lines).size, BRAIN_CAUSES.length, "each brain cause says its own hint");
    for (const cause of ["speech=live-account-unselected", "speech=live-account-unreadable", "speech=live-key-required",
        "speech=elevenlabs-voice"]) {
        const got = plain(readiness(gate, { kind: "answered", causes: [cause] }));
        assert.deepEqual([got.setupVoice.tone, got.setupVoice.action, typeof got.setupVoice.hint], ["warning", false, "string"],
            "Realtime voice setup never starts local model installation");
        assert.deepEqual(got.setupModel, { tone: "ok", text: "Done" });
    }
    // Before the daemon answers nothing reads ready or to do.
    const checking = plain(readiness(gate, { kind: "checking" }));
    assert.deepEqual([checking.setup.tone, checking.setup.action], ["info", undefined], "checking: setup");
    for (const key of ["setupVoice", "setupModel"])
        assert.deepEqual([checking[key].tone, checking[key].action], ["info", DONE_ACTION[key]], "checking: " + key);
    assert.equal(readiness(gate, { kind: "checking" }).setupVoice, gate.CHECKING);
    assert.equal(readiness(gate, { kind: "answered", causes: ["speech=local-loading"] }).setupVoice, gate.LOADING);
    assert.equal(readiness(gate, { kind: "answered", causes: ["speech=local-loading"] }).setup, gate.LOADING_SUMMARY);
    // ElevenLabs's voices being read load; a read that failed is to do.
    assert.equal(readiness(gate, { kind: "answered", causes: ["speech=elevenlabs-voices-reading"] }).setupVoice, gate.LOADING,
        "ElevenLabs voices being read: loading");
    assert.notEqual(readiness(gate, { kind: "answered", causes: ["speech=elevenlabs-voice"] }).setupVoice.hint,
        readiness(gate, { kind: "answered", causes: ["speech=elevenlabs-voices-reading"] }).setupVoice.hint, "a failed read says so");
    assert.notEqual(gate.LOADING, gate.CHECKING, "loading and initial checking have distinct values");
    for (const causes of [["speech=local-loading"], ["speech=local-loading", "brain=unselected"]]) {
        const loading = plain(readiness(gate, { kind: "answered", causes }));
        assert.deepEqual([loading.setupVoice.tone, loading.setupVoice.action], ["info", false]);
        assert.equal(loading.setup.tone, causes.length === 1 ? "info" : "warning");
        assert.equal(loading.setup.action, undefined);
        assert.deepEqual([loading.setupModel.tone, loading.setupModel.action], causes.length === 1 ? ["ok", undefined] : ["warning", "key"]);
    }
    // A stopped daemon runs no check: its steps claim none and offer none.
    const stopped = plain(readiness(gate, { kind: "stopped" }));
    assert.deepEqual(Object.keys(stopped).sort(), ["setup", "setupHome", "setupModel", "setupVoice"], "stopped");
    assert.deepEqual([stopped.setupHome, checking.setupHome], [{ tone: "warning", text: "Not checked" }, { tone: "warning", text: "Not checked" }], "Home stays pending before the daemon checks it");
    // A refused home folder is the step to do. Editable user files offer
    // the named file action, a folder that is no Jarvis home yet Set up;
    // the voice and AI model stay done.
    HOME_CAUSES.forEach(cause => {
        const got = plain(readiness(gate, { kind: "answered", causes: [cause] }));
        assert.deepEqual([got.setup.tone, got.setupHome.tone, got.setupHome.action, got.setupHome.lines, got.setupVoice.tone, got.setupModel.tone],
            ["warning", "warning", HOME_CAUSE_ACTIONS[cause], undefined, "ok", "ok"], cause);
        assert.equal(typeof got.setupHome.hint === "string" && got.setupHome.hint !== "" && !/=/.test(got.setupHome.hint), true,
            cause + ": a plain hint, no keyed cause on screen");
    });
    // The Copilot Memory row shows for a usable GitHub Copilot account alone.
    const account = (provider, value) => ({ provider, value });
    for (const [label, accounts, shown] of [
        ["no account", [], false], ["another app", [account("claude", "present")], false],
        ["a signed-out Copilot", [account("copilot", "signed-out")], false],
        ["a Copilot account", [account("codex", "present"), account("copilot", "present")], true]]) {
        const got = plain(gate.copilotMemory(accounts));
        assert.deepEqual([got.hidden === true, got.tone], shown ? [false, "info"] : [true, undefined], label);
        assert.equal(got.action, undefined, label + ": the user's step runs on GitHub, with no action here");
    }
    assert.equal(stopped.setup.tone, "danger", "stopped: the summary");
    assert.deepEqual([stopped.setup.lines, typeof stopped.setup.hint], [undefined, "string"], "stopped: the summary says why as its hint");
    for (const key of ["setupVoice", "setupModel"])
        assert.deepEqual([stopped[key].tone === checking[key].tone, stopped[key].action], [false, DONE_ACTION[key]], "stopped: " + key);
    assert.throws(() => readiness(gate, { kind: "answered", causes: ["voice=missing"] }), /^Error: jarvis-setup: cause=voice=missing/);
    const manifest = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    const piHint = readiness(gate, { kind: "answered", causes: ["brain=pi-update"] }).setupModel.hint;
    assert.equal(pageReference.parse(piHint).tab, "Settings/tool:pi", "Pi recovery links the row that updates Pi");
    // The Local voice row offers no action: it is a state of the
    // Voice step while that step offers Set up local voice, else keeps its
    // reading's tone under a voice that hears the user on this computer and
    // reads optional under another: [label,
    // entry, the reader's value, the voice the daemon runs, the Voice step's
    // value, the published [tone, text, action]].
    const voiceTodo = gate.voiceCheck(readiness(gate, { kind: "answered", causes: ["speech=local-not-set-up"] }).setupVoice, null);
    const voiceDone = gate.voiceCheck(gate.DONE, null);
    for (const [label, key, value, provider, voice, want] of [
        ["local voice to set up under Local, beside a Voice step to do", "localRuntime", LOCAL_ABSENT, "local", voiceTodo, ["info", "Not set up", undefined]],
        ["local voice to set up under Local, beside a done Voice step", "localRuntime", LOCAL_ABSENT, "local", voiceDone, ["warning", "Not set up", undefined]],
        ["local voice ready under Local", "localRuntime", LOCAL_READY, "local", voiceTodo, ["ok", "Ready: small", undefined]],
        ["local voice ready under Local, beside a done Voice step", "localRuntime", LOCAL_READY, "local", voiceDone, ["ok", "Ready: small", undefined]],
        ["local voice to set up under Realtime", "localRuntime", LOCAL_ABSENT, "realtime", voiceDone, ["info", "Not set up", undefined]],
        ["local voice to set up under Gemini Live", "localRuntime", LOCAL_ABSENT, "gemini", voiceDone, ["info", "Not set up", undefined]],
        ["local voice ready under Realtime", "localRuntime", LOCAL_READY, "realtime", voiceDone, ["ok", "Ready: small", undefined]],
        ["local voice to set up under ElevenLabs, beside a Voice step to do", "localRuntime", LOCAL_ABSENT, "elevenlabs", voiceTodo, ["info", "Not set up", undefined]],
        ["local voice to set up under ElevenLabs, which hears through it", "localRuntime", LOCAL_ABSENT, "elevenlabs", voiceDone, ["warning", "Not set up", undefined]]]) {
        const got = plain(gate.localVoiceStep(value, provider, voice));
        assert.deepEqual([got.tone, got.text, got.action], want, label);
        assert.equal(judge.statusWrite(manifest, {}, key, got).ok, true, label + ": the manifest judge accepts " + key);
    }
    // The Local voice row links no field the page withholds under the voice
    // the user chose: under a voice that hears elsewhere Local voice model is
    // withheld, so the row's hint links Voice service instead.
    for (const option of manifest.schema.voiceProvider.options)
        for (const value of [LOCAL_ABSENT, LOCAL_READY]) {
            const settingsNow = { ...plain(manifest.settings), voiceProvider: option.value };
            const values = { localRuntime: plain(gate.localVoiceStep(value, option.value, voiceDone)) };
            const withheld = judge.withheldFields(manifest, values, settingsNow);
            const row = judge.statusRows(manifest, values).find(entry => entry.key === "localRuntime");
            const linked = pageReference.references(row.hint).links.map(link => link.tab.split("/")[1]).filter(key => key !== undefined);
            assert.equal(linked.length > 0, !gate.hearsLocally(option.value), option.value + " " + value.text + ": the Local voice row links a field only to say why it is not used");
            assert.deepEqual(plain(linked.filter(key => withheld.includes(key))), [], option.value + " " + value.text + ": the Local voice row links no withheld field");
        }
    // Beside a Voice step that offers Set up local voice, a Local voice
    // reading that would offer that setup itself takes one line saying why
    // the step asks for it; a setup that runs, or a failed check whose hint
    // says why, takes none: [label, the reading, the row's line count].
    for (const [label, value, lines] of [
        ["not set up", LOCAL_ABSENT, 1],
        ["needs verification", { tone: "warning", text: "Choose Set up to check it again", action: true }, 1],
        ["setting up", { tone: "info", text: "Setting up", action: false }, 0],
        ["check failed", gate.checkFailure("failed", manifest.status.localRuntime), 0],
        ["check timed out", gate.checkFailure("timeout", manifest.status.localRuntime), 0]]) {
        const got = plain(gate.localVoiceStep(value, "local", voiceTodo));
        assert.equal((got.lines ?? []).length, lines, "beside a Voice step to do, " + label + ": its line count");
    }
    // After a failed start the Voice step reads Not checked and offers no
    // action, so the Local voice row adds no line and offers none either.
    for (const [label, cause] of FAILED_STARTS) {
        const voice = plain(gate.voiceCheck(readiness(gate, { kind: "problem", cause }).setupVoice, null));
        const got = plain(gate.localVoiceStep(LOCAL_ABSENT, "local", voice));
        assert.equal(voice.action, undefined, label + ": the Voice step offers no action");
        assert.deepEqual([got.lines, got.action], [undefined, undefined], label + ": the Local voice row adds no line and offers no setup");
    }
    // Every value the service publishes is one the manifest judge accepts
    // for its entry, so a refused write cannot stop the service's start.
    const answers = READINESS.map(row => row[1]).concat([{ kind: "checking" }, { kind: "stopped" },
        { kind: "answered", causes: ["speech=local-memory-insufficient"] },
        { kind: "answered", causes: ["speech=local-memory-unavailable"] }], HOME_CAUSES.map(cause => ({ kind: "answered", causes: [cause] })));
    for (const accounts of [[], [{ provider: "copilot", value: "present" }]])
        assert.equal(judge.statusWrite(manifest, {}, "copilotMemory", plain(gate.copilotMemory(accounts))).ok, true, "the manifest judge accepts copilotMemory");
    // The row's link is words of its declared hint, to GitHub alone.
    const memory = judge.statusRows(manifest, { copilotMemory: plain(gate.copilotMemory([{ provider: "copilot", value: "present" }])) })
        .find(entry => entry.key === "copilotMemory");
    assert.equal(memory.hint.includes(memory.link.text) && new URL(memory.link.url).hostname === "github.com", true);
    assert.equal(settings.statusView(memory, String).link.url, memory.link.url, "Settings draws the row's link");
    assert.equal(judge.statusRows(manifest, { copilotMemory: plain(gate.copilotMemory([])) }).some(entry => entry.key === "copilotMemory"), false,
        "no Copilot account, no row");
    for (const answer of answers)
        for (const [key, value] of Object.entries(plain(readiness(gate, answer))))
            assert.equal(judge.statusWrite(manifest, {}, key, key === "setupVoice" ? gate.voiceCheck(value, null) : value).ok, true,
                "the manifest judge accepts " + key + " for " + JSON.stringify(answer));
    const published = {
        ...plain(readiness(gate, { kind: "answered", causes: ["speech=local-memory-insufficient"] })),
        browser: plain(ABSENT),
        input: plain(INPUT_ABSENT)
    };
    const fixtureManifest = plain(manifest);
    published.setupVoice = gate.voiceCheck(published.setupVoice, null);
    published.setupVoice.hint = "fixture state voice guidance";
    for (const key of ["setupVoice", "browser", "input"]) {
        fixtureManifest.status[key].hint = "fixture declaration " + key;
        if (key !== "setupVoice") {
            assert.equal(published[key].hint, undefined, "optional guidance stays in the manifest");
            assert.equal(typeof manifest.status[key].hint, "string");
            assert.notEqual(manifest.status[key].hint.trim(), "", "the manifest owns the guidance");
        }
        const hint = key === "setupVoice" ? "fixture state voice guidance" : "fixture declaration " + key;
        const accepted = judge.statusWrite(fixtureManifest, {}, key, published[key]);
        assert.equal(accepted.ok, true);
        const row = judge.statusRows(fixtureManifest, accepted.values).find(entry => entry.key === key);
        const view = settings.statusView(row, String);
        assert.deepEqual(plain([view.hint, view.lines]), [hint, []], "Settings draws one badge with plain guidance: " + key);
    }
}

// The run a change of the Local voice setting starts, and the setting after
// a run ended: the written value is one the setting then holds, so it starts
// no run.
function verifyTiers(gate) {
    for (const [label, wanted, pick, ready, run, after] of TIERS) {
        assert.deepEqual(plain(gate.tierRun(wanted, pick, ready)), run, label + ": the run");
        assert.deepEqual(gate.tierAfterRun(wanted, pick, ready), after, label + ": the setting after a run");
        if (after !== null) assert.equal(gate.tierRun(after, pick, ready), null, label + ": the written setting starts no run");
    }
    const choices = [{ value: "auto", label: "Auto: Large, English, graphics card, 1.2 GB" }, { value: "small", label: "Small: English, quick setup, 685 MB" }];
    assert.equal(judge.statusWrite(manifest, {}, "localTiers", choices).ok, true, "the manifest judge accepts the Local voice offers");
    assert.equal(manifest.schema.localTier.optionsFrom, "localTiers", "the Local voice setting reads its offers");
    assert.equal(manifest.settings.localTier, "auto", "the Local voice setting defaults to the pick");
}

// The Jarvis session row: every state and reason pair of the package's
// contract, copied here from the contract and not from SetupGate.js, is a
// row the manifest
// judge accepts, a session that lives reads the same whatever the boot
// setting, only a session that does not run offers Start, only a failure
// offers Retry, and an answer outside the contract is a failure.
const SESSION_CONTRACT = {
    running: ["resumed", "new-no-record", "new-history-gone", "new-selection-changed", "new-requested", "existing"],
    starting: ["launching", "resuming"], "handing-over": ["succession"], stopping: ["stop-requested"],
    stopped: ["never-started", "stopped", "ended"], off: ["app-off"],
    blocked: ["app-off", "name-conflict", "record-unreadable", "sign-in-required", "selection-conflict", "tmux-missing", "app-missing", "trust-required"],
    failed: ["launch-failed", "handover-failed"]
};
// Each block of backend/session-control.js, copied from its contract, with
// the row action it offers, "none" for a block whose hint links the page
// that fixes it, and the blocks that wait only on a choice or that the home
// cannot offer, which read in the info tone.
const SESSION_BLOCK_ACTIONS = { "no-account": "start:start-session", "not-app": "start:start-session", "no-home": "none", package: "repair:repair-home",
    "not-set-up": "none", unread: "retry:start-session", "home-link": "none", "home-kind": "none", "home-unreadable": "none" };
const SESSION_INFO_BLOCKS = ["no-account", "not-app", "no-home", "not-set-up"];
const SESSION_TONES = { running: "ok", starting: "info", "handing-over": "info", stopping: "info", stopped: "info", off: "info", failed: "danger" };
// The ISO 8601 offset of the local zone at AT, so a time reads back as the
// same local clock.
function offset(at) {
    const minutes = -at.getTimezoneOffset();
    const two = n => String(Math.floor(Math.abs(n))).padStart(2, "0");
    return (minutes < 0 ? "-" : "+") + two(minutes / 60) + ":" + two(minutes % 60);
}
function verifySession(gate) {
    const names = { home: "~/Jarvis", account: "Claude Code, beijuan@vanillagreen.com" };
    const offered = value => {
        assert.equal(judge.statusWrite(manifest, {}, "sessionStart", value).ok, true, "the manifest judge accepts the row: " + JSON.stringify(value));
        const request = plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { sessionStart: value }, "sessionStart"));
        return request.ok ? value.action + ":" + request.name : "none";
    };
    assert.deepEqual(plain(gate.sessionStart(true, null, "main")), { hidden: true }, "no row before the first answer");
    for (const [state, reasons] of Object.entries(SESSION_CONTRACT))
        for (const reason of reasons)
            for (const wanted of [true, false]) {
                const label = state + " " + reason + " boot " + wanted;
                const value = plain(gate.sessionStart(wanted, { kind: "answer", state, reason, detail: "The package's line.", names }, "main"));
                const action = offered(value);
                assert.equal(typeof value.text === "string" && value.text !== "" && typeof value.hint === "string" && value.hint !== "", true, label + ": the row has its words");
                if (state === "blocked") assert.equal(value.tone, reason === "app-off" ? "info" : "warning", label + ": the tone");
                else assert.equal(value.tone, SESSION_TONES[state], label + ": the tone");
                assert.equal(action, state === "stopped" || reason === "app-off" ? "start:start-session"
                    : state === "failed" || reason === "trust-required" ? "retry:start-session"
                    : state === "running" ? "stop:stop-session" : "none", label + ": the action the row offers");
                if (state !== "stopped")
                    assert.deepEqual(value, plain(gate.sessionStart(!wanted, { kind: "answer", state, reason, detail: "The package's line.", names }, "main")),
                        label + ": the boot setting changes no row of a session that is not stopped");
                if (["failed"].includes(state) || reason === "sign-in-required" || reason === "trust-required")
                    assert.equal(value.hint, "The package's line.", label + ": the package's own line is shown");
                if (reason === "record-unreadable") assert.match(value.hint, /session file for this home under kendex and jarvis in your state folder/);
                if (reason === "selection-conflict") assert.match(value.hint, /account.*Start Jarvis/i);
                if (["resumed", "existing", "new-requested"].includes(reason))
                    assert.equal(value.hint.includes(names.home) && value.hint.includes(names.account), true, label + ": the recorded home and account are named");
            }
    assert.equal(offered(plain(gate.sessionStart(true, { kind: "answer", state: "running", reason: "existing", detail: "", names: null }, "main"))), "stop:stop-session",
        "a running session with no recorded names is a row the judge accepts");
    // The status judge's hint limit: a detail at the limit is drawn, and
    // names too long for one hint leave the row its text alone.
    const limit = plain(gate.sessionStart(true, { kind: "answer", state: "failed", reason: "launch-failed", detail: "x".repeat(200), names }, "main"));
    assert.deepEqual([limit.hint.length, offered(limit)], [200, "retry:start-session"], "a detail at the hint limit is a row the judge accepts");
    const long = plain(gate.sessionStart(true, { kind: "answer", state: "running", reason: "resumed", detail: "",
        names: { home: "~/" + "h".repeat(120), account: "Claude Code, ~/" + "a".repeat(120) } }, "main"));
    assert.deepEqual([long.text, long.hint, offered(long)], [plain(gate.sessionStart(true, { kind: "answer", state: "running", reason: "resumed", detail: "", names }, "main")).text, undefined, "stop:stop-session"],
        "names too long for a hint leave a row the judge accepts");
    assert.deepEqual(Object.keys(SESSION_CONTRACT).filter(state => gate.sessionLive(state)), ["running", "starting", "handing-over"], "the states of a session that lives");
    const stopped = wanted => plain(gate.sessionStart(wanted, { kind: "answer", state: "stopped", reason: "ended", detail: "", names: null }, "main"));
    assert.notEqual(stopped(true).text, stopped(false).text, "a stopped session reads by the boot setting");
    // Every block of the contract has its row and no other does; a choice
    // the user has not made yet, or a home that offers no session, reads as
    // an optional step, the rest as a fault to fix. Each row offers its
    // action, or links the page that fixes it: none is a dead end.
    assert.deepEqual(Object.keys(gate.SESSION_BLOCKS).sort(), Object.keys(SESSION_BLOCK_ACTIONS).sort(), "a row for each block of the contract");
    for (const [block, action] of Object.entries(SESSION_BLOCK_ACTIONS)) for (const wanted of [true, false]) {
        const value = plain(gate.sessionStart(wanted, { kind: "blocked", block }, "main"));
        assert.deepEqual([value.tone, offered(value)], [!wanted && SESSION_INFO_BLOCKS.includes(block) ? "info" : "warning", action], block + ": the tone and the action");
        if (wanted && SESSION_INFO_BLOCKS.includes(block)) assert.notEqual(value.text, gate.SESSION_BLOCKS[block].text, block + ": boot enabled names the block");
        assert.equal(typeof value.text === "string" && value.text !== "" && typeof value.hint === "string" && value.hint !== "", true, block + ": the row has its words");
        const row = judge.statusRows(manifest, { sessionStart: value }).find(entry => entry.key === "sessionStart");
        assert.equal(row.value.available, action === "none" ? false : undefined, block + ": only a blocked session without an action is unavailable");
        if (action === "none") {
            assert.notEqual(pageReference.parse(value.hint).page, "", block + ": the hint links the page that fixes it");
            const shown = settings.stepView(row, String, jarvisOn, []);
            assert.deepEqual([shown.text, shown.tone, shown.hint], ["", "", value.hint], block + ": the page draws that link once");
        }
    }
    // The no-home hint links the Home folder field, as the Instructions row
    // does, whose badge already says no folder is chosen. A folder that is
    // no Jarvis home yet links the Home folder step, whose Set up makes it
    // one.
    const homeless = plain(gate.sessionStart(true, { kind: "blocked", block: "no-home" }, "main")).hint;
    assert.deepEqual([oneSentence(homeless), homeless.includes("[Home folder](page:vgs.jarvis/Settings/home)"), /home folder/.test(homeless)], [true, true, false],
        "no-home: the hint is one sentence that links the Home folder field");
    const notSetUp = pageReference.parse(plain(gate.sessionStart(false, { kind: "blocked", block: "not-set-up" }, "main")).hint);
    assert.deepEqual([notSetUp.page, notSetUp.tab], ["vgs.jarvis", "Settings/setupHome"], "not-set-up: the hint links the Home folder step");
    assert.throws(() => gate.sessionStart(true, { kind: "blocked", block: "unknown" }, "main"), { message: "jarvis-setup: session=unknown" });
    for (const result of [{ kind: "failed" }, { kind: "answer", state: "running", reason: "launching", detail: "", names: null }, { kind: "other" }]) {
        const value = plain(gate.sessionStart(true, result, "main"));
        assert.deepEqual([value.tone, offered(value)], ["danger", "retry:start-session"], "an answer outside the contract is a failure with Retry");
    }
    const kept = plain(gate.sessionStart(true, { kind: "answer", state: "running", reason: "resumed", detail: "", names, unapplied: "not-app" }, "main"));
    assert.deepEqual([kept.text === plain(gate.sessionStart(true, { kind: "answer", state: "running", reason: "resumed", detail: "", names }, "main")).text,
        Array.isArray(kept.lines) && kept.lines.length === 1 && offered(kept)], [true, "stop:stop-session"], "a selection that failed its check shows beside the session that stays");
    // A running session's model and start time draw as the row's lines,
    // only while it lives and as the package gives them.
    const since = "2026-10-17T11:02:00" + offset(new Date(2026, 9, 17, 11, 2));
    const running = { kind: "answer", state: "running", reason: "existing", detail: "", names, model: "claude-fable-5-1", since };
    const shownRunning = plain(gate.sessionStart(true, running, "main"));
    assert.deepEqual([shownRunning.lines, offered(shownRunning)], [["Model: claude-fable-5-1", "Running since 11:02"], "stop:stop-session"], "the model and since lines");
    assert.equal(offered(plain(gate.sessionStart(true, { ...running, model: "m".repeat(100) }, "main"))), "stop:stop-session", "the longest model is a row the judge accepts");
    assert.equal(plain(gate.sessionStart(true, { kind: "answer", state: "running", reason: "existing", detail: "", names }, "main")).lines, undefined,
        "no field, no line");
    assert.equal(plain(gate.sessionStart(true, { ...running, state: "stopped", reason: "ended" }, "main")).lines, undefined, "a session that does not live shows neither");
    assert.equal(manifest.settings.startAtBoot, false, "the setting is off at first");
    for (const [wanted, values] of [[false, []], [true, ["", "new"]]]) {
        const offers = plain(gate.sessionModes(wanted, "main"));
        assert.equal(judge.statusWrite(manifest, {}, "sessionModes", offers).ok, true, "the manifest judge accepts the session offers");
        const drawn = plain(judge.settingChoices(manifest, { sessionModes: offers }, manifest.settings).bootSession);
        assert.deepEqual(drawn.map(choice => choice.value), values, "the session field while the setting is " + wanted);
    }
}

// A satellite, a computer whose Jarvis package names a main, starts no
// session by itself: Settings shows the Jarvis main row in place of the
// session row, with no Start and no summary fault, and Settings withholds
// Start Jarvis at boot and Session at boot while their stored values stay.
// The role is the package's reading alone (SetupGate.role).
function verifySatellite(gate, sessionSource) {
    const at = "2026-11-26T09:41:00Z";
    const clock = gate.sessionClock(at);
    const satellite = fields => ({ kind: "satellite", host: "jarvis", reachable: true, cause: "", checkedAt: at, ...fields });
    for (const [label, reach, role] of [
        ["no reading yet", null, "unknown"],
        ["an unread package", { kind: "unavailable", host: "", cause: "package-unread" }, "unknown"],
        // A home that cannot hold a role is Jarvis main, as the Jarvis main
        // row reads it; only an unanswered package leaves a satellite
        // possible but unconfirmed.
        ...["no-home", "not-set-up", "package", "home-link", "home-kind", "home-unreadable", "package-old"]
            .map(cause => ["a home that cannot hold a role: " + cause, { kind: "unavailable", host: "", cause }, "main"]),
        ["Jarvis main", { kind: "main" }, "main"],
        ["a satellite", satellite({}), "satellite"],
        ["a satellite whose main's name is unparsed", satellite({ reachable: null, cause: "setting-invalid", checkedAt: null }), "satellite"]])
        assert.equal(gate.role(reach), role, label + ": the role");
    assert.throws(() => gate.role({ kind: "other" }), { message: "jarvis-setup: main-reach=other unexpected" });
    // The Jarvis main row, the role step on both roles: Jarvis main reads
    // This computer; a satellite reads the main's name, whether it answered
    // and when the package checked, beside the state. Change, the role's
    // screen, shows wherever the package holds a role or a home can.
    const unavailable = cause => ({ kind: "unavailable", host: "", cause });
    for (const [label, reach, want, change] of [
        ["no reading yet", null, { tone: "info", text: "Checking", action: false }, "none"],
        ["Jarvis main", { kind: "main" }, { tone: "ok", text: "This computer", action: true }, "main-host"],
        ["no home yet", unavailable("no-home"), { tone: "ok", text: "This computer", action: true,
            hint: "Nothing is set up here yet, so this is the main computer" }, "main-host"],
        ["a folder Setup has yet to set up", unavailable("not-set-up"), { tone: "ok", text: "This computer", action: true,
            hint: "Nothing is set up here yet, so this is the main computer" }, "main-host"],
        ["an unread package", unavailable("package-unread"), { tone: "warning", text: "Cannot read", action: true,
            hint: "The Jarvis package in your home folder did not say which computer runs Jarvis. Change reads it again." }, "main-host"],
        ["an older package", unavailable("package-old"), { tone: "ok", text: "This computer",
            hint: "Jarvis is too old in this folder. [Update it](page:vgs.jarvis/Settings/setupPackage)." }, "none"],
        ["a home missing its session program", unavailable("package"), { tone: "ok", text: "This computer",
            hint: "The Jarvis package in your home folder has no session program. Repair it on the Home folder step." }, "none"],
        ["reachable", satellite({}), { tone: "ok", text: "jarvis: answers · checked " + clock, action: true }, "main-host"],
        ["not reachable", satellite({ reachable: false, cause: "main-unreachable" }), { tone: "ok", text: "jarvis: does not answer · checked " + clock,
            action: true, hint: "Requests wait here until jarvis answers" }, "main-host"],
        ["never checked", satellite({ reachable: null, checkedAt: null }), { tone: "ok", text: "jarvis: not checked yet", action: true }, "main-host"],
        ["unparsed name", satellite({ reachable: null, cause: "setting-invalid", checkedAt: null }), { tone: "warning", text: "Cannot read the main computer's name",
            action: true, hint: "The Jarvis package in your home folder holds a name it cannot read" }, "main-host"]]) {
        const value = plain(gate.jarvisMain(reach));
        assert.deepEqual(value, want, label + ": the Main computer row");
        assert.equal(judge.statusWrite(manifest, {}, "jarvisMain", value).ok, true, label + ": the judge accepts the row");
        const request = plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { jarvisMain: value }, "jarvisMain"));
        assert.equal(request.ok ? request.name : "none", change, label + ": the row's action");
    }
    for (const cause of ["no-home", "package", "not-set-up", "home-link", "home-kind", "home-unreadable", "package-old", "package-unread"])
        assert.equal(judge.statusWrite(manifest, {}, "jarvisMain", plain(gate.jarvisMain(unavailable(cause)))).ok, true, cause + ": every unread role is a row");
    // On a satellite no session answer needs the user, and the role leads the
    // steps: it is the manifest's first.
    const doneStep = { tone: "ok", text: "Done", action: false };
    const satelliteValues = { setupHome: doneStep, setupModel: doneStep, setupVoice: doneStep, jarvisMain: gate.jarvisMain(satellite({})),
        sessionStart: gate.sessionStart(true, { kind: "answer", state: "stopped", reason: "never-started", detail: "", names: null }, "satellite") };
    for (const key of ["clonedVoiceSetup", "instructions", "browser", "screenSetup", "input", "setupFleet", "setupPackage"]) satelliteValues[key] = { hidden: true };
    assert.deepEqual(plain(setupState.setupProblems(judge.statusRows(manifest, plain(satelliteValues)), [], jarvisOn)), [], "on a satellite whose steps are done, no row needs attention");
    const stepKeys = Object.keys(manifest.status).filter(key => manifest.status[key].setup !== undefined);
    assert.equal(stepKeys[0], "jarvisMain", "the role is the manifest's first setup step");
    // Every session answer, a failed start and a block to fix among them,
    // leaves the session row hidden and the summary clear on a satellite.
    const results = [{ kind: "failed" }, { kind: "blocked", block: "unread" }, { kind: "blocked", block: "no-account" },
        { kind: "answer", state: "failed", reason: "launch-failed", detail: "", names: null },
        { kind: "answer", state: "stopped", reason: "never-started", detail: "", names: null }];
    for (const result of results)
        for (const wanted of [true, false]) {
            const label = JSON.stringify(result) + " boot=" + wanted;
            assert.deepEqual(plain(gate.sessionStart(wanted, result, "satellite")), { hidden: true }, label + ": no session row on a satellite");
            const ready = { tone: "ok", text: "Ready" };
            assert.deepEqual(plain(gate.sessionSummary(ready, gate.sessionStart(wanted, result, "satellite"))), ready, label + ": no session fault in the summary");
            assert.notDeepEqual(plain(gate.sessionStart(wanted, result, "main")), { hidden: true }, label + ": the session row stays on Jarvis main");
            // Until the role is read, no Start is offered anywhere.
            assert.deepEqual(plain(gate.sessionStart(wanted, result, "unknown")), { hidden: true }, label + ": no session row while the role is unknown");
        }
    assert.deepEqual(plain(gate.sessionModes(true, "satellite")), [], "Session at boot offers nothing on a satellite");
    assert.deepEqual(plain(gate.sessionModes(true, "unknown")), [], "Session at boot offers nothing while the role is unknown");
    assert.deepEqual(plain(gate.sessionModes(true, "main")).map(mode => mode.value), ["resume", "new"], "Session at boot offers both on Jarvis main");
    // SessionStart's publication, as the page reads it: Start Jarvis at
    // boot is withheld through its presence entry, and the stored value
    // stays.
    const publish = sessionSource.match(/^    function publish\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publish, "SessionStart publishes its rows");
    for (const [label, reach, withheld, hidden] of [
        ["Jarvis main", { kind: "main" }, false, []],
        ["a role not read yet", null, true, ["sessionStart"]],
        ["an unread package", { kind: "unavailable", host: "", cause: "package-unread" }, true, ["sessionStart"]],
        // The session row keeps its guidance and Repair where no role can
        // be held, and the boot rows stay.
        ["a home not set up", { kind: "unavailable", host: "", cause: "not-set-up" }, false, []],
        ["a home missing its session program", { kind: "unavailable", host: "", cause: "package" }, false, []],
        ["a satellite", satellite({}), true, ["sessionStart"]]]) {
        const values = {};
        const settings = { startAtBoot: true, bootSession: "new" };
        const shell = { manifest, settings, status: { isOk: judge.statusReplyOk, set: (key, value) => {
            const write = judge.statusWrite(manifest, values, key, value);
            assert.equal(write.ok, true, label + ": accepted " + key);
            values[key] = plain(value);
            return "ok";
        } } };
        const result = { kind: "answer", state: "stopped", reason: "never-started", detail: "", names: null };
        assert.equal(vm.runInNewContext("(" + publish[0] + ")", { shell, result, Gate: gate, PageReference: pageReference, reachFor: () => reach,
            warn: () => assert.fail(label + ": a refused write") })(), true, label + ": every row is accepted");
        assert.equal(judge.withheldFields(manifest, values, settings).includes("startAtBoot"), withheld, label + ": Start Jarvis at boot withheld");
        assert.equal(plain(judge.settingChoices(manifest, values, settings).bootSession).length === 0, withheld, label + ": Session at boot offers nothing");
        assert.deepEqual(settings, { startAtBoot: true, bootSession: "new" }, label + ": the stored values stay");
        for (const key of ["sessionStart", "jarvisMain"])
            assert.equal(values[key].hidden === true, hidden.includes(key), label + ": " + key + (hidden.includes(key) ? " is hidden" : " shows"));
    }
}

// SessionStart takes the role from SetupGate.role alone: its build, the
// one automatic call, waits until the role is read and runs only on
// Jarvis main, once; a satellite or an unknown role builds nothing.
// Start asks for the app exactly while the package's status read names no
// record, a start's no-account block among them.
function verifySessionRole(gate, source) {
    const read = name => {
        const method = source.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(method, name + ": the production handler is read");
        return method[0];
    };
    const calls = [];
    const root = { buildPending: true, changePending: false, following: null, startFailure: null, roleReading: null,
        Gate: gate, shell: { settings: { home: "~/Jarvis", bootSession: "", startAtBoot: true } }, publish: () => {},
        sessionHome: "~/Jarvis", judged: JSON.stringify({ home: "~/Jarvis" }), call: (...args) => calls.push(plain(args)) };
    const context = vm.createContext(root);
    for (const name of ["reachFor", "selectedRole", "settleRole"])
        root[name] = vm.runInContext("(" + read(name) + ")", context);
    const run = root.settleRole;
    run();
    assert.deepEqual(calls, [], "no build while the role is unknown");
    root.roleReading = { home: "~/Jarvis", reach: { kind: "main" } };
    run();
    run();
    assert.deepEqual(calls, [["build", "~/Jarvis", ["~/Jarvis", "resume", "on"]]], "one build once the role reads Jarvis main");
    calls.length = 0;
    Object.assign(root, { buildPending: true, roleReading: { home: "~/Jarvis", reach: { kind: "satellite" } } });
    run();
    assert.deepEqual([calls, root.buildPending], [[], false], "a satellite builds nothing");

    const handler = source.match(/^    onShellChanged: \{\n([\s\S]*?)^    \}/m);
    assert.ok(handler, "the Home selection's production handler is read");
    const changed = vm.runInContext("(function () {" + handler[1] + "})", context);
    for (const [kind, want] of [
        ["satellite", ["status", "~/Other", ["~/Other"]]],
        ["main", ["change", "~/Other", ["~/Jarvis", "~/Other", "new"]]]]) {
        Object.assign(root, { buildPending: false, changePending: false, judged: JSON.stringify({ home: "~/Jarvis" }),
            roleReading: { home: "~/Jarvis", reach: { kind: "main" } } });
        root.shell = { settings: { home: "~/Other", bootSession: "new", startAtBoot: true } };
        changed();
        assert.deepEqual(calls, [], kind + ": selecting a Home waits for that Home's role");
        root.roleReading = { home: "~/Earlier", reach: { kind: "main" } };
        run();
        assert.deepEqual(calls, [], kind + ": a late role from another Home changes no session");
        root.roleReading = { home: "~/Other", reach: { kind } };
        run();
        run();
        assert.deepEqual(calls.splice(0), [want], kind + ": the selected role permits one appropriate call");
    }

    const handlers = {};
    root.root = root;
    root.judged = "";
    root.roleReading = { home: "~/Other", reach: { kind: "satellite" } };
    root.shell.ipc = { handle: (key, fn) => { handlers[key] = fn; } };
    changed();
    calls.length = 0;
    assert.equal(handlers["stop-session"](), "refused: role=satellite", "an open Stop prompt cannot stop on a satellite");
    root.roleReading = null;
    assert.equal(handlers["stop-session"](), "refused: role=unknown", "an open Stop prompt cannot stop while the role is unread");
    assert.deepEqual(calls, [], "an unavailable Stop launches no helper");
    root.roleReading = { home: "~/Other", reach: { kind: "main" } };
    root.sessionHome = "~/Jarvis";
    assert.equal(handlers["stop-session"](), "ok", "Stop remains available after a refused main-to-main change");
    assert.deepEqual(calls, [["stop", "~/Jarvis", ["~/Jarvis"]]], "Stop targets the applied home after a refused change");
    const record = source.match(/^    function recordState\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(record, "SessionStart reads the record");
    const names = { home: "~/Jarvis", account: "Claude Code" };
    for (const [label, result, want] of [
        ["before an answer", null, "unknown"],
        ["a recorded session", { kind: "answer", state: "stopped", reason: "ended", detail: "", names }, "recorded"],
        ["a session with no record", { kind: "answer", state: "stopped", reason: "never-started", detail: "", names: null }, "none"],
        ["a boot start's no-record block", { kind: "blocked", block: "no-account", record: "none" }, "none"],
        ["a home block", { kind: "blocked", block: "not-set-up" }, "unknown"],
        ["a failure", { kind: "failed" }, "unknown"]])
        assert.equal(vm.runInNewContext("(" + record[0] + ")", { result })(), want, label + ": the record Start reads");
}

// The role is read again after every step that can change it in the same
// home, by the daemon while it runs, and while it does not run, and so
// reports no role, once through the same owner alone; a starting daemon
// reads it as it starts.
function verifyRoleReadAgain(source) {
    const read = source.match(/^    function readRole\(\) \{\n[\s\S]*?^    \}/m);
    const steps = source.match(/^    readonly property string roleSteps: [\s\S]*?\n    \}\)\)$/m);
    assert.ok(read && steps, "the service reads the role again after its steps");
    for (const name of ["main-host", "repair-home", "setup-home", "clone-home"])
        assert.ok(steps[0].includes('"' + name + '"'), name + ": its end reads the role again");
    for (const [label, lifetime, want] of [["a ready daemon", "ready", ["intent main-host-read"]], ["a daemon in its problem state", "problem", ["alone"]],
        ["a stopped daemon", "stopped", ["alone"]], ["a starting daemon", "starting", []]]) {
        const done = [];
        const root = { shell: {}, lifetime: { kind: lifetime }, cause: "", child: { running: true },
            sendIntent: name => done.push("intent " + name), readRoleAlone: () => done.push("alone") };
        vm.runInNewContext("(function() { with(root) { return (" + read[0] + ").call(root); } })()", { root });
        assert.deepEqual(done, want, label + ": the role is read again");
    }
    const publish = source.match(/^    function publishMainReach\(home, reach\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publish, "the role publication is read");
    const values = {};
    const context = { ...SERVICE_IMPORTS, roleReading: null, shell: { settings: { home: "~/Other" }, status: {
        values, isOk: judge.statusReplyOk, set: (key, value) => { values[key] = plain(value); return "ok"; }
    } } };
    const publishReach = vm.runInNewContext("(" + publish[0] + ")", context);
    publishReach("~/Jarvis", { kind: "main" });
    assert.deepEqual([context.roleReading, values], [null, {}], "the previous Home's answer reaches neither session actions nor the Console");
    const reach = { kind: "satellite", host: "main", reachable: null, checkedAt: null, cause: "" };
    publishReach("~/Other", reach);
    assert.deepEqual(plain(context.roleReading), { home: "~/Other", reach }, "the service lends the selected Home's role to session actions");
    assert.deepEqual(values.mainReach, reach, "the Console reads the selected Home's reach");
}

// The QML engine refuses a document whose root object declares a property,
// a handler or a function twice ("Duplicate property name", "Property
// value set multiple times"), and the plugin then loads nothing. The
// tests here run functions cut from the files, which never compile the
// document, so each root object's members are read once here: every
// line at the root's member indent that declares one.
function verifyMembersOnce(label, source) {
    const members = [];
    for (const line of source.split("\n")) {
        const declared = /^    (?:readonly |required |default )*property \S+ (\w+)/.exec(line) || /^    (on[A-Z]\w*):/.exec(line)
            || /^    function (\w+)\(/.exec(line);
        if (declared !== null) members.push(declared[1]);
    }
    assert.ok(members.length >= 20, label + ": the root object's members are read: " + members.length);
    const twice = members.filter((name, index) => members.indexOf(name) !== index);
    assert.deepEqual(twice, [], label + ": each root member is declared once");
}

// Run the shipped service's function NAME over ROOT, with GATE.
function serviceCall(serviceSource, name, root, gate) {
    const found = serviceSource.match(new RegExp("^    function " + name + "\\(\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
    assert.ok(found, name);
    vm.runInNewContext("(function() { with(root) { return (" + found[0] + ").call(root); } })()", { ...SERVICE_IMPORTS, root, Gate: gate });
}

// The ElevenLabs voices row through the shipped service's publication, one
// state per fact: [label, facts, the row's tone and text, or "hidden"].
// With a key chosen the row never asks for one. The row's link draws
// where its hint holds the link's words: while no stored key is chosen
// and after a failed read, the states that send the user to that page.
const ELEVEN_KEY_STORED = [{ value: "eleven-1", label: "ElevenLabs / personal", provider: "elevenlabs" }];
const ELEVEN_ROWS = [
    ["another voice", { provider: "local", keys: ELEVEN_KEY_STORED, account: "eleven-1", answer: { kind: "answered", causes: [] }, voices: 3 }, "hidden"],
    ["no key chosen", { provider: "elevenlabs", keys: [], account: "", answer: { kind: "answered", causes: ["speech=live-account-unselected"] }, voices: 0 }, ["info", "No key chosen"]],
    ["a chosen key no longer stored", { provider: "elevenlabs", keys: [], account: "eleven-1", answer: { kind: "answered", causes: ["speech=live-key-required"] }, voices: 0 }, ["info", "Key not saved"]],
    ["the voices being read", { provider: "elevenlabs", keys: ELEVEN_KEY_STORED, account: "eleven-1", answer: { kind: "answered", causes: ["speech=elevenlabs-voices-reading"] }, voices: 0 }, ["info", "Loading voices"]],
    ["before the daemon answers", { provider: "elevenlabs", keys: undefined, account: "eleven-1", answer: { kind: "checking" }, voices: 0 }, ["info", "Loading voices"]],
    ["a failed read", { provider: "elevenlabs", keys: ELEVEN_KEY_STORED, account: "eleven-1", answer: { kind: "answered", causes: ["speech=elevenlabs-voice"] }, voices: 0 }, ["warning", "Could not read voices"]],
    ["another cause holding the Voice step", { provider: "elevenlabs", keys: ELEVEN_KEY_STORED, account: "eleven-1", answer: { kind: "answered", causes: ["speech=local-not-set-up"] }, voices: 0 }, ["info", "Waiting for setup"]],
    ["voices listed", { provider: "elevenlabs", keys: ELEVEN_KEY_STORED, account: "eleven-1", answer: { kind: "answered", causes: [] }, voices: 12 }, ["ok", "12 voices"]],
    ["one voice listed", { provider: "elevenlabs", keys: ELEVEN_KEY_STORED, account: "eleven-1", answer: { kind: "answered", causes: ["brain=unselected"] }, voices: 1 }, ["ok", "1 voice"]]
];
function verifyElevenLabsRow(gate, serviceSource) {
    const hints = new Set();
    for (const [label, facts, want] of ELEVEN_ROWS) {
        const values = {};
        const shell = { manifest, settings: { voiceAccount: facts.account }, status: { isOk: judge.statusReplyOk, set: (key, value) => {
            assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": the ElevenLabs voices row is accepted");
            values[key] = value;
            return "ok";
        } } };
        serviceCall(serviceSource, "publishElevenLabs", { shell, voiceProvider: facts.provider, accountReader: { voiceKeys: facts.keys },
            setupAnswer: facts.answer, voiceOffers: facts.voices }, gate);
        const row = judge.statusRows(manifest, values).find(item => item.key === "elevenLabs");
        if (want === "hidden") {
            assert.equal(row, undefined, label + ": the ElevenLabs voices row is hidden");
            continue;
        }
        assert.ok(row !== undefined, label + ": the ElevenLabs voices row shows");
        assert.deepEqual([row.tone, values.elevenLabs.text, row.action], [{ info: "info", ok: "success", warning: "warning" }[want[0]], want[1], null],
            label + ": the ElevenLabs voices row");
        assert.equal(new URL(row.link.url).hostname, "elevenlabs.io", label + ": the ElevenLabs voices row links ElevenLabs");
        assert.equal(row.hint.includes(row.link.text), ["No key chosen", "Key not saved", "Could not read voices"].includes(want[1]),
            label + ": the ElevenLabs voices row draws its link only where the user needs the key page");
        assert.equal(oneSentence(row.hint), true, label + ": the ElevenLabs voices row's hint is one sentence");
        assert.equal(facts.account !== "" && facts.keys?.length !== 0 && /Get a key/.test(row.hint), false,
            label + ": the ElevenLabs voices row asks for no key once one is chosen");
        hints.add(row.hint);
    }
    assert.equal(hints.size, 5, "the ElevenLabs voices row: each state words its own hint");
    // The failed read reads as the Voice step does.
    assert.equal(gate.elevenLabsStep(ELEVEN_ROWS[5][1]).hint, readiness(gate, { kind: "answered", causes: ["speech=elevenlabs-voice"] }).setupVoice.hint,
        "the ElevenLabs voices row: a failed read uses the Voice step's hint");
}

// The voiceRoute row the service publishes from the chosen Voice service:
// each one its name and its own sentence, drawn as a fact on Details.
function verifyVoiceRoute(gate, serviceSource) {
    const sentences = new Set();
    for (const option of manifest.schema.voiceProvider.options) {
        const values = {};
        const shell = { manifest, settings: { voiceProvider: option.value }, status: { isOk: judge.statusReplyOk, set: (key, value) => {
            assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, option.value + ": the Voice service hint is accepted");
            values[key] = value;
            return "ok";
        } } };
        serviceCall(serviceSource, "publishVoiceRoute", { shell, voiceProvider: option.value, accountReader: { voiceKeys: [] } }, gate);
        const status = judge.statusRows(manifest, values);
        assert.equal(settings.detailEntries(status, jarvisOn).some(entry => entry.key === "voiceRoute"), true, option.value + ": Details draws the route");
        const hint = status.find(entry => entry.key === "voiceRoute").hint;
        assert.equal(values.voiceRoute.text, option.label, option.value + ": the Voice service row names " + option.label);
        sentences.add(hint);
    }
    assert.equal(sentences.size, manifest.schema.voiceProvider.options.length, "the Voice service hint: one sentence per service");
}

function verifyEchoCancellation(gate, serviceSource) {
    const cases = [
        [null, "", "info", "info"],
        ["idle", "", "info", "info"],
        ["pending", "connecting", "info", "info"],
        ["active", "", "ok", "ok"],
        ["unavailable", "targets-missing", "warning", "info"],
        ["unavailable", "targets-changed", "warning", "info"],
        ["unavailable", "route-failed", "warning", "info"]
    ];
    for (const provider of ["local", "elevenlabs", "realtime", "gemini"]) {
        const local = provider === "local" || provider === "elevenlabs";
        for (const [state, reason, cancellation, route] of cases) {
            const values = {};
            const shell = { settings: { holdToTalk: false }, status: { isOk: judge.statusReplyOk, set: (key, value) => {
                assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, provider + ": " + state + ": accepted status");
                values[key] = value;
                return "ok";
            } } };
            const root = { shell, voiceProvider: provider, echoCancel: state === null ? null : { state, reason } };
            serviceCall(serviceSource, "publishEchoCancel", root, gate);
            assert.equal(values.echoCancel.tone, local ? "info" : cancellation);
            assert.equal(values.echoRoute.tone, local ? "info" : route);
            assert.equal(values.echoCancel.action, undefined);
            const status = judge.statusRows(manifest, values);
            for (const key of ["echoRoute", "echoCancel"])
                assert.equal(settings.detailEntries(status, jarvisOn).some(entry => entry.key === key), true);
            // The setting takes effect before the daemon's next route reading.
            shell.settings.holdToTalk = true;
            serviceCall(serviceSource, "publishEchoCancel", root, gate);
            assert.equal(values.echoRoute.tone, "info", "Hold to talk closes the microphone for replies");
            assert.equal(values.echoCancel.tone, "info", "Hold to talk never reports an active or failed route");
            if (!local) assert.equal(pageReference.parse(values.echoCancel.hint).tab, "Settings/holdToTalk");
        }
    }
    assert.equal(manifest.status.echoCancel.setup, undefined);
    assert.equal(manifest.tui["setup-echo-cancel"], undefined);
    // The Skydive row: setup-local's answer while the setting is on.
    const skydive = { tone: "info", text: "Not set up", action: true };
    for (const [on, want] of [[true, ["Not set up", true]], [false, ["Off", false]]]) {
        const row = plain(gate.skydiveStep(skydive, on));
        assert.deepEqual([row.text, row.action], want);
        assert.equal(judge.statusWrite(manifest, {}, "screenSetup", row).ok, true);
    }
}

// Drive the same state and route frames Service receives on Talk. The
// notification endpoint alone is a stand-in, which delivers, refuses the
// send, or accepts it and then reports a failed delivery to a caller that
// asked. A failed route can arrive after the first state. The service gets
// one try, whatever that try answers.
function verifyInterruptionNotice(gate, serviceSource) {
    const methods = ["receive", "conversationChanged", "publishEchoCancel", "explainInterruption", "notice"].map(name => {
        const method = serviceSource.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(method, name);
        return "root." + name + " = (" + method[0] + ");";
    }).join("\n");
    for (const [provider, outcome] of ["local", "elevenlabs", "realtime", "gemini"]
        .flatMap(name => ["delivered", "refused", "failed"].map(answer => [name, answer]))) {
        const local = provider === "local" || provider === "elevenlabs";
        const name = provider + " " + outcome;
        const notices = [], deliveries = [];
        const settings = { voiceProvider: provider, holdToTalk: false };
        const revision = "a".repeat(64);
        const root = { ...SERVICE_IMPORTS, Gate: gate, Protocol: protocol, Session: session, voiceProvider: provider,
            outputTail: "", cause: "", lifetime: { kind: "ready" }, sessionState: null, echoCancel: null,
            interruptionNoticed: false, childSerial: 1, console: { error: () => {} },
            shell: { settings, manifest: { __revision: revision }, status: { isOk: judge.statusReplyOk, set: () => "ok" },
                notify: { send(options, done) {
                    notices.push(options);
                    if (outcome === "refused") return "refused: notify=busy limit=8";
                    if (done !== undefined) deliveries.push(done);
                    return "ok";
                } } },
            lockObservation: () => false, publishShellSetup: () => true, restartChanged: () => {},
            broken: reason => assert.fail(reason) };
        vm.runInNewContext("(function() { with(root) { " + methods + " } })()", { root });
        let state = session.initial(), seq = 0;
        function send(message) {
            root.receive(JSON.stringify({ v: 1, gen: state.gen, revision, ...message }) + "\n");
        }
        function step(type, extra = {}) {
            state = session.reduce(state, { type, at: ++seq * 1000, ...extra }).state;
            send({ type: "state", seq, state, phase: session.phaseOf(state), brain: "" });
        }
        const route = (reading, reason) => send({ type: "echo-cancel", state: reading, reason });
        // Notifier answers a send first and reports its delivery later.
        const deliver = () => { for (const done of deliveries.splice(0)) done("", outcome); };
        step("snapshot", { locked: false, configured: true, engine: local ? "chained" : "duplex", settings });
        route("idle", "");
        assert.equal(notices.length, 0, name + ": no notice at startup");
        step("preview", { voice: "fixture" });
        assert.equal(notices.length, 0, name + ": preview does not start Talk");
        step("close");
        if (!local) route("unavailable", "route-failed");
        settings.holdToTalk = true;
        step("snapshot", { locked: false, configured: true, engine: local ? "chained" : "duplex", settings });
        step("talk-down");
        assert.equal(state.input.kind, "held");
        assert.equal(notices.length, local ? 1 : 0, name + ": Hold to talk warns only for local voices");
        deliver();
        step("close");
        settings.holdToTalk = false;
        step("snapshot", { locked: false, configured: true, engine: local ? "chained" : "duplex", settings });
        route("idle", "");
        if (!local) {
            step("talk-down");
            route("pending", "connecting");
            route("active", "");
            assert.equal(notices.length, 0, name + ": a working route needs no notice");
            step("close");
            route("idle", "");
        }
        step("talk-down");
        assert.equal(notices.length, local ? 1 : 0, name + ": only a local voice warns before a route verdict");
        if (!local) {
            route("pending", "connecting");
            assert.equal(notices.length, 0, name + ": no warning while connecting");
            route("unavailable", "route-failed");
        }
        assert.equal(notices.length, 1, name + ": the first conversation tries once");
        assert.equal(notices[0].transient, true);
        const link = pageReference.parse(notices[0].message);
        assert.deepEqual([link.page, link.tab], ["vgs.jarvis", local ? "Settings/voiceProvider" : "Details/echoCancel"]);
        deliver();
        step("close");
        step("talk-down");
        if (!local) {
            route("pending", "connecting");
            route("unavailable", "targets-missing");
        }
        assert.equal(notices.length, 1, name + ": a second Talk does not try again");
        if (!local) {
            route("active", "");
            route("unavailable", "route-failed");
            assert.equal(notices.length, 1, name + ": a fresh loss after recovery does not try again");
        }
        deliver();
        step("close");
        settings.voiceProvider = root.voiceProvider = local ? "realtime" : "local";
        step("snapshot", { locked: false, configured: true, engine: local ? "duplex" : "chained", settings });
        step("talk-down");
        if (local) route("unavailable", "route-failed");
        assert.equal(state.conversation.purpose, "conversation");
        assert.equal(notices.length, 1, name + ": the other kind of voice does not try again");
    }
}

// Every Jarvis session row beside every readiness summary, its states taken
// from SetupGate.js's own tables and required to hold the contract's: a
// warning or danger row stands beside a Ready summary only when that
// summary names the session, and a summary beside any other row is
// readiness's own. ONLY, when given, narrows the session answers to its own.
function verifyOneSessionJudgement(gate, only) {
    const label = manifest.status.sessionStart.label;
    const every = [{ kind: "failed" }, ...Object.keys(gate.SESSION_BLOCKS).map(block => ({ kind: "blocked", block })),
        ...Object.keys(gate.SESSION_ROWS).map(key => ({ kind: "answer", state: key.split(" ")[0], reason: key.split(" ")[1], detail: "The package's line.", names: null }))];
    const results = only === undefined ? every : only;
    for (const [state, reasons] of Object.entries(SESSION_CONTRACT))
        for (const reason of reasons) assert.ok(Object.hasOwn(gate.SESSION_ROWS, state + " " + reason), state + " " + reason + ": a row of the contract is judged");
    for (const block of ["no-home", "no-account", "not-app", "package"]) assert.ok(Object.hasOwn(gate.SESSION_BLOCKS, block), block + ": a block is judged");
    for (const causes of [[], ["setup=probe-timeout"], ["brain=unselected"], ["speech=local-loading"]]) {
        const setup = plain(readiness(gate, { kind: "answered", causes })).setup;
        for (const result of results)
            for (const wanted of [true, false]) {
                const session = plain(gate.sessionStart(wanted, result, "main"));
                const summary = plain(gate.sessionSummary(setup, session));
                const name = JSON.stringify(result) + " beside " + (causes.join(",") || "no cause");
                assert.equal(judge.statusWrite(manifest, {}, "setup", summary).ok, true, name + ": the judge accepts the summary");
                const fault = session.tone === "warning" || session.tone === "danger";
                assert.equal(summary.tone !== "ok" || !fault || String(summary.hint).includes(label), true, name + ": one judgement of the session");
                if (!fault || setup.tone !== "ok") assert.deepEqual(summary, setup, name + ": the summary is readiness's own");
                else assert.equal([summary.tone, summary.text].join(" ") === [setup.tone, setup.text].join(" ")
                    && (setup.hint === undefined || String(summary.hint).startsWith(setup.hint.replace(/\.?$/, ". "))), true, name + ": the session keeps the summary and its caution, a sentence of its own");
            }
    }
}

// Every hint the Jarvis page draws on its Settings and Details tabs
// keeps the copy rule (judge.hintFits): the manifest's status hints and setting
// descriptions, a description being its field's hint, and each hint
// SetupGate.js and AccountStatus.js word over the cases this suite builds.
// The control: one real hint of each length with its full stop put back on
// one sentence or taken off a longer one fails the rule.
function verifyHintStops(gate) {
    const hints = [];
    const take = (where, value) => {
        if (value !== null && typeof value === "object" && typeof value.hint === "string") hints.push([where, value.hint]);
    };
    for (const [key, entry] of Object.entries(manifest.status)) if (entry.hint !== undefined) hints.push(["status." + key, entry.hint]);
    for (const [key, entry] of Object.entries(manifest.schema)) {
        if (entry.description !== undefined) hints.push(["schema." + key, entry.description]);
        for (const [item, field] of Object.entries(entry.items ?? {})) if (field.description !== undefined) hints.push(["schema." + key + "." + item, field.description]);
    }
    const causes = [...Object.keys(gate.TODO), ...Object.keys(gate.DICTATION), ...Object.keys(gate.MEMORY), ...Object.keys(gate.HOME_TODO), ...Object.keys(gate.CAUTION),
        ...HOME_CAUSES, ...BRAIN_CAUSES, "brain=unnamed", "speech=local-not-set-up"];
    const answers = [...READINESS.map(([, answer]) => answer), ...causes.map(cause => ({ kind: "answered", causes: [cause] })),
        { kind: "answered", causes: ["setup=probe-timeout", "brain=unselected"] }, { kind: "stopped" }, { kind: "checking" },
        { kind: "answered", causes: ["setup=probe-timeout", ...Array.from(protocol.SETUP_CAUTIONS)] }, { kind: "answered", causes: ["guidance=agents-over-budget"] },
        ...START_CAUSES.flatMap(([, cause]) => [{ kind: "problem", cause }, { kind: "problem", cause, action: gate.RETRYING_START }])];
    for (const answer of answers)
        for (const [key, value] of Object.entries(plain(readiness(gate, answer)))) {
            take(JSON.stringify(answer) + " " + key, value);
            take(JSON.stringify(answer) + " voiceCheck", gate.voiceCheck(value, null));
        }
    for (const check of [{ kind: "waiting" }, { kind: "finishing" }, { kind: "failed", reason: "check-timeout" }, { kind: "done", result: "ready" },
        { kind: "done", result: "silent" }, { kind: "done", result: "not-heard" }, { kind: "ready" }])
        take("voiceCheck " + JSON.stringify(check), gate.voiceCheck(gate.DONE, check));
    for (const [, cause] of START_CAUSES) for (const retrying of [true, false]) take("startStatus " + cause, gate.startStatus(cause, retrying));
    take("modelStep signed out", gate.modelStep({ tone: "warning", text: "Not set up", action: "key" }, [], { kind: "signed-out" }));
    for (const [label, answer, provider, [selected, ready]] of CLONED) take("clonedVoiceStep " + label, gate.clonedVoiceStep(answer, provider, selected, ready));
    for (const provider of ["realtime", "gemini", "elevenlabs"])
        for (const cause of ["speech=live-key-required", "speech=live-account-unselected", "speech=live-key-refused"])
            for (const keys of [0, 1])
                take("voiceStep " + [provider, cause, keys].join(" "), gate.voiceStep({ tone: "warning", text: "Not set up", action: "key" },
                    { provider, voice: cloudVoice(provider), causes: [cause], talk: gate.talkHint(true, "Super+J"), keys, size: "", failure: null }));
    for (const [label, facts] of ELEVEN_ROWS) take("elevenLabsStep " + label, gate.elevenLabsStep(facts));
    for (const option of manifest.schema.voiceProvider.options) take("voiceRoute " + option.value, gate.voiceRoute(option.value, cloudVoice(option.value)));
    for (const kind of ["failed", "unreadable", "timeout"]) take("checkFailure " + kind, gate.checkFailure(kind, manifest.status.localRuntime));
    const results = [{ kind: "failed" }, ...Object.keys(gate.SESSION_BLOCKS).map(block => ({ kind: "blocked", block })),
        ...Object.keys(gate.SESSION_ROWS).flatMap(key => ["", "The package's line"].map(detail => ({ kind: "answer", state: key.split(" ")[0], reason: key.split(" ")[1], detail,
            names: { home: "~/Jarvis", account: "Claude / personal" } })))];
    for (const result of results)
        for (const wanted of [true, false]) {
            const session = gate.sessionStart(wanted, result, "main");
            take("sessionStart " + JSON.stringify(result), session);
            for (const answer of [{ kind: "answered", causes: [] }, { kind: "answered", causes: ["setup=probe-timeout"] }])
                take("sessionSummary " + JSON.stringify(result), gate.sessionSummary(readiness(gate, answer).setup, session));
        }
    for (const value of ["present", "absent", "locked", "unavailable"]) hints.push(["keyHint " + value, words.keyHint({ label: "fixture / test", value })]);
    for (const state of ["signed-in", "found", "unchecked", "verifying", "verified", "locked", "unavailable"])
        for (const source of ["cli", "variable", "keyring", "local"])
            for (const [value, mismatch, update] of [["present", false, false], ["present", true, false], ["signed-out", true, false], ["present", false, true]])
                hints.push(["accountHint " + [state, source, value, mismatch, update].join(" "),
                    words.accountHint({ state, source, value, plan: "pro", email: "team@example.invalid", mismatch, update })]);
    const drawn = hints.filter(([, hint]) => hint !== "");
    assert.ok(drawn.length >= 100 && drawn.some(([, hint]) => judge.hintSentences(hint).length === 1) && drawn.some(([, hint]) => judge.hintSentences(hint).length > 1),
        "the Jarvis hints of one sentence and of several are read");
    for (const [where, hint] of drawn) assert.equal(judge.hintFits(hint), true, where + ": " + JSON.stringify(hint) + " ends as the copy rule says");
    const one = drawn.find(([, hint]) => judge.hintSentences(hint).length === 1)[1];
    const longer = drawn.find(([, hint]) => judge.hintSentences(hint).length > 1)[1];
    assert.deepEqual([judge.hintFits(one + "."), judge.hintFits(longer.slice(0, -1))], [false, false], "a hint that breaks the copy rule fails the check");
}

// A home text over its budget, each of the wire's budget cautions
// (JarvisProtocol SETUP_CAUTIONS), by the file the caution names, and a
// voice rules file the home names that Jarvis does not load. Neither holds
// a step: the summary reads Ready and the Home folder step Done, with a
// hint that names each text over its budget or a line for the rules file,
// beside other steps' causes too. The Instructions row the shipped service
// publishes shows the whole AGENTS.md, with a line while it is over its
// budget.
const OVER_BUDGET_FILES = {
    "guidance=persona-over-budget": ["persona.md", "3,072"],
    "guidance=agents-over-budget": null,
    "guidance=voice-rules-over-budget": ["Voice rules", "4,096"],
    "guidance=skills-over-budget": ["skill list", "8,192"],
    "guidance=memory-over-budget": ["MEMORY.md", "4,096"],
    "guidance=start-over-budget": ["start of a conversation", "32,768"]
};
const VOICE_RULES_CAUSES = ["guidance=voice-rules-twice", "guidance=voice-rules-name", "guidance=voice-rules-missing", "guidance=voice-rules-link"];
function verifyOverBudget(gate, serviceSource) {
    const cautions = Array.from(protocol.SETUP_CAUTIONS);
    assert.deepEqual(cautions.filter(cause => !VOICE_RULES_CAUSES.includes(cause)), Object.keys(OVER_BUDGET_FILES), "each budget caution the wire carries names its file here");
    assert.deepEqual(cautions.filter(cause => VOICE_RULES_CAUSES.includes(cause)), VOICE_RULES_CAUSES, "the wire carries each voice rules refusal");
    for (const cause of Object.keys(OVER_BUDGET_FILES)) {
        const got = plain(readiness(gate, { kind: "answered", causes: [cause] }));
        assert.deepEqual([got.setup, got.setupHome.tone, got.setupHome.text, got.setupVoice.tone, got.setupModel.tone],
            [{ tone: "ok", text: "Ready" }, "ok", "Done", "ok", "ok"], cause + ": over its budget reads Ready");
        assert.equal(judge.statusWrite(manifest, {}, "setupHome", got.setupHome).ok, true, cause + ": the judge accepts the Home folder step");
        const target = OVER_BUDGET_FILES[cause];
        if (target === null) {
            assert.equal(got.setupHome.lines, undefined, "AGENTS.md appears only on Instructions");
        } else {
            assert.equal(got.setupHome.lines?.length, 1, cause + ": the warning is visible");
            assert.ok(got.setupHome.lines[0].includes(target[0]), cause + ": the warning names the text");
            assert.ok(got.setupHome.lines[0].includes(target[1] + " bytes"), cause + ": the warning names the target");
        }
    }
    for (const cause of VOICE_RULES_CAUSES) {
        const got = plain(readiness(gate, { kind: "answered", causes: [cause] }));
        assert.deepEqual([got.setup, got.setupHome.tone, got.setupHome.text, got.setupHome.lines?.length, got.setupVoice.tone, got.setupModel.tone],
            [{ tone: "ok", text: "Ready" }, "ok", "Done", 1, "ok", "ok"], cause + ": voice rules not loaded reads Ready, with its line");
        assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupHome: got.setupHome }, "setupHome")),
            { ok: true, kind: "file", path: "/home/user/Fixture/skills/" }, cause + ": the step opens the skills folder");
        assert.equal(judge.statusWrite(manifest, {}, "setupHome", got.setupHome).ok, true, cause + ": the judge accepts the Home folder step");
    }
    const all = plain(readiness(gate, { kind: "answered", causes: ["setup=probe-timeout", ...cautions, "brain=unselected"] }));
    assert.deepEqual([all.setup.tone, all.setupHome.tone, all.setupHome.text, all.setupModel.tone], ["warning", "ok", "Done", "warning"],
        "texts over their budget beside a step to do: that step alone is open");
    assert.equal(all.setupHome.lines.length, 5 + VOICE_RULES_CAUSES.length, "the Home folder shows all its warnings together");
    const set = { kind: "set", bytes: 128, limit: 8192, voiceRules: "" };
    const empty = { kind: "empty", bytes: 128, limit: 8192, voiceRules: "" };
    for (const [label, shown, want] of [
        ["a file with instructions", set, ["ok", "Set", undefined, "done"]],
        ["a file over its budget", { ...set, bytes: 8209 }, ["ok", "Set", ["AGENTS.md is 8,209 bytes. Shorten it to 8,192 bytes or less."], "done"]],
        ["an empty file", empty, ["info", "Your instructions are empty", undefined, "todo"]],
        ["an empty file over its budget", { ...empty, bytes: 8209 }, ["info", "Your instructions are empty", ["AGENTS.md is 8,209 bytes. Shorten it to 8,192 bytes or less."], "todo"]],
        ["a missing file", { kind: "missing" }, ["info", "File is missing", undefined, "unavailable"]],
        ["no home", { kind: "none" }, ["info", "No home folder", undefined, "unavailable"]],
        ["a home Jarvis cannot read", { kind: "unreadable" }, ["info", "Cannot be read", undefined, "unavailable"]]]) {
        const values = {};
        const shell = { status: { isOk: judge.statusReplyOk, set: (key, value) => {
            assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": the Instructions row is accepted");
            values[key] = value;
            return "ok";
        } } };
        serviceCall(serviceSource, "publishInstructions", { shell, instructionsShown: shown, homePathRead: { kind: "ready", path: "/home/user/Fixture" },
            mainReach: { kind: "main" } }, gate);
        const row = plain(values.instructions);
        const step = judge.statusRows(manifest, values).find(entry => entry.key === "instructions");
        assert.deepEqual([row.tone, row.text, row.lines, setupState.stepReading(step, jarvisOn, [])], want, label);
        const offered = plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, values, "instructions"));
        assert.deepEqual(offered, shown.kind === "set" || shown.kind === "empty" ? { ok: true, kind: "tui", name: "edit-instructions" }
            : { ok: false, answer: "refused: action=instructions reason=not-offered" }, label + ": Edit opens the whole file while there is one");
        if (shown.kind === "set") {
            assert.equal(pageReference.file(pageReference.parse(row.hint).page), "/home/user/Fixture/AGENTS.md", label + ": the row names the home’s AGENTS.md");
            assert.match(row.hint, /^From .+ in your Home folder$/, label + ": the hint names the source of the instructions");
        }
        if (shown.kind === "empty") assert.equal(row.action, true, label + ": Edit opens the empty file");
        if (shown.kind === "none") assert.deepEqual(settingLinks(row.hint), ["home"], label + ": the row links the Home folder setting");
        if (shown.kind === "unreadable" || shown.kind === "missing") assert.deepEqual([pageReference.parse(row.hint).page, pageReference.parse(row.hint).tab], ["vgs.jarvis", "Settings/setupHome"],
            label + ": the row defers to the Home folder step");
    }
    const ruled = { ...set, voiceRules: "skills/voice/references/rules.md" };
    const voice = gate.instructionsRow(ruled, { kind: "ready", path: "/home/user/Fixture" }, null);
    assert.equal(pageReference.file(pageReference.parse(voice.info).page), "/home/user/Fixture/skills/voice/references/rules.md");
    // On a satellite the row offers no Edit: only Jarvis main changes the
    // home, and the row says so.
    for (const shown of [set, empty, ruled]) {
        const row = plain(gate.instructionsRow(shown, { kind: "ready", path: "/home/user/Fixture" }, "jarvis"));
        assert.equal(judge.statusWrite(manifest, {}, "instructions", row).ok, true, shown.kind + " on a satellite: the row is accepted");
        assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { instructions: row }, "instructions")),
            { ok: false, answer: "refused: action=instructions reason=not-offered" }, shown.kind + " on a satellite: no Edit");
        assert.equal(row.hint, COPY_SENTENCE("jarvis"), shown.kind + " on a satellite: the row says where the home changes");
        if (shown.voiceRules) assert.equal(row.info, "Jarvis also reads Voice rules.", "the satellite names Voice rules without a link");
    }

}

// The Home folder step beside the home's package drift reading (D126,
// backend/Drift.js): [the reading's kind, the step's reading in Settings, the
// screen or route its action opens, null for none, whether the step adds a
// line]. Only `behind` offers Update, which runs kendex's refresh in the
// Repair window; a missing kendex links the tools review, whose required
// step holds the install; every reading that is no answer stays visible
// beside Done and never reads as current.
// The Jarvis package row for each drift kind the wire carries: [its
// reading (SetupState.stepReading), the screen its action opens or null, its
// state]. The states are the Jarvis settings design's (decision 5): Up to
// date, Update available and Could not check, beside Checking while kendex
// compares and kendex's own local-change reading.
const PACKAGE_STEPS = {
    none: ["optional", null, "Checking"], checking: ["optional", null, "Checking"], pending: ["optional", null, "Checking"],
    current: ["done", null, "Up to date"], behind: ["optional", "repair-home", "Update available"],
    drift: ["optional", null, "Changed in this folder"], unknown: ["optional", null, "Could not check"],
    "kendex-missing": ["optional", null, "Could not check"], malformed: ["optional", null, "Could not check"],
    timeout: ["optional", null, "Could not check"], failed: ["optional", null, "Could not check"]
};
// The sentence each satellite row says (the design's decision 5, with the
// main's name), and kendex's fix for a source copy behind the home's record
// (KEN-5547), which writes no file.
const COPY_SENTENCE = host => "This is a copy from " + host + ". Change it there.";
const SOURCE_REFRESH = "kendex source refresh";
const DRIFT_HOME = { kind: "ready", path: "/home/user/Fixture" };
function verifyHomeDrift(gate, serviceSource) {
    const kinds = Array.from(protocol.HOME_DRIFT);
    for (const required of ["none", "current", "behind", "kendex-missing", "unknown", "pending"])
        assert.ok(kinds.includes(required), required + ": a drift kind the wire carries");
    assert.deepEqual(kinds.slice().sort(), Object.keys(PACKAGE_STEPS).sort(), "a row for each drift kind the wire carries");
    const required = { ...plain(readiness(gate, { kind: "answered", causes: [] })), jarvisMain: plain(gate.jarvisMain({ kind: "main" })) };
    const lacking = judge.requirementRows(judge.requirementOwner(manifest, { nvidia: { state: "present" } }), ["kendex"], {});
    for (const [kind, [reading, route, state]] of Object.entries(PACKAGE_STEPS)) {
        for (const copy of [null, "jarvis"]) {
            const label = kind + (copy === null ? "" : " on a satellite");
            const value = plain(gate.packageStep(kind, true, copy));
            assert.equal(judge.statusWrite(manifest, {}, "setupPackage", value).ok, true, label + ": the judge accepts the Jarvis package row");
            const status = judge.statusRows(manifest, { ...required, setupPackage: value });
            const step = status.find(entry => entry.key === "setupPackage");
            assert.equal(setupState.stepReading(step, jarvisOn, []), reading === "optional" ? "todo" : reading, label + ": the row's reading");
            assert.equal(value.text, state, label + ": the row's state");
            // The Home folder step stays Done. The package reading adds no
            // Needs attention entry.
            assert.deepEqual([status.find(entry => entry.key === "setupHome").value.text, needsUser(status)], ["Done", false],
                label + ": a package reading leaves Home folder Done and Setup needing nothing");
            // A caution draws its own chip on this row alone (decision B).
            if (value.tone === "warning")
                assert.deepEqual(plain(settings.stepView(step, () => "", jarvisOn, [])).text, state, label + ": the row's own badge");
            const request = plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupPackage: value }, "setupPackage"));
            assert.equal(request.ok ? request.name : null, copy === null ? route : null, label + ": the action the row offers");
            if (copy !== null) assert.equal(value.hint, COPY_SENTENCE("jarvis"), label + ": the copy changes on Jarvis main");
            if (state === "Could not check" && kind !== "kendex-missing")
                assert.ok([value.hint, ...(value.lines || [])].some(text => text.includes(SOURCE_REFRESH)), label + ": the row names kendex's fix");
            if (kind === "kendex-missing" && copy === null) {
                const link = pageReference.parse(value.hint);
                assert.deepEqual([link.page, link.tab], ["vgs.jarvis", "Settings/Attention"], kind + ": the row links the required tools");
                const tool = setupState.setupProblems(status, lacking, jarvisOn).find(item => item.key === "tool:kendex");
                assert.equal(tool?.buttons[0]?.kind, "install", kind + ": the missing tool's row offers the install");
            }
        }
    }
    // A home that is not set up shows no package row: the Home folder step
    // owns it.
    assert.deepEqual(plain(gate.packageStep("behind", false, null)), { hidden: true }, "no package row beside a Home folder step to do");
    assert.throws(() => gate.packageStep("fixture", true, null), { message: "jarvis-setup: home-drift=fixture unexpected" });
    // The service shows a reading only for the home the daemon judges now,
    // as its homes message names it: [label, the message, that home, the
    // kind].
    const behind = folder => ({ v: 1, type: "home-drift", gen: 0, revision: 1, home: folder, drift: { kind: "behind" } });
    for (const [label, message, current, want] of [
        ["the selected home", behind("~/Fixture"), "~/Fixture", "behind"],
        ["a late result for an old home", behind("~/Old"), "~/Fixture", "none"],
        ["a result while no home is judged ready", behind("~/Fixture"), "", "none"],
        ["no reading yet", null, "~/Fixture", "none"],
        ["a result for no home", behind(""), "", "none"]]) {
        assert.equal(gate.driftKind(message, current), want, label);
    }
    // The shipped service: a home-drift message is kept and publishes the
    // Jarvis package row, which shows it only for the selected folder, and
    // never changes the Home folder step.
    const receive = serviceSource.match(/^                if \(message\.type === "home-drift"\) \{\n[\s\S]*?^                \}$/m);
    const publishSetup = serviceSource.match(/^    function publishSetup\(answer\) \{\n[\s\S]*?^    \}/m);
    assert.ok(receive && publishSetup, "the service reads and publishes the drift reading");
    for (const [label, folder, want] of [["the selected home", "~/Fixture", true], ["a late result for an old home", "~/Old", false]]) {
        const values = {};
        const context = { ...SERVICE_IMPORTS, Gate: gate, localTier: TIER_IDLE, homeRepair: { result: { kind: "unavailable" } }, homePathRead: DRIFT_HOME, dictationState: null,
            homeMessage: { homes: [], current: "~/Fixture" },
            voiceProvider: "local", accountReader: { modelAccess: { kind: "checking" } }, sessionState: null, setupAnswer: { kind: "answered", causes: [] },
            voiceStep: null, sessionStart: { result: null }, localRuntime: { setupCause: "", republish: () => true }, mainReach: null,
            shell: { manifest, shortcut: { keys: null }, settings: { voiceProvider: "local", holdToTalk: true, voiceAccount: "", startAtBoot: false },
                requirements: { missing: [] }, status: { values, isOk: judge.statusReplyOk, set: (key, value) => {
                    assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": accepted " + key);
                    values[key] = value;
                    return "ok";
                } } } };
        context.publishShellSetup = () => vm.runInNewContext("(" + publishSetup[0] + ")", context)(context.setupAnswer);
        vm.runInNewContext("(function() { for (const message of [" + JSON.stringify(behind(folder)) + "]) {\n" + receive[0] + "\n} })", context)();
        assert.equal(context.driftShown.home, folder, label + ": the service keeps the last reading");
        assert.equal(values.setupPackage.action, want, label + ": the Jarvis package row");
        assert.deepEqual([values.setupHome.tone, values.setupHome.text, values.setupHome.action], ["ok", "Done", undefined], label + ": the Home folder step stays Done");
    }
    // The Settings tab's opening and a finished Repair or Update ask for a
    // reading, once the daemon is ready; the page's opening on another tab
    // judges the home again and asks for none, and nor does a Voice start.
    const opened = serviceSource.match(/^    onPageViewedChanged: (.*)$/m);
    const setupBinding = serviceSource.match(/^    readonly property bool settingsViewed: (.*)$/m);
    const setupOpened = serviceSource.match(/^    onSettingsViewedChanged: (.*)$/m);
    assert.ok(setupBinding && setupOpened, "the service follows the Settings tab");
    for (const [tab, want] of [["Settings", true], ["Details", false], ["", false]])
        assert.equal(vm.runInNewContext(setupBinding[1], { shell: { status: { viewed: tab !== "", viewedTab: tab } } }), want,
            JSON.stringify(tab) + ": the Settings tab shows");
    const recheck = serviceSource.match(/^        onRecheck: (.*)$/m);
    const ask = serviceSource.match(/^    function askDrift\(\) \{\n[\s\S]*?^    \}/m);
    const deliver = serviceSource.match(/^    function deliverDrift\(\) \{\n[\s\S]*?^    \}/m);
    const intent = serviceSource.match(/^    function intent\(name\) \{\n[\s\S]*?^    \}/m);
    assert.ok(opened && recheck && ask && deliver && intent, "the service's drift requests");
    const service = lifetime => {
        const sent = [];
        const root = { shell: { status: {} }, lifetime: { kind: lifetime }, cause: "", child: { running: true }, driftWanted: false,
            sessionState: {}, locked: false, dictationCause: "",
            sendIntent: name => sent.push(name), hello: () => sent.push("hello") };
        vm.runInNewContext("(function() { with(root) { root.askDrift = " + ask[0] + "; root.deliverDrift = " + deliver[0] + "; } })()", { root });
        return { root, sent };
    };
    for (const [label, handler, shown, want] of [
        ["the Jarvis page opens", opened[1], true, ["hello"]],
        ["the Jarvis page closes", opened[1], false, []],
        ["the Settings tab opens", setupOpened[1], true, ["home-drift"]],
        ["the Settings tab closes", setupOpened[1], false, []],
        ["a Repair or Update ends", recheck[1], true, ["hello", "home-drift"]]]) {
        const { root, sent } = service("ready");
        vm.runInNewContext("(function() { with(root) { " + handler + " } })()", { root: Object.assign(root, { pageViewed: shown, settingsViewed: shown }) });
        assert.deepEqual(sent, want, label);
    }
    const starting = service("starting");
    vm.runInNewContext("(function() { with(root) { " + setupOpened[1] + " } })()", { root: Object.assign(starting.root, { settingsViewed: true }) });
    assert.deepEqual(starting.sent, [], "a request before the daemon is ready waits");
    starting.root.lifetime = { kind: "ready" };
    starting.root.deliverDrift();
    starting.root.deliverDrift();
    assert.deepEqual(starting.sent, ["home-drift"], "the waiting request goes once the daemon is ready, once");
    for (const name of ["talk-down", "talk-up"]) {
        const { root, sent } = service("ready");
        const run = vm.runInNewContext("(function() { with(root) { return (" + intent[0] + "); } })()", { ...SERVICE_IMPORTS, root, Gate: gate });
        run(name);
        assert.deepEqual(sent, [name], name + ": a Voice start asks for no drift reading");
    }
}

// A folder that is no Jarvis home yet: Set up makes it one, its screen
// asking first whether Jarvis runs on another computer, or, while the
// package names a main computer, the step offers a copy of that computer's
// home. Neither links a Settings field: VGS keeps no copy of the role.
function verifyHomeSetup(gate) {
    for (const cause of ["home=missing", "home=not-set-up"])
        for (const [main, action, tui] of [[false, "setup", "setup-home"], [true, "clone", "clone-home"]]) {
            const label = cause + (main ? " beside a main" : "");
            const value = plain(gate.readiness({ kind: "answered", causes: [cause] }, DRIFT_HOME, undefined, main ? "jarvis" : null).setupHome);
            assert.equal(judge.statusWrite(manifest, {}, "setupHome", value).ok, true, label + ": the judge accepts the step");
            assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupHome: value }, "setupHome")), { ok: true, kind: "tui", name: tui },
                label + ": the step's action");
            assert.deepEqual(Array.from(manifest.tui[tui].args), [action === "setup" ? "new" : "clone"], label + ": the screen's mode");
            const links = [value.hint, value.info].filter(text => text !== undefined).map(text => pageReference.parse(text)).filter(link => link.page !== "");
            assert.deepEqual(links.map(link => link.tab), [], label + ": no Settings field holds the role");
        }
}

// Production path and editor-completion callbacks, with no filesystem or
// desktop access. The Home gate owns refusal; this code only opens its path.
function verifyHomeActions(gate, source) {
    const instructionsFile = source.match(/^    function instructionsFile\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(instructionsFile, "the service exposes the selected-home file");
    const invoked = fs.readFileSync(path.join(path.dirname(file), manifest.tui["edit-instructions"].script), "utf8").match(/ipc call vgs\.jarvis invoke ([a-z-]+) ''/);
    assert.ok(invoked && source.includes('shell.ipc.handle("' + invoked[1] + '", () => instructionsFile());'), "Edit asks the service's handler for the file");
    for (const home of [{ kind: "empty" }, { kind: "reading" }, { kind: "failed" },
        { kind: "ready", path: "/home/user/My folder (chosen)/é#%notes" }]) {
        const context = { homePathRead: home };
        vm.runInNewContext(instructionsFile[0], context);
        assert.equal(context.instructionsFile(), home.kind === "ready" ? home.path + "/AGENTS.md" : "refused: home=none",
            home.kind + ": the refused home does not need a ready-home message");
        for (const [cause, action, suffix] of [["home=text", "agents", "/AGENTS.md"],
            ["guidance=home-skills-too-large", "skills", "/skills/"]]) {
            const value = plain(gate.readiness({ kind: "answered", causes: [cause] }, home).setupHome);
            assert.equal(value.action, home.kind === "ready" ? action : undefined, cause + ": action follows path readiness");
            assert.equal(value.file, home.kind === "ready" ? home.path + suffix : undefined, cause + ": the selected path");
            assert.equal(judge.statusWrite(manifest, {}, "setupHome", value).ok, true, cause + ": accepted file action");
            if (home.kind === "ready")
                assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupHome: value }, "setupHome")),
                    { ok: true, kind: "file", path: home.path + suffix }, cause + ": the core opens the selected file");
            if (home.kind === "ready" && cause === "home=text")
                assert.equal(pageReference.file(pageReference.parse(value.hint).page), home.path + suffix,
                    "a refused home still links its selected file");
        }
    }
    const resolve = source.match(/^    function resolveHomePath\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(resolve, "the service starts a selected-home path read");
    for (const selectedHome of ["", "~/new"]) {
        const published = [];
        const context = { selectedHome, shell: {}, homePathRead: { kind: "ready", path: "/home/user/old" },
            homePathProbe: { running: true }, setupAnswer: { kind: "answered", causes: ["home=text"] } };
        context.publishSetup = answer => published.push(plain(gate.readiness(answer, context.homePathRead).setupHome));
        vm.runInNewContext("(" + resolve[0] + ")", context)();
        assert.equal(published.length, 1, "a changed home publishes before the old helper ends");
        assert.equal(published[0].action, undefined, "a changed home removes the old file action immediately");
        assert.equal(published[0].file, undefined, "a changed home never opens the previous file");
    }
    const finish = source.match(/^    function homePathFinished\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(finish, "the service completes its path read");
    for (const [selected, code, timedOut, expected] of [["~/old", 0, false, "stale"], ["~/new", 0, false, "ready"],
        ["~/new", 1, false, "failed"], ["~/new", 0, true, "failed"]]) {
        const calls = [];
        const context = { selectedHome: "~/new", homePathProbe: { selected, code, timedOut, output: "/home/user/new \n" },
            homePathDeadline: { stop: () => {} }, resolveHomePath: () => calls.push("resolve"),
            shell: {}, setupAnswer: {}, publishSetup: () => calls.push("publish"), homePathRead: { kind: "reading" } };
        vm.runInNewContext("(" + finish[0] + ")", context)();
        assert.equal(context.homePathRead.kind, expected === "stale" ? "reading" : expected, expected + ": path result");
        assert.deepEqual(calls, expected === "stale" ? ["resolve"] : ["publish"], expected + ": a stale result cannot publish");
        if (expected === "ready") assert.equal(context.homePathRead.path, "/home/user/new ", "a trailing filename space is preserved");
    }
    const repairSource = fs.readFileSync(path.join(path.dirname(file), "HomeRepair.qml"), "utf8");
    const repairFinished = repairSource.match(/^    function finished\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(repairFinished, "the repair reader completes its status read");
    for (const [name, change, expected] of [
        ["read", {}, "ready"], ["failed process", { code: 1 }, "failed"],
        ["timeout", { timedOut: true }, "failed"], ["invalid output", { output: "{" }, "failed"],
        ["wrong owner", { output: JSON.stringify({ kind: "other", folder: "/fixture", lastRepair: null }) }, "failed"],
        ["no repair route", { output: JSON.stringify({ kind: "setup", folder: "/fixture", lastRepair: null }) }, "ready"],
        ["the retired install route", { output: JSON.stringify({ kind: "install", folder: "/fixture", lastRepair: null }) }, "failed"],
        ["pending read", { pending: true }, "reading"], ["changed selection", { selected: "~/previous" }, "reading"]]) {
        const calls = [], warnings = [];
        const { pending = false, ...probe } = change;
        const context = { pending, selected: "~/current", result: { kind: "reading" },
            probe: { selected: "~/current", code: 0, timedOut: false, output: JSON.stringify({ kind: "home", folder: "/fixture", lastRepair: null }), ...probe },
            deadline: { stop: () => {} }, refresh: () => calls.push("refresh"), tuiState: null,
            console: { warn: text => warnings.push(text) } };
        vm.runInNewContext("(" + repairFinished[0] + ")", context)();
        assert.equal(context.result.kind, expected, name + ": repair status result");
        assert.deepEqual(calls, expected === "reading" ? ["refresh"] : [], name + ": stale status reads again");
    }
    for (const running of [true, false]) {
        const context = { pending: false, selected: "~/current", result: { kind: "reading" },
            probe: { selected: "~/current", code: 0, timedOut: false,
                output: JSON.stringify({ kind: "home", folder: "/fixture", lastRepair: { kind: "running" } }) },
            deadline: { stop: () => {} }, refresh: () => {}, tuiState: { running, endedAt: "fixture-end" },
            console: { warn: () => {} } };
        vm.runInNewContext("(" + repairFinished[0] + ")", context)();
        assert.equal(context.result.repair.lastRepair.kind, running ? "running" : "failed", "an interrupted repair is no completed repair");
    }
    const repairEnd = repairSource.match(/^    onEndedAtChanged: (.*)$/m);
    assert.ok(repairEnd, "the repair reader handles terminal completion");
    for (const endedAt of [null, "2026-10-18T00:00:00Z"]) {
        const calls = [];
        vm.runInNewContext(repairEnd[1], { endedAt,
            refresh: () => calls.push("current-path"), recheck: () => calls.push("home-check") });
        assert.deepEqual(calls, endedAt === null ? [] : ["current-path", "home-check"], "repair end checks the current selected Home");
    }
    // A partial package kendex installed takes Repair; one kendex never
    // installed takes Set up (fleet-setup.js repair-status). A failed Repair
    // stays named on the step it left to do, never on a Done one.
    const PACKAGE_ROUTES = { home: ["repair", "repair-home"], setup: ["setup", "setup-home"] };
    for (const kind of Object.keys(PACKAGE_ROUTES)) {
        for (const lastRepair of [null, { kind: "complete" }, { kind: "failed", cause: "refresh-failed", code: 1 }, { kind: "failed", cause: "not-set-up" }]) {
            const home = { kind: "ready", path: "/home/user/Fixture", repair: { kind, folder: "/home/user/Fixture", lastRepair } };
            for (const causes of [["home=package"], []]) {
                const normal = plain(gate.readiness({ kind: "answered", causes }, home, home).setupHome);
                const value = plain(gate.homeRepairResult(normal, home));
                assert.equal(value.action, causes.length ? PACKAGE_ROUTES[kind][0] : undefined, kind + ": only a damaged Home offers its route");
                assert.equal(value.tone, causes.length ? "warning" : "ok", kind + ": the normal Home check owns readiness");
                assert.equal(value.hint !== normal.hint, kind === "home" && lastRepair?.kind === "failed" && causes.length > 0,
                    kind + ": only a failed Repair of a kendex package names its cause, on the step it left to do");
                assert.equal(judge.statusWrite(manifest, {}, "setupHome", value).ok, true, kind + ": the repaired row is accepted");
                if (causes.length) assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupHome: value }, "setupHome")),
                    { ok: true, kind: "tui", name: PACKAGE_ROUTES[kind][1] }, kind + ": the step opens its declared floating TUI");
            }
        }
    }
    // A failed Update stays named on the Jarvis package row beside every
    // drift reading but a current one: a reading that still offers Update,
    // a non-answer or none yet leaves the cause named (jarvis.md, the
    // repair and drift rules), while the Done Home folder step stays clear.
    // [the reading's kind, whether the failed run stays named].
    {
        const home = { kind: "ready", path: "/home/user/Fixture", repair: { kind: "home", folder: "/home/user/Fixture", lastRepair: { kind: "failed", cause: "refresh-failed", code: 1 } } };
        const done = plain(gate.readiness({ kind: "answered", causes: [] }, home, home).setupHome);
        assert.deepEqual(plain(gate.homeRepairResult(done, home)), done, "a failed Update leaves a Done Home folder step as it is");
        for (const [kind, named] of [["behind", true], ["current", false], ["failed", true], ["none", true], ["timeout", true], ["unknown", true]]) {
            const row = plain(gate.packageStep(kind, true, null));
            assert.equal(plain(gate.homeRepairResult(row, home)).hint !== row.hint, named,
                kind + ": only a failed Repair of a kendex package names its cause, until a current reading");
        }
        assert.deepEqual(plain(gate.homeRepairResult({ hidden: true }, home)), { hidden: true }, "a hidden package row stays hidden");
    }
    const end = source.match(/^    onHomeEditEndedAtChanged: (.*)$/m);
    assert.ok(end, "the service handles edit completion");
    const calls = [];
    const context = { homeEditEndedAt: null, hello: () => calls.push("hello") };
    vm.runInNewContext(end[1], context);
    assert.deepEqual(calls, [], "no edit has ended");
    context.homeEditEndedAt = "2026-10-18T00:00:00Z";
    vm.runInNewContext(end[1], context);
    assert.deepEqual(calls, ["hello"], "edit completion requests a fresh home judgement without Talk");
    const publishSetup = source.match(/^    function publishSetup\(answer\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publishSetup, "the service publishes the Voice step");
    const missingCases = [[[], "status"], [["gum"], "install"], [["uv"], "status"], [["curl"], "status"],
        [["unshare"], "install"], [["python3"], "install"], [["uv", "curl"], "status"], [["uv", "gum"], "install"]];
    const setupTui = manifest.status.setupVoice.actions.setup.tui;
    for (const command of manifest.tui[setupTui].requires)
        assert.ok(missingCases.some(([missing]) => missing.includes(command)), command + ": the selected Voice action dependency is covered");
    for (const [missing, expected] of missingCases) {
        const label = missing.join("+") || "all present";
        const values = {};
        const shell = { manifest, shortcut: { keys: null }, settings: { voiceProvider: "local", holdToTalk: true, voiceAccount: "", startAtBoot: false }, requirements: { missing },
            status: { values, isOk: judge.statusReplyOk, set: (key, value) => {
                assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": accepted " + key);
                values[key] = value;
                return "ok";
            } } };
        vm.runInNewContext("(" + publishSetup[0] + ")", { ...SERVICE_IMPORTS, Gate: gate, shell, homeRepair: { result: { kind: "unavailable" } }, homePathRead: { kind: "empty" }, dictationState: null,
            voiceProvider: shell.settings.voiceProvider, accountReader: { modelAccess: { kind: "checking" } }, localRuntime: { setupCause: "", republish: () => true }, localTier: TIER_IDLE,
            voiceStep: null, sessionState: null, sessionStart: { result: null }, mainReach: null, setupAnswer: { kind: "checking" } })(
            { kind: "answered", causes: ["speech=local-not-ready"] });
        const requirements = judge.requirementRows(judge.requirementOwner(manifest, { nvidia: { state: "present" } }), missing, {});
        const row = stepRows(judge.statusRows(manifest, values), requirements)
            .find(item => item.key === "setupVoice");
        assert.equal(row.button?.kind, expected, label + ": the Voice step keeps a usable route");
        if (expected === "status") {
            assert.equal(row.button.name, setupTui, label + ": the declared setup action stays offered");
            const action = judge.statusActionRequest(manifest, "vgs.jarvis", true, values, "setupVoice");
            assert.deepEqual(plain(action), { ok: true, kind: "tui", name: setupTui }, label + ": the setup press opens the declared terminal");
            const request = judge.tuiRunFor(manifest, true, "/snapshot", { launcher: "present", busy: [], run: "fixture" }, action.name, missing);
            assert.equal(request.ok, true, label + ": the setup request is accepted");
            if (missing.length > 0) assert.deepEqual(plain(request), { ok: true, kind: "install", commands: missing },
                label + ": the notice names the missing optional commands");
            else assert.equal(request.key, "vgs.jarvis/setup-local", label + ": the launcher starts the selected setup terminal");
        }
    }
    for (const answer of [{ kind: "stopped" }, { kind: "problem", cause: "jarvis: hello=timeout" }]) {
        const values = readiness(gate, answer);
        for (const key of ["setupModel", "setupVoice"])
            assert.equal(pageReference.parse(values[key].hint).page, "vgs.jarvis", key + ": a stopped check links Settings");
    }
}

// The local voice setup (plan step 14 of VGS-1953): the Voice step of a
// failed setup of the tier the user wants, each recorded cause with the log
// it names and the setup action, also while the tier before it still serves;
// a run that failed keeps the chosen tier, a cancelled or finished one
// writes the ready tier back; a setup the daemon closed its sidecar for
// reads as setting up; and the download opens only on a choice made on the
// Jarvis page (LocalTier.chosen), never on a change of the setting.
const localTierFile = path.join(path.dirname(file), "LocalTier.qml");
const LOCAL_CAUSES = ["busy", "download", "disk", "probe", "unavailable", "refused", "cancelled", "other"];
function verifyLocalSetup(gate) {
    const log = "/home/user/.local/state/vgshell/jarvis/setup-local.log";
    const record = cause => ({ tone: "warning", text: "Medium is not set up", action: true,
        failure: { cause, tier: "medium", log, text: "Medium is not set up" } });
    // [label, reading, wanted, ready, failure kept]
    for (const [label, reading, wanted, ready, kept] of [
        ["the wanted tier failed, none ready", record("busy"), "medium", null, true],
        ["the wanted tier failed, the tier before it ready", { ...record("busy"), tone: "ok", text: "Ready: small", action: false }, "medium", "small", true],
        ["the user went back to the ready tier", record("busy"), "small", "small", false],
        ["a later run set up the wanted tier", record("busy"), "medium", "medium", false],
        ["no record", { tone: "warning", text: "Not set up", action: true }, "medium", null, false],
        ["no reading", null, "medium", null, false],
        ["a reader without one", undefined, "medium", null, false]
    ]) {
        const failure = gate.localFailure(reading, wanted, ready);
        assert.equal(failure !== null, kept, "local failure: " + label);
        if (kept) assert.deepEqual(plain(failure), { cause: "busy", log, text: "Medium is not set up" }, "local failure fields: " + label);
    }
    const facts = (provider, failure) => ({ provider, voice: cloudVoice(provider), causes: [], talk: "Hold Super+J while you speak", keys: 0, size: "1.2 GB", failure });
    const hints = new Set();
    for (const cause of LOCAL_CAUSES) {
        const failure = gate.localFailure(record(cause), "medium", "small");
        for (const [label, value] of [["beside the ready tier before it", { tone: "ok", text: "Done" }],
            ["with no tier ready", { tone: "warning", text: "Not set up", action: "setup" }]]) {
            const step = gate.voiceStep(value, facts("local", failure));
            assert.deepEqual([step.tone, step.text, step.action], ["warning", "Medium is not set up", "setup"], "Setup row of a " + cause + " failure " + label);
            const links = pageReference.references(step.hint).links;
            assert.deepEqual(plain(links.map(link => pageReference.file(link.page))), [log], "the " + cause + " hint links the setup log " + label);
            hints.add(step.hint);
        }
    }
    assert.equal(hints.size, LOCAL_CAUSES.length, "each recorded cause has its own words");
    const unknown = gate.voiceStep({ tone: "ok", text: "Done" }, facts("local", gate.localFailure(record("planted"), "medium", null))).hint;
    assert.equal(unknown, gate.voiceStep({ tone: "ok", text: "Done" }, facts("local", gate.localFailure(record("other"), "medium", null))).hint,
        "an unknown cause reads as other");
    const failure = gate.localFailure(record("busy"), "medium", "small");
    assert.equal(gate.voiceStep({ tone: "ok", text: "Done" }, facts("realtime", failure)).text, "OpenAI Realtime",
        "a voice that hears elsewhere keeps its done step");
    assert.deepEqual(plain(gate.voiceStep({ tone: "warning", text: "Needs uv", action: "install" }, facts("local", failure))),
        { tone: "warning", text: "Needs uv", action: "install" }, "a step another action mends keeps it");
    assert.equal(gate.voiceStep({ tone: "info", text: "Setting up", action: false }, facts("local", failure)).text, "Setting up",
        "a setup that runs keeps its state");
    // [label, wanted, pick, ready, code, setting after]
    for (const [label, wanted, pick, ready, code, after] of [
        ["a failed run keeps Medium", "medium", "small", "small", 1, null],
        ["a busy release keeps Medium", "medium", "small", "small", 75, null],
        ["a missing tool keeps Medium", "medium", "small", "small", 77, null],
        ["a cancelled run writes the ready tier back", "medium", "small", "small", 130, "auto"],
        ["a finished run that left another tier writes it back", "medium", "small", "large", 0, "large"],
        ["a run the TUI refused writes the ready tier back", "medium", "large", "small", null, "small"],
        ["a failed run that left the wanted tier keeps it", "medium", "small", "medium", 1, null]
    ]) assert.equal(gate.tierAfterRun(wanted, pick, ready, code), after, "the setting after a run: " + label);
    const settingUp = gate.readiness({ kind: "answered", causes: ["speech=local-setting-up"] }, { kind: "none" }, { kind: "unavailable" }).setupVoice;
    assert.deepEqual([settingUp.tone, settingUp.text, settingUp.action], ["info", "Setting up", false], "the setup's cause reads as setting up");
    // [label, before, after, ready, opens]
    for (const [label, before, after, ready, opens] of [
        ["Local in place of a cloud voice", "realtime", "local", null, true],
        ["ElevenLabs in place of a cloud voice", "gemini", "elevenlabs", null, true],
        ["Local beside a ready tier", "realtime", "local", "small", false],
        ["a cloud voice", "local", "realtime", null, false],
        ["one local voice in place of another", "local", "elevenlabs", null, false]
    ]) assert.equal(gate.localVoiceChosen(before, after, { pick: "small", ready, choices: [] }), opens, "the download opens: " + label);
    assert.equal(gate.localVoiceChosen("realtime", "local", null), false, "the download waits for a choices read");
    // One choice opens one window. [label, before, after, ready, keys, window]
    const elevenKey = { value: "elevenlabs-1", label: "ElevenLabs, key 1", provider: "elevenlabs" };
    for (const [label, before, after, ready, keys, window] of [
        ["ElevenLabs with no tier ready and no key", "gemini", "elevenlabs", null, [], "key-editor"],
        ["ElevenLabs with no tier ready beside its key", "gemini", "elevenlabs", null, [elevenKey], "setup-local"],
        ["ElevenLabs with no tier ready before the keys are read", "gemini", "elevenlabs", null, undefined, "setup-local"],
        ["ElevenLabs beside a ready tier with no key", "gemini", "elevenlabs", "small", [], "key-editor"],
        ["Local with no tier ready", "realtime", "local", null, [], "setup-local"],
        ["Local beside a ready tier", "realtime", "local", "small", [], null],
        ["a cloud voice with no key", "local", "gemini", null, [elevenKey], "key-editor"],
        ["a cloud voice before the keys are read", "local", "gemini", null, undefined, null]
    ]) assert.equal(gate.providerWindow(before, after, { pick: "small", ready, choices: [] }, keys, cloudVoice(after)), window, "the one window: " + label);
    verifyLocalTierRuns(gate);
}

// The Service's in-place update of the ready local voice: one attempt for
// each package lists' key setup-local status asks for, its cause from the
// run's keyed line or the record status reads, and a Local voice row that
// agrees with the Voice step whatever runs.
function verifyLocalUpdate(gate) {
    const log = "/home/user/.local/state/vgshell/jarvis/setup-local.log";
    const asks = key => ({ tone: "info", text: "Needs an update", action: false, update: key });
    const ready = { tone: "ok", text: "Ready: small", action: false };
    const recorded = { tone: "warning", text: "Local voice update failed", action: true,
        updateFailure: { cause: "download", tier: "small", log, text: "Local voice update failed" } };
    const idle = plain(gate.UPDATE_IDLE);
    // [label, state, reading, setup window runs, next state]
    for (const [label, state, reading, setup, next] of [
        ["an idle read that asks", idle, asks("k1"), false, { kind: "waiting", key: "k1" }],
        ["an idle read that asks while a setup window runs", idle, asks("k1"), true, idle],
        ["an idle ready read", idle, ready, false, idle],
        ["no reading", idle, null, false, idle],
        ["a checked run whose lists still ask", { kind: "checking", key: "k1", cause: "busy" }, asks("k1"), false, { kind: "done", key: "k1", cause: "busy" }],
        ["a checked run that finished", { kind: "checking", key: "k1" }, ready, false, idle],
        ["a checked run that recorded its failure", { kind: "checking", key: "k1" }, recorded, false, idle],
        ["a done attempt read again", { kind: "done", key: "k1" }, asks("k1"), false, { kind: "done", key: "k1" }],
        ["a done attempt whose lists changed again", { kind: "done", key: "k1" }, asks("k2"), false, { kind: "waiting", key: "k2" }],
        ["a timed-out attempt read again", { kind: "timed-out", key: "k1" }, asks("k1"), false, { kind: "timed-out", key: "k1" }],
        ["a timed-out attempt a setup replaced", { kind: "timed-out", key: "k1" }, { tone: "warning", text: "Large is not set up", action: true }, false, idle],
        ["a timed-out attempt whose lists changed again", { kind: "timed-out", key: "k1" }, asks("k2"), false, { kind: "waiting", key: "k2" }],
        ["a waiting attempt", { kind: "waiting", key: "k1" }, asks("k1"), false, { kind: "waiting", key: "k1" }],
        ["a running attempt", { kind: "running", key: "k1" }, asks("k1"), false, { kind: "running", key: "k1" }]
    ]) assert.deepEqual(plain(gate.localUpdateAfterRead(state, reading, setup)), next, "update state: " + label);
    // [label, stderr line, { cause, log } or null]
    for (const [label, line, want] of [
        ["busy with its log", "jarvis-setup: update-failed=busy log=" + log, { cause: "busy", log }],
        ["disk with no log", "jarvis-setup: update-failed=disk", { cause: "disk" }],
        ["a run past its time limit", "jarvis-setup: update-failed=timeout log=" + log, { cause: "timeout", log }],
        ["a cause the step does not word", "jarvis-setup: update-failed=planted log=" + log, { cause: "other", log }],
        ["the refusal line after it", "jarvis-setup: failed=setup=busy holder=1 program=jarvisd", null],
        ["an empty line", "", null]
    ]) assert.deepEqual(plain(gate.localUpdateLine(line)), want, "update line: " + label);
    const update = (cause, extra) => ({ cause, text: gate.UPDATE_FAILED, update: true, ...extra });
    // [label, reading, state, failure]
    for (const [label, reading, state, want] of [
        ["the record status reads", recorded, idle, update("download", { log })],
        ["a ready reading", ready, { kind: "done", key: "k1", cause: "busy" }, null],
        ["a timed-out attempt", asks("k1"), { kind: "timed-out", key: "k1" }, update("busy")],
        ["a timed-out attempt for other lists", asks("k2"), { kind: "timed-out", key: "k1" }, null],
        ["a run that named a full disk", asks("k1"), { kind: "done", key: "k1", cause: "disk", log }, update("disk", { log })],
        ["a run that named no cause", asks("k1"), { kind: "done", key: "k1" }, update("other")],
        ["a done attempt whose reading asks for none", { tone: "warning", text: "Not set up", action: true }, { kind: "done", key: "k1" }, null],
        ["an attempt still waiting", asks("k1"), { kind: "waiting", key: "k1" }, null],
        ["an idle read that asks", asks("k1"), idle, null]
    ]) assert.deepEqual(plain(gate.localUpdateFailure(reading, state)), want, "update failure: " + label);
    // The Local voice row says what the Voice step says of the update.
    const facts = (failure, updating) => ({ provider: "local", voice: null, causes: [], talk: "Hold Super+J while you speak", keys: 0, size: "", failure, updating });
    const answer = asks("k1");
    const value = { tone: "info", text: "Loading", action: false };
    for (const [label, voice] of [
        ["an update that runs", gate.voiceStep(value, facts(null, true))],
        ["an update that timed out", gate.voiceStep(value, facts(gate.localUpdateFailure(answer, { kind: "timed-out", key: "k1" }), false))],
        ["an update that named its cause", gate.voiceStep(value, facts(gate.localUpdateFailure(answer, { kind: "done", key: "k1", cause: "busy", log }), false))]]) {
        const row = plain(gate.localVoiceStep(answer, "local", voice));
        assert.equal(row.text, voice.text, "the Local voice row agrees with the Voice step: " + label);
        assert.equal(judge.statusWrite(manifest, {}, "localRuntime", row).ok, true, label + ": the manifest judge accepts the row");
    }
    const failed = gate.voiceStep(value, facts(gate.localUpdateFailure(answer, { kind: "timed-out", key: "k1" }), false));
    // An update stopped at its time limit says so, apart from a cause the step does not know.
    const worded = cause => gate.voiceStep(value, facts(update(cause, { log }), false)).hint;
    assert.notEqual(worded("timeout"), worded("planted"), "a timed-out update names its cause");
    assert.deepEqual([failed.tone, failed.action], ["warning", "setup"], "a failed update offers Set up local voice");
    const quiet = plain(gate.localVoiceStep(answer, "local", gate.voiceStep(value, facts(null, false))));
    assert.notEqual(quiet.text, gate.UPDATING_VOICE.text, "the Local voice row claims no update while none runs");
    // The Voice step while an update runs is one the manifest judge accepts.
    for (const provider of ["local", "elevenlabs"]) {
        const updating = plain(gate.voiceStep(value, { ...facts(null, true), provider }));
        assert.equal(updating.text, gate.UPDATING_VOICE.text, provider + ": the Voice step says the update runs");
        assert.equal(judge.statusWrite(manifest, {}, "setupVoice", updating).ok, true, provider + ": the manifest judge accepts the updating Voice step");
    }
    // A recorded update failure reaches the row through every branch the
    // status judge must accept: each voice provider beside a Voice step
    // still checking, done, or offering the setup the failure asks for.
    const steps = [["checking", readiness(gate, { kind: "checking" }).setupVoice], ["done", gate.voiceCheck(gate.DONE, null)],
        ["failed update", gate.voiceStep(value, facts(gate.localUpdateFailure(recorded, idle), false))]];
    for (const option of manifest.schema.voiceProvider.options)
        for (const [label, voice] of steps) {
            const row = plain(gate.localVoiceStep(recorded, option.value, voice));
            assert.equal(judge.statusWrite(manifest, {}, "localRuntime", row).ok, true,
                "a recorded update failure under " + option.value + " beside a " + label + " Voice step: the manifest judge accepts the row");
        }
}

// LocalTier's own functions under node, with a stand-in shell: a read that
// answers after any change of the setting opens no run, a choice on the
// page does, also one made before its read answered, and a choice of a
// voice that hears locally opens the setting's download.
function verifyLocalTierRuns(gate) {
    const source = fs.readFileSync(localTierFile, "utf8");
    const functions = ["chosen", "setUp", "decide", "follow", "answered"].map(name => {
        const found = source.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}$", "m"));
        assert.notEqual(found, null, "LocalTier function " + name);
        return found[0];
    }).join("\n");
    const world = (wanted, ready) => {
        const scope = { Gate: gate, reading: null, chosenTier: null, afterRun: false, pending: false, wanted, endedWanted: null,
            runCode: null, code: 0, output: JSON.stringify({ pick: "small", ready, choices: [] }), runs: [], writes: [],
            console: { warn: () => {} }, Qt: { callLater: () => {} } };
        scope.shell = { tui: { run: (name, args) => { scope.runs.push([name, ...args]); return "ok"; } },
            status: { set: () => "ok", isOk: () => true }, configure: { set: (key, value) => { scope.writes.push([key, value]); return "ok"; } } };
        vm.runInNewContext(functions, scope);
        return scope;
    };
    // [label, steps, wanted, ready, runs]
    for (const [label, steps, wanted, ready, runs] of [
        ["a changed setting read after its change", w => w.answered(), "medium", "small", []],
        ["Medium chosen on the page", w => { w.answered(); w.chosen("medium"); }, "medium", "small", [["setup-local", "medium"]]],
        ["Medium chosen before the read answered", w => { w.chosen("medium"); w.answered(); }, "medium", "small", [["setup-local", "medium"]]],
        ["the ready tier chosen", w => { w.answered(); w.chosen("small"); }, "small", "small", []],
        ["a voice that hears locally asks for the download", w => { w.answered(); w.setUp(); }, "auto", null, [["setup-local"]]]
    ]) {
        const w = world(wanted, ready);
        steps(w);
        assert.deepEqual(plain(w.runs), runs, "LocalTier runs: " + label);
    }
    verifyVoiceChoices(gate, fs.readFileSync(serviceFile, "utf8"));
}

// The service hands each page choice of the Local voice model to
// LocalTier, and a page choice of a Voice provider starts the one step
// SetupGate.providerWindow names: the key editor, with the choice it
// replaced to put back on Cancel, or LocalTier's download. Only the choice
// hook starts either (ruling 7), and no choice opens a terminal.
function verifyVoiceChoices(gate, serviceSource) {
    const registration = serviceSource.match(/^            for \(const key of \["localTier", "voiceProvider"\]\) \{\n[\s\S]*?^            \}$/m);
    const chooser = serviceSource.match(/^    function voiceChosen\(key, value, previous\) \{\n[\s\S]*?^    \}$/m);
    assert.ok(registration !== null && chooser !== null, "the service's choice registration and handler");
    assert.equal(serviceSource.split("keyEditor.providerNeedsKey(").length - 1, 1, "one place opens the key editor for a provider");
    assert.ok(chooser[0].includes("keyEditor.providerNeedsKey(previous)"), "the choice handler opens the key editor");
    const gemini = { value: "gemini-1", label: "Gemini, key 1", provider: "gemini" };
    // [label, keys read, tier ready, choices, LocalTier calls, windows]
    for (const [label, keys, ready, choices, tiers, windows] of [
        ["Local and a model", [], null, [["localTier", "medium", "auto"], ["voiceProvider", "local", "realtime"]],
            [["chosen", "medium"], ["setUp"]], []],
        ["Local beside a ready tier", [], "small", [["voiceProvider", "local", "realtime"]], [], []],
        ["a cloud voice with no key", [], null, [["voiceProvider", "gemini", "local"]], [], [["local"]]],
        ["a cloud voice whose key is stored", [gemini], null, [["voiceProvider", "gemini", "local"]], [], []],
        ["another cloud voice than the key's", [gemini], null, [["voiceProvider", "realtime", "gemini"]], [], [["gemini"]]],
        ["keys not read yet", undefined, null, [["voiceProvider", "gemini", "local"]], [], []],
        ["ElevenLabs with no tier ready and no key opens the key editor alone", [gemini], null, [["voiceProvider", "elevenlabs", "gemini"]], [], [["gemini"]]]
    ]) {
        const handlers = {}, chosen = [], runs = [];
        const scope = { ...SERVICE_IMPORTS, Gate: gate, accountReader: { voiceKeys: keys }, console: { warn: () => {} },
            keyEditor: { providerNeedsKey: previous => runs.push([previous]) },
            localTier: { reading: { pick: "small", ready, choices: [] }, chosen: value => chosen.push(["chosen", value]), setUp: () => chosen.push(["setUp"]) },
            shell: { tui: { run: (name, args) => { runs.push([name, ...args]); return "ok"; } },
                status: { handleChoice: (key, handler) => { handlers[key] = handler; return "ok"; } } } };
        vm.runInNewContext(chooser[0].replace("function voiceChosen", "this.voiceChosen = function"), scope);
        vm.runInNewContext(registration[0], scope);
        for (const [key, value, previous] of choices) handlers[key](value, previous);
        assert.deepEqual(plain(chosen), tiers, label + ": LocalTier's runs");
        assert.deepEqual(plain(runs), windows, label + ": the key editor, with the provider Cancel puts back");
    }
}

function verifyNoHome(gate) {
    const home = { kind: "empty" };
    const ready = gate.readiness({ kind: "answered", causes: [] }, home);
    const values = {
        setupHome: plain(ready.setupHome),
        instructions: plain(gate.instructionsRow({ kind: "none" }, home)),
        sessionStart: plain(gate.sessionStart(false, { kind: "blocked", block: "no-home" }, "main"))
    };
    for (const [key, value] of Object.entries(values))
        assert.equal(judge.statusWrite(manifest, {}, key, value).ok, true, key + ": the judge accepts the row with no Home folder");
    const rows = judge.statusRows(manifest, values).filter(row => Object.hasOwn(values, row.key));
    const keys = ["setupHome", "instructions", "sessionStart"];
    const reading = key => setupState.stepReading(rows.find(row => row.key === key), jarvisOn, []);
    assert.deepEqual(keys.map(reading), ["unavailable", "unavailable", "unavailable"], "no Home folder: the three rows agree");
    assert.deepEqual(keys.map(key => values[key].action), [undefined, undefined, undefined], "no Home folder: none of these rows offers an action");
    assert.deepEqual([values.setupHome.text, values.instructions.text], ["No folder chosen", "No home folder"]);
    assert.deepEqual([oneSentence(values.setupHome.hint), settingLinks(values.setupHome.hint)], [true, ["home"]]);
    assert.deepEqual([ready.setup.tone, ready.setupVoice.tone, needsUser(rows)], ["ok", "ok", false],
        "no Home folder: Voice is ready and Setup does not need attention");
}

function verify(gate) {
    verifyLocalModel(gate);
    verifyLocalModelCompletion(gate);
    verifyLocalSetup(gate);
    verifyHomeActions(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyOverBudget(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyBrowserRow();
    verifyRepliesRows(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyHomeDrift(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyHomeSetup(gate);
    verifyNoHome(gate);
    verifyLimitPresentation(gate);
    verifySession(gate);
    verifyOneSessionJudgement(gate);
    for (const check of [{ kind: "ready" }, { kind: "done", result: "ready" }]) {
        const value = gate.voiceCheck(readiness(gate, { kind: "answered", causes: ["speech=local-ready-timeout"] }).setupVoice, check);
        const expected = plain(readiness(gate, { kind: "answered", causes: ["speech=local-ready-timeout"] }).setupVoice);
        assert.deepEqual(plain(value), { ...expected, action: "setup" }, "voice setup cause survives microphone check");
        assert.deepEqual(keyedCauses(value, ["text", "hint", "lines"]), [], "voice setup cause survives microphone check without diagnostics");
    }
    for (const [check, tone, action] of [[{ kind: "ready" }, "info", "check"],
        [{ kind: "waiting" }, "info", undefined], [{ kind: "recording" }, "info", undefined],
        [{ kind: "finishing" }, "info", undefined], [{ kind: "failed", reason: "check-timeout" }, "danger", "check"],
        [{ kind: "failed", reason: "speech=local-ready-timeout" }, "danger", "check"], [{ kind: "done", result: "ready" }, "ok", "check"],
        [{ kind: "done", result: "silent" }, "warning", "check"], [{ kind: "done", result: "not-heard" }, "warning", "check"]]) {
        const value = gate.voiceCheck(gate.DONE, check, gate.talkHint(true, "Super+J"));
        assert.deepEqual([value.tone, value.action], [tone, action]);
        assert.equal(judge.statusWrite(manifest, {}, "setupVoice", value).ok, true, JSON.stringify(check));
    }
    verifyOneReadiness(gate);
    verifyScreensOnce(gate);
    verifyReadiness(gate);
    verifyChipTitles(gate);
    verifyStartRefusal(gate);
    verifyTiers(gate);
    verifyModelConsumers(gate, fs.readFileSync(serviceFile, "utf8"), fs.readFileSync(accountsFile, "utf8"));
    verifyPlacement(gate, manifest);
    // Its control: a Local voice entry that declares its own setup again.
    assert.throws(() => verifyPlacement(gate, localSetupManifest()), assert.AssertionError, "a Local voice setup action turns the check red");
    console.log("test-jarvis-setup-gate: control=local-voice-setup-action rejected=true");
    verifyVoice(gate, fs.readFileSync(serviceFile, "utf8"), fs.readFileSync(accountsFile, "utf8"));
    verifyModelChoice(require(providersFile));
    verifyUnlisted(gate, require(providersFile), fs.readFileSync(serviceFile, "utf8"));
    verifyListRead(require(providersFile), fs.readFileSync(accountsFile, "utf8"));
    verifyDictation(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyElevenLabsRow(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyVoiceRoute(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyEchoCancellation(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyInterruptionNotice(gate, fs.readFileSync(serviceFile, "utf8"));
    for (const [label, value, requires, missing, names] of SETUP) {
        const got = gate.setupValue(value, requires, missing);
        if (names === null) {
            if (value === ABSENT && requires.length > 0) {
                assert.deepEqual(plain(got), { ...value, tone: "info" }, label + ": the optional action is available");
                const row = judge.statusRows(manifest, { browser: plain(got) }).find(entry => entry.key === "browser");
                const shown = settings.stepView(row, String, jarvisOn, []);
                assert.deepEqual([shown.text, shown.tone, shown.hint], ["", "", row.hint], label + ": only the hint and action read");
                assert.equal(settings.lineButtons(row, jarvisOn, []).action.label, row.action.label);
            } else assert.equal(got, value, label + ": the probe value is published as it is");
            continue;
        }
        assert.equal(got.tone, "warning", label);
        assert.equal(got.action, false, label + ": the setup step is withheld");
        for (const command of requires)
            assert.equal(got.text.includes(command), names.includes(command), label + ": the text names " + command + " only while it is missing");
        const at = names.map(command => got.text.indexOf(command));
        assert.deepEqual(at, [...at].sort((x, y) => x - y), label + ": the missing commands in declaration order");
    }
    for (const [label, missing, outdated, want] of FLOORED)
        assert.deepEqual(plain(gate.flooredValue("agent-browser", missing, outdated)), want, "a command with a floor: " + label);
    // The manifest gives both programs Jarvis holds to a version their
    // floor, and the judge accepts each value their rows publish.
    const judged = judge.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8")), path.dirname(file)).manifest;
    assert.deepEqual(["agent-browser", "pi"].map(command => typeof judged.requirements.find(row => row.name === command).floor), ["string", "string"],
        "the browser driver and Pi declare a floor");
    for (const [, missing, outdated] of FLOORED)
        assert.equal(judge.statusWrite(judged, {}, "browserDriver", plain(gate.flooredValue("agent-browser", missing, outdated))).ok, true, "the manifest judge accepts the driver row");
    // Neither fact installs or updates its tool: Settings holds the
    // tool and its install action beside the feature.
    const update = judge.statusActionRequest(judged, "vgs.jarvis", true, { setupModel: plain(readiness(gate, { kind: "answered", causes: ["brain=pi-update"] })).setupModel }, "setupModel");
    assert.deepEqual(plain(update), { ok: false, answer: "refused: action=setupModel reason=not-offered" }, "a Pi below its floor offers no step on the AI model row");
    assert.deepEqual(plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { browserDriver: plain(gate.flooredValue("agent-browser", [], ["agent-browser"])) }, "browserDriver")),
        { ok: false, answer: "refused: action=browserDriver reason=undeclared" }, "the driver row declares no step");
    verifyFleetRoute(gate, judged);
    verifyHomeRouteTools(judged);
    // Its control: a Repair screen that asks for node alone, whose press
    // without kendex runs and fails in the window.
    const nodeOnly = judge.validateManifest(JSON.parse(changedManifest(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8"),
        raw => { raw.tui["repair-home"].requires = ["node"]; })), path.dirname(file)).manifest;
    assert.throws(() => verifyHomeRouteTools(nodeOnly), assert.AssertionError, "a Repair screen that asks for node alone turns the check red");
    verifySetupButtons(gate, judged);
    verifyClonedVoice(gate, judged);
    // Its control: the manifest with a launcher entry for the home setup
    // TUI, which the manager then lists in every state.
    const listed = plain(judged);
    listed.tui["setup-home"].entry = { label: "Set up home", icon: "workflow", group: "Jarvis" };
    assert.throws(() => verifySetupButtons(gate, listed), assert.AssertionError, "a listed home setup TUI turns the check red");
    assert.deepEqual(plain(judge.tuiMissingRequirements(judged, "setup-home", ["kendex", "git", "tmux"])), ["git", "kendex"],
        "the setup terminal needs git and kendex");
    // kendex is the one writer of the Jarvis package (D126), so Jarvis
    // requires it; git only sets up or copies a home.
    assert.deepEqual(["git", "kendex"].map(command => judged.requirements.find(row => row.name === command).optional), [true, false],
        "git is optional and kendex required");
    verifyCheckedReader(gate, fs.readFileSync(localRuntimeFile, "utf8"));
    verifyVoiceStepRepublish(gate, fs.readFileSync(serviceFile, "utf8"));
    verifyCheckFailures(gate);
    verifyOneLocalVoiceTask(gate, gate.localVoiceStep);
    verifyPathForm(gate);
    verifySatellite(gate, fs.readFileSync(path.join(path.dirname(file), "SessionStart.qml"), "utf8"));
    verifySessionRole(gate, fs.readFileSync(path.join(path.dirname(file), "SessionStart.qml"), "utf8"));
    verifyRoleReadAgain(fs.readFileSync(serviceFile, "utf8"));
    for (const name of ["Service.qml", "SessionStart.qml"])
        verifyMembersOnce(name, fs.readFileSync(path.join(path.dirname(file), name), "utf8"));
    for (const [label, cause, kind] of START_CAUSES) {
        const words = gate.startCause(cause);
        assert.equal(words.kind, kind, label + ": classified");
        assert.equal(typeof words.title, "string", label + ": title");
        assert.equal(typeof words.action, "string", label + ": action");
        assert.equal(words.lines.length, 1, label + ": detail line");
        const setup = readiness(gate, { kind: "problem", cause }).setup;
        assert.deepEqual([setup.text, setup.hint], [words.title, words.action], label + ": the start failure summary says its state and hint");
        assert.deepEqual([setup.lines, keyedCauses(setup, ["text", "hint"])], [undefined, []], label + ": the start failure summary draws no keyed cause");
    }
    let fallback;
    assert.doesNotThrow(() => { fallback = gate.startCause(ARBITRARY_STDERR); }, "arbitrary stderr maps to daemon exit");
    assert.equal(fallback.kind, "daemon-exit", "arbitrary stderr maps to daemon exit");
    for (const cause of ["jarvis: daemon=exit code=1 status=0 " + "x".repeat(240), "jarvis: protocol=bad\u0001line"]) {
        const words = gate.startCause(cause);
        const daemon = gate.startStatus(cause, false);
        const setup = readiness(gate, { kind: "problem", cause }).setup;
        assert.equal(judge.statusWrite(manifest, {}, "daemon", daemon).ok, true, "daemon accepts bounded cause line");
        assert.equal(judge.statusWrite(manifest, {}, "setup", setup).ok, true, "setup accepts bounded cause line");
        assert.equal(words.lines[0].length <= 200 && !/[\u0000-\u001f]/.test(words.lines[0]), true, "cause line is bounded and printable");
    }
    verifyWordedText(gate);
    verifyHintStops(gate);
    verifyLocalUpdate(gate);
}

// The deployed producers publish typed causes. Their presentation must keep
// an explanation and, for a home file, a route to the selected path even
// when the daemon refused that home's contents. Wording remains review work.
function verifyLimitPresentation(gate) {
    const home = { kind: "ready", path: "/home/user/Fixture (chosen)/é#%notes" };
    const skills = gate.homeStep("guidance=home-skills-too-large", home);
    assert.equal(typeof skills.info === "string" && skills.info.length > 0, true, "the skill-entry refusal has a reason info");
    assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupHome: skills }, "setupHome")),
        { ok: true, kind: "file", path: home.path + "/skills/" }, "the skill-entry refusal has a file action");
    // A search that stopped at a limit says what to do under its row, and the
    // list keeps Find more, its recovery action.
    for (const partial of ["entry-limit", "account-limit"]) {
        const value = words.appRows([], { kind: "found", partial });
        assert.equal(value.length, 1, partial + ": the search's own row");
        assert.equal(typeof value[0].secondary === "string" && value[0].secondary.length > 0, true, partial + ": the row says what to do");
        assert.equal(judge.statusWrite(manifest, {}, "apps", plain(value)).ok, true, partial + ": accepted search row");
        assert.equal(judge.statusRows(manifest, { apps: plain(value) }).find(entry => entry.key === "apps").action.offered, true, partial + ": Find stays offered");
    }
    const voice = gate.voiceCheck(gate.DONE, { kind: "recording" });
    assert.equal(typeof voice.hint === "string" && voice.hint.length > 0, true, "the running check says how long the microphone stays open");
    const consoleSource = fs.readFileSync(path.join(path.dirname(file), "Console.qml"), "utf8");
    const memoryText = consoleSource.match(/^    function memoryProblemText\(problem\) \{\n[\s\S]*?^    \}/m);
    assert.ok(memoryText, "the console maps memory causes");
    const context = { Gate: gate, values: { homePath: home.path } };
    vm.runInNewContext(memoryText[0], context);
    assert.equal(pageReference.file(pageReference.parse(context.memoryProblemText("bootstrap")).page), home.path + "/memory/MEMORY.md",
        "the console bootstrap refusal links the chosen file");
    assert.ok(consoleSource.includes("readonly property var messageLimit: Gate.messageLimit(Session.TRANSCRIPT_CHARS)"),
        "the console reads its actual typed-message bound");
    const limit = gate.messageLimit(session.TRANSCRIPT_CHARS);
    assert.equal(limit.maximum, 4096, "the console uses the Session character bound");
    assert.equal(typeof limit.info === "string" && limit.info.length > 0, true, "the message bound has a reason info");
    const refusalText = consoleSource.match(/^    function refusalText\(key\) \{\n[\s\S]*?^    \}/m);
    const refusalContext = { messageLimit: limit, Gate: gate };
    vm.runInNewContext(refusalText[0], refusalContext);
    assert.ok(refusalText[0].includes("Gate.numberText(messageLimit.maximum)"), "the typed rejection renders its actual bound");
    assert.equal(typeof refusalContext.refusalText("say-text"), "string", "the typed rejection renders without a QML-only formatter");
    verifyConsoleTalk(consoleSource);
    const fileProblem = consoleSource.match(/LinkText\s*\{[^}]*text: root\.memoryProblemText\(modelData\.problem\)[^}]*onPageActivated:/);
    assert.ok(fileProblem, "the console draws memory file references with an open handler");
    // The bar's home fault links its Settings row once; that row's file links
    // open the chosen files (the home cause table above).
    const homeFault = widget.faultText({ kind: "error", reason: "home=text", category: "other" }, "dictation", {});
    assert.deepEqual(Array.from(pageReference.references(homeFault.action).links, link => [link.page, link.tab]),
        [["vgs.jarvis", "Settings/setupHome"]], "the home fault links its Setup row once");

}

// The Jarvis Voice browser row (the Jarvis settings design, decision 6):
// its label, its hint and the explainer its label's dotted underline
// opens are the owner's approved words, which a copy sweep must not
// rewrite. The design's three lines hold 468 characters, past the judge's
// INFO_MAX of 400, so the explainer keeps each line's facts in fewer words
// until a ruling (VGS-2742).
const BROWSER_ROW = {
    label: "Jarvis Voice browser",
    hint: "A separate, empty browser. Jarvis Voice asks before it clicks or types on a website.",
    info: ["Jarvis Voice opens web pages in a browser of its own on this computer. It starts empty for each conversation and does not use your sign-ins or passwords.",
        "Before Jarvis Voice clicks or types on a website, it asks you. Your yes covers that website until the conversation ends; sending a form asks every time.",
        "Jarvis on Jarvis main has a different, signed-in browser. This row does not change it."].join("\n")
};
function verifyBrowserRow() {
    const declared = manifest.status.browser;
    assert.deepEqual({ label: declared.label, hint: declared.hint, info: declared.info }, BROWSER_ROW, "the Jarvis Voice browser row's words");
    const row = judge.statusRows(manifest, {}).find(entry => entry.key === "browser");
    assert.equal(row.info, BROWSER_ROW.info, "the label's explainer is the declared one");
    const raw = fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8");
    assert.equal(/act as you/.test(raw), false, "no manifest text says the browser acts as you");
}

// Replies show the selected home's effective choices and the last write's outcome.
function verifyRepliesRows(gate, serviceSource) {
    const entry = judge.statusRows(manifest, {}).find(row => row.key === "replyChoices");
    assert.equal(entry.label, "Writing style");
    assert.equal(entry.tab, "Settings");
    const reading = { kind: "read", technical: "on", style: "friendly" };
    const rowsFor = (reading, copy, writable, write = null) => {
        assert.equal(protocol.replies(reading), true, reading.kind + ": a reading the wire carries");
        const rows = plain(gate.replyRows(reading, copy, writable, write));
        assert.equal(judge.statusWrite(manifest, {}, entry.key, rows).ok, true);
        return rows;
    };
    for (const [kind, text] of [["reading", "Checking"], ["unread", "Cannot be read"]])
        assert.deepEqual(rowsFor({ kind }, null, true).map(row => [row.state.text, row.actions]), [[text, []], [text, []]]);
    const main = rowsFor(reading, null, true);
    assert.deepEqual(main.map(row => [row.label, row.state.text, row.actions]),
        [["Technical", "On", ["off"]], ["Style", "Friendly", ["concise", "fun"]]]);
    for (const [row, action] of [["technical", "off"], ["style", "fun"]]) {
        const offered = judge.statusActionRequest(manifest, "vgs.jarvis", true, { replyChoices: main }, entry.key, row, action);
        assert.deepEqual(plain(offered), { ok: true, kind: "handler", key: entry.key, action, row });
    }
    const satellite = rowsFor(reading, "jarvis", false);
    assert.deepEqual(satellite.map(row => [row.secondary, row.actions]), [["Set on the main computer", []], ["Set on the main computer", []]],
        "a satellite: the reply choices say where they are set");
    const saving = rowsFor(reading, null, true, { kind: "saving", key: "style" });
    assert.deepEqual(saving.map(row => row.actions), [[], []]);
    assert.equal(saving[1].secondary, "Saving");
    const layered = rowsFor(reading, null, true, { kind: "saved", key: "style", written: "fun", value: "friendly", layer: "private-file" });
    assert.deepEqual([layered[1].state.text, layered[1].secondary], ["Friendly", "Saved, but Jarvis still uses another choice, because of your private settings."]);
    const refused = rowsFor(reading, null, true, { kind: "refused", key: "technical", cause: "not-allowed" });
    assert.deepEqual([refused[0].state.text, refused[0].secondary], ["On", "Could not save. The Jarvis package does not allow this choice."]);
    for (const [cause, message] of [
        ["timeout", "Could not confirm the save. Kendex took too long."],
        ["output-limit", "Could not confirm the save. Kendex returned too much output."],
        ["interrupted", "Could not confirm the save. Kendex stopped before it answered."],
        ["unsupported", "Could not save. Reply settings need Kendex 1.26.0 or later."],
        ["locked", "Could not save. Your session was locked."]
    ]) {
        const outcome = rowsFor(reading, null, true, { kind: "refused", key: "style", cause })[1];
        assert.deepEqual([outcome.state.text, outcome.secondary], ["Friendly", message], cause);
    }
    for (const [folder, want] of [["~/Fixture", main], ["~/Old", []]]) {
        const values = {};
        const shell = { status: { values, isOk: judge.statusReplyOk, set: (key, value) => { values[key] = value; return "ok"; } } };
        serviceCall(serviceSource, "publishReplies", { shell, repliesShown: { home: folder, replies: reading },
            homeMessage: { current: "~/Fixture" }, mainReach: { kind: "main" }, replyWritesReady: true }, gate);
        assert.deepEqual(plain(values.replyChoices), want, folder + ": the result belongs to the selected home");
    }
}

verify(load(file));

// Stop and Close address an admitted call. Starting the service and its
// retry lifecycle remain independent of all three action entry points.
function verifyCallControls(serviceSource) {
    const found = serviceSource.match(/^    function callControl\(name, physicalStop\) \{\n[\s\S]*?^    \}/m);
    assert.ok(found, "the shared call-control gate");
    for (const [kind, running, cause] of [["new", false, ""], ["starting", true, ""],
        ["retry", false, "jarvis: daemon=ended"], ["problem", false, "jarvis: daemon=ended"],
        ["stopped", false, ""], ["ready", false, ""], ["ready", true, "jarvis: hello=timeout"], ["ready", true, ""]]) {
        const sent = [];
        const state = Object.assign(session.initial(), { conversation: { kind: "active", purpose: "conversation" } });
        const root = { shell: {}, lifetime: { kind }, cause, sessionState: state,
            child: { running }, sendIntent: name => sent.push(name) };
        const control = vm.runInNewContext("(function() { with(root) { return (" + found[0] + "); } })()", { root, Session: session });
        control("stop", true);
        control("stop");
        control("close");
        assert.deepEqual(sent, kind === "ready" && running && cause === "" ? ["stop", "close"] : [],
            kind + ": only an admitted call can close; only the physical Stop revokes an idle grant");
        assert.equal(root.lifetime.kind, kind, "call controls leave service startup running");
    }
}
// start() runs synchronously on shell assignment, before voiceProvider's
// dependent binding must have updated. Run its real Setup gate and startup
// continuation with that prior observation; retired writes must still stop it.
function verifySetupStart(serviceSource) {
    const methods = ["start", "publishSetup", "publishMainReach"].map(name => {
        const found = serviceSource.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(found, name + ": the startup owner exists");
        return "root." + name + " = (" + found[0] + ");";
    }).join("\n");
    for (const option of manifest.schema.voiceProvider.options) {
        for (const observed of ["", option.value === "local" ? "realtime" : "local"]) {
            for (const live of [true, false]) {
                const label = option.value + "/" + (observed || "initial") + "/" + (live ? "live" : "retired-at-setup");
                const values = {};
                const root = {
                    ...SERVICE_IMPORTS, Gate: load(file), Conversation: load(path.join(path.dirname(file), "Conversation.js")),
                    childSerial: 0, lifetime: { kind: "new" }, child: { running: false, stdinEnabled: false },
                    voiceProvider: observed, sessionState: null, setupAnswer: { kind: "checking" }, voiceStep: null,
                    localTier: TIER_IDLE, homeRepair: { result: { kind: "unavailable" } },
                    homePathRead: { kind: "empty" }, dictationState: null, sessionStart: { result: null }, mainReach: null, roleReading: null,
                    accountReader: { voiceKeys: undefined, modelAccess: { kind: "checking" } },
                    localRuntime: { setupCause: "", reading: null, republish: () => true },
                    publishEchoCancel: () => true, publishHomes: () => true, publishInput: () => true,
                    shellStatus: () => true, publish: () => true,
                    shell: { manifest, shortcut: { keys: null }, requirements: { missing: [] },
                        settings: { ...plain(manifest.settings), voiceProvider: option.value },
                        status: { values, isOk: judge.statusReplyOk, set: (key, value) => {
                            if (!live && key === "setupVoice") return "refused: status=" + key + " reason=retired";
                            assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": accepted " + key);
                            values[key] = plain(value);
                            return "ok";
                        } } }
                };
                vm.runInNewContext("(function() { with(root) { " + methods + " } })()", { root });
                root.start();
                assert.equal(root.child.running, live, label + ": only a current instance starts its child");
                assert.equal(root.lifetime.kind, "starting", label + ": starting never fabricates daemon readiness");
                assert.equal(values.setupVoice !== undefined, live, label + ": initial Setup publication is not lost to a prior binding");
            }
        }
    }
}
// The core invokes these actual registrations. Supply only capabilities and
// observation ports; the callbacks retain the displayed request identity.
function verifyShortcutRegistration(serviceSource) {
    const handler = serviceSource.match(/^    onShellChanged: \{\n([\s\S]*?)^    \}/m);
    assert.ok(handler, "the service installs shortcut handlers");
    const shortcuts = {}, ipc = {}, intents = [], sent = [], offers = [];
    const hold = { gen: 7, id: "request", digest: "digest" };
    const card = { displayedHold: hold, hold, approvalPresented: true };
    const root = {
        showTask: null, showOwner: null,
        lifetime: { kind: "new" }, cause: "", child: { running: true }, roleReading: null,
        releaseTextOffer: null, destroying: false, textOfferReason: "Fixture is starting", shell: {
            settings: { home: "/fixture" },
            shortcut: { register: (name, label, press, release) => { shortcuts[name] = { press, release }; } },
            ipc: { handle: (name, callback) => { ipc[name] = callback; } },
            handoff: { offer: (name, accept, reason) => { offers.push([name, accept, reason]); return () => {}; } },
            status: { handlePreview: () => "ok", handleChoice: () => "ok" },
            layers: { show: () => {} }
        },
        publishMicrophoneMute: () => {}, publishGrants: () => {}, ownerAskOperation: () => null, setOwnerAskOperation: () => {},
        bubble: {}, start: () => {}, intent: name => intents.push(name),
        callControl: (name, physicalStop) => intents.push([name, physicalStop === true]),
        bubbles: [card], send: value => sent.push(plain(value))
    };
    const methods = ["displayedApproval", "cancelApproval", "confirmApproval", "checkShow", "refreshTextOffer"].map(name => {
        const found = serviceSource.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(found, name);
        return "root." + name + " = (" + found[0] + ");";
    });
    vm.runInNewContext("(function() { with(root) { " + methods.join("\n") + handler[1] + " } })()", { root });
    assert.equal(root.showTask, null, "installing shortcuts with no show leaves the drawing empty");
    assert.deepEqual(offers, [["compose", null, root.textOfferReason]], "initial registration keeps the unavailable offer's reason");
    root.lifetime = { kind: "ready" };
    shortcuts.talk.press();
    assert.equal(typeof shortcuts.talk.release, "function", "Talk registers its release companion");
    shortcuts.talk.release(false);
    shortcuts.talk.release(true);
    shortcuts["voice-mute"].press();
    shortcuts.stop.press();
    shortcuts.close.press();
    ipc.stop();
    ipc.close();
    shortcuts.deny.press();
    shortcuts.confirm.press();
    assert.deepEqual(intents, ["talk-down", "talk-up", "talk-cancel", "voice-mute", ["stop", true], ["close", false], ["stop", false], ["close", false]]);
    const cancel = { type: "intent", intent: "cancel", gen: hold.gen, id: hold.id };
    const confirm = { ...cancel, intent: "confirm", source: "key", digest: hold.digest };
    assert.deepEqual(sent.splice(0), [cancel, confirm], "ordinary shortcuts use the displayed request identity");
    // The presented frame predates playback. Its identity stays fixed
    // while the service observes the live hold becoming answerable.
    card.displayedHold = { ...hold, purpose: "question", played: false, grantable: false };
    const ready = { ...card.displayedHold, played: true, shownAt: 0, since: null };
    for (const update of [{ played: false }, { shownAt: null }, { since: 1 }]) {
        card.hold = { ...ready, ...update };
        shortcuts.deny.press();
        shortcuts.confirm.press();
    }
    card.hold = ready;
    card.approvalPresented = false;
    shortcuts.deny.press();
    shortcuts.confirm.press();
    assert.deepEqual(sent, [], "neither shortcut can answer before playback or after loss");
    card.approvalPresented = true;
    shortcuts["confirm-always"].press();
    shortcuts.deny.press();
    shortcuts.confirm.press();
    root.cancelApproval(card.displayedHold, "button");
    root.cancelApproval(card.displayedHold);
    assert.deepEqual(sent, [{ ...confirm, intent: "cancel" }, confirm,
        { ...cancel, source: "button", digest: hold.digest }, cancel]);
    assert.equal(Object.hasOwn(shortcuts, "mute"), false, "privacy mute has no registration");
    assert.equal(typeof ipc["microphone-mute"], "function", "system microphone has an explicit action");
    assert.equal(Object.hasOwn(ipc, "mute"), false);
}
const registeredSource = fs.readFileSync(serviceFile, "utf8");
verifySetupStart(registeredSource);
{
    const provider = '        const provider = shell.settings.voiceProvider;\n        const setupCause = localRuntime.setupCause;';
    assert.equal(registeredSource.split(provider).length, 2, "one Setup provider observation");
    const changed = registeredSource.replace(provider,
        '        if (voiceProvider === "") return false;\n        const provider = voiceProvider;\n        const setupCause = localRuntime.setupCause;');
    assert.throws(() => verifySetupStart(changed), assert.AssertionError, "a prior binding must not block initial child startup");
}
verifyShortcutRegistration(registeredSource);
for (const [label, needle, replacement] of [
    ["Talk release", 'expired => intent(expired ? "talk-cancel" : "talk-up")', 'expired => intent(expired ? "talk-cancel" : "talk-down")'],
    ["Talk expiry", 'expired => intent(expired ? "talk-cancel" : "talk-up")', '() => intent("talk-up")'],
    ["Deny identity", '() => cancelApproval(displayedApproval(), "key")', '() => cancelApproval(null)'],
    ["Deny withdraws instead of answering", '() => cancelApproval(displayedApproval(), "key")', '() => cancelApproval(displayedApproval())'],
    ["premature keyboard answer", '!hold.played || hold.shownAt === null', 'hold.shownAt === null']
]) {
    assert.equal(registeredSource.split(needle).length, 2, label + ": one control target");
    assert.throws(() => verifyShortcutRegistration(registeredSource.replace(needle, replacement)), assert.AssertionError, label);
}
for (const value of [{ kind: "unavailable" }, { kind: "ready", muted: false }, { kind: "ready", muted: true }]) {
    const writes = [];
    serviceCall(registeredSource, "publishMicrophoneMute", {
        microphoneMute: value,
        shell: { status: { values: {}, isOk: answer => answer === "ok", set: (key, observed) => { writes.push([key, plain(observed)]); return "ok"; } } }
    }, load(file));
    assert.deepEqual(writes, [["microphoneMute", value]], "status publishes the actual microphone observation");
}

verifyCallControls(registeredSource);
const controlGate = 'if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running || sessionState === null)';
const methodStart = registeredSource.indexOf("function callControl(");
const startGate = registeredSource.indexOf(controlGate, methodStart);
assert.ok(startGate > methodStart);
assert.throws(() => verifyCallControls(registeredSource.slice(0, startGate)
    + registeredSource.slice(startGate).replace(controlGate, 'if (sessionState === null)')), assert.AssertionError,
    "letting an unready service admit call controls fails the startup assertion");
verifyVoiceConsumers(load(file));
console.log("test-jarvis-setup-gate: consumer=Setup hint=" + readiness(load(file), { kind: "answered", causes: ["brain=unselected"] }).setupModel.hint);

// Each control removes one rule from a copy and keeps the text around it:
// [label, needle, replacement].
const CONTROLS = [
    ["a failed run writes the ready tier back", "if (code !== undefined && code !== null && code !== 0 && code !== 130) return null;\n", "", "a failed run keeps Medium"],
    ["a failure of a tier the user left stays", "if (failure.tier !== wanted || ready === wanted) return null;", "", "local failure: the user went back"],
    ["a failure beside the tier before it reads done", 'var failed = facts.failure !== null && hearsLocally(facts.provider);', "var failed = false;", "Setup row of a busy failure beside the ready tier before it"],
    ["the download opens beside a local voice", "&& hearsLocally(after) && !hearsLocally(before);", "&& hearsLocally(after);", "the download opens: one local voice in place of another"],
    ["the stopped notice draws its keyed cause", 'message: sentence(problem.action), tone: "danger"', 'message: sentence(cause), tone: "danger"', "the stopped notice draws no keyed cause"],
    ["the Daemon row loses its cause", 'hint: retrying ? RETRYING_START : problem.action, lines: problem.lines };', 'hint: retrying ? RETRYING_START : problem.action };', "the Daemon row keeps the cause"],
    ["check failure hidden", 'if (check.kind === "failed") return', 'if (false) return'],
    ["microphone check hides a setup cause", "if (value.tone !== \"ok\" || check === null", "if (check === null", "voice setup cause survives microphone check"],
    ["silent check is ready", 'if (check.result === "silent") return { tone: "warning"', 'if (check.result === "silent") return { tone: "ok"'],
    ["the AI model hint links the Settings field", "[Choose an AI account](page:vgs.jarvis/Settings/brain)", "Choose an AI account", "Setup AI model hint"],
    ["present keys still offer Add key", 'var absent = keys !== undefined && keys.every(function (key) { return key.value === "absent"; });', 'var absent = keys !== undefined;'],
    ["a signed-in app still offers Add key", 'access.kind === "absent"', 'access.kind !== "checking"'],
    ["a signed-out cause offers Add key", 'cause === "brain=signed-out" ? "signIn" : ', "", "a signed-out AI model: setupModel"],
    ["a signed-out cause loses Sign in beside a key", 'if (value.action !== "key") return value;', "if (value.action === undefined) return value;"],
    ["a signed-out app offers Add key", 'if (absent && access.kind === "signed-out") return', "if (false) return"],
    ["a signed-out app keeps the unselected hint", "{ hint: SIGNED_OUT_HINT, action: \"signIn\" }", "{ action: \"signIn\" }",
        "signed-out hint replaces the unselected one"],
    ["a signed-out app reads as none", 'account.signIn === true; }) ? "signed-out"', 'false; }) ? "signed-out"'],
    ["a merely found app suppresses Add key", '["signed-in", "verified", "verifying"].indexOf(account.state) !== -1', '["found", "unchecked", "signed-in", "verified", "verifying"].indexOf(account.state) !== -1'],
    ["checking account discovery offers Add key", 'access.kind === "absent"', 'access.kind !== "present"'],
    ["memory guidance is a badge", "out.setupVoice = MEMORY[cause];", "out.setupVoice = Object.assign({}, MEMORY[cause], { lines: [MEMORY[cause].hint], hint: undefined });"],
    ["an optional reading keeps its open tone", 'value.tone === "ok" ? value : Object.assign({}, value, { tone: "info" })', "value", "the browser and input read optional"],
    ["Local voice reads open beside the Voice step", 'if (voice.action === "setup") {', "if (false) {", "partial under Local: the browser and input read optional"],
    ["Local voice is required under a cloud voice", "return hearsLocally(provider) ? reading : Object.assign(", "return true ? reading : Object.assign(", "partial under Realtime: "],
    ["the Local voice row links a withheld field under a cloud voice", "Object.assign(optionalStep(reading), { hint: LOCAL_VOICE_UNUSED })", "Object.assign(optionalStep(reading), { hint: \"Uses the [Local voice model](page:vgs.jarvis/Settings/localTier)\" })", "the Local voice row links no withheld field"],
    ["Local voice stays open beside the Voice step", 'var row = { tone: "info", text: value.text };', "var row = { tone: value.tone, text: value.text };", "partial under Local: the browser and input read optional"],
    ["Local voice does not say why the Voice step asks for it", "value.action === true && value.hint === undefined ? [LOCAL_VOICE_NEEDED] : []", "[]", "not set up: its line count"],
    ["Local voice says why the Voice step asks for it while it runs", "value.action === true && value.hint === undefined ? [LOCAL_VOICE_NEEDED] : []", "[LOCAL_VOICE_NEEDED]", "setting up: its line count"],
    ["Local voice offers its reading's setup", "var reading = noAction(value);", "var reading = value;", "local voice to set up under Local, beside a done Voice step"],
    ["a Voice step with any action takes the local setup", 'if (voice.action === "setup") {', "if (voice.action) {", "dictation setup leaves local voice maintenance available: the browser and input read optional"],
    ["a timed-out check gets warning severity", 'var unfinished = { tone: "info",', 'var unfinished = { tone: "warning",', "timeout: the check remains informational"],
    ["a timed-out check offers setup", "Object.assign(unfinished, { action: false })", "Object.assign(unfinished, { action: true })",
        "the row offers its setup only while setup mends it"],
    ["a timed-out check draws its keyed cause", 'hint: "Jarvis works without this check and runs it again after the next setup" };', 'hint: "setup=probe-timeout" };',
        "timeout: the row draws no keyed cause"],
    ["the Local voice row reads as a setup the Voice step does not offer", 'if (voice.action === "setup") {', 'if (voice.action === "setup" || voice.tone === "warning") {',
        "dictation setup leaves local voice maintenance available: the browser and input read optional"],
    ["a home hint names a path with no page", '"home=path": { hint: "Jarvis cannot use this folder: choose a [Home folder](page:vgs.jarvis/Settings/home) inside your own home directory" }',
        '"home=path": { hint: "Jarvis cannot use this folder. Choose a folder inside your own home directory in Settings > Home." }', "home=path: the converted hint links its tab"],
    ["the voices hint links the Voice field", "](page:vgs.jarvis/Settings/voice)", "]",
        "the voices hint links the Voice field"],
    ["a failed check names another reader's action", '" Press " + setup.label + " to set it up', '" Press Set up local voice to set it up', "the hint names"],
    ["a failed reading names a setup it does not offer", 'if (setup === undefined) return { tone: "warning", text: failure.text, hint: failure.reason };',
        'if (setup === undefined) return { tone: "warning", text: failure.text, hint: sentence(failure.reason) + " Press Set up local voice to set it up." };',
        "a reading states the failure and offers nothing"],
    ["memory refusal offers reinstall", 'if (Object.prototype.hasOwnProperty.call(MEMORY, cause)) {', 'if (false) {'],
    ["loading is initial checking", "out.setupVoice = cause === \"speech=local-setting-up\" ? SETTING_UP : LOADING;", "out.setupVoice = cause === \"speech=local-setting-up\" ? SETTING_UP : CHECKING;"],
    ["loading offers setup", "if (cause === \"speech=local-loading\" || cause === \"speech=dictation-starting\" || cause === \"speech=elevenlabs-voices-reading\"", "if (cause === \"speech=dictation-starting\" || cause === \"speech=elevenlabs-voices-reading\""],
    ["a starting recording offers setup", "if (cause === \"speech=local-loading\" || cause === \"speech=dictation-starting\" || cause === \"speech=elevenlabs-voices-reading\"", "if (cause === \"speech=local-loading\" || cause === \"speech=elevenlabs-voices-reading\"", "daemon starting"],
    ["a voice list being read reads as a failed one", "if (cause === \"speech=local-loading\" || cause === \"speech=dictation-starting\" || cause === \"speech=elevenlabs-voices-reading\"", "if (cause === \"speech=local-loading\" || cause === \"speech=dictation-starting\"", "ElevenLabs voices being read"],
    ["missing voxtype is not named", 'var ACTION_REQUIRES = { dictation: ["voxtype"] };', "var ACTION_REQUIRES = {};", "voxtype missing"],
    ["missing voxtype withholds Set up dictation", 'if (value.action === "dictation") { withheld.action = "dictation"; delete withheld.hint; }', 'if (false) withheld.action = "dictation";', "voxtype missing"],
    ["another voxtype offers setup", '"speech=dictation-elsewhere": { tone:',
        '"speech=dictation-elsewhere": { action: "dictation", tone:', "another daemon holds the old model: the Voice step"],
    ["the holder omits a missing engine name", 'if (!setup.compiled) lines.push(', 'if (false) lines.push(', "the holder names"],
    ["the holder omits a missing model name", 'if (!setup.installed) lines.push(', 'if (false) lines.push(', "the holder names"],
    ["a failed daemon offers no setup", '"speech=dictation-failed": { tone: "warning", text: TO_DO, hint: "Set up dictation again", action: "dictation" },',
        '"speech=dictation-failed": { tone: "warning", text: TO_DO, hint: "Set up dictation again" },', "the Voice step"],
    ["the ElevenLabs voices row never shows", 'if (facts.provider !== "elevenlabs") return { hidden: true };', "return { hidden: true };", "the ElevenLabs voices row"],
    ["a stored ElevenLabs key still reads as not chosen", 'if (!chosen) return { tone: "info", text: named === "" ? "No key chosen" : "Key not saved" };', 'return { tone: "info", text: "No key chosen" };', "the ElevenLabs voices row"],
    ["a failed voice read reads as being read", 'if (causes.indexOf("speech=elevenlabs-voice") !== -1) return', "if (false) return", "the ElevenLabs voices row"],
    ["listed voices still link the key page", '](page:vgs.jarvis/Settings/voice)";', '](page:vgs.jarvis/Settings/voice), or open ElevenLabs API keys";',
        "draws its link only where the user needs the key page"],
    ["a failed voice read names no key page", "check under ElevenLabs API keys that it may read voices", "check that it may read voices",
        "draws its link only where the user needs the key page"],
    ["an ElevenLabs voices hint has more than one sentence", 'var ELEVENLABS_READING = "Loading your ElevenLabs voices";',
        'var ELEVENLABS_READING = "Loading your ElevenLabs voices. It takes a moment.";', "hint is one sentence"],
    ["every voice provider reads as Local", "hint: VOICE_ROUTES[setting] };", "hint: VOICE_ROUTES.local };", "the Voice service hint"],
    ["the ElevenLabs voice runs no dictation", 'return provider === "local" || provider === "elevenlabs";', 'return provider === "local";', "ElevenLabs"],
    ["another device is no cause", 'return otherDevice(state) ? "speech=dictation-device" : "";', 'return "";', "another device"],
    ["the Realtime voice takes the cause", 'if (!hearsLocally(provider) || state === null) return "";', 'if (state === null) return "";', "Realtime ignores the old model: the cause"],
    ["the service starts another device", 'return otherDevice(state) ? "refused: dictation=device" : "";', 'return "";', "another device"],
    ["a step's named action is dropped", ': typeof value.action === "string" ? value : noAction(value);', ': noAction(value);', "the Voice step"],
    ["the key row offers another voice's keys", "return keys.filter(function (key) { return voice !== null && key.provider === voice.provider; })", "return keys.filter(function (key) { return key.provider === \"openai\"; })"],
    ["the Realtime voice offers clone setup", '    if (provider !== "local") return CLONE_WITHHELD.provider;\n', "", "the Realtime voice withholds setup"],
    ["another chosen model offers clone setup", '    if (selected !== "large") return CLONE_WITHHELD.tier;\n', "", "a smaller chosen model withholds setup"],
    ["the two withheld reasons swapped", 'if (provider !== "local") return CLONE_WITHHELD.provider;\n    if (selected === "") return value.tierReady === false ? CLONE_WITHHELD.unread : null;\n    if (selected !== "large") return CLONE_WITHHELD.tier;',
        'if (provider !== "local") return CLONE_WITHHELD.tier;\n    if (selected === "") return value.tierReady === false ? CLONE_WITHHELD.unread : null;\n    if (selected !== "large") return CLONE_WITHHELD.provider;', "the Realtime voice withholds setup: the hint names provider"],
    // Today's row before VGS-2742: it read the clone probe's tierReady
    // alone, so a chosen Large that was not ready read Needs the Large model.
    ["a chosen Large reads as a missing choice", '    if (selected !== "large") return CLONE_WITHHELD.tier;\n    return value.tierReady === false || ready !== "large" ? CLONE_WITHHELD.notReady : null;',
        "    return value.tierReady === false ? CLONE_WITHHELD.tier : null;", "a chosen Large that is not set up says so and offers its setup: the hint names notReady"],
    ["a chosen Large not ready offers no setup", "        if (reason.aside === true) row.aside = true;\n", "", "the step that readies the Large model"],
    ["a not-ready clone row reads as an open step", 'var row = reading ? { tone: value.tone === "ok" ? "ok" : "info", text: value.text }', "var row = reading ? { tone: value.tone, text: value.text }",
        "a failed read offers setup"],
    ["a recording loses Remove under another voice", 'if ((reason === null || action === "remove") && typeof action === "string") row.action = action;',
        'if (reason === null && typeof action === "string") row.action = action;', "a recording keeps Remove under the Realtime voice"],
    ["a clone row keeps a failed read's keyed line", "    else if (row.tone === \"ok\") row.hint = CLONE_READY_HINT;\n    return row;",
        "    else if (row.tone === \"ok\") row.hint = CLONE_READY_HINT;\n    if (value.lines !== undefined) row.lines = value.lines;\n    return row;",
        "a timed-out read words its state: the row draws no keyed cause"],
    ["a ready clone row keeps the setup instruction", '    else if (row.tone === "ok") row.hint = CLONE_READY_HINT;\n', "", "a ready cloned voice offers Remove and says what the recording gives"],
    ["a ready clone hint has more than one sentence", 'var CLONE_READY_HINT = "Jarvis uses it while Own voice is on";',
        'var CLONE_READY_HINT = "The recording is ready. Jarvis uses it while Own voice is on.";'],
    ["a failed clone read offers a boolean", 'var action = value.action === true ? "setup" : value.action;', "var action = value.action;", "a failed read offers setup"],
    ["the fleet row shows with no home", "if (home === null)", "if (false)", "no home chosen: the row shows"],
    ["the fleet row hides once the tool is found", "if (tool !== null) return DONE;", "if (tool !== null) return { hidden: true };", "a home with the mail tool: the row shows"],
    ["the fleet row offers no setup", 'if (tool !== null) return DONE;\n    return { tone: "info", text: "Optional", action: true };', 'if (tool !== null) return DONE;\n    return { tone: "info", text: "Optional", action: false };'],
    ["a missing command does not withhold setup", "return missing.indexOf(command) !== -1; });", "return false; });"],
    ["the withheld step keeps its action", 'else if (typeof value.action !== "string") withheld.action = false;', 'else withheld.action = value.action;'],
    ["a withheld named action reads false", 'if (value.action === "dictation") { withheld.action = "dictation"; delete withheld.hint; }', 'if (value.action === "dictation") withheld.action = false;', "accepted status setupVoice"],
    ["any missing command withholds setup", "var lacking = requires.filter(", "var lacking = missing.filter("],
    ["optional Voice tools hide its setup action", 'requirement.name === command && !requirement.optional', 'requirement.name === command'],
    ["the withheld text names every required command", 'lacking.join(" and ")', 'requires.join(" and ")'],
    ["the Realtime voice offers the local install action", 'return cause.indexOf("speech=live-") !== 0 && ', 'return true && '],
    ["a cause marks no step", "out[REQUIRED[step]] = hint === undefined", "void (hint === undefined)"],
    ["a cause marks the other step", 'speech: "setupVoice", brain: "setupModel" };', 'speech: "setupModel", brain: "setupVoice" };'],
    ["a caution reads not ready", 'blocking.length === 0 ? { tone: "ok", text: "Ready", hint:', 'false ? { tone: "ok", text: "Ready", hint:', "the bar and the Setup status state one readiness"],
    ["a caution turns its step to do", 'var blocking = causes.filter(function (cause) { return !Object.prototype.hasOwnProperty.call(CAUTION, cause); });\n        var out',
        'var blocking = causes.filter(function (cause) { return !Object.prototype.hasOwnProperty.call(CAUTION, cause); });\n        REQUIRED.setup = "setupVoice"; TODO["setup=probe-timeout"] = CAUTION["setup=probe-timeout"]; blocking = causes;\n        var out'],
    ["a satellite keeps Instructions Edit", "    if (copy === undefined || copy === null || value.action !== true) return value;", "    return value;", "on a satellite: no Edit"],
    ["a satellite offers a refreshing Repair", '    if (copy !== null) return { tone: "warning", text: TO_DO, hint: copyRepairText(copy) };\n', "", "on a satellite: its action"],
    ["a satellite opens files for editing", "    if (value.action !== undefined && copy !== null) {", "    if (false) {", "on a satellite: nothing opens"],
    ["an over-budget text holds its step", 'var causes = answer.causes.filter(function (cause) { return !homeCaution(cause); });',
        "var causes = answer.causes;", "over its budget reads Ready"],
    ["a voice rules file not loaded holds its step", "|| Object.prototype.hasOwnProperty.call(VOICE_RULES, cause);",
        ";", "voice rules not loaded reads Ready"],
    ["a satellite links to the voice rules editor", 'var rules = copy === undefined || copy === null ? homeReference("Voice rules", home, "/" + shown.voiceRules) : "Voice rules";',
        'var rules = homeReference("Voice rules", home, "/" + shown.voiceRules);', "the satellite names Voice rules without a link"],
    ["the budget warnings disappear", "if (rules.length === 0 && lines.length === 0) return value;",
        "if (rules.length === 0) return value;", "the warning is visible"],
    ["the AGENTS.md line is dropped", "if (shown.bytes > shown.limit)", "if (false)", "a file over its budget"],
    ["a voice rules file not loaded adds no line", "if (rules.length === 0 && lines.length === 0) return value;",
        "if (lines.length === 0) return value;", "voice rules not loaded reads Ready"],
    ["a wire-defect title overflows the chip", 'title: "Jarvis message error"', 'title: "Jarvis and its daemon could not understand each other"', "fits the Setup status chip"],
    ["a home cause marks no step", 'if (REQUIRED[step] === "setupHome") {', 'if (false) {'],
    ["a home text cause marks the voice step", 'guidance: "setupHome", ', 'guidance: "setupVoice", '],
    ["the home causes share one reading", "out.setupHome = homeStep(cause, home, repair, copy);", "out.setupHome = { tone: \"warning\", text: \"Not set up\", hint: HOME_STEP_TODO };"],
    ["the completed Home folder step disappears", 'var HOME_READY = { tone: "ok", text: "Done" };', "var HOME_READY = { hidden: true };"],
    ["the unchecked Home folder reads Done", 'var HOME_UNCHECKED = { tone: "warning", text: "Not checked" };', 'var HOME_UNCHECKED = { tone: "ok", text: "Done" };'],
    ["the home folder action loses its path", '        value.file = home.path + HOME_FILES[value.action];\n    }\n    if (home.kind === "ready")',
        '    }\n    if (home.kind === "ready")'],
    ["any account shows Copilot Memory", 'account.provider === "copilot" && ', ""],
    ["a signed-out Copilot shows Copilot Memory", ' && account.value === "present"; })', "; })"],
    ["a command below its floor reads as installed", 'if (outdated.indexOf(command) !== -1) return { tone: "warning", text: "Needs an update" };', ""],
    ["a missing command with a floor reads as installed", 'if (missing.indexOf(command) !== -1) return { tone: "warning", text: "Not installed" };', ""],
    ["a Pi older than its floor offers Add key", '            if (cause === "brain=pi-update") out[REQUIRED[step]] = noAction(out[REQUIRED[step]]);\n', ""],
    ["a Pi older than its floor takes the step's hint", '    "brain=pi-update": ', '    "brain=pi-update-removed": ', "Pi recovery links the row that updates Pi"],
    ["the brain causes share one hint", "var hint = Object.prototype.hasOwnProperty.call(TODO, cause) ? TODO[cause] : STEP_TODO[step];", "var hint = STEP_TODO[step];"],
    ["an unknown cause has no hint", "var hint = Object.prototype.hasOwnProperty.call(TODO, cause) ? TODO[cause] : STEP_TODO[step];", "var hint = TODO[cause];"],
    ["local voice repeats its action as its hint", "var STEP_TODO = { brain:", 'var STEP_TODO = { speech: "fixture repeat", brain:'],
    ["the timed-out Voice step draws its cause", ': { tone: "warning", text: text, hint: hint, action: action };',
        ': cause === "speech=local-ready-timeout" ? { tone: "warning", text: text, hint: hint, action: action, lines: [String(cause)] } : { tone: "warning", text: text, hint: hint, action: action };',
        "voice setup cause survives microphone check"],
    ["a start failure summary draws its cause", "hint: answer.action || problem.action },", "hint: answer.action || problem.action, lines: problem.lines },",
        "hello timeout: the start failure summary draws no keyed cause"],
    ["a stopped summary draws its reason as a line", 'hint: START_STOPPED }', 'lines: [START_STOPPED] }'],
    ["the not-ready summary draws its causes", ': { tone: "warning", text: "Not ready" },', ': { tone: "warning", text: "Not ready", lines: answer.causes.map(String) },', "nothing set up: the summary draws no keyed cause"],
    ["a caution summary draws its cause", 'return CAUTION[cause]; })) }', 'return CAUTION[cause]; })), lines: answer.causes.map(String) }', "probe timeout: the summary draws no keyed cause"],
    ["causes leave the summary ready", 'setup: causes.length === 0 ? { tone: "ok", text: "Ready" }', 'setup: true ? { tone: "ok", text: "Ready" }'],
    ["checking reads done", 'return { setup: CHECKING_SUMMARY, setupHome: HOME_UNCHECKED, setupVoice: CHECKING, setupModel: noAction(CHECKING) };', 'return { setup: CHECKING_SUMMARY, setupHome: HOME_UNCHECKED, setupVoice: DONE, setupModel: noAction(DONE) };'],
    ["an optional step reads open when ok", 'return value.tone === "ok" ? value :', "return false ? value :", "local voice ready under Realtime"],
    ["the checking summary offers a step", "return { setup: CHECKING_SUMMARY,", "return { setup: CHECKING,"],
    ["a stopped daemon's steps read checking", 'case "stopped":\n        return { setup: { tone: "danger", text: "Not ready", hint: START_STOPPED },\n            setupHome: HOME_UNCHECKED, setupVoice: UNCHECKED, setupModel: noAction(UNCHECKED) };',
        'case "stopped":\n        return { setup: { tone: "danger", text: "Not ready", hint: START_STOPPED },\n            setupHome: HOME_UNCHECKED, setupVoice: CHECKING, setupModel: noAction(CHECKING) };'],
    ["a keyed start cause has no words", '[/^jarvis: hello=timeout$/, { kind: "hello-timeout", title: "Jarvis did not answer in time", detail: "Jarvis could not finish starting.", action: START_STOPPED }],', ""],
    ["an arbitrary stderr line has no words", "return { kind: DAEMON_EXIT.kind, title: DAEMON_EXIT.title, action: DAEMON_EXIT.action, lines: [DAEMON_EXIT.detail] };", 'throw new Error("jarvis-setup: start-cause=" + cause + " has no words");'],
    ["a cause naming no step is taken", 'if (!Object.prototype.hasOwnProperty.call(REQUIRED, step)) throw new Error("jarvis-setup: cause=" + cause + " names no step");', ""],
    ["auto names no tier of its own", 'return wanted === "auto" ? pick : wanted;', "return wanted;"],
    ["a ready wanted tier downloads again", "if (wantedTier(wanted, pick) === ready) return null;\n    return wanted", "return wanted"],
    ["auto passes its own name to setup", 'return wanted === "auto" ? [] : [wanted];', "return [wanted];"],
    ["the setting ignores what a run left ready", "if (wantedTier(wanted, pick) === ready) return null;\n    if (code", "return null;\n    if (code"],
    ["the setting follows a ready wanted tier", "if (wantedTier(wanted, pick) === ready) return null;\n    if (code", "if (code"],
    ["the ready pick is written by name", 'return ready === pick ? "auto" : ready;', "return ready;"],
    ["a stopped session offers no Start", '{ tone: "info", text: "Starts with the computer", hint: SESSION_BOOT, action: "start" }', '{ tone: "info", text: "Starts with the computer", hint: SESSION_BOOT }', "the action the row offers"],
    ["a failure offers no Retry", '"failed launch-failed": { tone: "danger", text: "Not started", detail: true, action: "retry" }', '"failed launch-failed": { tone: "danger", text: "Not started", detail: true }', "the action the row offers"],
    ["a missing tmux offers a step", '"blocked tmux-missing": { tone:',
        '"blocked tmux-missing": { action: "retry", tone:', "the action the row offers"],
    ["the boot setting hides a running session", '    if (row.wanted) value = wanted ?', '    if (row.wanted || !wanted) value = wanted ?', "the boot setting changes no row"],
    ["an answer outside the contract reads as a state", "    if (row === undefined) return failure;", '    if (row === undefined) return { tone: "ok", text: "Running", hint: "Planted." };', "outside the contract"],
    ["the package's failure line is dropped", 'var hint = row.detail ? (result.detail !== "" ? result.detail : SESSION_FAILED)', "var hint = row.detail ? SESSION_FAILED", "the package's own line is shown"],
    ["the unapplied selection is not shown", "    if (result.unapplied !== undefined) lines.push(SESSION_BLOCKS[result.unapplied].hint);", "", "a selection that failed its check"],
    ["names too long for a hint are published", "hint === \"\" || hint.length > SESSION_HINT_MAX ?", "hint === \"\" ?", "the manifest judge accepts the row"],
    ["the model line is dropped", 'if (running.model !== null) lines.push("Model: " + running.model);', "", "the model and since lines"],
    ["a stopped session shows its model", 'var live = result !== null && result.kind === "answer" && sessionLive(result.state);', 'var live = result !== null && result.kind === "answer";', "a session that does not live shows neither"],
    ["a starting session is not live", 'var SESSION_LIVE = ["running", "starting", "handing-over"];', 'var SESSION_LIVE = ["running", "handing-over"];', "the states of a session that lives"],
    ["the session field draws while the setting is off", "return wanted && role === \"main\" ? SESSION_MODES : [];", "return role === \"main\" ? SESSION_MODES : [];", "the session field while the setting is false"],
    ["a satellite shows the session row", "if (result === null || role !== \"main\") return { hidden: true };", "if (result === null) return { hidden: true };", "no session row on a satellite"],
    ["a home that holds no role reads unknown", 'if (ROLE_HELD_NOWHERE.indexOf(reach.cause) !== -1) return "main";', 'if (ROLE_HELD_NOWHERE.indexOf(reach.cause) !== -1) return "unknown";',
        "a home that cannot hold a role: no-home: the role"],
    ["a satellite offers the boot session", "return wanted && role === \"main\" ? SESSION_MODES : [];", "return wanted ? SESSION_MODES : [];", "Session at boot offers nothing on a satellite"],
    ["the no-home hint names its Settings path", '"no-home": { text: "Optional", hint: "Choose a [Home folder](page:vgs.jarvis/Settings/home) first" }',
        '"no-home": { text: "Optional", hint: "Choose a [Settings > Jarvis > Home folder](page:vgs.jarvis/Settings) first" }', "no-home: the hint is one sentence that links the Home folder field"],
    ["the no-home hint repeats the Instructions badge", '"no-home": { text: "Optional", hint: "Choose a [Home folder](page:vgs.jarvis/Settings/home) first" }',
        '"no-home": { text: "Optional", hint: "Jarvis needs a home folder: choose one in [Home folder](page:vgs.jarvis/Settings/home)" }', "no-home: the hint is one sentence that links the Home folder field"],
    ["the no-home hint has more than one sentence", '"no-home": { text: "Optional", hint: "Choose a [Home folder](page:vgs.jarvis/Settings/home) first" }',
        '"no-home": { text: "Optional", hint: "Jarvis cannot start. Choose a [Home folder](page:vgs.jarvis/Settings/home) first" }', "no-home: the hint is one sentence that links the Home folder field"],
    ["a choice not made reads as a fault", "var SESSION_CHOICES = [\"no-account\", \"not-app\", \"no-home\", \"not-set-up\"];", "var SESSION_CHOICES = [];", "the tone and the action"],
    ["boot choices read as optional", '!wanted && SESSION_CHOICES.indexOf(result.block)', 'SESSION_CHOICES.indexOf(result.block)', "no-account: the tone and the action"],
    ["a missing package reads optional", "var SESSION_CHOICES = [\"no-account\", \"not-app\", \"no-home\", \"not-set-up\"];", "var SESSION_CHOICES = [\"no-account\", \"not-app\", \"no-home\", \"not-set-up\", \"package\"];", "package: the tone and the action"],
    ["a Ready summary ignores the session", "    if (setup.tone !== \"ok\" || !Object.prototype.hasOwnProperty.call(SESSION_FAULTS, session.tone)) return setup;",
        "    return setup;", "one judgement of the session"],
    ["the session drops the summary's caution", 'hint: setup.hint === undefined ? fault : joinedHint([setup.hint, fault])', "hint: fault",
        "keeps the summary and its caution"],
    ["the session's fault runs on from the summary's caution", 'hint: setup.hint === undefined ? fault : joinedHint([setup.hint, fault])', 'hint: setup.hint === undefined ? fault : setup.hint + " " + fault', "keeps the summary and its caution"],
    ["a summary that is not ready names the session", 'if (setup.tone !== "ok" || !', "if (!", "the summary is readiness's own"],
    ["the session warning links Details", "var SESSION_FAULT = \"[Jarvis in the terminal cannot start](page:vgs.jarvis/Settings/sessionStart)\";", "var SESSION_FAULT = \"[Jarvis in the terminal cannot start](page:vgs.jarvis/Details)\";", "the session hint links its row"],
    ["the missing tmux hint links its tool", '[Install tmux](page:vgs.jarvis/Settings/tool:tmux) first" }', '[Install tmux](page:vgs.jarvis/Details) first" }', "the session hint links its row"],
    ["a one-sentence hint ends with a full stop", '"brain=models-reading": "Jarvis is loading the models",', '"brain=models-reading": "Jarvis is loading the models.",', "ends as the copy rule says"],
    ["a longer hint leaves its last full stop off", 'Add a key with Add API key to use an AI model."', 'Add a key with Add API key to use an AI model"',
        "ends as the copy rule says"],
    ["the stopped notice takes the hint's one sentence as it is", "message: sentence(problem.action),", "message: problem.action,", "notice's message ends as a sentence"],
    ["joined hints run on with no full stop between them", "hints.map(sentence).join", "hints.join", "keeps the summary and its caution, a sentence of its own"],
    ["Local writes a key", "    if (voice === null) return null;\n", "", "Local"],
    ["a late drift result shows for another home", 'return message !== null && current !== "" && message.home === current ? message.drift.kind : "none";', 'return message !== null ? message.drift.kind : "none";', "a late result for an old home"],
    ["the fleet row ignores the main computer", "return Object.assign({}, value, { action: homeSetupRoute(main) });", 'return Object.assign({}, value, { action: "setup" });', "beside a main: the route the row offers"],
    ["the fleet row offers setup before the home is ready", '    if (!homeReady) return { tone: "info", text: "Needs a home folder", available: false, hint: FLEET_HOME_FIRST };\n', "", "beside a Home folder to do: the route the row offers"],
    ["a package kendex never installed ignores the main computer", "var route = homeSetupRoute(main === true);", 'var route = "setup";', "a package kendex never installed beside a main: the home's setup route"],
    ["a current reading keeps a failed run's cause", 'if (value.hidden === true || value.tone === "ok" || home.kind !== "ready"', 'if (value.hidden === true || home.kind !== "ready"', "only a failed Repair of a kendex package names its cause"],
    ["a reading that is no answer drops a failed run's cause", 'if (value.hidden === true || value.tone === "ok" || home.kind !== "ready"', 'if (value.hidden === true || value.tone !== "warning" || home.kind !== "ready"', "names its cause, until a current reading"],
    ["an unknown reading reads as current", '    unknown: { tone: "warning", text: COULD_NOT_CHECK,', '    unknown: { tone: "ok", text: "Up to date",', "unknown: "],
    ["Could not check names no fix", '    unknown: { tone: "warning", text: COULD_NOT_CHECK, hint: SOURCE_REFRESH,', '    unknown: { tone: "warning", text: COULD_NOT_CHECK, hint: "kendex could not check",', "unknown: the row names kendex's fix"],
    ["behind offers no Update", 'text: "Update available", action: true },', 'text: "Update available" },', "behind: the action the row offers"],
    ["a missing kendex reads as current", '    "kendex-missing": { tone: "warning", text: COULD_NOT_CHECK,', '    "kendex-missing": { tone: "ok", text: "Up to date",', "kendex-missing: the row's reading"],
    ["a missing kendex links no tools", '"kendex-missing": { tone: "warning", text: COULD_NOT_CHECK, hint: TOOLS_HINT,', '"kendex-missing": { tone: "warning", text: COULD_NOT_CHECK, hint: SOURCE_REFRESH,', "kendex-missing: the row links the required tools"],
    ["a satellite reply row hides where it is set", '        if (copy !== null) row.secondary = "Set on the main computer";\n', "", "a satellite: the reply choices say where they are set"],
    ["a satellite package row offers Update", "    if (copy === null) return value;\n    value.action = false;\n", "    if (copy === null) return value;\n", "on a satellite: the action the row offers"],
    ["the Home folder reads Done without a selection", 'if (home && home.kind === "empty") return { tone: "info", text: "No folder chosen", available: false,', 'if (false) return { tone: "info", text: "No folder chosen", available: false,', "no Home folder: the three rows agree"],
    ["an empty file offers no Edit", 'text: "Your instructions are empty", hint: "Choose Edit to write them", action: true }', 'text: "Your instructions are empty", hint: "Choose Edit to write them", available: false }', "an empty file"],
    ["a folder that is no home offers no Set up", '    "home=not-set-up": { setup: true },\n', "", "home=not-set-up"],
    ["a main's home is never offered", 'return homeSetupRoute(main) === "clone" ? { tone: "warning", text: TO_DO, action: "clone", hint: HOME_CLONE }', 'return false ? { tone: "warning", text: TO_DO, action: "clone", hint: HOME_CLONE }', "beside a main: the step's action"],
    ["a folder that is no home is a session fault", 'var SESSION_CHOICES = ["no-account", "not-app", "no-home", "not-set-up"];', 'var SESSION_CHOICES = ["no-account", "not-app", "no-home"];', "not-set-up: the tone and the action"]
];

const source = fs.readFileSync(file, "utf8");
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "jarvis-setup-gate-control-"));
try {
    const microphoneAction = path.join(path.dirname(file), "tui/check-microphone.sh");
    verifyMicrophoneAction(microphoneAction, temp);
    const wrongAction = path.join(temp, "wrong-microphone-action.sh");
    fs.writeFileSync(wrongAction, fs.readFileSync(microphoneAction, "utf8").replace("invoke check-microphone", "invoke talk-down"));
    assert.throws(() => verifyMicrophoneAction(wrongAction, temp), assert.AssertionError);
    console.log("test-jarvis-setup-gate: control=microphone-action-target rejected=true");
    const editAction = path.join(path.dirname(file), "tui/edit-instructions.sh");
    verifyEditAction(editAction, temp);
    console.log("test-jarvis-setup-gate: case=edit-screen passed=true");
    for (const [name, script, verify, needle, replacement] of [
        ["edit-editor-status", editAction, verifyEditAction, 'vgs_tui_edit "$file"', 'vgs_tui_edit "$file" || true'],
        ["edit-close-prompt", editAction, verifyEditAction, "trap 'status=$?; [[ $status == 0 ]] || vgs_tui_close_prompt \"$status\"' EXIT\n", ""]
    ]) {
        const source = fs.readFileSync(script, "utf8");
        assert.equal(source.split(needle).length, 2, name + " mutation match");
        const copy = path.join(temp, name + ".sh");
        fs.writeFileSync(copy, source.replace(needle, replacement));
        assert.throws(() => verify(copy, temp), assert.AssertionError, name + " must turn red");
        console.log("test-jarvis-setup-gate: control=" + name + " rejected=true");
    }
    // The Voice field offers the voices Jarvis publishes, the first standing
    // for the unset voice, keeps the configured voice while none are
    // published, and draws nothing then. Each offer carries its own id, the
    // voice its speaker plays, also the first offer that stands for the
    // unset voice; a stored voice no offer holds plays nothing.
    const voiceOffers = [{ label: "Alloy, American English, female", value: "af_alloy" }, { label: "Heart, American English, female", value: "af_heart" }];
    assert.deepEqual(JSON.parse(JSON.stringify(judge.settingChoices(manifest, { voices: voiceOffers }, { ...manifest.settings, voice: "af_heart" }).voice)),
        [{ label: "Alloy, American English, female", value: "", offer: "af_alloy" }, { label: "Heart, American English, female", value: "af_heart", offer: "af_heart" }]);
    assert.deepEqual(JSON.parse(JSON.stringify(judge.settingChoices(manifest, { voices: voiceOffers }, manifest.settings).voice)).map(row => row.offer),
        ["af_alloy", "af_heart"], "under the default voice the first offer plays its own voice");
    assert.deepEqual(JSON.parse(JSON.stringify(judge.settingChoices(manifest, { voices: voiceOffers }, { ...manifest.settings, voice: "af_gone" }).voice)).map(row => row.offer),
        ["af_alloy", "af_heart", undefined], "a stored voice no offer holds plays nothing");
    assert.deepEqual(JSON.parse(JSON.stringify(judge.settingChoices(manifest, { voices: [] }, { ...manifest.settings, voice: "af_heart" }).voice)), [],
        "no published voices draw no Voice field, and the setting is not written");
    console.log("test-jarvis-setup-gate: case=voice-field passed=true");
    const serviceSource = fs.readFileSync(serviceFile, "utf8");
    verifyDictationStart(serviceSource);
    verifyDictationUpdate(serviceSource);
    // Its controls: a judge that opens the key editor beside a stored key,
    // and a choice handler that opens the download beside the editor.
    const gateSource = fs.readFileSync(file, "utf8");
    const staleGuard = "Date.parse(run.endedAt) >= started";
    assert.equal(gateSource.split(staleGuard).length, 2, "one local model completion guard");
    const staleCopy = path.join(temp, "stale-model-SetupGate.js");
    fs.writeFileSync(staleCopy, gateSource.replace(staleGuard, "true"));
    assert.throws(() => verifyLocalModelCompletion(load(staleCopy)), assert.AssertionError,
        "a previous setup must not change the model on startup");
    console.log("test-jarvis-setup-gate: control=stale-model-completion rejected=true");
    const keyNeedle = "keys !== undefined && voiceKeys(keys, voice).length === 0) return \"key-editor\";";
    assert.equal(gateSource.split(keyNeedle).length, 2, "the key editor control's text occurs once");
    const keyCopy = path.join(temp, "voice-key-window-SetupGate.js");
    fs.writeFileSync(keyCopy, gateSource.replace(keyNeedle, "keys !== undefined) return \"key-editor\";"));
    assert.throws(() => verifyVoiceChoices(load(keyCopy), serviceSource), assert.AssertionError, "a stored key keeps the key editor closed");
    console.log("test-jarvis-setup-gate: control=voice-key-window rejected=true");
    const bothNeedle = '            keyEditor.providerNeedsKey(previous);\n            return;';
    assert.equal(serviceSource.split(bothNeedle).length, 2, "the one-step control's text occurs once");
    assert.throws(() => verifyVoiceChoices(load(file), serviceSource.replace(bothNeedle,
        '            keyEditor.providerNeedsKey(previous);\n            if (Gate.localVoiceChosen(previous, value, localTier.reading)) localTier.setUp();\n            return;')),
        assert.AssertionError, "one choice starts one step");
    console.log("test-jarvis-setup-gate: control=voice-one-window rejected=true");
    console.log("test-jarvis-setup-gate: case=dictation-start passed=true");
    for (const [label, needle, replacement] of [
        ["dictation-start-unwaited", 'observing ? !observed : state.phase === "unread"', "observing && !observed"],
        ["dictation-before-observation", 'state.phase === phase && state.holder', "state.holder"],
        ["dictation-foreign-holder", 'state.holder === (phase === "idle" ? "" : shell.manifest.id)', "true"],
        ["dictation-start-locked", 'lockObservation() ? "refused: locked" : ', ""]]) {
        assert.equal(serviceSource.split(needle).length, 2, label + ": the text to replace must occur once");
        assert.throws(() => verifyDictationStart(serviceSource.replace(needle, replacement)), assert.AssertionError, label + " must turn red");
        console.log("test-jarvis-setup-gate: control=" + label + " rejected=true");
    }
    {
        const needle = '        values.setupVoice = Gate.dictationSetup(values.setupVoice, dictationState);\n';
        assert.equal(serviceSource.split(needle).length, 2, "the configured-part publication control text occurs once");
        const copy = path.join(temp, "dictation-setup-unpublished-Service.qml");
        fs.writeFileSync(copy, serviceSource.replace(needle, ""));
        assert.throws(() => verifyDictation(load(file), fs.readFileSync(copy, "utf8")), assert.AssertionError,
            "control: bypassing core setup publication must omit the configured names");
        console.log("test-jarvis-setup-gate: control=dictation-setup-unpublished rejected=true");
    }
    // The service publishes each row from its own facts.
    for (const [label, needle, replacement, check] of [
        ["elevenlabs-row-offers-unread", "answer: setupAnswer, voices: voiceOffers }", "answer: setupAnswer, voices: 0 }", verifyElevenLabsRow],
        ["elevenlabs-row-key-unread", "keys: accountReader.voiceKeys, account: shell.settings.voiceAccount", "keys: [], account: shell.settings.voiceAccount", verifyElevenLabsRow],
        ["home-editor-no-recheck", 'if (homeEditEndedAt !== null) hello()', 'if (false && homeEditEndedAt !== null) hello()', verifyHomeActions],
        ["home-path-not-invalidated", 'homePathRead = { kind: selectedHome === "" ? "empty" : "reading" };', 'if (false) homePathRead = { kind: selectedHome === "" ? "empty" : "reading" };', verifyHomeActions],
        ["home-path-stale", 'if (homePathProbe.selected !== selectedHome) { resolveHomePath(); return; }', 'if (false && homePathProbe.selected !== selectedHome) { resolveHomePath(); return; }', verifyHomeActions],
        ["home-path-failed-accepted", 'homePathRead = homePathProbe.code === 0 && !homePathProbe.timedOut', 'homePathRead = true || homePathProbe.code === 0 && !homePathProbe.timedOut', verifyHomeActions],
        ["repeated-interruption-notice", "if (interruptionNoticed) return;", "if (false) return;", verifyInterruptionNotice],
        ["voice-route-fixed", 'Gate.voiceRoute(voiceProvider, Providers.cloudVoice(voiceProvider))', 'Gate.voiceRoute("local", null)', verifyVoiceRoute],
        ["edit-ipc-unregistered", 'shell.ipc.handle("instructions-file", () => instructionsFile());', 'shell.ipc.handle("notes-file", () => instructionsFile());', verifyHomeActions],
        ["drift-unbound", "Gate.packageStep(Gate.driftKind(driftShown, homeMessage.current),", 'Gate.packageStep(driftShown === null ? "none" : driftShown.drift.kind,', verifyHomeDrift],
        // The defect the Jarvis package row removes: a package reading that
        // turns the Home folder step to To do.
        ["update-turns-home-to-do", "        values.setupPackage = Gate.packageStep(",
            '        values.setupHome = Object.assign({}, values.setupHome, { tone: "warning", text: "Not set up" });\n        values.setupPackage = Gate.packageStep(', verifyHomeDrift],
        ["replies-unbound", "repliesShown !== null && repliesShown.home === homeMessage.current ? repliesShown.replies : null", "repliesShown !== null ? repliesShown.replies : null", verifyRepliesRows],
        ["drift-settings-open-unasked", "onSettingsViewedChanged: if (settingsViewed) askDrift()", "onSettingsViewedChanged: if (settingsViewed) void 0", verifyHomeDrift],
        ["drift-any-page-open", "onPageViewedChanged: if (pageViewed) hello()", "onPageViewedChanged: if (pageViewed) { hello(); askDrift(); }", verifyHomeDrift],
        ["drift-any-tab", 'readonly property bool settingsViewed: shell !== null && shell.status.viewedTab === "Settings"', "readonly property bool settingsViewed: shell !== null && shell.status.viewed", verifyHomeDrift],
        ["drift-update-unasked", "onRecheck: { root.hello(); root.askDrift(); }", "onRecheck: { root.hello(); }", verifyHomeDrift],
        ["drift-before-ready", 'if (!driftWanted || shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running) return;', "if (!driftWanted || shell === null) return;", verifyHomeDrift]]) {
        assert.equal(serviceSource.split(needle).length, 2, label + ": the text to replace must occur once");
        assert.throws(() => check(load(file), serviceSource.replace(needle, replacement)), assert.AssertionError, label + " must turn red");
        console.log("test-jarvis-setup-gate: control=" + label + " rejected=true");
    }
    {
        const entry = "function intent(name) {";
        assert.equal(serviceSource.split(entry).length, 2, "one voice intent entry");
        const withDrift = serviceSource.replace(entry, entry + '\n        if (name === "talk-down") askDrift();');
        assert.throws(() => verifyHomeDrift(load(file), withDrift),
            error => error instanceof assert.AssertionError && error.message.includes("talk-down: a Voice start asks for no drift reading"),
            "a drift request on Talk must fail the voice-start assertion");
        console.log("test-jarvis-setup-gate: control=drift-at-voice-start rejected=true");
    }
    verifyDiagnosticSeverity(serviceSource);
    {
        const needle = String.raw`root.lastDiagnostic = line.replace(/ time=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/, "");`;
        assert.equal(serviceSource.split(needle).length - 1, 1);
        assert.throws(() => verifyDiagnosticSeverity(serviceSource.replace(needle, "root.lastDiagnostic = line;")),
            error => error instanceof assert.AssertionError && error.actual === "daemon-exit" && error.expected === "node-too-old",
            "removing metadata separation must break the typed Node startup diagnosis");
        console.log("test-jarvis-setup-gate: control=diagnostic-time-payload rejected=true");
    }
    verifyHomeSwitch(serviceSource);
    console.log("test-jarvis-setup-gate: case=home-switch passed=true");
    const consoleText = fs.readFileSync(path.join(path.dirname(file), "Console.qml"), "utf8");
    for (const [label, needle, replacement] of [
        ["console-talk-link", "page:vgs.jarvis/Settings/Keys", "page:vgs.jarvis/Settings"],
        ["console-talk-mode", "return message + (hold ?", "return message + (true ?"]]) {
        assert.equal(consoleText.split(needle).length, 2, label + ": the text to replace occurs once");
        assert.throws(() => verifyConsoleTalk(consoleText.replace(needle, replacement)), assert.AssertionError, label + " must turn red");
        console.log("test-jarvis-setup-gate: control=" + label + " rejected=true");
    }
    {
        const needle = 'notice({ title: "Home folder not changed",';
        assert.equal(serviceSource.split(needle).length, 2);
        const changed = serviceSource.replace(needle, 'false && ' + needle);
        const copy = path.join(temp, "home-switch-no-notice.qml");
        fs.writeFileSync(copy, changed);
        assert.throws(() => verifyHomeSwitch(fs.readFileSync(copy, "utf8")), assert.AssertionError);
        console.log("test-jarvis-setup-gate: control=home-switch-notice rejected=true");
    }
    const accountsSource = fs.readFileSync(accountsFile, "utf8");
    const startSource = fs.readFileSync(path.join(path.dirname(file), "SessionStart.qml"), "utf8");
    {
        const needle = "roleReading !== null && roleReading.home === home";
        assert.equal(startSource.split(needle).length, 2, "the role's Home check matches once");
        const stale = startSource.replace(needle, "roleReading !== null");
        assert.throws(() => verifySessionRole(load(file), stale),
            error => error instanceof assert.AssertionError && error.message.includes("selecting a Home waits for that Home's role"));
    }
    for (const [label, needle, replacement, failure] of [
        ["session-boot-block-log", '            warn(current.verb + "=" + ', '            false && warn(current.verb + "=" + ', "no-account: boot true log"],
        ["session-start-diagnosis", 'if (current.verb === "status" && wanted && startFailure !== null', 'if (false && current.verb === "status" && wanted && startFailure !== null', "no-account / stopped status"],
        ["session-start-diagnosis-clearing", 'if (current.verb !== "status" || (answer.kind === "answer" && answer.state !== "stopped")) startFailure = null;',
            'if (false && (current.verb !== "status" || (answer.kind === "answer" && answer.state !== "stopped"))) startFailure = null;', "no-account / fresh package block / next stopped"],
        ["session-boot-choice-clearing", 'if (!wanted) startFailure = null;', 'if (false && !wanted) startFailure = null;', "no-account / boot choice / back on"],
        ["session-automatic-retry", 'attempt !== null && !attempt.retried', 'false && attempt !== null && !attempt.retried', "launch-failed / build: automatic start"],
        ["session-read-only", 'answer.startAttempt === true && !current.superseded', '(answer.startAttempt === true || current.verb !== "status") && !current.superseded', "build: a read of an earlier failure starts nothing"],
        ["session-retry-allowance", '!attempt.retried && ', '', "the second answer launches no third attempt"],
        ["session-follow-bound", 'Date.now() >= following.until', 'false', "the launch follow ends at its bound"],
        ["session-repaired-placement", '(answer.block === "no-account" || answer.block === "not-app")', '(true || answer.block === "no-account" || answer.block === "not-app")', "repair re-probes package"]
    ]) {
        assert.equal(startSource.split(needle).length, 2, label + ": the mutation matches once");
        assert.throws(() => verifySessionAnswers(load(file), startSource.replace(needle, replacement)),
            error => error instanceof assert.AssertionError && error.message.includes(failure), label + " rejects its planted defect");
        console.log("test-jarvis-setup-gate: control=" + label + " rejected=true");
    }
    const localRuntimeSource = fs.readFileSync(localRuntimeFile, "utf8");
    {
        // A failed check read as an answer keeps the text the guard reads.
        const needle = '        if (code !== 0) return Gate.checkFailure("failed", entry);';
        assert.equal(localRuntimeSource.split(needle).length, 2);
        assert.throws(() => verifyCheckedReader(load(file), localRuntimeSource.replace(needle, "        if (code > 0) code = 0;\n" + needle)),
            error => error instanceof assert.AssertionError && error.message.startsWith("a check that exits non-zero: the reader's value"),
            "a reader that reads a failed check as an answer turns red");
        console.log("test-jarvis-setup-gate: control=LocalRuntime.qml check=failed-check-read rejected=true");
    }
    for (const [label, needle, replacement = "", matches = 1] of [["voice-step-republish-dropped", "            if (!localRuntime.republish()) return false;\n", "            if (false && !localRuntime.republish()) return false;\n"],
        ["voice-step-unstored", "            voiceStep = values.setupVoice;\n"],
        ["session-summary-unjudged", "        values.setup = Gate.sessionSummary(values.setup, Gate.sessionStart(shell.settings.startAtBoot, sessionStart.result, role));\n"],
        ["session-answer-unpublished", "; onResultChanged: root.publishShellSetup()"],
        ["tier-reading-unpublished", "; onReadingChanged: root.publishShellSetup()"],
        ["talk-name-unpublished", "onSpelledTalkChanged: Qt.callLater(root.publishShellSetup)", "onSpelledTalkChanged: Qt.callLater(() => {})"],
        ["talk-name-snapshot", "View.spelledKeys(effectiveKeys, ShortcutLabels.shortcutText).talk", "null"],
        ["talk-publisher-ignores-name", "Gate.talkHint(shell.settings.holdToTalk, spelledTalk)", 'Gate.talkHint(shell.settings.holdToTalk, "Super+J")'],
        // publishShellSetup and its actual publishSetup callee both refuse
        // the released shell. Remove the behavior across that call chain,
        // not only the outer guard whose callee still protects the input.
        ["talk-queued-after-release", "if (shell === null) return false;", "if (false) return false;", 2]]) {
        assert.equal(serviceSource.split(needle).length, matches + 1, label + ": every owner control target occurs");
        const changed = serviceSource.split(needle).join(replacement);
        assert.notEqual(changed, serviceSource, label + ": the control changes its source");
        assert.throws(() => verifyVoiceStepRepublish(load(file), changed), assert.AssertionError, label + " must turn red");
        console.log("test-jarvis-setup-gate: control=" + label + " rejected=true");
    }
    for (const [target, original, needle, replacement] of [
        ["Service.qml", serviceSource, 'values.setupModel = Gate.modelStep(values.setupModel, shell.status.values["keys"], accountReader.modelAccess);', 'values.setupModel = values.setupModel;'],
        ["Accounts.qml", accountsSource, 'modelAccess = Gate.accountAccess(value.accounts);', 'modelAccess = { kind: "absent" };']
    ]) {
        assert.equal(original.split(needle).length, 2);
        const changed = original.replace(needle, replacement);
        assert.notEqual(changed, original);
        const copy = path.join(temp, target);
        fs.writeFileSync(copy, changed);
        let failure = null;
        try { verifyModelConsumers(load(file), target === "Service.qml" ? fs.readFileSync(copy, "utf8") : serviceSource,
            target === "Accounts.qml" ? fs.readFileSync(copy, "utf8") : accountsSource); }
        catch (error) { failure = error; }
        assert.ok(failure instanceof assert.AssertionError);
        assert.equal(failure.check, "setup-model-action");
        console.log("test-jarvis-setup-gate: control=" + target + " check=setup-model-action rejected=true");
    }
    const manifestFile = path.join(path.dirname(file), "manifest.json");
    for (const [target, original, needle, replacement] of [
        ["Service.qml", serviceSource, "voiceProvider: provider, dictation", 'voiceProvider: "local", dictation'],
        ["Accounts.qml", accountsSource, "voiceKeys = value.voiceAccounts;", "voiceKeys = [];"],
        ["Accounts.qml", accountsSource, "voiceKeys = undefined;", "voiceKeys = [];"],
        ["Accounts.qml", accountsSource, 'const chosen = pending || voiceCleared && shell.settings.voiceAccount === "" ? null : Gate.voiceChoice(keys, voice, shell.settings.voiceAccount);', "const chosen = null;"],
        ["Accounts.qml", accountsSource, "const voiceChoices = Gate.voiceKeys(keys, voice);", 'const voiceChoices = keys.filter(key => key.provider === "openai").map(key => ({ value: key.value, label: key.label }));'],
        ["Accounts.qml", accountsSource, "providers = value.providers;", "providers = {};"],
        ["Accounts.qml", accountsSource, "providers = {};", "providers = providers;"],
    ]) {
        assert.equal(original.split(needle).length, 2);
        let failure = null;
        try { verifyVoice(load(file), target === "Service.qml" ? original.replace(needle, replacement) : serviceSource,
            target === "Accounts.qml" ? original.replace(needle, replacement) : accountsSource); }
        catch (error) { failure = error; }
        assert.ok(failure instanceof assert.AssertionError, target + " " + needle + ": " + failure);
        assert.equal(failure.check, "voice-default");
        console.log("test-jarvis-setup-gate: control=" + target + " check=voice-default rejected=true");
    }
    const voiceManifestControls = [
        ["voice-default", raw => {
            assert.equal(raw.settings.voiceProvider, "local");
            raw.settings.voiceProvider = "realtime";
        }],
        ["gemini-option", raw => withoutProvider(raw, "gemini")],
        ["elevenlabs-option", raw => withoutProvider(raw, "elevenlabs")],
        ["key-hint", raw => {
            assert.equal(raw.schema.voiceAccount.description, undefined);
            raw.schema.voiceAccount.description = "Choose the key of the company that runs the cloud voice";
        }],
        ["key-add-choice-omitted", raw => {
            assert.equal(typeof raw.schema.voiceAccount.addChoice, "object");
            delete raw.schema.voiceAccount.addChoice;
        }],
        ["voice-service-help-omitted", raw => {
            assert.equal(typeof raw.schema.voiceProvider.info, "string");
            delete raw.schema.voiceProvider.info;
        }],
        ["voice-preview-omitted", raw => {
            assert.equal(raw.schema.voice.preview, true);
            delete raw.schema.voice.preview;
        }]
    ];
    for (const [label, change] of voiceManifestControls) {
        const readFile = fs.readFileSync;
        const copy = path.join(temp, label + "-manifest.json");
        fs.writeFileSync(copy, changedManifest(readFile(manifestFile, "utf8"), change));
        let failure = null;
        fs.readFileSync = (name, ...rest) => readFile(name === manifestFile ? copy : name, ...rest);
        try { verifyVoice(load(file), serviceSource, accountsSource); }
        catch (error) { failure = error; }
        finally { fs.readFileSync = readFile; }
        assert.ok(failure instanceof assert.AssertionError, label + ": the manifest control must fail an assertion: " + failure);
        assert.equal(failure.check, "voice-default", label + ": the intended voice check rejects the change");
        console.log("test-jarvis-setup-gate: control=manifest.json case=" + label + " check=voice-default rejected=true");
    }
    // The model and effort choice and its list read: one rule at a time.
    const providersSource = fs.readFileSync(providersFile, "utf8");
    const CHOICE_CONTROLS = [
        ["AccountProviders.js", 'var PREFERRED_MODELS = ["claude-fable-5-1", "claude-opus-5-5"];', 'var PREFERRED_MODELS = ["claude-opus-5-5", "claude-fable-5-1"];'],
        ["AccountProviders.js", 'var PREFERRED_MODELS = ["claude-fable-5-1", "claude-opus-5-5"];', 'var PREFERRED_MODELS = ["claude-fable-5-1"];'],
        ["AccountProviders.js", 'var PREFERRED_EFFORT = "high";', 'var PREFERRED_EFFORT = "medium";'],
        ["AccountProviders.js", '.replace(/\\[[^\\]]*\\]$/, "")', ""],
        ["AccountProviders.js", '.replace(/\\./g, "-")', ""],
        ["AccountProviders.js", "var first = preferred && offer.efforts.indexOf(PREFERRED_EFFORT) !== -1 ? PREFERRED_EFFORT", "var first = preferred ? PREFERRED_EFFORT"],
        ["AccountProviders.js", ": offer.efforts.indexOf(offer.effort) !== -1 ? offer.effort : OWN_EFFORT;", ": OWN_EFFORT;"],
        ["AccountProviders.js", "var ordered = preferred === null ? offers\n        : [preferred].concat(offers.filter(function (offer) { return offer !== preferred; }));", "var ordered = offers;"],
        ["AccountProviders.js", 'var chosen = ordered.filter(function (offer) { return settings.model === "" || offer.value === settings.model; })[0];', "var chosen = ordered[0];"],
        ["AccountProviders.js", "if (chosen === undefined) return { model: settings.model, effort: settings.effort, models: models, shown: settings.model, efforts: one(settings.effort) };", "if (chosen === undefined) chosen = ordered[0];"],
        ["AccountProviders.js", "if (chosen === undefined) return { model: settings.model, effort: settings.effort, models: models, shown: settings.model, efforts: one(settings.effort) };",
            "if (chosen === undefined) return { model: settings.model, effort: settings.effort, models: models, shown: settings.model, efforts: [] };"],
        ["AccountProviders.js", "var effort = efforts.some(function (level) { return level.value === settings.effort; }) ? settings.effort", 'var effort = settings.effort !== "" ? settings.effort'],
        ["AccountProviders.js", 'effort: effort === OWN_EFFORT ? "" : effort,', "effort: effort,"],
        ["AccountProviders.js", "PREFERRED_MODELS.some(function (id) { return namesModel(chosen.value, id); })", "chosen === ordered[0]"],
        ["AccountProviders.js", 'return level === OWN_EFFORT ? "Model default"', 'return level === OWN_EFFORT ? "default"'],
        ["AccountProviders.js", "Object.prototype.hasOwnProperty.call(EFFORT_LABELS, level) ? EFFORT_LABELS[level]", "false ? EFFORT_LABELS[level]"],
        ["AccountProviders.js", 'var failed = listed.kind === "failed";', 'var failed = listed.kind !== "none";'],
        ["AccountProviders.js", 'var mark = failed ? " (list not read)" : "";', 'var mark = "";'],
        ["AccountProviders.js", ': failed && !local ? [{ label: "App default" + mark, value: OWN_MODEL }] : [];', ': true ? [{ label: "App default" + mark, value: OWN_MODEL }] : [];'],
        ["AccountProviders.js", ': failed && !local ? [{ label: "App default" + mark, value: OWN_MODEL }] : [];', ": [];"],
        ["AccountProviders.js", "var runs = failed ? unlistedChoice(settings, provider) : settings;", "var runs = settings;"],
        ["AccountProviders.js", "var runs = failed ? unlistedChoice(settings, provider) : settings;", "var runs = unlistedChoice(settings, provider);"],
        ["AccountProviders.js", 'return effort === "" ? [] : [{ label: effortLabel(effort), value: effort }];', "return [{ label: effort, value: effort }];"],
        ["AccountProviders.js", 'if (offers.length === 0) return { model: settings.model, effort: settings.effort, models: [], shown: "", efforts: [] };', ""],
        ["AccountProviders.js", 'if (offers.length === 0) return { model: settings.model, effort: settings.effort, models: [], shown: "", efforts: [] };', 'if (offers.length === 0) return { model: "", effort: "", models: [], shown: "", efforts: [] };'],
        ["AccountProviders.js", 'var PREFERRED_PROGRAM = "claude";', 'var PREFERRED_PROGRAM = "codex";'],
        ["AccountProviders.js", 'var model = settings.model !== "" ? "" :', "var model ="],
        ["AccountProviders.js", ": listedKeyModel(provider);", ': "";'],
        ["AccountProviders.js", "effort: settings.effort || PREFERRED_EFFORT };", "effort: PREFERRED_EFFORT };"],
        ["AccountProviders.js", "effort: settings.effort || PREFERRED_EFFORT };", "effort: settings.effort };"],
        ["Service.qml", "Providers.unlistedChoice(shell.settings, accountReader.providers[shell.settings.brain])),", "{}),"],
        ["Service.qml", "        delete settings.localTier;\n", ""],
        ["Service.qml", "Providers.unlistedChoice(shell.settings, accountReader.providers[shell.settings.brain])),", 'Providers.unlistedChoice(shell.settings, "claude")),'],
        ["Accounts.qml", "shell.settings, list, providers[brain])", "shell.settings, list)"],
        ["Accounts.qml", 'readonly property string wanted: shell !== null && (shell.status.viewed || consoleShown) ? brain : ""', "readonly property string wanted: brain"],
        ["Accounts.qml", "const changed = seenBrain !== null && seenBrain !== brain && shell.status.viewed;", "const changed = seenBrain !== null && seenBrain !== brain;"],
        ["Accounts.qml", "const changed = seenBrain !== null && seenBrain !== brain && shell.status.viewed;", "const changed = seenBrain !== brain && shell.status.viewed;"],
        ["Accounts.qml", "const changed = seenBrain !== null && seenBrain !== brain && shell.status.viewed;", "const changed = false;"],
        ["Accounts.qml", "        seenBrain = brain;\n", ""],
        ["Accounts.qml", "        Qt.callLater(save);\n", ""],
        ["Accounts.qml", "        Qt.callLater(save);\n", "        save();\n"],
        ["Accounts.qml", 'readonly property var list: listed.brain === brain ? listed : ({ kind: "none" })', "readonly property var list: listed"],
        ["Accounts.qml", 'list.kind === "read" && fills ? choice : shell.settings;', "shell.settings;"],
        ["Accounts.qml", "if (wanted[key] !== shell.settings[key] && shell.configure.set", "if (shell.configure.set"],
        ["Accounts.qml", "            lister.again = true;\n", "            lister.again = true;\n            lister.running = false;\n"],
        ["Accounts.qml", "            root.readList(fresh);\n", ""],
        ["Accounts.qml", 'if (wanted === "" || listed.brain === wanted && listed.kind !== "none" && !again) return;', 'if (wanted === "") return;'],
        ["Accounts.qml", 'if (wanted === "" || listed.brain === wanted && listed.kind !== "none" && !again) return;', 'if (wanted === "" || listed.brain === wanted && listed.kind !== "none") return;'],
        ["Accounts.qml", 'if (wanted === "" || listed.brain === wanted && listed.kind !== "none" && !again) return;', 'if (listed.brain === wanted && listed.kind !== "none" && !again) return;'],
        ["Accounts.qml", '        listed = { brain: "", kind: "none" };\n        readList(false);', "        readList(false);"],
        ["Accounts.qml", "const fills = shell.status.viewed || modelChanged;", "const fills = shell.status.viewed;"],
        ["Accounts.qml", "const fills = shell.status.viewed || modelChanged;", "const fills = true;"],
        ["Accounts.qml", "        seenModel = shell.settings.model;\n        const fills", "        const fills"],
        ["Accounts.qml", '        lister.output = "";\n', ""],
        ["Accounts.qml", 'catch (error) { answer = { kind: "failed", reason: "helper" }; }', 'catch (error) { answer = { kind: "none" }; }'],
        ["Accounts.qml", 'if (answer.kind === "failed") console.warn("jarvis-accounts: models=" + answer.reason);', ""],
        ["Accounts.qml", "listed = Object.assign({ brain: listed.brain }, answer);", "listed = answer;"],
        ["Accounts.qml", 'shell.status.set("efforts", choice.efforts)', 'shell.status.set("efforts", [])'],
        ["AccountProviders.js", 'shown: settings.model !== "" ? chosen.value : unsetOffer(offers, settings, provider), efforts: efforts', "shown: settings.model, efforts: efforts"],
        ["Accounts.qml", 'onWantedChanged: readList(shell !== null && shell.status.viewed || listed.kind === "failed")', "onWantedChanged: readList(shell !== null && shell.status.viewed)"],
    ];
    for (const [index, [target, needle, replacement]] of CHOICE_CONTROLS.entries()) {
        const original = { "AccountProviders.js": providersSource, "Accounts.qml": accountsSource, "Service.qml": serviceSource }[target];
        assert.equal(original.split(needle).length, 2, "the text to replace occurs once: " + needle);
        const changed = original.replace(needle, () => replacement);
        // One file a control: require caches a module by its path.
        const copy = path.join(temp, "choice-" + index + "-" + target);
        fs.writeFileSync(copy, changed);
        let failure = null;
        try {
            const providers = target === "AccountProviders.js" ? require(copy) : require(providersFile);
            verifyModelChoice(providers);
            verifyUnlisted(load(file), providers, target === "Service.qml" ? changed : serviceSource);
            verifyListRead(providers, target === "Accounts.qml" ? changed : accountsSource);
        } catch (error) { failure = error; }
        assert.ok(failure instanceof assert.AssertionError, "the suite passed, or failed on no assertion, without: " + needle + (failure === null ? "" : ": " + failure));
        assert.equal(failure.check, "model-choice");
        console.log("test-jarvis-setup-gate: control=" + target + " check=model-choice rejected=true");
    }
    for (const [label, change] of [
        ["empty-effort-field", raw => {
            assert.equal(raw.schema.effort.hideEmpty, true);
            delete raw.schema.effort.hideEmpty;
        }],
        ["model-placeholder", raw => {
            assert.equal(typeof raw.schema.model.placeholder, "string");
            delete raw.schema.model.placeholder;
        }]
    ]) {
        const readFile = fs.readFileSync;
        const copy = path.join(temp, label + "-manifest.json");
        fs.writeFileSync(copy, changedManifest(readFile(manifestFile, "utf8"), change));
        let failure = null;
        fs.readFileSync = (name, ...rest) => readFile(name === manifestFile ? copy : name, ...rest);
        try {
            const providers = require(providersFile);
            verifyModelChoice(providers);
            verifyUnlisted(load(file), providers, serviceSource);
            verifyListRead(providers, accountsSource);
        } catch (error) { failure = error; }
        finally { fs.readFileSync = readFile; }
        assert.ok(failure instanceof assert.AssertionError, label + ": the manifest control must fail an assertion");
        assert.equal(failure.check, "model-choice", label + ": the intended model check rejects the change");
        console.log("test-jarvis-setup-gate: control=manifest.json case=" + label + " check=model-choice rejected=true");
    }
    // The Agent fleet row's read-only probes: no home, a home without
    // the canonical reader, then the same home with it. The control removes
    // tool discovery. Installer release is covered by the daemon suite.
    const backendDir = path.join(path.dirname(file), "backend");
    const fleetReader = helperFile => {
        const scratch = fs.mkdtempSync(path.join(temp, "fleet-home-"));
        const run = (verb, setting) => cp.spawnSync(process.execPath, [helperFile, "--tree", path.join(__dirname, ".."), verb, setting],
            { env: { PATH: process.env.PATH, HOME: scratch }, encoding: "utf8" });
        const status = setting => {
            const result = run("status", setting);
            assert.equal(result.status, 0, result.stderr);
            const value = JSON.parse(result.stdout);
            return value.hidden === true ? "hidden" : value.action === true ? "offered" : value.tone === "ok" && value.action === false ? "done" : "other";
        };
        const answer = (verb, setting) => {
            const result = run(verb, setting);
            return [result.status, result.status === 0 ? result.stdout : result.stderr];
        };
        const folder = path.join(scratch, "Jarvis");
        const tool = path.join(folder, ".agents/skills/mailbox/scripts/lane-mail");
        for (const setting of ["", "Jarvis"]) {
            assert.equal(status(setting), "hidden", JSON.stringify(setting) + ": no home, no row");
            assert.deepEqual(answer("folder", setting), [1, "jarvis: fleet-setup=home-unchosen\n"]);
        }
        assert.equal(status("~/Jarvis"), "offered", "a home without the mail tool offers its setup");
        assert.deepEqual(answer("folder", "~/Jarvis"), [0, folder + "\n"]);
        assert.deepEqual(answer("tool", "~/Jarvis"), [1, "jarvis: fleet-setup=tool-absent\n"]);
        fs.mkdirSync(path.dirname(tool), { recursive: true });
        fs.writeFileSync(tool, "#!/bin/sh\n", { mode: 0o755 });
        assert.equal(status("~/Jarvis"), "offered", "a home that is no repository of its own still needs its setup");
        fs.mkdirSync(path.join(folder, ".git"));
        assert.equal(status("~/Jarvis"), "done", "a home with the mail tool needs no setup");
        assert.deepEqual(answer("tool", "~/Jarvis"), [0, tool + "\n"]);
        for (const verb of ["bogus", "release"])
            assert.deepEqual(answer(verb, "~/Jarvis"), [2, "jarvis: fleet-setup=arguments\n"]);
        assert.equal(fs.existsSync(path.join(folder, ".vgs-mailbox-cutover.json")), false, "probes consume no automatic attempt");
    };
    fleetReader(path.join(backendDir, "fleet-setup.js"));
    verifyWatchSetup(path.join(backendDir, "fleet-setup.js"), temp, manifest);
    {
        const plugin = path.join(temp, "fleet-plugin");
        fs.mkdirSync(path.join(plugin, "backend"), { recursive: true });
        for (const name of ["Core.js", "Home.js", "Tools.js"]) fs.copyFileSync(path.join(backendDir, name), path.join(plugin, "backend", name));
        fs.copyFileSync(file, path.join(plugin, "SetupGate.js"));
        const reader = fs.readFileSync(path.join(backendDir, "fleet-setup.js"), "utf8");
        const needle = "const tool = folder === null ? null : Home.mailTool(folder);";
        assert.equal(reader.split(needle).length, 2, "the fleet reader control's text occurs once");
        fs.writeFileSync(path.join(plugin, "backend/fleet-setup.js"), reader.replace(needle, "const tool = null;"));
        assert.throws(() => fleetReader(path.join(plugin, "backend/fleet-setup.js")), assert.AssertionError, "a reader that finds no tool turns red");
        console.log("test-jarvis-setup-gate: control=fleet-reader-tool rejected=true");
    }
    {
        // The no-home row as main shipped it before VGS-1520: Cannot start in
        // the warning tone beside a Ready summary that names no session.
        let shipped = source;
        for (const [needle, replacement] of [['var SESSION_CHOICES = ["no-account", "not-app", "no-home", "not-set-up"];', "var SESSION_CHOICES = [];"],
            ['    if (setup.tone !== "ok" || !Object.prototype.hasOwnProperty.call(SESSION_FAULTS, session.tone)) return setup;', "    return setup;"]]) {
            assert.equal(shipped.split(needle).length, 2, "the no-home control's text occurs once");
            shipped = shipped.replace(needle, () => replacement);
        }
        const copy = path.join(temp, "SetupGate.js");
        fs.writeFileSync(copy, shipped);
        assert.throws(() => verifyOneSessionJudgement(load(copy), [{ kind: "blocked", block: "no-home" }]),
            error => error instanceof assert.AssertionError && error.message.includes('"no-home"') && error.message.includes("one judgement of the session"),
            "the shipped no-home row beside a Ready summary turns red");
        console.log("test-jarvis-setup-gate: control=session-no-home-shipped rejected=true");
    }
    for (const [label, needle, replacement, assertion] of CONTROLS) {
        assert.equal(source.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        const changed = source.replace(needle, () => replacement);
        assert.notEqual(changed, source, `control "${label}": the copy changed`);
        const copy = path.join(temp, "SetupGate.js");
        fs.writeFileSync(copy, changed);
        let failure = null;
        try {
            verify(load(copy));
        } catch (e) {
            failure = e;
        }
        assert.ok(failure instanceof assert.AssertionError, `control "${label}": the suite passed on a copy without that rule` +
            (failure === null ? "" : ", or failed on something other than an assertion: " + failure));
        if (assertion !== undefined) assert.equal(failure.message.includes(assertion), true,
            label + ": the intended assertion fails; expected=" + JSON.stringify(assertion) + " actual=" + JSON.stringify(failure.message));
    }
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}
console.log("test-jarvis-setup-gate: ok");
// Every screen that runs kendex in the home, its setup, its clone and its
// Repair or Update, asks for each command its run needs before it opens, in
// JUDGED, a judged manifest: a press with one of them missing raises the
// install notice, never a run that fails in its window.
function verifyHomeRouteTools(judged) {
    for (const screen of ["setup-home", "clone-home", "repair-home"])
        for (const command of ["node", "kendex", "python3", "setpriv", "flock"])
            assert.deepEqual(plain(judge.tuiRunFor(judged, true, "/sources", { launcher: "present", busy: [], run: "test" }, screen, [command])),
                { ok: true, kind: "install", commands: [command] }, screen + " without " + command + ": its press asks for it");
}

function verifyWatchSetup(backend, temp, judged) {
    const scratch = fs.mkdtempSync(path.join(temp, "fleet-watch-"));
    const folder = path.join(scratch, "Satellite");
    const bin = path.join(scratch, "bin");
    const managerCalls = path.join(scratch, "manager-calls");
    const role = path.join(scratch, "main-host");
    const unit = path.join(scratch, "watch-unit");
    const installerCalls = path.join(scratch, "installer-calls");
    const watchPath = ".agents/skills/jarvis/scripts/watch-loop";
    const env = {
        HOME: scratch, PATH: bin + ":" + process.env.PATH,
        XDG_CONFIG_HOME: path.join(scratch, "config"), XDG_DATA_HOME: path.join(scratch, "data"),
        XDG_STATE_HOME: path.join(scratch, "state"), XDG_CACHE_HOME: path.join(scratch, "cache"),
        XDG_RUNTIME_DIR: path.join(scratch, "run"),
        DBUS_SESSION_BUS_ADDRESS: "unix:path=" + path.join(scratch, "run", "bus")
    };
    for (const name of [bin, env.XDG_RUNTIME_DIR]) fs.mkdirSync(name);
    const fixture = (name, source, mode = 0o644) => {
        fs.mkdirSync(path.dirname(name), { recursive: true });
        fs.writeFileSync(name, source, { mode });
    };
    const fake = (name, body) => fixture(name, `#!${process.execPath}
const fs = require("node:fs");
${body}
`, 0o755);
    fs.mkdirSync(folder);
    const init = cp.spawnSync("git", ["init", "--quiet", "--", folder], { env, encoding: "utf8" });
    assert.equal(init.status, 0, init.stderr);
    fs.mkdirSync(path.join(folder, "state"));
    fixture(path.join(folder, "AGENTS.md"), "# Fixture\n");
    fixture(path.join(folder, "memory/MEMORY.md"), "# Fixture\n");
    fixture(path.join(folder, ".agents/skills/jarvis/SKILL.md"), "---\nname: jarvis\n---\n");
    fixture(path.join(folder, ".agents/skills/jarvis/persona.md"), "# Fixture\n");
    fixture(path.join(folder, ".kendex-lock.json"), JSON.stringify({ version: 12, entries: { "skill:jarvis": { kind: "skill", name: "jarvis" } } }));
    fake(path.join(folder, ".agents/skills/mailbox/scripts/lane-mail"), "process.exit(98);");
    fake(path.join(folder, ".agents/skills/jarvis/scripts/jarvis-session"), `
process.stdout.write(JSON.stringify({ JARVIS_MAIN_HOST: fs.readFileSync(${JSON.stringify(role)}, "utf8") }));
`);
    fake(path.join(folder, watchPath), `
fs.appendFileSync(${JSON.stringify(installerCalls)}, JSON.stringify(process.argv.slice(2)) + "\\n");
if (JSON.stringify(process.argv.slice(2)) !== JSON.stringify(["install", "--home", ${JSON.stringify(folder)}])) process.exit(98);
const result = require("node:child_process").spawnSync("systemctl", ["--user", "daemon-reload"], { stdio: "inherit" });
if (result.status !== 0) process.exit(result.status ?? 98);
fs.writeFileSync(${JSON.stringify(unit)}, ${JSON.stringify(`LoadState=loaded\nActiveState=active\nWorkingDirectory=${folder}\n`)});
`);
    fake(path.join(bin, "systemctl"), `
const args = process.argv.slice(2);
fs.appendFileSync(${JSON.stringify(managerCalls)}, JSON.stringify(args) + "\\n");
if (JSON.stringify(args) === JSON.stringify(["--user", "daemon-reload"])) {
    if (process.env.XDG_RUNTIME_DIR !== ${JSON.stringify(env.XDG_RUNTIME_DIR)}
        || process.env.DBUS_SESSION_BUS_ADDRESS !== ${JSON.stringify(env.DBUS_SESSION_BUS_ADDRESS)}) process.exit(98);
    // systemd v263's getpeercred rejects a manager PID invisible to the caller.
    if (fs.readlinkSync("/proc/self/ns/pid") !== ${JSON.stringify(fs.readlinkSync("/proc/self/ns/pid"))}) {
        process.stderr.write("Failed to connect to user scope bus via local transport: No data available\\n");
        process.exit(1);
    }
    process.exit(0);
}
if (JSON.stringify(args) !== JSON.stringify(["--user", "--property=LoadState,ActiveState,WorkingDirectory", "show", "--", "jarvis-watch.service"])) process.exit(98);
try { process.stdout.write(fs.readFileSync(${JSON.stringify(unit)}, "utf8")); }
catch { process.exit(1); }
`);

    const tree = path.join(__dirname, "..");
    const run = (...args) => {
        const result = cp.spawnSync(process.execPath, [backend, "--tree", tree, ...args],
            { env, encoding: "utf8", timeout: 15000 });
        assert.equal(result.error, undefined);
        assert.equal(result.status, 0, result.stderr);
        return result.stdout;
    };
    const plan = run("plan", folder, "clone", "/fixture/source", "main-pc:/fixture/main");
    assert.equal(plan.trimEnd().split("\n").at(-1), `${watchPath} install --home ${folder}`,
        "the clone confirmation includes the watch install for the selected home");

    const gate = load(path.join(path.dirname(backend), "../SetupGate.js"));
    const value = (home, satellite) => plain(gate.fleetRoute(JSON.parse(run("status", home)), true, satellite));
    assert.deepEqual(value("", false), { hidden: true }, "no selected home hides the fleet row");
    fs.writeFileSync(role, "");
    const onMain = value(folder, false);
    assert.deepEqual(onMain, plain(gate.fleetRoute(gate.fleetStep(folder, "mail-tool"), true, false)),
        "Jarvis main keeps its ordinary fleet row");
    assert.equal(fs.existsSync(managerCalls), false, "no watch lookup runs on Jarvis main or without a home");
    assert.equal(fs.existsSync(installerCalls), false, "showing the setup plan and status has no install side effect");

    fs.writeFileSync(role, "main-pc:/fixture/main");
    const loaded = (state, workingDirectory = folder) =>
        `LoadState=loaded\nActiveState=${state}\nWorkingDirectory=${workingDirectory}/.\n`;
    const states = new Set();
    for (const [name, response, tone, repair] of [
        ["running", loaded("active"), "ok", false],
        ["stopped", loaded("inactive"), "warning", true],
        ["absent", "LoadState=not-found\nActiveState=inactive\n", "warning", true],
        ["unreadable", null, "warning", true]
    ]) {
        if (response === null) fs.rmSync(unit);
        else fs.writeFileSync(unit, response);
        const shown = value(folder, true);
        states.add(shown.text);
        assert.equal(shown.tone, tone, name + ": the fleet row reports the manager's state");
        assert.equal(judge.statusWrite(judged, {}, "setupFleet", shown).ok, true, name + ": the manifest accepts the row");
        const request = plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { setupFleet: shown }, "setupFleet"));
        assert.equal(request.ok ? request.name : null, repair ? "repair-watch" : null, name + ": the row opens only the repair action where needed");
    }
    assert.equal(states.size, 4, "Setup distinguishes a running, stopped, missing and unreadable watch");
    fs.writeFileSync(unit, loaded("active", path.join(scratch, "Old Home")));
    const otherHome = value(folder, true);
    assert.notEqual(otherHome.tone, "ok", "an active watch for another home does not cover the selected home");
    assert.equal(otherHome.action, "repairWatch", "a watch for another home can be repaired");
    assert.equal(fs.existsSync(installerCalls), false, "reading a watch state never runs its installer");

    const lastManagerCalls = fs.readFileSync(managerCalls, "utf8");
    fs.rmSync(role);
    const roleUnread = value(folder, false);
    assert.equal(roleUnread.tone, "warning", "an unreadable role cannot confirm fleet setup");
    assert.equal(judge.statusWrite(judged, {}, "setupFleet", roleUnread).ok, true, "the manifest accepts an unreadable role");
    assert.equal(judge.statusActionRequest(judged, "vgs.jarvis", true, { setupFleet: roleUnread }, "setupFleet").ok, false,
        "an unreadable role cannot offer a repair");
    assert.equal(fs.readFileSync(managerCalls, "utf8"), lastManagerCalls, "an unreadable role does not query the watch");

    fs.writeFileSync(role, "main-pc:/fixture/main");
    fs.writeFileSync(unit, loaded("inactive"));
    run("repair-watch", folder);
    assert.deepEqual(JSON.parse(fs.readFileSync(installerCalls, "utf8").trim()), ["install", "--home", folder]);
    assert.equal(value(folder, true).tone, "ok", "Repair watch reaches the user manager from the Setup worker");
}
// The Agent fleet row over JUDGED, a judged manifest: hidden with no home,
// done with the home's mail tool, else, beside a Home folder step that is
// not Done, a link to that step, which owns the setup route, and beside a
// Done one the same route that step takes (homeSetupRoute), under that
// step's label: the clone while Main Jarvis host names another computer,
// so a satellite is never offered a new home of its own. The route's press
// without kendex asks for it first. A partial package kendex never
// installed takes the same route on the Home folder step.
function verifyFleetRoute(gate, judged) {
    const SCREENS = { setup: "setup-home", clone: "clone-home" };
    for (const [label, home, tool, shown] of FLEET)
        for (const homeReady of [true, false])
            for (const main of [false, true]) {
                const name = label + (homeReady ? "" : " beside a Home folder to do") + (main ? " beside a main" : "");
                const value = plain(gate.fleetRoute(gate.fleetStep(home, tool), homeReady, main));
                assert.equal(judge.statusWrite(judged, {}, "setupFleet", value).ok, true, name + ": the manifest judge accepts the row");
                const row = judge.statusRows(judged, { setupFleet: value }).find(entry => entry.key === "setupFleet");
                assert.equal(row !== undefined, shown, name + ": the row shows");
                if (!shown) continue;
                const request = plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { setupFleet: value }, "setupFleet"));
                const route = tool === null && homeReady ? (main ? "clone" : "setup") : null;
                assert.equal(request.ok ? request.name : null, route === null ? null : SCREENS[route], name + ": the route the row offers");
                if (tool === null && !homeReady) {
                    const link = pageReference.parse(value.hint);
                    assert.deepEqual([link.page, link.tab, setupState.stepReading(row, jarvisOn, [])], ["vgs.jarvis", "Settings/setupHome", "unavailable"],
                        name + ": the row links the Home folder step");
                }
                if (route === null) continue;
                assert.equal(judged.status.setupFleet.actions[route].label, judged.status.setupHome.actions[route].label, name + ": the Home folder step's label");
                assert.deepEqual(plain(judge.tuiRunFor(judged, true, "/sources", { launcher: "present", busy: [], run: "test" }, SCREENS[route], ["kendex"])),
                    { ok: true, kind: "install", commands: ["kendex"] }, name + ": its press without kendex asks for it");
            }
    for (const main of [false, true]) {
        const home = { kind: "ready", path: "/home/user/Fixture", repair: { kind: "setup", folder: "/home/user/Fixture", lastRepair: null } };
        const value = plain(gate.readiness({ kind: "answered", causes: ["home=package"] }, home, home, main ? "jarvis" : null).setupHome);
        assert.deepEqual(plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { setupHome: value }, "setupHome")),
            { ok: true, kind: "tui", name: main ? "clone-home" : "setup-home" }, "a package kendex never installed" + (main ? " beside a main" : "") + ": the home's setup route");
    }
    // A copy kendex installed that lost files takes Repair on Jarvis main.
    // On a satellite a refreshing Repair would write the copy, so the step
    // offers none and names the way back: a new copy in a new folder.
    for (const copy of [null, "jarvis"]) {
        const home = { kind: "ready", path: "/home/user/Fixture", repair: { kind: "home", folder: "/home/user/Fixture", lastRepair: null } };
        const value = plain(gate.readiness({ kind: "answered", causes: ["home=package"] }, home, home, copy).setupHome);
        assert.equal(judge.statusWrite(judged, {}, "setupHome", value).ok, true, "a broken copy: the judge accepts the step");
        const request = plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { setupHome: value }, "setupHome"));
        assert.equal(request.ok ? request.name : null, copy === null ? "repair-home" : null, "a broken copy" + (copy === null ? "" : " on a satellite") + ": its action");
        if (copy !== null) assert.deepEqual(settingLinks(value.hint), ["home"], "a broken copy on a satellite: the step links a new Home folder");
    }
    // A file a satellite's step would open for editing is Jarvis main's to
    // change: the step names it and opens nothing.
    for (const cause of ["home=text", "guidance=home-skills-too-large"]) {
        const value = plain(gate.readiness({ kind: "answered", causes: [cause] }, DRIFT_HOME, undefined, "jarvis").setupHome);
        assert.equal(judge.statusWrite(judged, {}, "setupHome", value).ok, true, cause + " on a satellite: the judge accepts the step");
        assert.equal(plain(judge.statusActionRequest(judged, "vgs.jarvis", true, { setupHome: value }, "setupHome")).ok, false, cause + " on a satellite: nothing opens");
        assert.ok(value.hint.endsWith(COPY_SENTENCE("jarvis")), cause + " on a satellite: the step says where the home changes");
    }
}
// The Agent fleet step offers the home's Set up, whose Jarvis bundle holds
// the mail tool: in MANIFEST, a judged manifest, the launcher lists no
// home setup TUI, the step is optional in Settings and hides
// while no home is chosen and is never a Details fact, and the offered step
// draws its button, whose press the core turns into that terminal, kendex
// missing or not: the press asks for it first.
function verifySetupButtons(gate, manifest) {
    for (const [label, home, tool, shown, offered] of FLEET)
        for (const missing of [[], ["kendex"]]) {
            const tuis = judge.listedTuis(manifest);
            assert.equal(tuis.some(tui => tui.name === "setup-home"), false, label + ": the launcher lists no home setup");
            const value = plain(gate.fleetRoute(gate.fleetStep(home, tool), true, false));
            const status = judge.statusRows(manifest, { setupFleet: value });
            const row = stepRows(status).find(item => item.key === "setupFleet");
            assert.equal(detailActionRows(status).some(item => item.key === "setupFleet"), false, label + ": no fleet fact on Details");
            assert.equal(row !== undefined, shown, label + ": the fleet step shows while a home is chosen");
            assert.equal(row !== undefined && row.button !== null && row.button.enabled, offered,
                label + ": only the shown fleet step offers its action, missing " + missing);
            if (offered)
                assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, { setupFleet: value }, "setupFleet")), { ok: true, kind: "tui", name: "setup-home" },
                    label + ": the row's press opens the home's Set up");
        }
}
// Local voice, browser and input screens offered by more than one page row.
function drawnTwice(rows) {
    const screens = ["setup-local", "setup-browser", "setup-input"];
    const names = rows.filter(item => item.button !== null && screens.includes(item.button.name)).map(item => String(item.button.name));
    return names.filter((name, at) => names.indexOf(name) !== at);
}
function verifyScreensOnce(gate) {
    const tuis = judge.listedTuis(manifest);
    for (const [label, provider, causes, local, browser, input, offering, localTone] of ONCE) {
        const values = plain(readiness(gate, { kind: "answered", causes }));
        values.setupVoice = gate.voiceCheck(values.setupVoice, null);
        values.setupModel = gate.modelStep(values.setupModel, [{ value: "absent" }], { kind: "absent" });
        Object.assign(values, plain({ localRuntime: gate.localVoiceStep(local, provider, values.setupVoice), browser, input,
            keyStore: { tone: "ok", text: "1 key stored", action: true } }));
        const status = judge.statusRows(manifest, values);
        const required = stepRows(status);
        const rows = required.concat(detailActionRows(status));
        assert.deepEqual(drawnTwice(rows), [], label + ": each screen once");
        assert.deepEqual(required.filter(item => ["localRuntime", "browser", "input"].includes(item.key)).map(item => String(item.key)).sort(),
            ["browser", "input"], label + ": the browser and input are Optional steps on Setup, Local voice a reading on Details");
        assert.deepEqual(Object.fromEntries(Object.keys(offering).map(name => [name, rows.filter(item => item.button !== null && item.button.name === name).map(item => String(item.key))])),
            offering, label + ": the rows that offer the local voice, browser and input screens");
        // The Local voice reading's tone, and each optional step's reading
        // as the page draws its chip.
        const tones = Object.fromEntries(rows.filter(item => ["localRuntime", "browser", "input"].includes(item.key))
            .map(item => [item.key, item.key === "localRuntime" ? item.entry.tone : setupState.stepReading(item.entry, jarvisOn, [])]));
        const open = causes.length > 0;
        assert.deepEqual(tones, { localRuntime: localTone, browser: open ? "todo" : "done", input: open ? "todo" : "done" },
            label + ": the browser and input read optional, Local voice required under Local while it holds its own setup");
    }
    // Its control: the Voice step's and the Local voice row's setup both
    // offered, as a Local voice entry that declares its own setup would.
    const both = plain(readiness(gate, { kind: "answered", causes: ["speech=local-not-set-up"] }));
    both.setupVoice = gate.voiceCheck(both.setupVoice, null);
    both.localRuntime = LOCAL_ABSENT;
    const bothStatus = judge.statusRows(localSetupManifest(), both);
    assert.deepEqual(drawnTwice(stepRows(bothStatus).concat(detailActionRows(bothStatus))), ["setup-local"],
        "two rows that offer Set up local voice turn the check red");
}
// Across required Voice setup and the Local voice reading on Details, the
// Voice step alone offers local voice setup. Failed checks keep their
// reason on the reading.
function verifyOneLocalVoiceTask(gate, step) {
    const tuis = judge.listedTuis(manifest);
    for (const [voiceLabel, answer] of LOCAL_VOICE_TASK.voice)
        for (const [localLabel, reading] of LOCAL_VOICE_TASK.local)
            for (const provider of LOCAL_VOICE_TASK.providers) {
                const label = voiceLabel + " / " + localLabel + " / " + provider;
                const values = plain(readiness(gate, answer));
                values.setupVoice = plain(gate.voiceCheck(values.setupVoice, null));
                const local = typeof reading === "string" ? gate.checkFailure(reading, manifest.status.localRuntime) : reading;
                values.localRuntime = plain(step(local, provider, values.setupVoice));
                assert.equal(judge.statusWrite(manifest, {}, "localRuntime", values.localRuntime).ok, true, label + ": the manifest judge accepts the Local voice row");
                const status = judge.statusRows(manifest, values);
                const required = stepRows(status);
                const attached = detailActionRows(status);
                assert.equal(required.some(item => item.key === "localRuntime"), false, label + ": Local voice maintenance stays off Setup");
                const rows = required.concat(attached);
                const offering = rows.filter(item => item.button !== null && item.button.name === "setup-local").map(item => String(item.key));
                assert.equal(offering.length <= 1, true, label + ": one action for local voice setup, not " + JSON.stringify(offering));
                assert.equal(values.localRuntime.action, undefined, label + ": the Local voice reading offers no action");
                assert.deepEqual(offering, values.setupVoice.action === "setup" ? ["setupVoice"] : [], label + ": the Voice step alone offers local voice setup");
                if (typeof reading === "string") assert.equal(typeof values.localRuntime.hint, "string", label + ": the failed check says why");
            }
}
// A failed, unreadable or timed-out check of each setup reader that shares
// LocalRuntime.qml: each published value fits its entry, and a failed or
// unreadable one names the action that sets it up again, read from the
// manifest by its own path, or for a reading with no action states the
// failure alone: [status key, the path of its setup action's label or
// null, the reader's shape]. A timed-out one is no open step, offers no
// setup and draws no keyed cause, so the Ready summary a probe timeout
// keeps stands over no open step.
function verifyCheckFailures(gate) {
    const raw = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8"));
    const voiceDone = gate.voiceCheck(gate.DONE, null);
    for (const [key, labelPath, shape] of [
        ["localRuntime", null, value => gate.localVoiceStep(value, "local", voiceDone)],
        ["browser", ["action", "label"], value => value],
        ["setupFleet", ["actions", "setup", "label"], value => gate.fleetRoute(value, true, false)],
        ["clonedVoiceSetup", ["actions", "setup", "label"], value => gate.clonedVoiceStep(value, "local", "large", "large")]]) {
        const label = labelPath === null ? null : labelPath.reduce((at, name) => at[name], raw.status[key]);
        for (const kind of ["failed", "unreadable", "timeout"]) {
            const value = plain(shape(gate.setupValue(gate.checkFailure(kind, manifest.status[key]), [], [])));
            assert.equal(judge.statusWrite(manifest, {}, key, value).ok, true, key + " " + kind + ": the manifest judge accepts the value");
            assert.equal(typeof value.hint, "string", key + " " + kind + ": the row says why");
            const row = judge.statusRows(manifest, { [key]: value }).find(entry => entry.key === key);
            if (label === null) {
                assert.deepEqual([oneSentence(value.hint), value.action, row.action], [true, undefined, null], key + " " + kind + ": a reading states the failure and offers nothing");
                continue;
            }
            if (kind !== "timeout") assert.equal(value.hint.includes(label), true, key + " " + kind + ": the hint names " + label);
            assert.equal(row.action.offered, kind !== "timeout", key + " " + kind + ": the row offers its setup only while setup mends it");
            if (kind !== "timeout") continue;
            assert.equal(value.tone, "info", key + " timeout: the check remains informational");
            assert.deepEqual([row.setup, needsUser([row])], ["optional", false], key + " timeout: an Optional step that never waits on the user");
            const completed = { ...plain(readiness(gate, { kind: "answered", causes: [] })), jarvisMain: plain(gate.jarvisMain({ kind: "main" })), [key]: value };
            assert.equal(needsUser(judge.statusRows(manifest, completed)), false,
                key + " timeout: a completed required setup keeps its warning clear");
            const unchecked = { ...plain(readiness(gate, { kind: "checking" })), [key]: value };
            assert.equal(needsUser(judge.statusRows(manifest, unchecked)), true,
                key + " timeout: required setup still warns before its checks answer");
            assert.deepEqual(keyedCauses(value, ["text", "hint", "lines"]), [], key + " timeout: the row draws no keyed cause");
        }
    }
    // Jarvis takes a request while its setup check has timed out, so the
    // summary is Ready, and neither its caution nor the Local voice row
    // asks for a restart beside it (VGS-1520's one judgement).
    const probeTimeout = plain(readiness(gate, { kind: "answered", causes: ["setup=probe-timeout"] })).setup;
    const timedOutRow = plain(gate.localVoiceStep(gate.checkFailure("timeout", manifest.status.localRuntime), "local", voiceDone));
    assert.deepEqual([probeTimeout.tone, probeTimeout.text], ["ok", "Ready"], "probe timeout: the summary is Ready");
    assert.throws(() => gate.checkFailure("lost", manifest.status.localRuntime), /^Error: jarvis-setup: check-failure=lost unexpected/);
}
// Every cause the Setup table knows states one readiness on the bar and in
// the Setup status. Session's gate follows the daemon alone (jarvisd.js
// configured): up while its causes are none or only speech=local-loading,
// else down unconfigured. The shell's own cause, LocalRuntime.qml's
// setupCause, never reaches the daemon.
// Each DICTATION row through the shipped service's setup publication: the
// cause the daemon publishes is the summary's line, the Voice step names
// Set up dictation only where it is offered, and its press opens the core's
// dictation setup.
function verifyDictation(gate, serviceSource) {
    const publishSetup = serviceSource.match(/^    function publishSetup\(answer\) \{\n[\s\S]*?^    \}/m);
    const intent = serviceSource.match(/^    function intent\(name\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publishSetup);
    for (const [label, voice, state, missing, cause, expect, offered, names] of DICTATION) {
        assert.equal(gate.dictationCause(voice, state), cause, label + ": the cause");
        const values = {};
        const shell = { manifest, shortcut: { keys: null }, settings: { voiceProvider: voice, holdToTalk: true, voiceAccount: "" }, requirements: { missing }, status: { values, isOk: judge.statusReplyOk, set: (key, value) => {
            assert.equal(judge.statusWrite(manifest, values, key, value).ok, true, label + ": accepted status " + key);
            values[key] = value;
            return "ok";
        } } };
        vm.runInNewContext("(" + publishSetup[0] + ")", { ...SERVICE_IMPORTS, Gate: gate, shell, homeRepair: { result: { kind: "unavailable" } }, homePathRead: { kind: "ready", path: "/home/user/Fixture" }, dictationState: state === null ? null : Object.assign({ setup: null }, state), voiceProvider: shell.settings.voiceProvider, accountReader: { modelAccess: { kind: "checking" } },
            localRuntime: { setupCause: "", republish: () => true }, localTier: TIER_IDLE, voiceStep: null, sessionState: null, sessionStart: { result: null }, mainReach: null, setupAnswer: { kind: "checking" } })({ kind: "answered", causes: cause === "" ? [] : [cause] });
        const voice_ = plain(values.setupVoice);
        if (expect === "withheld")
            assert.deepEqual([voice_.tone, voice_.action, "hint" in voice_], ["warning", "dictation", false], label + ": the Voice step");
        else if (expect === "named") {
            assert.deepEqual([voice_.tone, voice_.action], ["warning", "dictation"], label + ": the Voice step retains setup");
            for (const name of ["moonshine", "base"])
                assert.equal(voice_.hint.includes(name), names.includes(name), label + ": the holder names " + name + " only when missing");
        }
        // A done step names the voice and how to talk; no Talk key is set here.
        else assert.deepEqual(voice_, plain({ entry: gate.DICTATION[cause], loading: gate.noAction(gate.LOADING),
            done: { tone: "ok", text: voice === "local" ? "This computer" : cloudVoice(voice).product, hint: gate.talkHint(true, null) } }[expect]), label + ": the Voice step");
        assert.equal(values.setup.lines, undefined, label + ": the summary draws no cause line");
        const row = judge.statusRows(manifest, values).find(item => item.key === "setupVoice");
        assert.equal(row.action.offered && row.action.label === "Set up dictation", offered, label + ": Set up dictation");
        if (offered)
            assert.deepEqual(plain(judge.statusActionRequest(manifest, "vgs.jarvis", true, values, "setupVoice")),
                { ok: true, kind: "core", name: "dictation-setup" }, label + ": the press opens the core's setup");
        const repair = Object.hasOwn(gate.DICTATION_REPAIRS, cause);
        const refusal = cause === "speech=dictation-device" || repair
            ? cause.replace("speech=dictation-", "refused: dictation=") : "";
        if (!gate.hearsLocally(voice)) continue;
        assert.equal(gate.dictationRefusal(state ?? { daemon: "absent", device: "" }), refusal,
            label + ": the start the service refuses itself");
        if (repair) {
            const problems = setupState.setupProblems(judge.statusRows(manifest, values), [], jarvisOn);
            const step = problems.find(item => item.key === "setupVoice");
            assert.deepEqual(plain(step.buttons), [], label + ": the Voice step offers no second action");
            assert.deepEqual(plain(gate.dictationSetup({ action: "dictation" }, state)), voice_, label + ": a stale setup step keeps the same link");
            const notices = [], sent = [];
            const world = { ...SERVICE_IMPORTS, Gate: gate, shell, lifetime: { kind: "ready" }, cause: "", child: { running: true },
                locked: false, dictationCause: cause, sendIntent: name => sent.push(name), notice: options => notices.push(plain(options)) };
            const press = vm.runInNewContext("(" + intent[0] + ")", world);
            const warning = { title: voice_.text, message: voice_.hint, tone: "warning", icon: "vgs-letter-j", transient: true };
            press("talk-down");
            press("talk-up");
            press("talk-down");
            assert.deepEqual(notices, [warning, warning], label + ": one linked warning on each Talk press");
            assert.deepEqual(sent, ["talk-up"], label + ": only release reaches the daemon");
            world.locked = true;
            press("talk-down");
            assert.equal(notices.length, 2, label + ": no repair notice while locked");
            world.locked = false;
            world.child.running = false;
            press("talk-down");
            assert.equal(notices.length, 3, label + ": the unavailable daemon gives one warning");
            assert.equal(pageReference.parse(notices[2].message).page, "vgs.jarvis", label + ": the daemon warning links Jarvis");
            const down = { ...plain(session.initial()), gate: { kind: "down", reason: "unconfigured" } };
            const talk = session.reduce(down, { type: "talk-down", at: 1 });
            assert.deepEqual(plain(talk.talk), { outcome: "refused", reason: "unconfigured" }, label + ": Talk is refused");
            assert.deepEqual(plain(talk.effects), [], label + ": Talk starts no capture");
            const bar = widget.view({ ...values, detail: { phase: session.phaseOf(talk.state), seq: 1, state: talk.state } }, null);
            assert.deepEqual(plain(bar.tooltipDetails), [voice_.hint], label + ": the bar and Settings give the same link");
            const fault = widget.faultText({ kind: "error", reason: cause, category: "other" }, "dictation", null);
            assert.deepEqual(plain(fault), { title: voice_.text, action: voice_.hint }, label + ": a stale start names the same cause and link");
        }
    }
    const scan = { voxtype: oldTool.version };
    const owner = judge.requirementOwner(manifest, { nvidia: { state: "absent" } });
    const tools = judge.requirementRows(owner, [], scan);
    const tool = tools.find(row => row.name === "voxtype");
    assert.deepEqual([tool.optional, tool.floor, tool.state], [true, "2.0.0", "outdated"], "the local voice needs voxtype 2.0.0");
    assert.equal(settings.besideRows([], tools).find(row => row.key === "tool:voxtype").setting, "localTier", "the tool sits beside Local voice model");
    const button = settings.toolView(tool, null).button;
    assert.deepEqual(plain([button.label, button.commands]), ["Update", ["voxtype"]], "the tool offers Update alone");
    const notice = judge.noticeRequest(owner, [], scan, "offered", button.commands);
    const view = judge.noticeView(owner, [], scan, notice,
        { primary: { id: "pacman", binary: "pacman" }, overlays: [{ id: "aur", binary: "paru" }], sources: [] });
    assert.deepEqual(plain([view.run.action, view.run.args]), ["update", ["--manager", "aur", "voxtype-bin"]], "Update targets the installed package");
    assert.equal(judge.requirementState(tool, [], { voxtype: "voxtype 2.0.0" }), "present", "the floor satisfies the tool row");
}

// A version scan can finish after the package was replaced in place. The
// core's restart clears setup synchronously, even with two holders.
function verifyDictationUpdate(serviceSource) {
    const binding = serviceSource.match(/^    readonly property bool voxtypeOutdated: (.*)$/m);
    const handler = serviceSource.match(/^    onVoxtypeOutdatedChanged: (\{\n[\s\S]*?^    \})/m);
    assert.ok(binding && handler, "Jarvis observes the version scan");
    let state = { daemon: "absent", setup: oldTool };
    let restarts = 0;
    const shell = { requirements: { outdated: ["voxtype"], missing: [] }, dictation: {
        get state() { return state; },
        restart() {
            restarts++;
            state = { daemon: "starting", setup: null };
            return "ok";
        }
    } };
    const changed = () => {
        const voxtypeOutdated = vm.runInNewContext(binding[1], { shell });
        vm.runInNewContext("(() => " + handler[1] + ")()", { shell, voxtypeOutdated });
    };
    changed();
    assert.equal(restarts, 0, "a tool still below the floor starts no probe");
    shell.requirements.outdated = [];
    shell.requirements.missing = ["voxtype"];
    changed();
    assert.equal(restarts, 0, "a missing tool starts no probe");
    shell.requirements.missing = [];
    changed();
    assert.equal(restarts, 1, "Jarvis alone asks the core to recheck the new version");
    changed();
    assert.equal(restarts, 1, "a probe already started by the other holder stays in flight");
    state = { daemon: "absent", setup: oldModel };
    changed();
    assert.equal(restarts, 1, "an old model still needs the user's press");
}

// The service's dictation start against a stand-in of the core that, as
// DictationModel.start does, refuses a start while its read after the last
// recording's command runs (phase `unread`): a start that follows a cancel
// at once waits for the read and is taken, a read that outlasts the wait's
// bound answers the core's refusal, a second start answers the first, and a
// lock answers a waiting start.
function verifyDictationStart(serviceSource) {
    const pick = name => {
        const found = serviceSource.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(found, name);
        return found[0];
    };
    const source = pick("queueStart") + "\n" + pick("startDictation");
    const world = () => {
        const core = { phase: "unread", starts: 0, holder: "", daemon: "ready" };
        const replies = [];
        const root = { pendingStart: null, childSerial: 1, lifetime: { kind: "ready" }, child: { running: true }, locked: false,
            shell: { manifest: { id: "vgs.jarvis" }, dictation: { get state() { return { ...core, device: "default" }; },
                start: mode => { core.starts++; assert.equal(mode, "text"); return core.phase === "unread" ? "refused: dictation=engine-busy state=unread" : "ok"; } } },
            startWait: { running: false, restart() { this.running = true; }, stop() { this.running = false; } },
            lockObservation: () => root.locked,
            reply: (message, result) => replies.push([message.id, result.answer]) };
        vm.runInNewContext("(function() { with(root) { " + source + "\n root.queueStart = queueStart; root.startDictation = startDictation; } })()",
            { ...SERVICE_IMPORTS, root, Gate: load(file) });
        return { core, replies, root };
    };
    // The setup changes after the hello, while Talk waits on the last read.
    for (const [setup, reason] of [[oldModel, "migration"], [retiredModel, "retired"], [oldTool, "update"], [failedModel, "load-failed"]]) {
        const waiting = world();
        waiting.root.queueStart({ id: 0, kind: "dictation.start" });
        Object.assign(waiting.core, { phase: "idle", daemon: setup.loadFailed ? "failed" : "absent", setup });
        waiting.root.startDictation(false);
        assert.deepEqual(waiting.replies, [[0, "refused: dictation=" + reason]], reason + ": the start names the cause");
        assert.equal(waiting.core.starts, 0, reason + ": the service starts no recording");
    }
    // A cancel followed at once by a start: the start waits for the read.
    let w = world();
    w.root.queueStart({ id: 1 });
    assert.deepEqual([w.replies, w.core.starts, w.root.startWait.running], [[], 0, true], "the start waits for the core's read");
    w.core.phase = "idle";
    w.root.startDictation(false);
    assert.deepEqual([w.replies, w.core.starts, w.root.startWait.running], [[[1, "ok"]], 1, false], "the read's end takes the start");
    // The bound passes while the core still reads: its refusal is answered.
    w = world();
    w.root.queueStart({ id: 2 });
    w.root.startDictation(true);
    assert.deepEqual(w.replies, [[2, "refused: dictation=engine-busy state=unread"]], "a read past the bound answers the refusal");
    // A start with no read pending is taken at once; a second start answers the first.
    w = world();
    w.core.phase = "idle";
    w.root.queueStart({ id: 3 });
    assert.deepEqual(w.replies, [[3, "ok"]], "a start with no read pending is taken at once");
    w.core.phase = "unread";
    w.root.queueStart({ id: 4 });
    w.root.queueStart({ id: 5 });
    assert.deepEqual(w.replies.slice(1), [[4, "refused: dictation=engine-busy state=unread"]], "a second start answers the first");
    // A lock answers the waiting start and starts nothing.
    w.root.locked = true;
    w.root.startDictation(true);
    assert.deepEqual(w.replies.slice(2), [[5, "refused: locked"]], "a lock starts no recording");
    // A queued start still reads idle with a holder. A queued cancel
    // clears the holder before voxtype reports idle.
    const observe = (id, phase) => w.root.queueStart({ id, kind: "dictation.state", args: [phase] });
    w = world();
    observe(6, "idle");
    assert.deepEqual(w.replies, []);
    w.core.phase = "idle";
    w.root.startDictation(false);
    assert.deepEqual(w.replies, [[6, "ok"]]);
    w.core.holder = "vgs.jarvis";
    observe(7, "recording");
    assert.deepEqual(w.replies, [[6, "ok"]]);
    w.core.phase = "recording";
    w.root.startDictation(false);
    assert.deepEqual(w.replies, [[6, "ok"], [7, "ok"]]);
    assert.equal(w.core.starts, 0);
    for (const state of [{ phase: "recording", holder: "vgs.voice" }, { phase: "idle", holder: "vgs.jarvis" },
        { phase: "idle", daemon: "failed" }]) {
        w = world();
        Object.assign(w.core, state);
        observe(8, state.phase);
        w.root.startDictation(true);
        assert.deepEqual(w.replies, [[8, "refused: dictation=state"]]);
    }
    w = world();
    observe(9, "idle");
    observe(10, "idle");
    w.core.phase = "idle";
    w.root.startDictation(false);
    assert.deepEqual(w.replies, [[9, "refused: dictation=state"], [10, "ok"]]);
    w = world();
    w.root.queueStart({ id: 11, kind: "dictation.start" });
    observe(12, "idle");
    assert.deepEqual(w.replies, [[12, "refused: dictation=state"]]);
    assert.equal(w.core.starts, 0);
}

function verifyOneReadiness(gate) {
    const shellCause = /setupCause: timedOut \? "([^"]+)"/.exec(fs.readFileSync(localRuntimeFile, "utf8"))[1];
    const daemonCauses = [...Object.keys(gate.TODO), ...Object.keys(gate.HOME_TODO), ...Object.keys(gate.MEMORY),
        ...Object.keys(gate.DICTATION), "speech=local-loading", "speech=dictation-starting", "speech=elevenlabs-voices-reading"];
    assert.equal(daemonCauses.includes(shellCause), false, "the shell's cause is no daemon cause");
    const sets = [[], [shellCause], ...daemonCauses.map(cause => [cause]), ...daemonCauses.map(cause => [shellCause, cause])];
    for (const causes of sets) {
        const status = plain(readiness(gate, { kind: "answered", causes }));
        const configured = causes.every(cause => cause === shellCause || cause === "speech=local-loading");
        const state = Object.assign(plain(session.initial()), { gate: configured ? { kind: "up" } : { kind: "down", reason: "unconfigured" } });
        assert.equal(session.validate(state), true, causes.join(",") + ": a Session record");
        const bar = widget.view(Object.assign({ daemon: { tone: "info", text: "Ready" }, audio: { tone: "ok", text: "Devices" },
            detail: { phase: session.phaseOf(state), seq: 1, state } }, status), null);
        assert.equal(bar.state === "ready", status.setup.tone === "ok", causes.join(",") + ": the bar and the Setup status state one readiness");
    }
}

// The class check: every text a user reads after a READINESS case or a
// failed start (the bar tooltip, the desktop notices and the Setup values)
// words its state; the service log keeps the keyed cause.
function verifyWordedText(gate) {
    const state = Object.assign(plain(session.initial()), { gate: { kind: "down", reason: "unconfigured" } });
    const up = { daemon: { tone: "info", text: "Ready. The microphone is off" }, audio: { tone: "ok", text: "Ready" },
        detail: { phase: session.phaseOf(state), seq: 1, state } };
    for (const [label, answer] of READINESS) {
        const status = plain(readiness(gate, answer));
        const bar = widget.view(Object.assign({}, up, status), null);
        assert.deepEqual(keyedCauses(bar, ["tooltip", "tooltipDetails"]), [], label + ": the bar tooltip draws no keyed cause");
    }
    const causes = START_CAUSES.map(([label, cause]) => [label, cause]).concat([["keyed stderr", "node: heap=exhausted"]]);
    for (const [label, cause] of causes) {
        for (const retrying of [true, false]) {
            const daemon = plain(gate.startStatus(cause, retrying));
            assert.deepEqual(daemon.lines, [gate.startCause(cause).lines[0]], label + ": the Daemon row keeps the cause");
            assert.equal(judge.statusWrite(manifest, {}, "daemon", daemon).ok, true, label + ": the daemon value fits its entry");
            const setup = plain(readiness(gate, retrying ? { kind: "problem", cause, action: gate.RETRYING_START } : { kind: "problem", cause }));
            const bar = widget.view(Object.assign({ daemon, detail: null }, setup), null);
            assert.equal(bar.state, "problem", label + ": the bar reads a problem");
            assert.deepEqual(keyedCauses(bar, ["tooltip", "tooltipDetails"]), [], label + " retrying=" + retrying + ": the bar tooltip draws no keyed cause");
        }
        for (const [name, notice] of [["stopped", gate.stoppedNotice(cause)], ["voice mute refused", gate.voiceMuteRefusedNotice(cause)]]) {
            assert.deepEqual(keyedCauses(notice, ["title", "message"]), [], label + ": the " + name + " notice draws no keyed cause");
            assert.equal(notice.message.endsWith("."), true, label + ": the " + name + " notice's message ends as a sentence");
        }
    }
}

// Link targets are typed page references, independent of their visible words.
function verifyPathForm(gate) {
    const voices = pageReference.parse(gate.ELEVENLABS_READY);
    assert.deepEqual([voices.page, voices.tab], ["vgs.jarvis", "Settings/voice"], "the voices hint links the Voice field");
    for (const [cause, page, tab] of [
        ["brain=unselected", "vgs.jarvis", "Settings/brain"],
        ["brain=model-required", "vgs.jarvis", "Settings/model"],
        ...["models-unavailable", "model-unavailable", "signed-out"].map(name => ["brain=" + name, "vgs.jarvis", "Settings"]),
        ["brain=account-unavailable", "vgs.jarvis", "Settings/providerKeys"],
        ["brain=pi-update", "vgs.jarvis", "Settings/tool:pi"],
        ["speech=live-account-unselected", "vgs.jarvis", "Settings/providerKeys"],
        ["speech=live-account-unreadable", "vgs.jarvis", "Settings/providerKeys"],
        ["speech=live-key-required", "vgs.jarvis", "Settings/voiceAccount"],
        ["speech=local-ready-timeout", "vgs.jarvis", "Settings/setupVoice"],
        ["speech=dictation-elsewhere", "vgs.voice", "Settings/otherService"],
        ["speech=dictation-device", "vgs.voice", "Settings"],
        ["speech=dictation-migration", "vgs.voice", "Settings/setup"],
        ["speech=dictation-retired", "vgs.voice", "Settings/setup"],
        ["speech=dictation-load-failed", "vgs.voice", "Settings/setup"],
        ["speech=dictation-update", "vgs.jarvis", "Settings/tool:voxtype"],
        ["home=link", "vgs.jarvis", "Settings/home"],
        ["home=path", "vgs.jarvis", "Settings/home"]]) {
        const values = gate.readiness({ kind: "answered", causes: [cause] }, { kind: "empty" });
        const entryKey = cause.startsWith("brain=") ? "setupModel" : cause.startsWith("home=") ? "setupHome" : "setupVoice";
        const hint = values[entryKey].hint;
        const reference = pageReference.parse(hint);
        assert.deepEqual([reference.page, reference.tab], [page, tab], cause + ": the converted hint links its tab");
        assert.ok(judge.hintFits(hint), cause + ": a converted hint fits the status reading");
    }
    // The summary's session fault links the Jarvis session row, which holds
    // its action, and the tmux hint the row that installs tmux.
    for (const [name, sessionHint, tab] of [
        ...["warning", "danger"].map(tone => ["summary " + tone, gate.sessionSummary({ tone: "ok", text: "Ready" }, { tone }).hint, "Settings/sessionStart"]),
        ["blocked tmux-missing", gate.sessionStart(true, { kind: "answer", state: "blocked", reason: "tmux-missing", detail: "", names: null }, "main").hint, "Settings/tool:tmux"]]) {
        const reference = pageReference.parse(sessionHint);
        assert.deepEqual([reference.page, reference.tab], ["vgs.jarvis", tab], name + ": the session hint links its row");
    }
    const hint =readiness(gate, { kind: "answered", causes: ["brain=unselected"] }).setupModel.hint;
    assert.deepEqual(settingLinks(hint), ["brain"], "Setup AI model hint links the field");
    const source = fs.readFileSync(path.join(path.dirname(file), "SessionStart.qml"), "utf8");
    verifySessionAnswers(gate, source);
    const publish = source.match(/^    function publish\(\) \{\n[\s\S]*?^    \}/m);
    const reachFor = source.match(/^    function reachFor\(home\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publish && reachFor);
    for (const block of ["no-home", "no-account", "not-app"]) {
        const values = {};
        const result = { kind: "answer", state: "running", reason: "resumed", detail: "", names: null, unapplied: block };
        const shell = { manifest, settings: { startAtBoot: true, home: "~/Jarvis" }, status: { isOk: judge.statusReplyOk, set: (key, value) => { values[key] = plain(value); return "ok"; } } };
        const context = vm.createContext({ shell, result, Gate: gate, PageReference: pageReference, roleReading: { home: "~/Jarvis", reach: { kind: "main" } } });
        vm.runInContext(reachFor[0], context);
        vm.runInContext("(" + publish[0] + ")", context)();
        assert.deepEqual(values.sessionStart.lines, [pageReference.plain(gate.SESSION_BLOCKS[block].hint)], block + ": unapplied badges draw the reference's words");
        // A home with no record needs no field: Start asks for the app.
        assert.equal(pageReference.parse(gate.sessionStart(true, { kind: "blocked", block }, "main").hint).page, block === "no-home" ? "vgs.jarvis" : "",
            block + ": the blocked hint links only a field that fixes it");
    }
}

function sessionWarning(source, logs) {
    const method = source.match(/^    function warn\(message\) \{\n[\s\S]*?^    \}/m);
    assert.ok(method, "the package diagnostic writer is read");
    return vm.runInNewContext("(" + method[0] + ")", { console: { warn(line) {
        const match = /^(.*) time=(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z)$/.exec(line);
        assert.ok(match, "package diagnostic has an ISO wall-clock timestamp");
        assert.equal(new Date(match[2]).toISOString(), match[2]);
        logs.push(match[1]);
    } } });
}

function verifySessionAnswers(gate, source) {
    const answered = source.match(/^    function answered\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(answered, "the session answer handler is read");
    const create = wanted => {
        const logs = [], calls = [];
        const context = { output: "", errors: "", exitCode: 0, current: null, wanted,
            shell: { settings: { home: "~/Jarvis", brain: "", startAtBoot: wanted } }, unapplied: "", result: null, startFailure: null, following: null, role: "main",
            repairEndedAt: "2026-11-08T00:00:00Z", judged: "selection", sessionHome: "~/Jarvis",
            Gate: gate, reachFor: () => ({ kind: "main" }), canStart: () => true, console: { warn: text => logs.push(text) }, publish: () => {}, takeNext: () => {}, call: (...args) => calls.push(args) };
        context.warn = sessionWarning(source, logs);
        const handle = vm.runInNewContext("(" + answered[0] + ")", context);
        return { context, logs, calls, drive(verb, value) {
            context.current = { verb, home: "~/Jarvis" };
            context.output = JSON.stringify(value);
            handle();
            return plain(context.result);
        } };
    };
    const stopped = { kind: "answer", state: "stopped", reason: "never-started", detail: "", names: null };
    const running = { kind: "answer", state: "running", reason: "existing", detail: "", names: null };
    const refusal = { kind: "answer", state: "blocked", reason: "trust-required", detail: "Trust this folder", names: null };
    // The shell log consumes the keyed line, including selection choices.
    for (const [name, value, block] of [
        ...SESSION_INFO_BLOCKS.map(block => [block, { kind: "blocked", block }, block]), ["package refusal", refusal, "trust-required"]
    ]) for (const wanted of [true, false]) {
        const run = create(wanted);
        run.drive("build", value);
        assert.deepEqual(run.logs, wanted ? ["jarvis-session: build=blocked block=" + block] : [], name + ": boot " + wanted + " log");
    }
    // Actual action results whose diagnosis a successful stopped status
    // cannot reconstruct. New actions and authoritative package states
    // replace the attempt; a failed status probe still shows its own cause.
    for (const [name, failure] of [["no-account", { kind: "blocked", block: "no-account" }],
        ["not-app", { kind: "blocked", block: "not-app" }], ["start failed", { kind: "failed" }], ["package refusal", refusal]]) {
        for (const [transition, verb, next, expectedNext, expectedStopped] of [
            ["stopped status", "status", stopped, failure, failure],
            ["fresh unread status", "status", { kind: "blocked", block: "unread" }, { kind: "blocked", block: "unread" }, failure],
            ["fresh package block", "status", refusal, refusal, stopped],
            ["live session", "status", running, running, stopped],
            ["Account selection while stopped", "change", stopped, stopped, stopped],
            ["new start failure", "start", { kind: "failed" }, { kind: "failed" }, { kind: "failed" }],
            ["new start running", "start", running, running, stopped]
        ]) {
            const run = create(true);
            run.drive("build", failure);
            assert.deepEqual(run.drive(verb, next), expectedNext, name + " / " + transition);
            assert.deepEqual(run.drive("status", stopped), expectedStopped, name + " / " + transition + " / next stopped");
        }
        const run = create(true);
        run.drive("build", failure);
        const wantedHandler = source.match(/^    onWantedChanged: \{\n([\s\S]*?)^    \}/m);
        assert.ok(wantedHandler, "the boot-choice handler is read");
        const changed = vm.runInNewContext("(function () {" + wantedHandler[1] + "})", run.context);
        for (const wanted of [false, true]) {
            run.context.wanted = wanted;
            run.context.shell.settings.startAtBoot = wanted;
            changed();
            assert.deepEqual(run.drive("status", stopped), stopped, name + " / boot choice / " + (wanted ? "back on" : "off"));
        }
    }
    // Repair ends through this actual callback. Placement is re-probed,
    // so a repaired package never retains the old missing-program block.
    const repair = create(true);
    repair.drive("build", { kind: "blocked", block: "package" });
    const repaired = source.match(/^    onRepairEndedAtChanged: ([^\n]+)/m);
    assert.ok(repaired, "the repair completion handler is read");
    vm.runInNewContext("(function () {" + repaired[1] + "})", repair.context)();
    assert.deepEqual(plain(repair.calls), [["status", "~/Jarvis", ["~/Jarvis"]]], "Repair completion asks for status");
    assert.deepEqual(repair.drive("status", stopped), stopped, "repair re-probes package");
    verifySessionRetry(gate, source);
}

function verifySessionRetry(gate, source) {
    const read = name => {
        const method = source.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(method, name + ": the production handler is read");
        return method[0];
    };
    const create = () => {
        const published = [], logs = [];
        const deferred = [];
        let now = 0;
        const helper = { running: false, command: [] };
        const context = { helper, roleReading: { home: "~/Jarvis", reach: { kind: "main" } },
            program: "/fixture/session-control.js", Quickshell: { shellDir: "/fixture/shell" },
            Qt: { callLater: fn => deferred.push(fn) },
            shell: { settings: { home: "~/Jarvis", startAtBoot: true } }, wanted: true,
            sessionHome: "~/Jarvis", unapplied: "", result: null, startFailure: null, waiting: [], following: null, launchWaitMs: 55000, Date: { now: () => now },
            output: "", errors: "", exitCode: 0, Gate: gate, console: { warn: line => logs.push(line) },
            publish: () => published.push(plain(gate.sessionStart(true, context.result, "main"))), takeNext: () => {} };
        context.warn = sessionWarning(source, logs);
        for (const name of ["reachFor", "selectedRole", "canStart", "call", "followStart"])
            context[name] = vm.runInNewContext("(" + read(name) + ")", context);
        context.root = context;
        const answered = vm.runInNewContext("(" + read("answered") + ")", context);
        return { context, helper, published, logs, advance(ms) { now += ms; },
            drainQueue() {
                context.takeNext = vm.runInNewContext("(" + read("takeNext") + ")", context);
                context.takeNext();
                while (deferred.length > 0) deferred.shift()();
            },
            answer(value) {
                helper.running = false;
                context.output = JSON.stringify(value) ?? "";
                answered();
            } };
    };
    // Off Jarvis main no failed start is tried again by itself.
    for (const role of ["satellite", "unknown"]) {
        const run = create();
        run.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
        run.context.roleReading = role === "unknown" ? null : { home: "~/Jarvis", reach: { kind: role } };
        run.answer({ kind: "answer", state: "failed", reason: "launch-failed", detail: "fixture", names: null, startAttempt: true });
        assert.equal(run.helper.running, false, role + ": a failed start is not tried again");
        assert.deepEqual(run.logs, ["jarvis-session: start=failed reason=launch-failed"], role + ": the issued start keeps its diagnosis");
    }
    const running = { kind: "answer", state: "running", reason: "existing", detail: "", names: null };
    const stopped = { ...running, state: "stopped", reason: "ended" };
    for (const [label, selected, reading] of [
        ["home switched", "~/Other", { home: "~/Other", reach: { kind: "main" } }],
        ["role changed", "~/Jarvis", { home: "~/Jarvis", reach: { kind: "satellite" } }]]) {
        const run = create();
        run.context.call("status", "~/Jarvis", ["~/Jarvis"]);
        run.context.call("build", "~/Jarvis", ["~/Jarvis", "resume", "on"]);
        assert.equal(run.context.waiting.length, 1, label + ": the build waits for status");
        run.context.shell.settings.home = selected;
        run.context.roleReading = reading;
        run.answer(stopped);
        run.drainQueue();
        assert.equal(run.helper.running, false, label + ": an inapplicable queued build launches nothing");
    }
    {
        const run = create();
        run.context.call("status", "~/Jarvis", ["~/Jarvis"]);
        run.context.call("build", "~/Jarvis", ["~/Jarvis", "resume", "on"]);
        run.context.shell.settings.home = "~/Other";
        run.context.roleReading = { home: "~/Other", reach: { kind: "satellite" } };
        run.context.call("status", "~/Other", ["~/Other"]);
        run.answer(stopped);
        run.drainQueue();
        assert.deepEqual(plain(run.helper.command.slice(4)), ["status", "~/Other"], "the old build does not swallow the selected Home's status");
    }
    {
        const run = create();
        run.context.call("status", "~/Jarvis", ["~/Jarvis"]);
        run.context.call("stop", "~/Jarvis", ["~/Jarvis"]);
        assert.equal(run.context.waiting.length, 1, "Stop waits for the status read");
        run.context.roleReading = { home: "~/Jarvis", reach: { kind: "satellite" } };
        run.answer(running);
        run.drainQueue();
        assert.equal(run.helper.running, false, "a queued Stop launches nothing after the role becomes satellite");
        run.context.shell.settings.home = "~/Other";
        run.context.roleReading = { home: "~/Other", reach: { kind: "main" } };
        run.context.call("stop", "~/Jarvis", ["~/Jarvis"]);
        assert.deepEqual(plain(run.helper.command.slice(4)), ["stop", "~/Jarvis"], "Stop can still reach the applied home from a selected main");
    }
    for (const reason of ["launch-failed", "handover-failed"]) for (const verb of ["build", "start", "change"]) {
        // Start carries the account its screen asked for; build and change
        // carry none, so their retry starts on the record.
        const args = verb === "change" ? ["~/Old", "~/Jarvis", "resume"] : verb === "build" ? ["~/Jarvis", "resume", "on"] : ["account", "~/Jarvis", "resume"];
        const kept = verb === "start" ? "account" : "";
        for (const second of [running, { kind: "answer", state: "failed", reason, detail: "fixture", names: null, startAttempt: true }]) {
            const run = create(), failure = { kind: "answer", state: "failed", reason, detail: "fixture", names: null, startAttempt: true };
            run.context.call(verb, "~/Jarvis", args);
            run.answer(failure);
            assert.equal(run.helper.running, true, reason + " / " + verb + ": automatic start");
            assert.deepEqual(plain(run.helper.command.slice(4)), ["start", kept, "~/Jarvis", "resume", "retry"], "the second attempt keeps the selection");
            assert.ok(run.published.every(row => row.action !== "retry"), "the first failure offers no Retry");
            assert.equal(run.logs[0], "jarvis-session: " + verb + "=failed reason=" + reason);
            run.answer(second);
            assert.equal(run.helper.running, false, "the second answer launches no third attempt");
            assert.deepEqual(plain(run.context.result), second, "the second answer is published with its cause");
            assert.equal(run.published.at(-1).action === "retry", second.state === "failed", "only a second failure offers Retry");
            run.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
            run.answer(failure);
            assert.equal(run.helper.running, true, "another independent start owns a fresh allowance");
        }
    }
    const blocks = Object.keys(gate.SESSION_BLOCKS).map(block => ({ kind: "blocked", block }));
    const packageBlocks = Object.keys(gate.SESSION_ROWS).filter(key => key.startsWith("blocked "))
        .map(key => ({ kind: "answer", state: "blocked", reason: key.slice(8), detail: "fixture", names: null }));
    for (const answer of [...blocks, ...packageBlocks, { kind: "failed" }, running]) for (const asynchronous of [false, true]) {
        const run = create();
        run.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
        if (asynchronous) {
            run.answer({ kind: "answer", state: "starting", reason: "launching", detail: "", names: null, startAttempt: true });
            run.context.followStart();
        }
        run.answer(answer);
        assert.equal(run.helper.running, false, JSON.stringify(answer) + ": no automatic retry");
        assert.equal(run.context.following, null, JSON.stringify(answer) + ": the terminal answer ends any follow");
    }
    // The package's status can read a saved launch failure even though this
    // shell issued no start. Only the main computer owns that diagnosis.
    const savedFailure = { kind: "answer", state: "failed", reason: "launch-failed", detail: "fixture", names: null };
    for (const [label, reading] of [
        ["role unread", null],
        ["satellite", { home: "~/Jarvis", reach: { kind: "satellite" } }],
        ["main", { home: "~/Jarvis", reach: { kind: "main" } }]
    ]) {
        const run = create();
        run.context.roleReading = reading;
        run.context.call("status", "~/Jarvis", ["~/Jarvis"]);
        run.answer(savedFailure);
        assert.equal(run.helper.running, false, label + ": reading a failed session starts nothing");
        assert.deepEqual(run.logs, label === "main" ? ["jarvis-session: status=failed reason=launch-failed"] : [],
            label + ": saved session failure logs only on Jarvis main");
        if (label === "main") {
            const row = run.published.at(-1);
            assert.equal(row.tone, "danger");
            assert.equal(row.action, "retry");
        }
    }
    const switched = create();
    switched.context.roleReading = { home: "~/Jarvis", reach: { kind: "satellite" } };
    switched.context.call("status", "~/Jarvis", ["~/Jarvis"]);
    switched.context.shell.settings.home = "~/Other";
    switched.context.roleReading = { home: "~/Other", reach: { kind: "main" } };
    switched.answer(savedFailure);
    assert.deepEqual(switched.logs, [], "a main role for another home does not own a stale status failure");

    const noAnswer = create();
    noAnswer.context.roleReading = { home: "~/Jarvis", reach: { kind: "satellite" } };
    noAnswer.context.call("status", "~/Jarvis", ["~/Jarvis"]);
    noAnswer.answer(undefined);
    assert.deepEqual(noAnswer.logs, [], "no helper answer on a satellite writes no failure line");
    for (const verb of ["build", "change"]) {
        const run = create();
        const args = verb === "build" ? ["~/Jarvis", "resume", "off"] : ["~/Old", "~/Jarvis", "resume"];
        run.context.call(verb, "~/Jarvis", args);
        run.answer({ kind: "answer", state: "failed", reason: "launch-failed", detail: "fixture", names: null });
        assert.equal(run.helper.running, false, verb + ": a read of an earlier failure starts nothing");
    }
    for (const state of ["starting", "handing-over"]) {
        const pending = { kind: "answer", state, reason: state === "starting" ? "launching" : "succession", detail: "", names: null };
        const failure = { kind: "answer", state: "failed", reason: "launch-failed", detail: "fixture", names: null };
        const run = create();
        run.context.call("build", "~/Jarvis", ["~/Jarvis", "resume", "on"]);
        run.answer({ ...pending, startAttempt: true });
        assert.notEqual(run.context.following, null, state + ": the issued start remains owned");
        run.context.followStart();
        assert.deepEqual(plain(run.helper.command.slice(4)), ["status", "~/Jarvis"], state + ": the owner follows through status");
        run.answer(failure);
        assert.deepEqual(plain(run.helper.command.slice(4)), ["start", "", "~/Jarvis", "resume", "retry"], state + ": delayed failure retries once");
        run.answer({ ...pending, startAttempt: true });
        run.context.followStart();
        run.answer(failure);
        assert.equal(run.helper.running, false, state + ": a delayed second failure starts no third attempt");
        assert.equal(run.context.following, null, state + ": the terminal answer ends its follow");
        assert.equal(run.published.at(-1).action, "retry", state + ": the delayed second failure offers Retry");

        const success = create();
        success.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
        success.answer({ ...pending, startAttempt: true });
        success.context.followStart();
        success.answer(running);
        assert.equal(success.context.following, null, "a running answer ends the launch follow");
        success.context.followStart();
        assert.equal(success.helper.running, false, "a finished launch has no background reads");

        const readOnly = create();
        readOnly.context.call("status", "~/Jarvis", ["~/Jarvis"]);
        readOnly.answer(pending);
        assert.equal(readOnly.context.following, null, "a plain pending status starts no follow");

        const roleLost = create();
        roleLost.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
        roleLost.answer({ ...pending, startAttempt: true });
        roleLost.context.roleReading = { home: "~/Jarvis", reach: { kind: "satellite" } };
        roleLost.context.followStart();
        assert.equal(roleLost.context.following, null, "a role change ends a pending follow");
        assert.equal(roleLost.helper.running, false, "a satellite does not poll a pending main launch");

        const bound = create();
        bound.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
        bound.answer({ ...pending, startAttempt: true });
        bound.advance(55000);
        bound.context.followStart();
        assert.equal(bound.context.following, null, "the launch follow ends at its bound");
        assert.equal(bound.helper.running, false, "an unfinished launch at the bound starts no retry");
        assert.equal(bound.logs.at(-1), "jarvis-session: start=failed reason=follow-timeout");

        const superseded = create();
        superseded.context.call("start", "~/Jarvis", ["account", "~/Jarvis", "resume"]);
        superseded.answer({ ...pending, startAttempt: true });
        superseded.context.followStart();
        superseded.context.shell.settings.home = "~/Other";
        superseded.context.roleReading = { home: "~/Other", reach: { kind: "main" } };
        superseded.context.call("change", "~/Other", ["~/Jarvis", "~/Other", "resume"]);
        superseded.answer(failure);
        assert.equal(superseded.helper.running, false, "a late failure of a superseded start launches nothing");
        assert.equal(superseded.context.following, null, "a new selection ends the old follow");
        assert.equal(superseded.context.waiting.length, 1, "the newer selection stays in the existing queue");
    }
}

// The service's start refused by its own hello check (Service.qml
// refuseStart): the cause names the setting the refusal names, by its
// Settings label, and links its field; the stopped status offers no retry;
// a change of that setting, and no other, ends the refusal. Rows: [label,
// key the refusal names, settings after it, whether the refusal holds].
function verifyStartRefusal(gate) {
    const label = manifest.schema.fallbacks.label;
    const settings = { ...plain(manifest.settings), fallbacks: [{ brain: "cli:fixture", model: "" }] };
    const refusal = gate.startRefusal("fallbacks", label, settings);
    const words = gate.startCause(refusal.cause);
    assert.equal(words.kind, "setting-refused", "a named setting's refusal");
    assert.ok(words.lines[0].includes(label), "the detail names the setting by its label");
    const link = pageReference.parse(words.action);
    assert.deepEqual([link.words, link.page, link.tab], [label, "vgs.jarvis", "Settings/fallbacks"], "the action links the setting's field");
    const daemon = plain(gate.startStatus(refusal.cause, false));
    assert.deepEqual([daemon.tone, daemon.hint], ["danger", words.action], "the stopped status says what to change, not that Jarvis retries");
    assert.equal(judge.statusWrite(manifest, {}, "daemon", daemon).ok, true, "the daemon value fits its entry");
    const fixed = [{ name: "1", brain: "cli:fixture", model: "" }];
    for (const [row, key, after, holds] of [
        ["unchanged", "fallbacks", settings, true],
        ["another setting changed", "fallbacks", { ...settings, holdToTalk: !settings.holdToTalk }, true],
        ["the setting changed", "fallbacks", { ...settings, fallbacks: fixed }, false],
        ["no setting named, unchanged", "", settings, true],
        ["no setting named, any setting changed", "", { ...settings, holdToTalk: !settings.holdToTalk }, false]
    ])
        assert.equal(gate.refusalHolds(gate.startRefusal(key, key === "" ? "" : label, settings), after), holds, row);
    for (const [row, key, named] of [["no setting", "", ""], ["a label that cannot be a link's words", "fallbacks", "Backup [models]"], ["no label", "fallbacks", ""]])
        assert.equal(gate.startCause(gate.startRefusal(key, named, settings).cause).kind, "settings-refused", row + ": the settings cause");
}

function verifyChipTitles(gate) {
    const titles = gate.START_CAUSES.map(([, words]) => words.title).concat([gate.DAEMON_EXIT.title]);
    assert.equal(titles.length >= 6, true, "the start cause table is read");
    for (const title of titles)
        assert.equal(title.length <= CHIP_TITLE_MAX, true, JSON.stringify(title) + " fits the Setup status chip");
}

// LocalRuntime.qml's checked(), SOURCE's, run as the reader runs it: a
// check that exits non-zero, answers no JSON or passes its deadline gives
// SetupGate's failure for the reader's entry, and an answer gives its parse.
function verifyCheckedReader(gate, source) {
    const checked = source.match(/^    function checked\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(checked, "LocalRuntime.qml declares checked()");
    const entry = manifest.status.localRuntime;
    for (const [label, timedOut, code, output, want] of [
        ["a check that exits non-zero", false, 77, "", gate.checkFailure("failed", entry)],
        ["a check that answers no JSON", false, 0, "not JSON", gate.checkFailure("unreadable", entry)],
        ["a check past its deadline", true, -1, "", gate.checkFailure("timeout", entry)],
        ["a check that answers", false, 0, JSON.stringify(LOCAL_ABSENT), LOCAL_ABSENT]]) {
        const got = vm.runInNewContext("(" + checked[0] + ")", { Gate: gate, shell: { manifest }, statusKey: "localRuntime", timedOut, code, output })();
        assert.deepEqual(plain(got), plain(want), label + ": the reader's value");
    }
}
// Service.qml's publishSetup, SERVICESOURCE's: once the Voice step's value
// changes it stores the value as voiceStep and then has the Local voice
// reader publish its row again, and it does neither while the value stays:
// [label, the daemon's answer, whether the row is published again].
function verifyVoiceStepRepublish(gate, serviceSource) {
    const publishSetup = serviceSource.match(/^    function publishSetup\(answer\) \{\n[\s\S]*?^    \}/m);
    assert.ok(publishSetup, "Service.qml declares publishSetup");
    const values = {};
    const calls = [];
    const writes = [];
    const context = { ...SERVICE_IMPORTS, Gate: gate, localTier: TIER_IDLE, homeRepair: { result: { kind: "unavailable" } }, homePathRead: { kind: "ready", path: "/home/user/Fixture" }, dictationState: null, voiceProvider: "local", accountReader: { modelAccess: { kind: "checking" } }, sessionState: null, setupAnswer: { kind: "checking" },
        voiceStep: readiness(gate, { kind: "checking" }).setupVoice, sessionStart: { result: null }, mainReach: { kind: "main" },
        shell: { manifest, shortcut: { keys: null }, settings: { voiceProvider: "local", holdToTalk: true, voiceAccount: "", startAtBoot: false }, requirements: { missing: [] }, status: { values, isOk: judge.statusReplyOk, set: (key, value) => { writes.push(key); values[key] = value; return "ok"; } } } };
    context.localRuntime = { setupCause: "", republish: () => { calls.push(plain(context.voiceStep)); return true; } };
    const publish = vm.runInNewContext("(" + publishSetup[0] + ")", context);
    for (const [label, answer, republished] of [
        ["checking", { kind: "checking" }, true],
        ["checking again", { kind: "checking" }, false],
        ["local voice to do", { kind: "answered", causes: ["speech=local-not-set-up"] }, true],
        ["local voice to do again", { kind: "answered", causes: ["speech=local-not-set-up"] }, false],
        ["done", { kind: "answered", causes: [] }, true]]) {
        const before = calls.length;
        publish(answer);
        assert.equal(calls.length - before, republished ? 1 : 0, label + ": the Local voice row is published again only for a changed Voice step");
        if (republished) assert.deepEqual(calls.at(-1), plain(values.setupVoice), label + ": the row is shaped beside the published Voice step");
    }
    // The summary publishSetup writes is judged beside the session row, and
    // each answer of the session publishes it again (the SessionStart
    // element's handler, read from the source: its shape, not its run).
    context.sessionStart.result = { kind: "answer", state: "blocked", reason: "tmux-missing", detail: "", names: null };
    publish({ kind: "answered", causes: [] });
    assert.deepEqual(plain(values.setup), plain(gate.sessionSummary(readiness(gate, { kind: "answered", causes: [] }).setup,
        gate.sessionStart(false, context.sessionStart.result, "main"))), "the published summary names a session that cannot start");
    assert.notDeepEqual(plain(values.setup), plain(readiness(gate, { kind: "answered", causes: [] }).setup), "the session changes the published summary");
    assert.match(serviceSource, /^ {4}Jarvis\.SessionStart \{[^\n]*onResultChanged: root\.publishShellSetup\(\)/m, "each session answer publishes the summary again");
    // The Voice step reads the download size and a failed setup from the
    // tier reading, so each tier reading publishes it again.
    context.localTier = { ...TIER_IDLE, pickSize: "685 MB" };
    publish({ kind: "answered", causes: ["speech=local-not-set-up"] });
    assert.ok(values.setupVoice.hint.includes("685 MB"), "the Voice step names the tier reading's download size");
    assert.match(serviceSource, /^ {4}Jarvis\.LocalTier \{[^\n]*onReadingChanged: root\.publishShellSetup\(\)/m, "each tier reading publishes the Voice step again");
    const binding = serviceSource.match(/^    readonly property var spelledTalk: (.*)$/m);
    const handler = serviceSource.match(/^    onSpelledTalkChanged: (.*)$/m);
    const refresh = serviceSource.match(/^    function publishShellSetup\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(binding && handler && refresh, "the reactive Talk publication boundary");
    const queue = [];
    let names = keyNav.symbolNames(judge.CAPTURE_KEY_NAMES);
    context.ShortcutLabels = { shortcutText: key => keyNav.shortcutText(key, names) };
    context.effectiveKeys = { talk: "SUPER+code:44" };
    context.Qt = { callLater: fn => queue.push(fn) };
    context.root = context;
    context.publishSetup = publish;
    context.publishShellSetup = vm.runInNewContext("(" + refresh[0] + ")", context);
    context.setupAnswer = { kind: "answered", causes: [] };
    for (const [label, native, expected] of [
        ["unresolved", null, null],
        ["resolved", { keysym: "j", codepoint: 106 }, "Hold Super+J while you speak"],
        ["layout changed", { keysym: "Cyrillic_o", codepoint: 1086 }, "Hold Super+О while you speak"],
        ["layout lost", null, null]
    ]) {
        names = Object.assign(keyNav.symbolNames(judge.CAPTURE_KEY_NAMES), { "CODE:44": native });
        context.spelledTalk = vm.runInNewContext(binding[1], context);
        vm.runInNewContext(handler[1], context);
        assert.equal(queue.length, 1, label + ": the name change queues publication");
        queue.shift()();
        const hint = values.setupVoice.hint;
        const resolution = keyNav.shortcutText(context.effectiveKeys.talk, names);
        const reference = pageReference.parse(hint);
        assert.equal(resolution.kind, native === null ? "unresolved" : "resolved", label + ": the binding resolves in the current layout");
        if (native === null) {
            assert.equal(hint, resolution.text, label + ": the stored Voice step carries the shared shortcut guidance");
            assert.deepEqual([reference.page, reference.tab], ["vgs.settings", ""], label + ": the guidance opens Settings");
        } else {
            assert.equal(reference.text, expected, label + ": the stored Voice step follows the layout");
            assert.equal(reference.page, "", label + ": the resolved shortcut needs no Settings link");
        }
    }
    const retainedShell = context.shell;
    context.shell = null;
    const writesBeforeRelease = writes.length;
    let released;
    assert.doesNotThrow(() => { released = context.publishShellSetup(); }, "a queued publication after release writes nothing");
    assert.equal(released, false);
    assert.equal(writes.length, writesBeforeRelease, "a queued publication after release performs no status write");
    context.shell = retainedShell;
}
