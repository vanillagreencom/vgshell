#!/usr/bin/env node
// Exercises the setup judge (shell/Commons/SetupState.js) and the Settings
// page's view of it (vgs.settings/Steps.js) with PluginLogic's manager
// rows.
// - Needs attention: the failed rows, then the ones only the user can
//   finish, then the ones that wait, with what each offers and what counts.
//   An extra never stands there before the user added it.
// - Where every other row stands: under its setting, in its group or in
//   Extras. Every step of every shipped manifest is named here with its
//   place, so a new one without a place fails.
// - What each row draws and offers, and the status judge behind it.
// Expected placements and actions are independent data. Each control edits
// production source and fails its named assertion.
// loads: shell/Commons/* shell/Ui/* shell/Core/* shell/plugins/*/manifest.json -- the world links the shell folders and core files it lists, and the places read every manifest
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");
const root = path.join(__dirname, "..");
const file = path.join(root, "shell/plugins/vgs.settings/Steps.js");
const setupFile = path.join(root, "shell/Commons/SetupState.js");
const setup = load(setupFile);
const values = load(path.join(root, "shell/Commons/SettingValues.js"));
const loadSteps = (from, readiness = setup) => load(from, { "qs.Commons 1.0": { SetupState: readiness, SettingValues: values } });
const producerFile = path.join(root, "shell/Core/PluginLogic.js");
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message);
const entry = (label, more) => Object.assign({ label: label, icon: "wrench", group: "Fixture" }, more);
const tui = {
    required: { entry: entry("Set model"), requires: ["required-a"] },
    feature: { entry: entry("Configure feature"), requires: [] },
    configure: { entry: entry("Configure", { settings: true }), requires: [] },
    task: { entry: entry("Sign in"), requires: ["optional-tool"] },
    chore: { entry: entry("Run chore"), requires: [] },
    extra: { entry: entry("Feature action"), requires: [] },
    fixing: { entry: null, requires: [] }
};
const status = {
    model: { type: "state", label: "Model", setup: true, action: { label: "Set model", tui: "required" } },
    home: { type: "state", label: "Home", setup: true, hint: "Choose a home folder first" },
    account: { type: "state", label: "Account", setup: true, settings: true, group: "Account", actions: { signIn: { label: "Sign in", tui: "task" }, out: { label: "Sign out", tui: "required" } } },
    extra: { type: "state", label: "Extra", setup: "optional", setting: "feature", hint: "Adds the feature", action: { label: "Configure feature", tui: "feature" } },
    loose: { type: "state", label: "Loose", setup: "optional" },
    keys: { type: "presenceList", label: "Provider keys", setting: "feature" },
    accountKeys: { type: "presenceList", label: "Account keys", settings: true, group: "Account" },
    pairs: { type: "rows", label: "Pairs", settings: true, rowActions: { check: { label: "Check", handler: true }, edit: { label: "Edit", handler: true, confirm: true }, remove: { label: "Remove", handler: true, tone: "danger" } } },
    history: { type: "rows", label: "History" },
    fact: { type: "state", label: "Automatic work", action: { label: "Open log", tui: "fixing" } }
};
const ready = { tone: "ok", text: "Ready", action: false };
const blocked = { tone: "warning", text: "Waiting for account" };
const modelOpen = { tone: "warning", text: "Needs a key", action: true };
const allDone = { model: ready, home: ready, account: Object.assign({}, ready, { action: "out" }), extra: ready, loose: ready, fact: ready };
const on = { id: "acme.fixture", enabled: true, name: "Fixture", startState: "running", failureExplanation: "", keyTool: "" };
const off = { ...on, enabled: false };
const starting = { ...on, startState: "starting" };
const failed = { ...on, startState: "failed", failureExplanation: "This plugin could not start." };
// A step the user cannot act on, as its plugin publishes it, one a missing
// or outdated tool blocks, and one VGS checks.
const unavailable = { tone: "warning", text: "No reader on this computer", hint: "Connect a reader to set this up", available: false };
const toolBlocked = { tone: "warning", text: "Needs its tool", action: "tools" };
const pending = { tone: "info", text: "Working", pending: true };
const without = (values, key) => Object.fromEntries(Object.entries(values).filter(([name]) => name !== key));

// Where every setup step of the shipped plugins stands: Attention for a
// required step the page draws only while it is open, a setting's key for
// an extra under it, else the group it names, Extras for none (design,
// VGS-2924). A step missing here has no place anyone chose.
const STEP_PLACES = {
    "vgs.agent-warden": { setup: "Attention" },
    "vgs.ai-usage": { claude: "showClaude", codex: "showCodex" },
    "vgs.automations": { linger: "Extras" },
    "vgs.bluetooth": { service: "Attention" },
    "vgs.capture": { languages: "ocrLanguages" },
    "vgs.displays": { appleAccess: "brightnessStep", ddcAccess: "brightnessStep" },
    "vgs.google-drive": { cloudKeys: "Attention", connection: "Google account", firstPair: "Attention", pairList: "Attention", initialization: "Attention", schedule: "Attention" },
    "vgs.greeter": { greeter: "Attention", unattendedRestart: "Extras", restartRecovery: "Extras" },
    "vgs.jarvis": { jarvisMain: "Home", clonedVoiceSetup: "clonedVoice", instructions: "home", sessionStart: "startAtBoot", browser: "Extras", screenSetup: "skydive",
        input: "Extras", setupHome: "Attention", setupPackage: "home", localModel: "AI model", setupModel: "Attention", setupVoice: "Attention", setupFleet: "Extras" },
    "vgs.polkit": { agent: "Attention" },
    "vgs.power": { powerKey: "Attention", lidSwitch: "lidAction", diskSleep: "Extras", wakeSources: "Attention" },
    "vgs.printers": { printing: "Attention" },
    "vgs.remote-desktop": { ssh: "hosting" },
    "vgs.screen-mirroring": { discovery: "Extras", firewall: "Extras", receiverFirewall: "Extras" },
    "vgs.tailscale": { setup: "Attention" },
    "vgs.themes": { browserTheming: "Extras" },
    "vgs.traffic": { capture: "Extras" },
    "vgs.updates": { autoAccess: "Attention", accessState: "autoUpdate", autoSupport: "autoUpdate" },
    "vgs.voice": { setup: "Attention", otherService: "Attention" },
    "vgs.vpn": { killSwitch: "Extras" }
};
function verifyPlaces(logic, producer, readiness) {
    const base = path.join(root, "shell", "plugins");
    const seen = {};
    const manifests = {};
    for (const id of fs.readdirSync(base).filter(name => fs.existsSync(path.join(base, name, "manifest.json")))) {
        const judged = producer.validateManifest(JSON.parse(fs.readFileSync(path.join(base, id, "manifest.json"), "utf8")), path.join(base, id));
        assert.ok(judged.ok, id + ": " + judged.error);
        manifests[id] = judged.manifest;
    }
    const ids = Object.keys(manifests);
    const config = { plugins: [] };
    const stages = producer.idleStages(manifests, ids, config).stages;
    const idleFields = Object.values(producer.idleSettingFields(manifests, ids, config, stages));
    const plugins = ids.map(id => ({ ...manifests[id], enabled: true, idleFields,
        paneHolder: manifests[id].kinds.includes("pane") ? "vgs.system" : "" }));
    for (const manifest of plugins) {
        const id = manifest.id;
        const rows = producer.statusRows(manifest, {});
        const owner = producer.requirementOwner(manifest, { nvidia: { state: "present" } });
        const missing = producer.requirementRows(owner, manifest.requirements.map(row => row.name), {});
        const beside = logic.besideRows(rows, missing, manifest, plugins);
        const moved = entry => entry.setting !== "" && logic.settingPage(manifest, entry.setting, plugins) !== "";
        const placeOf = key => beside.filter(row => row.key === key).map(row => row.setting === "" ? row.group : row.setting);
        const steps = rows.filter(readiness.isStep);
        // Every step once its plugin runs and reads it as undone.
        const open = readiness.setupProblems(steps.map(row => Object.assign({}, row, { report: "reported", tone: "warning", value: { text: "Open" } })), [], on).map(row => row.key);
        for (const step of steps) {
            const own = placeOf(step.key);
            const places = own.length > 0 ? own : open.includes(step.key) ? ["Attention"] : [];
            const declared = (STEP_PLACES[id] || {})[step.key] || "no place";
            if (moved(step)) same(step.setting, declared, id + ": step " + step.key + " names its field");
            const expected = moved(step) ? "Extras" : declared;
            same(places, [expected], id + ": step " + step.key + " has the place the design gives it");
            same(open.includes(step.key), step.setup === "required", id + ": step " + step.key + " needs attention only while the plugin needs it");
            if (step.setup === "optional" && step.type === "state") {
                const value = { tone: "warning", text: "Unavailable", available: false, hint: "Choose a device" };
                const reported = producer.statusRows(manifest, { [step.key]: value }).find(row => row.key === step.key);
                const drawn = logic.stepView(reported, String, on, []);
                same([drawn.text, drawn.tone, drawn.hint], ["", "", value.hint], id + ": " + step.key + " explains an unavailable extra once");
            }
            seen[id + " " + step.key] = true;
        }
        for (const tool of missing) {
            const drawn = placeOf(readiness.toolKey(tool.name));
            const wanted = readiness.setupProblems([], missing, on).some(row => row.key === readiness.toolKey(tool.name));
            same([drawn.length, wanted], [tool.optional && !tool.requestOnly ? 1 : 0, !tool.optional], id + ": tool " + tool.name + " stands in one place");
            if (tool.optional && !tool.requestOnly && moved(tool))
                same(drawn, ["Extras"], id + ": tool " + tool.name + " stays reachable when its setting moves");
        }
        same(logic.besideRows([], producer.requirementRows(owner, [], {})), [], id + ": an installed tool leaves Settings");
    }
    same(Object.keys(STEP_PLACES).flatMap(id => Object.keys(STEP_PLACES[id]).map(key => id + " " + key)).filter(name => !seen[name]), [], "every named step is a shipped one");
    const clock = producer.validateManifest(JSON.parse(fs.readFileSync(path.join(base, "vgs.clock", "manifest.json"), "utf8")), path.join(base, "vgs.clock")).manifest;
    const browsers = ["chromium", "google-chrome-stable", "brave", "vivaldi-stable", "microsoft-edge-stable"];
    const without = producer.requirementRows(clock, browsers, {});
    same([logic.besideRows([], without), readiness.setupProblems([], without, on), logic.toolsView(without).tools.filter(row => browsers.includes(row.name))], [[], [], []],
        "Clock's five browsers are choices of a list: no page names one as missing");
}

// What a closed entry of each shipped list with several fields reads, by its
// manifest: [plugin, list, its published choices, the fields that differ
// from a new entry's, the name, the second line]. A choice's id is never
// read, and the list with no such field here fails.
const ENTRY_LINES = [
    ["vgs.webapps", "apps", {}, { url: "https://news.example/", title: "News" }, "News", "https://news.example/"],
    ["vgs.webapps", "apps", {}, { url: "https://mail.google.com/" }, "Gmail", ""],
    ["vgs.webapps", "apps", {}, {}, "None", ""],
    ["vgs.scratchpads", "pads", {}, { command: "kitty --class notes", class: "notes", position: "bottom", preload: true }, "kitty --class notes", ""],
    ["vgs.scratchpads", "pads", {}, {}, "Terminal", ""],
    ["vgs.scratchpads", "pads", {}, { command: "", class: "" }, "Not set", ""],
    ["vgs.remote-desktop", "profiles", {}, { host: "studio", screen: "private", window: "fullscreen", clipboard: false }, "studio", "A separate display, Full screen"],
    ["vgs.remote-desktop", "profiles", {}, { host: "studio" }, "studio", "The display in use, In a window"],
    ["vgs.remote-desktop", "profiles", {}, {}, "No computer", "The display in use, In a window"],
    ["vgs.jarvis", "fallbacks", { brains: [{ value: "acct-1", label: "OpenAI, Work" }] }, { brain: "acct-1", model: "gpt-fast" }, "OpenAI, Work", "gpt-fast"],
    ["vgs.jarvis", "fallbacks", { brains: [{ value: "acct-1", label: "OpenAI, Work" }] }, { brain: "acct-1" }, "OpenAI, Work", "Jarvis default"],
    ["vgs.jarvis", "fallbacks", { brains: [] }, { brain: "acct-1" }, "Saved choice", "Jarvis default"],
    ["vgs.jarvis", "fallbacks", { brains: [] }, {}, "None", "Jarvis default"]
];
function verifyEntries(logic, producer) {
    const several = [];
    for (const id of fs.readdirSync(path.join(root, "shell/plugins")).filter(name => fs.existsSync(path.join(root, "shell/plugins", name, "manifest.json")))) {
        const schema = JSON.parse(fs.readFileSync(path.join(root, "shell/plugins", id, "manifest.json"), "utf8")).schema || {};
        for (const key of Object.keys(schema)) if (schema[key].type === "list" && Object.keys(schema[key].items).length > 1) several.push(id + "/" + key);
    }
    same(several.sort(), [...new Set(ENTRY_LINES.map(row => row[0] + "/" + row[1]))].sort(), "entries: every shipped list with several fields");
    for (const [id, key, values, fields, name, line] of ENTRY_LINES) {
        const manifest = JSON.parse(fs.readFileSync(path.join(root, "shell/plugins", id, "manifest.json"), "utf8"));
        const spec = manifest.schema[key], item = Object.assign({ name: "7" }, spec.defaults, fields);
        const read = logic.listItem(spec, item, producer.settingChoices({ schema: { [key]: spec } }, values, { [key]: [item] })[key][0]);
        same([read.text, read.secondary], [name, line], `entries: ${id} reads ${JSON.stringify(fields)}`);
    }
}
function verifyStageRoutes(logic, producer) {
    const manifests = {};
    for (const id of ["vgs.power", "vgs.displays", "vgs.screensaver", "vgs.lock"]) {
        const dir = path.join(root, "shell", "plugins", id);
        const result = producer.validateManifest(JSON.parse(fs.readFileSync(path.join(dir, "manifest.json"))), dir);
        assert.ok(result.ok, result.error);
        manifests[id] = result.manifest;
    }
    const config = { plugins: [] };
    const enabled = Object.keys(manifests);
    const fields = producer.idleSettingFields(manifests, enabled, config, producer.idleStages(manifests, enabled, config).stages);
    const pane = { ...manifests["vgs.power"], enabled: true, paneHolder: "vgs.system", idleFields: Object.values(fields) };
    for (const [id, stage, keys] of [
        ["vgs.displays", "dim", ["dimAfterSeconds", "dimPercent"]],
        ["vgs.screensaver", "screensaver", ["idleSeconds", "idleEnabled"]],
        ["vgs.lock", "lock", ["idleLockSeconds"]]
    ]) {
        const source = manifests[id];
        const route = target => keys.map(key => logic.settingPage(source, key, target ? [target] : []));
        const local = keys.map(() => "");
        same(route(pane), keys.map(() => pane.id), id + ": Power draws each winning field");
        same(route(null), local, id + ": a missing destination leaves fields local");
        same(route({ ...pane, enabled: false }), local, id + ": an off destination leaves fields local");
        const withStage = changes => ({ ...pane, idleFields: pane.idleFields.map(field =>
            field.stage === stage ? { ...field, ...changes } : field) });
        same(route(withStage({ plugin: "acme.other", setting: "after" })), local, id + ": a competitor leaves both fields local");
        same(route(withStage({ reason: "off" })), [pane.id, ...local.slice(1)], id + ": only the time offers Turn on");
    }
}

function verify(logic, producer, readiness = setup) {
    verifyStageRoutes(logic, producer);
    verifyEntries(logic, producer);
    const manifest = {
        status: status, tui: tui,
        requirements: producer.normalRequirements([
            { command: "required-a", packages: { pacman: "pkg-a" }, purpose: "Basic work" },
            { command: "required-b", packages: { pacman: "pkg-b" }, purpose: "More work" },
            { command: "optional-tool", packages: { pacman: "pkg-optional", aur: "pkg-a" }, optional: true, setting: "feature", purpose: "Optional feature" },
            { dbus: { bus: "system", name: "org.example.Tool", label: "Tool service" }, optional: true, group: "Account", purpose: "Its own feature" },
            { command: "loose-tool", optional: true, purpose: "Automatic alternative" },
            { command: "request-tool", optional: true, requestOnly: true, purpose: "One choice of a list" }
        ])
    };
    const screens = producer.listedTuis(manifest);
    const rows = values => producer.statusRows(manifest, values);
    const requirements = missing => producer.requirementRows(manifest, missing, {});
    const outdated = requirements([]).map(row => Object.assign({}, row, { state: row.name === "required-b" ? "outdated" : "present" }));
    const problems = (values, missing, plugin, failure) => readiness.setupProblems(rows(values), Array.isArray(missing) && missing.every(name => typeof name === "string") ? requirements(missing) : missing, plugin, failure);
    const offered = row => row.buttons.map(button => [button.kind, button.label].concat(button.commands === undefined ? [] : [button.commands]));
    same(producer.statusError(status, ["status", "tui"], tui, undefined) + producer.pagePlacementError(status, { feature: {} }, true, []), "", "the fixture is a status PluginLogic admits");

    // An action names a row by its label, and by its label and secondary line
    // together where the row says so, so two rows of one act stay apart.
    const allowed = folder => ({ id: folder, label: "Run any command", secondary: "In " + folder, namedBySecondary: true, actions: ["remove"] });
    const named = logic.rowsView(rows({ pairs: [allowed("/home/u/a"), allowed("/home/u/b"), { id: "p", label: "Delete", secondary: "/home/U/p", namedBySecondary: true, actions: ["remove"] }, { id: "w", label: "Work", secondary: "In /home/u/w", actions: ["check", "remove"] }] })
        .find(row => row.key === "pairs"), on).rows;
    same(named.map(row => [row.text].concat(row.actions.concat([row.remove]).map(action => action.name))), [
        ["Run any command", "Remove Run any command in /home/u/a"], ["Run any command", "Remove Run any command in /home/u/b"],
        ["Delete", "Remove Delete /home/U/p"], ["Work", "Check Work", "Remove Work"]],
        "rows: each action names its whole row");

    // Needs attention: [name, values, missing tools, the plugin, each row as
    // [key, kind, what it offers], the count].
    const rest = without(allDone, "home");
    const T = key => "tool:" + key;
    for (const [name, values, missing, plugin, want, count] of [
        ["nothing open", allDone, [], on, [], 0],
        ["one failed row beside done ones", { ...allDone, model: { tone: "danger", text: "Refused", action: true } }, [], on, [["model", "failed", [["status", "Set model"]]]], 1],
        ["failed, then open, then waiting, whatever the manifest order", { model: modelOpen, home: unavailable, account: { tone: "danger", text: "Sign-in refused", action: "signIn" }, extra: ready, loose: ready }, [], on,
            [["account", "failed", [["status", "Sign in"]]], ["model", "todo", [["status", "Set model"]]], ["home", "waiting", []]], 2],
        ["a step with nothing to press", { ...allDone, home: blocked }, [], on, [["home", "todo", []]], 1],
        ["required tools missing: one row each, one question", { ...allDone, model: modelOpen }, ["required-a", "required-b", "optional-tool"], on,
            [[T("required-a"), "todo", [["install", "Install", ["required-a", "required-b"]]]], [T("required-b"), "todo", [["install", "Install", ["required-a", "required-b"]]]], ["model", "todo", [["status", "Set model"]]]], 3],
        ["a required tool out of date", allDone, outdated, on, [[T("required-b"), "todo", [["install", "Update", ["required-b"]]]]], 1],
        ["only an optional tool missing", allDone, ["optional-tool", "org.example.Tool", "loose-tool", "request-tool"], on, [], 0],
        ["a step that waits for a required tool", { ...allDone, home: toolBlocked }, ["required-a"], on, [[T("required-a"), "todo", [["install", "Install", ["required-a"]]]], ["home", "waiting", []]], 1],
        ["a required step that needs an optional tool", { ...allDone, home: toolBlocked }, ["optional-tool"], on, [["home", "todo", [["install", "Install", ["optional-tool"]]]]], 1],
        ["a step the user cannot act on", { ...allDone, home: unavailable }, [], on, [["home", "waiting", []]], 0],
        ["a step VGS checks", { ...allDone, home: pending }, [], on, [["home", "waiting", []]], 0],
        ["a step not published yet", rest, [], on, [["home", "waiting", []]], 0],
        ["extras not added", { ...allDone, extra: { tone: "info", text: "Not set up", action: true }, loose: { tone: "warning", text: "Not allowed" } }, [], on, [], 0],
        ["an extra that broke after he added it", { ...allDone, extra: { tone: "danger", text: "Feature failed", action: true } }, [], on, [["extra", "failed", [["status", "Configure feature"]]]], 1],
        ["a plugin that starts", allDone, [], starting, [["model", "waiting", []], ["home", "waiting", []], ["account", "waiting", []]], 0],
        ["a plugin that could not start", { ...allDone, extra: { tone: "danger", text: "Feature failed" } }, ["required-a"], failed,
            [[T("required-a"), "todo", [["install", "Install", ["required-a"]]]], ["model", "waiting", []], ["home", "waiting", []], ["account", "waiting", []]], 1],
        ["a plugin that is off", { model: modelOpen }, ["required-a"], off, [], 0]
    ]) {
        const got = problems(values, missing, plugin);
        same(got.map(row => [row.key, row.kind, offered(row)]), want, "attention: " + name);
        same(readiness.attentionCount(got), count, "attention: " + name + ": the count");
        same(new Set(got.map(row => row.slot)).size, got.length, "attention: " + name + ": each row keeps a slot of its own");
    }
    same([readiness.attentionTone(problems({ ...allDone, model: modelOpen }, [], on)), readiness.attentionTone(problems({ ...allDone, extra: { tone: "danger", text: "Failed" }, model: modelOpen }, [], on))],
        ["warning", "danger"], "attention: the count is in danger while a row failed");
    // What a row says: [name, values, missing, the plugin, its text, whether
    // it is checked, the action it offers later].
    for (const [name, values, missing, plugin, text, checking, disabled] of [
        ["a step's own hint", { ...allDone, home: blocked }, [], on, status.home.hint, false, ""],
        ["a step without a hint", { ...allDone, model: modelOpen }, [], on, "Needs a key", false, ""],
        ["a failed step says what failed and what to do", { ...allDone, home: { tone: "danger", text: "Folder is gone", hint: "Choose another folder" } }, [], on, "Folder is gone. Choose another folder.", false, ""],
        ["a step the user cannot act on", { ...allDone, home: unavailable }, [], on, unavailable.hint, false, ""],
        ["a waiting step greys its action", { ...allDone, model: unavailable }, [], on, unavailable.hint, false, "Set model"],
        ["a checked step", { ...allDone, home: pending }, [], on, readiness.CHECKING_LINE, true, ""],
        ["a step of a plugin that could not start", {}, [], failed, failed.failureExplanation, false, "Set model"]
    ]) {
        const row = problems(values, missing, plugin)[0];
        same([row.text, row.checking, row.disabled], [text, checking, disabled], "attention text: " + name);
    }

    // The rows of a list on Settings that failed, with the list's own fix.
    const pair = (id, tone, actions) => ({ id: id, label: "Pair " + id, state: { tone: tone, text: "State " + id }, actions: actions });
    const pairRows = [pair("a", "danger", ["edit", "check", "remove"]), pair("b", "danger", ["edit", "remove"]), pair("c", "warning", ["check"]), pair("d", "ok", [])];
    same(problems({ ...allDone, pairs: pairRows, history: [{ id: "old", label: "Old run", state: { tone: "danger", text: "Failed" } }],
        keys: [{ label: "OpenAI", value: "unsafe", secret: "openai" }, { label: "Gemini", value: "absent", secret: "gemini" }] }, [], on)
        .map(row => [row.key, row.kind, row.label, row.text, offered(row), row.buttons[0].tab || row.buttons[0].row]),
        [["keys", "failed", "OpenAI", readiness.UNSAFE_KEY, [["show", "Show"]], "Settings/keys"],
            ["pairs", "failed", "Pair a", "State a", [["row", "Check"]], "a"],
            ["pairs", "failed", "Pair b", "State b", [["show", "Show"]], "Settings/pairs"]],
        "lists: a failed key and each failed row count, a list of facts does not, and the fix is the list's own first safe action");
    const tenDone = Array.from({ length: 10 }, (_, index) => pair(String(index), "ok", []));
    const oneFailed = problems({ ...allDone, pairs: [pair("a", "danger", ["check"]), ...tenDone] }, [], on);
    same([oneFailed.map(row => [row.slot, row.kind, offered(row)]), readiness.attentionCount(oneFailed)],
        [[["pairs/a", "failed", [["row", "Check"]]]], 1], "attention: one failed list row beside ten done rows");

    // A failed install (the manager's installFailures entry).
    const failure = { action: "install", manager: "pacman", packages: ["pkg-a", "pkg-b"], lines: ["error: failed retrieving file", "error: failed to commit transaction"] };
    const silent = problems(allDone, ["required-a"], on, { ...failure, lines: [], run: "7-1" })[0];
    same([silent.text.includes("could not tell why"), silent.buttons[0].label], [true, "Try again"], "a quiet failure identifies the missing cause and offers retry");
    const unstarted = problems(allDone, ["required-a"], on, { ...failure, lines: [], run: null })[0];
    same([unstarted.text.includes("setup window"), unstarted.buttons[0].label], [true, "Try again"], "a failed launch names the setup window and offers retry");
    const twice = problems(allDone, ["required-a", "required-b"], on, failure);
    same(twice.map(row => [row.key, row.kind, offered(row), row.output.length]), [[T("required-a"), "failed", [["retry", "Try again", ["required-a", "required-b"]]], 2], [T("required-b"), "failed", [["retry", "Try again", ["required-a", "required-b"]]], 0]],
        "a failed install: each required tool it held failed, and the first alone draws the last lines");
    same(failure.packages.every(name => twice[0].text.includes(name)) && !/pkg run|pacman/.test(twice[0].text), true, "a failed install names its packages and no command");
    same(problems(allDone, ["required-a"], on, { ...failure, packages: ["pkg-other"] }).map(row => row.kind), ["todo"], "a failed install of another package fails no tool");
    same(problems(allDone, ["optional-tool"], on, { ...failure, packages: ["pkg-optional"] }), [], "an extra's failed install never needs attention");
    const extraTool = requirements(["optional-tool"]).find(row => row.name === "optional-tool");
    const toolSays = (row, held) => { const view = logic.toolView(row, held); return [view.error !== "", view.output.length, view.button === null ? null : [view.button.kind, view.button.commands]]; };
    same([toolSays(extraTool, null), toolSays(extraTool, { ...failure, packages: ["pkg-optional"] }), toolSays(extraTool, { ...failure, manager: "aur", packages: ["pkg-optional"] })],
        [[false, 0, ["install", ["optional-tool"]]], [true, 2, ["retry", ["optional-tool"]]], [false, 0, ["install", ["optional-tool"]]]], "an extra's own row installs it alone and says when its install failed");

    // Where the other rows stand.
    same(logic.besideRows(rows({}), requirements(["optional-tool", "org.example.Tool", "loose-tool", "request-tool", "required-a"])).map(row => [row.kind, row.key, row.setting, row.group]), [
        ["step", "account", "", "Account"], ["step", "extra", "feature", ""], ["step", "loose", "", "Extras"], ["keys", "keys", "feature", ""], ["keys", "accountKeys", "", "Account"],
        ["tool", T("optional-tool"), "feature", ""], ["tool", T("org.example.Tool"), "", "Account"], ["tool", T("loose-tool"), "", "Extras"]],
        "beside: a choice in its group, each extra by its setting, its group or Extras, and no required step or tool");
    same(logic.besideRows(rows(allDone), requirements([])).map(row => row.key), ["account", "extra", "loose", "keys", "accountKeys"], "beside: a done extra and a done choice keep their rows, an installed tool has none");
    same(["feature", "Keys", "Attention", "extra", T("loose-tool"), "gone", ""].map(key => logic.ownPageRow({ schema: { feature: {} } }, key)), [false, true, true, true, true, true, false],
        "links: only a schema field can stand on a Settings app page");
    const source = { schema: { feature: { page: "acme.pane" } } };
    const pane = { id: "acme.pane", enabled: true, paneHolder: "acme.host" };
    const places = plugins => logic.besideRows(rows({}), [extraTool], source, plugins)
        .filter(row => ["extra", "keys", T("optional-tool")].includes(row.key))
        .map(row => [row.setting, row.group]);
    const local = [["feature", ""], ["feature", ""], ["feature", ""]];
    same(places([pane]), [["", "Extras"], ["", "Extras"], ["", "Extras"]], "beside: a moved field leaves its step, keys and tool in Extras");
    same(places([{ ...pane, enabled: false }]), local, "beside: a disabled pane leaves the rows under their field");
    same(places([]), local, "beside: a missing pane leaves the rows under their field");
    verifyPlaces(logic, producer, readiness);

    // An extra's or a choice's own row: [name, entry, values, plugin, what it
    // reads as text and chip tone, its hint, its actions].
    const view = (key, values, plugin) => { const row = rows(values).find(item => item.key === key); return [logic.stepView(row, String, plugin, requirements([])), logic.lineButtons(row, plugin, requirements([]))]; };
    for (const [name, key, values, plugin, text, tone, hint, action] of [
        ["not added", "extra", { extra: { tone: "info", text: "Not set up", action: true } }, on, "", "", status.extra.hint, "Configure feature"],
        ["an extra with its own explanation", "extra", { extra: { tone: "info", text: "Waiting", hint: "Select a device", action: true } }, on, "Waiting", "", "Select a device", "Configure feature"],
        ["a problem with a tag", "extra", { extra: { tone: "warning", text: "Cannot start", action: true } }, on, "Cannot start", "warning", status.extra.hint, "Configure feature"],
        ["done", "extra", { extra: ready }, on, "Ready", "", status.extra.hint, null],
        ["a done choice with its Change", "account", allDone, on, "Ready", "", "", "Sign out"],
        ["checked", "extra", { extra: pending }, on, readiness.CHECKING_LINE, "", "", null],
        ["not published yet", "extra", {}, on, readiness.CHECKING_LINE, "", "", null],
        ["what this computer cannot do", "loose", { loose: unavailable }, on, "", "", unavailable.hint, null],
        ["off", "extra", {}, off, "", "", status.extra.hint, "Configure feature"],
        ["could not start", "extra", { extra: { tone: "info", text: "Not set up", action: true } }, failed, "Not available", "", "", null]
    ]) {
        const [drawn, buttons] = view(key, values, plugin);
        same([drawn.text, drawn.tone, drawn.hint, buttons.action === null ? null : buttons.action.label], [text, tone, hint, action], "row: " + name);
    }
    same(logic.lineButtons(rows({ extra: toolBlocked }).find(row => row.key === "extra"), on, requirements(["optional-tool"])).action, null, "row: an extra that lacks a tool leaves the install to the tool's own row");
    const signOut = { key: "account", type: "state", report: "reported", value: {}, action: { label: "Sign out", icon: "log-out", tone: "danger", offered: true, tui: "out" }, aside: { label: "Remove key", icon: "key", tone: "danger", offered: true, tui: "remove" } };
    same([logic.lineButtons(signOut, on, []).action, logic.lineButtons(signOut, on, []).aside].map(button => [button.icon, button.tone]), [["log-out", "danger"], ["key", "danger"]], "row: an action and its aside carry their marks");

    same([logic.lineButtons(signOut, off, []).action, logic.lineButtons(signOut, off, []).aside].map(button => [button.label, button.enabled]),
        [["Sign out", false], ["Remove key", false]], "row: declared actions stay locked while off");

    same(logic.lineButtons({ ...signOut, action: { label: "", offered: false }, aside: null }, off, []),
        { action: null, aside: null }, "row: an unreported choice of actions has no button");

    // Details: the readings the plugin published, and the one Tools row.
    const probe = { status: { access: { type: "state", label: "Access", action: { label: "Allow", system: "i2c-dev" } }, note: { type: "text", label: "Note" } } };
    const facts = (values, plugin) => logic.detailEntries(producer.statusRows(probe, values), plugin).map(row => [row.key, logic.statusView(row, String).text]);
    same([facts({}, on), facts({}, off), facts({}, failed), facts({ access: ready, note: "Hello" }, off)],
        [[["access", readiness.CHECKING_LINE]], [], [], [["access", "Ready"], ["note", "Hello"]]], "Details: a reading stands once published, or while the core's first probe runs");
    const inlineViews = producer.statusRows(probe, { access: ready, note: "Hello" }).map(row => logic.statusView(row, String));
    same(inlineViews.map(row => row.plainState), [true, false], "Details: plain states and comparable readings draw in different places when a button takes the right edge");
    const tagged = producer.statusRows(probe, { access: { tone: "warning", text: "No access" } }).find(row => row.key === "access");
    assert.equal(logic.statusView(tagged, String).plainState, false, "Details: a problem stays beside the label as a badge");
    for (const [groups, meaningful, title] of [
        [1, false, ""],
        [2, false, "Extras"], [1, true, "Extras"]
    ]) assert.equal(logic.shortGroupTitle("Extras", groups, meaningful), title, "page groups retain their title when it distinguishes a block or carries meaning");
    same(["Settings", "Details"].map(tab => logic.rowsEntries(rows({}), tab).map(row => row.key)).concat([logic.detailEntries(rows(allDone), on).map(row => row.key)]),
        [["pairs"], ["history"], ["fact"]], "Details: a list is a section of its own, and no step or key list is a reading");
    const tools = logic.toolsView(requirements(["required-b", "loose-tool", "request-tool"]));
    same([tools.text, tools.tools.map(row => row.name)], ["3 of 5 installed", ["required-b", "loose-tool", "required-a", "optional-tool", "org.example.Tool"]], "Details: the Tools row counts the tools and lists the missing ones first, without a request-only one");
    same(producer.REQUIREMENT_STATES.filter(state => !logic.TOOL_WORDS[state]), [], "Details: each state of a tool has its word");

    // A field a step blocks (`blockedBySetup`).
    for (const [name, value, lifecycle, expected, target] of [
        ["unpublished before service builds", undefined, starting, "checking", null],
        ["service refusal", undefined, failed, "unavailable", null],
        ["service refusal with a cached ready report", ready, failed, "unavailable", null],
        ["reported progress", pending, on, "checking", null],
        ["reported setup", blocked, on, "todo", "Settings/home"],
        ["reported unavailable", unavailable, on, "unavailable", null],
        ["finished", ready, on, null, null],
        ["turned off", blocked, off, null, null]
    ]) {
        const block = readiness.block(on.id, ["home"], rows(value === undefined ? {} : { home: value }), [], lifecycle);
        const home = block === null ? null : block[0];
        same([home && home.state, home && home.pageReference && home.pageReference.tab], [expected, target], "field readiness: " + name);
    }
    same(readiness.block(on.id, ["extra", "required-tools", "optional-tools"], rows({ extra: { tone: "info", text: "Not set up" } }), requirements(["required-a", "optional-tool"]), on).map(step => step.pageReference.tab),
        ["Settings/extra", "Settings/Attention", "Settings/tool:optional-tool"], "field readiness: each blocker links its own row");
    same(readiness.block(on.id, ["optional-tools"], [], [], on), null, "field readiness: an absent tool group has no dead link");

    // Pending is an exclusive typed publication.
    for (const [value, accepted] of [[pending, true], [{ ...pending, pending: "true" }, false],
        [{ ...pending, tone: "ok" }, false], [{ ...pending, available: false }, false], [{ ...pending, action: true }, false]])
        same(producer.statusWrite(manifest, {}, "home", value).ok, accepted, "pending is an exclusive typed publication");
    same([producer.statusWrite(manifest, {}, "extra", { hidden: true }).ok, producer.statusWrite(manifest, {}, "home", { hidden: true }).ok, rows({ extra: { hidden: true } }).some(row => row.key === "extra")], [true, false, false],
        "an extra alone can be hidden, and then has no row");

    // The status value judge: [name, the manifest, entry, value, admitted].
    const noRequiredTool = Object.assign({}, manifest, { requirements: manifest.requirements.filter(row => row.optional) });
    const noRequirement = Object.assign({}, manifest, { requirements: [] });
    for (const [name, judged, key, value, admitted] of [
        ["tools on a required step of a plugin with a required tool", manifest, "home", toolBlocked, true],
        ["tools on a required step of a plugin with optional tools alone", noRequiredTool, "home", toolBlocked, true],
        ["tools on an optional step", manifest, "extra", toolBlocked, true],
        ["tools on a plugin with no requirement", noRequirement, "home", toolBlocked, false],
        ["tools on a Details fact", manifest, "fact", toolBlocked, false],
        ["Not available on a required step", manifest, "home", unavailable, true],
        ["Not available on a Details fact", manifest, "fact", unavailable, false],
        ["Not available on an optional step", manifest, "extra", unavailable, true],
        ["Not available on a done step", manifest, "home", Object.assign({}, unavailable, { tone: "ok" }), false],
        ["Not available with an action", manifest, "model", Object.assign({}, unavailable, { action: true }), false],
        ["Not available with tools", manifest, "home", Object.assign({}, unavailable, { action: "tools" }), false],
        ["available true", manifest, "home", Object.assign({}, unavailable, { available: true }), false],
        ["Not available with no hint", manifest, "home", (({ hint, ...value }) => value)(unavailable), false]
    ]) same(producer.statusWrite(judged, {}, key, value).ok, admitted, "judge: " + name);
    // A `tools` value adds no second install route: the entry's own act
    // offers nothing for it, whether it declares one action or several.
    for (const key of ["model", "account"]) {
        const values = Object.assign({}, allDone, { [key]: toolBlocked });
        let request = null;
        assert.doesNotThrow(() => { request = producer.statusActionRequest(manifest, "fixture", true, values, key); }, "act on a tools value: " + key);
        same(request, { ok: false, answer: producer.statusActionRefusal(key, "not-offered") }, "act on a tools value: " + key);
        same(rows(values).find(entry => entry.key === key).action.offered, false, "act on a tools value: " + key + ": its declared action is not offered");
    }

    // A file action and a value's own info. A step that declares a
    // file action offers it as its status action, and the act opens its
    // path as the plugin's own edit run; a state value's `info` stands in
    // the entry's while present, judged as an entry's.
    const filedStatus = Object.assign({}, status, { notes: { type: "state", label: "Notes", setup: true, info: "Notes hold what the fixture reads",
        action: { label: "Open notes", file: "~/.local/share/fixture/notes.md" } } });
    const filed = Object.assign({}, manifest, { status: filedStatus });
    const tooLong = { tone: "warning", text: "Notes are too long", action: true, info: "The fixture reads the first 4 KB of the notes, so the rest never reaches it" };
    same(producer.statusError(filedStatus, ["status", "tui"], tui, undefined), "", "file action: a file action is admitted");
    for (const [name, path, scripts] of [
        ["a path that climbs out", "~/../notes.md", tui],
        ["a path with a control character", "notes\n.md", tui],
        ["an empty path", "", tui],
        ["a path that is no string", 3, tui],
        ["a manifest whose script is named edit", "~/notes.md", Object.assign({ edit: { entry: null, requires: [] } }, tui)]
    ]) {
        const bad = Object.assign({}, filedStatus, { notes: Object.assign({}, filedStatus.notes, { action: { label: "Open notes", file: path } }) });
        assert.ok(producer.statusError(bad, ["status", "tui"], scripts, undefined).startsWith("status.notes.action.file "), "file action: " + name + " is refused at its path");
    }
    same(producer.statusActionRequest(filed, "fixture", true, { notes: tooLong }, "notes"), { ok: true, kind: "file", path: "~/.local/share/fixture/notes.md" }, "file action: the act opens the declared path");
    same(producer.statusActionRequest(filed, "fixture", true, { notes: ready }, "notes"), { ok: false, answer: producer.statusActionRefusal("notes", "not-offered") }, "file action: a done step offers no file");
    const filedRows = values => producer.statusRows(filed, values);
    const notesAction = values => logic.lineButtons(filedRows(values).find(row => row.key === "notes"), on, manifest.requirements).action;
    same(((b) => [b.kind, b.label, b.enabled])(notesAction({ notes: tooLong })), ["status", "Open notes", true], "file action: a step offers Open file on the status route");
    same(notesAction({ notes: ready }), null, "file action: a done step offers no file");
    same(producer.statusWrite(filed, {}, "notes", tooLong).ok, true, "value info: a value with its own info is admitted");
    for (const [name, info] of [["empty", ""], ["past the bound", "x".repeat(producer.INFO_MAX + 1)], ["no string", 4]])
        same(producer.statusWrite(filed, {}, "notes", Object.assign({}, tooLong, { info: info })).ok, false, "value info: an info " + name + " is refused");
    same(filedRows({ notes: tooLong }).find(row => row.key === "notes").info, tooLong.info, "value info: a value's info stands in the entry's");
    same(filedRows({ notes: ready }).find(row => row.key === "notes").info, "Notes hold what the fixture reads", "value info: without its own info the entry's applies");
    same(filedRows({}).find(row => row.key === "notes").info, "Notes hold what the fixture reads", "value info: an unreported step reads the entry's info");
    same(logic.stepView(filedRows({ notes: tooLong }).find(row => row.key === "notes"), String, on, []).info, tooLong.info, "value info: the step draws the value's info");

    // A file action whose path its value supplies: a folder the user
    // chooses in Settings is the writer's to know, so the action declares
    // `file: true` and the value that offers it carries the path, judged as
    // a declared path is. The value carries `file` exactly while it offers
    // such an action.
    const chosenStatus = Object.assign({}, filedStatus, { homeFiles: { type: "state", label: "Home files", setup: true,
        actions: { agents: { label: "Open AGENTS.md", file: true }, skills: { label: "Open skills folder", file: true }, notes: { label: "Open notes", file: "notes.md" } } } });
    const chosen = Object.assign({}, manifest, { status: chosenStatus });
    const agentsLong = { tone: "warning", text: "AGENTS.md is long", action: "agents", file: "/srv/home/AGENTS.md" };
    const skillsFull = { tone: "warning", text: "Too many skills", action: "skills", file: "~/jarvis/skills/" };
    same(producer.statusError(chosenStatus, ["status", "tui"], tui, undefined), "", "file value: a file action whose value supplies the path is admitted");
    assert.ok(producer.statusError(Object.assign({}, chosenStatus, { held: { type: "presence", label: "Held", action: { label: "Open held", file: true } } }), ["status", "tui"], tui, undefined)
        .startsWith("status.held.action.file "), "file value: a presence entry, which carries no path, is refused a value path");
    same(producer.statusWrite(chosen, {}, "homeFiles", agentsLong).ok, true, "file value: a value naming its file action with a path is admitted");
    same(producer.statusActionRequest(chosen, "fixture", true, { homeFiles: agentsLong }, "homeFiles"), { ok: true, kind: "file", path: "/srv/home/AGENTS.md" }, "file value: the act opens the value's path");
    same(producer.statusActionRequest(chosen, "fixture", true, { homeFiles: skillsFull }, "homeFiles"), { ok: true, kind: "file", path: "~/jarvis/skills/" }, "file value: the act opens the value's folder");
    for (const [name, value] of [
        ["a value naming a file action without its path", { tone: "warning", text: "AGENTS.md is long", action: "agents" }],
        ["a value path beside a declared path", { tone: "warning", text: "Notes are long", action: "notes", file: "/srv/home/notes.md" }],
        ["a value path with no action", { tone: "ok", text: "Ready", file: "/srv/home/AGENTS.md" }],
        ["a value path on a done step", { tone: "ok", text: "Ready", action: false, file: "/srv/home/AGENTS.md" }],
        ["a value path that climbs out", Object.assign({}, agentsLong, { file: "/srv/home/../AGENTS.md" })],
        ["a value path with a control character", Object.assign({}, agentsLong, { file: "/srv/home/AGENTS\n.md" })],
        ["an empty value path", Object.assign({}, agentsLong, { file: "" })]
    ])
        same(producer.statusWrite(chosen, {}, "homeFiles", value).ok, false, "file value: " + name + " is refused");
    same(producer.statusWrite(filed, {}, "notes", Object.assign({}, tooLong, { file: "/srv/home/notes.md" })).ok, false, "file value: a value path beside the entry's declared path is refused");
    same(((b) => [b.kind, b.label, b.enabled])(logic.lineButtons(producer.statusRows(chosen, { homeFiles: skillsFull }).find(row => row.key === "homeFiles"), on, manifest.requirements).action), ["status", "Open skills folder", true], "file value: a step offers the value's file action on the status route");

    // Listed screens no status entry declares.
    const status0 = rows(allDone);
    same(logic.freeScreens(screens, status0, "Settings", on).map(screen => screen.name), ["configure"], "settings screens stay in More settings");
    same(logic.freeScreens(screens, status0, "Details", on).map(screen => [screen.name, screen.enabled]), [["chore", true], ["extra", true]], "task screens alone stay in Details");
    for (const place of ["Settings", "Details"]) {
        const held = logic.freeScreens(screens, status0, place, off);
        same([held.every(screen => !screen.enabled && screen.reason === logic.offReason(off.name)), logic.withheldHint(held)], [true, logic.offReason(off.name)], "off: " + place + " screens take no press and name why");
        same(logic.withheldHint(logic.freeScreens(screens, status0, place, on)), "", "on: " + place + " screens name no reason");
    }
    same(logic.itemView({ access: "connect", value: "absent", tone: "info" }), { tone: "", text: "" }, "absent stored key gives Add key its place");
    same([logic.itemView({ access: "", value: "present", tone: "success" }).tone, logic.itemView({ access: "", value: "signed-out", tone: "warning" }).tone], ["", "warning"], "a presence draws a chip only while it needs the user");
    // A stored key beside its Settings field draws no chip, whatever its
    // presence: [presence, whether it reads text, whether in the danger
    // colour, whether a sentence under it says what the user can do].
    for (const [presence, reads, danger, noted] of [
        ["present", true, false, false], ["absent", false, false, false], ["locked", true, false, true],
        ["unavailable", true, false, true], ["unsafe", true, true, false], ["signed-out", true, false, false]
    ]) {
        const got = logic.keyView({ access: "connect", value: presence, tone: "warning" }, on);
        same([got.tone, got.text !== "", got.danger, got.note !== ""], ["", reads, danger, noted], "Settings: a " + presence + " key reads plain text");
        // A signed-out account reads the same on both tabs.
        if (reads && presence !== "signed-out") assert.notEqual(got.text, logic.itemView({ access: "connect", value: presence, tone: "warning" }).text, "Settings: a " + presence + " key reads what is stored, not the Details reading");
    }
    // The row a key's note links while the tool the core reads keys with is
    // missing, in place of the keyring's remedy.
    const keyTool = (state, name) => ({ name: name || "secret-tool", title: name || "secret-tool", optional: true, state: state });
    for (const [name, requirements, want] of [
        ["the key tool missing", [keyTool("missing")], T("secret-tool")],
        ["the key tool present", [keyTool("present")], ""],
        ["another tool missing", [keyTool("missing", "curl")], ""],
        ["no tools declared", [], ""]
    ]) same(logic.keyToolRow(requirements), want, "Settings: " + name + ": the row a key's note links");
    const toolMissing = Object.assign({}, on, { keyTool: logic.keyToolRow([keyTool("missing")]) });
    const noteOf = (presence, plugin) => logic.keyView({ access: "connect", value: presence, tone: "warning" }, plugin).note;
    assert.notEqual(noteOf("unavailable", toolMissing), noteOf("unavailable", on), "Settings: an unavailable key names the missing key tool, not the keyring");
    assert.ok(noteOf("unavailable", toolMissing).includes("](page:" + on.id + "/Settings/" + T("secret-tool") + ")"), "Settings: an unavailable key links the row that installs the key tool");
    assert.ok(!noteOf("unavailable", on).includes("](page:"), "Settings: an unavailable key with its tool present links no row");
    same(noteOf("locked", toolMissing), noteOf("locked", on), "Settings: a locked key's note does not read the key tool");
    // A key's note reads alone under a key with no hint, and after the
    // key's hint otherwise: one sentence with no full stop, and two each
    // ending with one, as the manifest judge holds a hint (§ Copy).
    const keyNotes = ["locked", "unavailable"].flatMap(presence => [noteOf(presence, on), noteOf(presence, toolMissing)]);
    same(keyNotes.filter(note => !producer.hintFits(note)), [], "Settings: a key's note alone keeps the one-sentence hint rule");
    same(keyNotes.map(note => readiness.hintOf(["Each key unlocks the feature", note])).filter(hint => !producer.hintFits(hint) || producer.hintSentences(hint).length !== 2), [],
        "Settings: a key's note after its hint makes two sentences, each ending with a full stop");
    // A stored key list beside its Settings field: what it draws for the
    // plugin's state and its published list.
    const keyEntry = (report, value, hint) => ({ key: "keys", type: "presenceList", label: "Workspaces", hint: hint, info: "", report: report, value: value });
    const keyItem = (label, more) => Object.assign({ label: label, value: "absent", hint: "", info: "", tone: "warning", secret: "acme:" + label, access: "connect" }, more);
    const failedOn = { ...on, failureExplanation: "Fixture could not start.", startState: "failed" };
    const keysOf = (entryValue, plugin) => logic.keyListView(entryValue, plugin);
    const offKeys = keysOf(keyEntry("reported", [keyItem("A")], "None listed"), off);
    same([offKeys.items.length, offKeys.note !== "" && offKeys.note !== "None listed"], [0, true], "Settings: an off plugin's key list draws no key and says why");
    const finding = keysOf(keyEntry("unreported", null, "None listed"), on);
    same([finding.items.length, finding.note !== "" && finding.note !== offKeys.note && finding.note !== "None listed"], [0, true], "Settings: a starting plugin's key list says it is finding its keys");
    // Its own sentences stand where the list's hint does, so they keep the
    // hint's copy rule, the manifest judge's
    // (docs/architecture/design-system.md § Copy).
    same([offKeys.note, finding.note].filter(note => !producer.hintFits(note)), [], "Settings: a key list's own sentences keep the one-sentence hint rule");
    same(keysOf(keyEntry("unreported", null, "None listed"), failedOn), { items: [], note: failedOn.failureExplanation }, "Settings: a key list of a plugin that could not start says why");
    same(keysOf(keyEntry("reported", [], "None listed"), on), { items: [], note: "None listed" }, "Settings: an empty key list reads its hint");
    same(logic.keyListView(keyEntry("reported", [], "None listed"), on, true), { items: [], note: "" }, "Settings: an empty list under a switch with help leaves that help alone");
    same(logic.keyListView(keyEntry("unreported", null, "None listed"), on, true), { items: [], note: finding.note }, "Settings: a pending list still says it is finding keys");
    assert.notEqual(keysOf(keyEntry("reported", [], ""), on).note, "", "Settings: an empty key list with no hint still reads a sentence");
    const listed = keysOf(keyEntry("reported", [keyItem("A", { hint: "Its own" }), keyItem("B")], "Each key unlocks the feature"), on);
    same([listed.note, listed.items.map(item => [item.key, item.hint])], ["", [["secret acme:A", "Its own"], ["secret acme:B", "Each key unlocks the feature"]]], "Settings: each key reads its own hint, else its list's");
    same(logic.itemsKeyed([{ secret: "provider:key", label: "Provider" }, { secret: "", label: "Local" }, { secret: "", label: "Local" }]).map(item => item.key), ["secret provider:key", "label Local", "label Local 2"], "stored key rows keep stable identities");
    const buildLine = "build failed: service: file:///fixture/Service.qml:12: No such type";
    const refusalLine = "refused: capability=fixture.audio held-by=acme.other";
    for (const [errors, tone] of [
        [[], "warning"],
        [["hyprland: SUPER+COMMA for acme.example:toggle skipped: already bound by acme.other"], "warning"],
        [[buildLine], "danger"],
        [[refusalLine], "danger"],
        [["hyprland: SUPER+COMMA for acme.example:toggle skipped: already bound by acme.other", buildLine], "danger"]
    ]) same(readiness.problemTone(errors), tone, "problem tone follows start failure");
    const excluded = producer.requirementRows({ requirements: producer.normalRequirements([
        { command: "need-two", packages: { aur: "need-two" }, purpose: "Animates the screensaver text art" }
    ]) }, ["need-two"], {}, { primary: { id: "pacman", binary: "pacman" }, overlays: [{ id: "aur", binary: "paru" }], sources: [],
        aurAvailability: { machine: "aarch64", packages: { "need-two": { arches: ["x86_64"] } } } });
    const barred = readiness.setupProblems(rows({ ...allDone, home: toolBlocked }), excluded, on);
    same([barred.map(row => [row.key, row.kind, row.buttons.length]), readiness.attentionCount(barred), logic.toolView(excluded[0], null).button],
        [[[T("need-two"), "waiting", 0], ["home", "waiting", 0]], 0, null], "architecture exclusion: a tool this computer cannot have offers no install and counts nowhere");
}
verify(loadSteps(file), load(producerFile));
const controls = [
    ["More settings leaves Settings", 'place === "Settings" ? tui.settings', 'place === "Settings" ? false', "settings screens stay in More settings"],
    ["a locked key's note ends with a full stop", 'return "Saving may ask you to unlock your keyring";', 'return "Saving may ask you to unlock your keyring.";', "Settings: a key's note alone keeps the one-sentence hint rule"],
    ["the Turn on sentence ends with a full stop", '" to see " + entry.label };', '" to see " + entry.label + "." };', "Settings: a key list's own sentences keep the one-sentence hint rule"],
    ["an off plugin's Settings keys are drawn", 'if (!plugin.enabled) return { items: [], note: "Turn on "', 'if (false) return { items: [], note: "Turn on "', "Settings: an off plugin's key list draws no key and says why"],
    ["a Settings key reads no hint of its list", 'hint: item.hint !== "" ? item.hint : entry.hint', 'hint: item.hint', "Settings: each key reads its own hint, else its list's"],
    ["a screen that is off names no reason", 'reason: plugin.enabled ? "" : offReason(plugin.name)', 'reason: ""', "off: Settings screens take no press and name why"],
    ["a screen takes a press while the plugin is off", 'enabled: plugin.enabled, reason:', 'enabled: true, reason:', "off: Settings screens take no press and name why"],
    ["a Settings key draws a chip", 'return { tone: "", text: KEY_WORDS[item.value]', 'return { tone: item.tone, text: KEY_WORDS[item.value]', "Settings: a present key reads plain text"],
    ["an installed tool keeps its row", 'Setup.toolGroup(requirements, true).filter(Setup.requirementApplies)', 'Setup.toolGroup(requirements, true)', "beside: a done extra and a done choice keep their rows"],
    ["a done choice loses its row", ' || entry.setup === "required" && entry.settings) rows.push', ') rows.push', "beside: a choice in its group"],
    ["an extra stands under no field", 'var setting = moved ? "" : entry.setting;', 'var setting = "";', "beside: a choice in its group"],
    ["a moved extra stays under a missing field", 'var setting = moved ? "" : entry.setting;', 'var setting = entry.setting;', "beside: a moved field leaves its step, keys and tool in Extras"],
    ["good news keeps a chip", 'return tone === "warning" || tone === "danger" ? tone : "";', 'return tone;', "row: not added"],
    ["a row of a plugin that is off takes a press", 'entry !== null && plugin.enabled && plugin.startState === "running"', 'entry !== null', "row: could not start"],
    ["a reading nobody published stands on Details", '(entry.report === "reported" || awaited(entry, plugin))', 'true', "Details: a reading stands once published"],
    ["a link to a step opens the Settings app page", 'key !== "" && !Object', 'false && !Object', "links: only a schema field"],
    ["an unavailable key blames the keyring while its tool is missing", 'if (value === "unavailable" && plugin.keyTool !== "")', 'if (value === "unavailable" && false)', "names the missing key tool"]
];
// Each producer control edits PluginLogic, whose rows the page draws.
const producerControls = [
    ["tools on a plugin with no requirement passes", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return setupStep(entry) !== "";',
        "judge: tools on a plugin with no requirement"],
    ["tools on a Details fact passes", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return manifest.requirements.length > 0;',
        "judge: tools on a Details fact"],
    ["tools on an optional step is refused", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return entry.setup === true && manifest.requirements.length > 0;',
        "judge: tools on an optional step"],
    ["tools waits on a required tool alone", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return setupStep(entry) !== "" && manifest.requirements.some(function (row) { return !row.optional; });',
        "judge: tools on a required step of a plugin with optional tools alone"],
    ["Not available on a Details fact passes", 'value.available === false && (setupStep(entry) === "" || ', 'value.available === false && (false || ', "judge: Not available on a Details fact"],
    ["Not available on an optional step is refused", 'value.available === false && (setupStep(entry) === "" || ', 'value.available === false && (entry.setup !== true || ', "judge: Not available on an optional step"],
    ["an optional step is never hidden", '        if (entry.setup === true && statusStateHidden(value)) return false;', '        if (setupStep(entry) !== "" && statusStateHidden(value)) return false;', "an extra alone can be hidden, and then has no row"],
    ["Not available with an action passes", ' || (value.action !== undefined && value.action !== false) || ', ' || ', "judge: Not available with an action"],
    ["Not available with no hint passes", ' || value.aside === true\n            || value.hint === undefined))', ' || value.aside === true))', "judge: Not available with no hint"],
    ["available true passes", '&& (value.available === undefined || value.available === false);', ';', "judge: available true"],
    ["a tools value offers a declared action", '        if (value.action === STATUS_TOOLS_ACTION) return null;\n', '', "act on a tools value: account"],
    ["no info key in a state value", '"available", "info", "file", "pending"];', '"available", "file", "pending"];', "value info: a value with its own info is admitted"],
    ["no file key in a state value", '"available", "info", "file", "pending"];', '"available", "info", "pending"];', "file value: a value naming its file action with a path is admitted"],
    ["a value's info is not judged", '            && infoError(value.info, "", true) === ""\n', '', "value info: an info empty is refused"],
    ["the entry's info stands over the value's", '        var info = entry.type === "state" && value !== null && value.info !== undefined\n            ? value.info : entry.info', '        var info = false\n            ? value.info : entry.info', "value info: a value's info stands in the entry's"],
    ["no file route", 'var STATUS_ACTION_ROUTES = ["tui", "system", "undo", "dictation", "file", "handler"];', 'var STATUS_ACTION_ROUTES = ["tui", "system", "undo", "dictation", "handler"];', "vgs.jarvis: status.setupHome.actions.agents has unknown key"],
    ["a file act opens a script", '    if (action.file !== undefined)\n        return { ok: true, kind: "file", path: action.file === true ? values[key].file : action.file };\n', '', "file action: the act opens the declared path"],
    ["a file act ignores the value's path", 'path: action.file === true ? values[key].file : action.file };', 'path: action.file };', "file value: the act opens the value's path"],
    ["a value path is not judged", '(typeof value.file === "string" && editArgs(value.file).ok)', '(typeof value.file === "string")', "file value: a value path that climbs out is refused"],
    ["a value need not carry its action's path", '        if ((value.file !== undefined) !== statusValueOffersFile(entry, value)) return false;\n', '        if (value.file !== undefined && !statusValueOffersFile(entry, value)) return false;\n', "file value: a value naming a file action without its path is refused"],
    ["a value path need not match its action", '        if ((value.file !== undefined) !== statusValueOffersFile(entry, value)) return false;\n', '        if (value.file === undefined && statusValueOffersFile(entry, value)) return false;\n', "file value: a value path beside a declared path is refused"],
    ["a value path on any entry type", '            if (type !== "state")\n                return at + ".file true needs type state, whose value supplies the path";\n', '', "file value: a presence entry, which carries no path, is refused a value path"],
    ["a file path is not judged", '        } else if (typeof action.file !== "string" || !editArgs(action.file).ok)', '        } else if (typeof action.file !== "string")', "file action: a path that climbs out is refused at its path"],
    ["a file action beside a script named edit", '        if (isPlainObject(tui) && hasOwn(tui, STATUS_FILE_TUI))', '        if (false)', "file action: a manifest whose script is named edit is refused at its path"],
    ["a step leaves Settings for Details", 'if (setupStep(entry) !== "") return "setup";', 'if (setupStep(entry) !== "") return "details";', "Details: a list is a section of its own"],
    ["Details draws a Settings key list", '    if (entry.setting !== undefined || entry.settings === true) return "settings";\n', '', "a failed key and each failed row count"]
];
const setupControls = [
    ["pending reads as actionable", '        if (entry.value.pending === true) return "checking";\n', "", "attention: a step VGS checks"],
    ["an unpublished step counts", ' || entry.report !== "reported") return "checking";', ') return "checking";', "attention: a step not published yet"],
    ["a failed start reads as actionable", '        if (lifecycle.startState === "failed") return "unavailable";\n', "", "attention: a plugin that could not start"],
    ["an extra needs attention before he adds it", '(entry.setup === "optional" || reading === "done")', '(reading === "done")', "attention: extras not added"],
    ["an extra that broke stays silent", 'if (!failed && (entry.setup', 'if ((entry.setup', "attention: an extra that broke after he added it"],
    ["a disabled plugin needs attention", 'if (!lifecycle.enabled) return [];', '', "attention: a plugin that is off"],
    ["an optional tool needs attention", 'toolProblems(toolGroup(requirements, false), installFailure)', 'toolProblems(passiveTools(requirements), installFailure)', "attention: required tools missing"],
    ["an outdated tool passes", 'return row.state !== "present";', 'return row.state === "missing";', "attention: a required tool out of date"],
    ["the rows keep the manifest order", 'return KINDS.reduce((rows, kind) => rows.concat(found.filter(row => row.kind === kind)), []);', 'return found;', "attention: failed, then open, then waiting"],
    ["a waiting row counts", 'problems.filter(row => row.kind !== "waiting").length', 'problems.length', "whatever the manifest order: the count"],
    ["a failed list row is silent", '.concat(stepProblems(status, requirements, lifecycle), listProblems(status))', '.concat(stepProblems(status, requirements, lifecycle))', "lists: a failed key and each failed row count"],
    ["a failed row's fix is a removal", 'action.tone !== "danger" && !action.confirm', '!action.confirm', "lists: a failed key and each failed row count"],
    ["a step beside a missing tool counts twice", ' || waitsOnTools(entry) && toolsLack)', ')', "attention: a step that waits for a required tool"],
    ["every failed tool draws the last lines", '        output = [];\n', "", "a failed install: each required tool it held failed"],
    ["a failed package is the failed manager's", 'failure.packages.indexOf(row.packages[failure.manager]) !== -1;', 'Object.keys(row.packages).some(m => failure.packages.indexOf(row.packages[m]) !== -1);', "an extra's own row installs it alone"],
    ["request-only tools have rows", 'return requirements.filter(row => !row.requestOnly);', 'return requirements;', "beside: a choice in its group"],
    ["a hint and a note join as one sentence", ': part + ".").join(" ");', ': part).join(" ");', "a failed step says what failed and what to do"]
];
const temp = fs.mkdtempSync(path.join("/tmp", "settings-steps-control-"));
function mustFail(label, run, message) {
    let failed = false;
    try { run(); } catch (error) {
        assert.ok(error instanceof assert.AssertionError, `${label}: control must fail an assertion, not loading or execution: ${error}`);
        assert.ok(error.message.includes(message), `${label}: its named rule must reject the defect: ${error.message}`);
        failed = true;
    }
    assert.ok(failed, `${label}: the planted defect passed`);
}
function mutant(source, label, needle, replacement, name) {
    assert.equal(source.split(needle).length, 2, `${label}: source mutation must match once`);
    const copy = path.join(temp, name);
    fs.writeFileSync(copy, source.replace(needle, () => replacement));
    return copy;
}
try {
    const source = fs.readFileSync(file, "utf8"), producerSource = fs.readFileSync(producerFile, "utf8"), setupSource = fs.readFileSync(setupFile, "utf8");
    for (const [label, needle, replacement, failure] of controls)
        mustFail(label, () => verify(loadSteps(mutant(source, label, needle, replacement, "Steps.js")), load(producerFile)), failure);
    for (const [label, needle, replacement, failure] of setupControls) {
        const changed = load(mutant(setupSource, label, needle, replacement, "SetupState.js"));
        mustFail(label, () => verify(loadSteps(file, changed), load(producerFile), changed), failure);
    }
    // The producer's copy imports its neighbours by relative path, so it
    // stands in a tree of links to theirs.
    const core = path.join(temp, "shell", "Core");
    fs.mkdirSync(core, { recursive: true });
    // loads: shell/Commons/* shell/Ui/* -- the world links the shell folders it lists
    for (const dir of ["Commons", "Ui"]) fs.symlinkSync(path.join(root, "shell", dir), path.join(temp, "shell", dir));
    for (const name of fs.readdirSync(path.join(root, "shell", "Core")).filter(name => name.endsWith(".js") && name !== "PluginLogic.js"))
        fs.symlinkSync(path.join(root, "shell", "Core", name), path.join(core, name));
    for (const [label, needle, replacement, failure] of producerControls)
        mustFail(label, () => verify(loadSteps(file), load(mutant(producerSource, label, needle, replacement, path.join("shell", "Core", "PluginLogic.js")))), failure);
} finally { fs.rmSync(temp, { recursive: true, force: true }); }
console.log(`test-settings-steps: ok controls=${controls.length + producerControls.length + setupControls.length}`);
