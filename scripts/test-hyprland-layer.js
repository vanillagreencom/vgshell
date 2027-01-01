#!/usr/bin/env node
// Checks for the Hyprland layer's decisions: the manifest's `hyprland` key
// in shell/Core/PluginLogic.js, the key grammar in shell/Core/ConfigLogic.js,
// a plugins row's `keys` under ConfigLogic.configError,
// PluginLogic.hyprlandSection with the input options a plugins row sets, the
// text shell/Core/HyprlandLayer.js renders, and the writer's sequence,
// HyprlandLayer.step, with the reload hold shell/Core/MonitorState.qml feeds
// it. Each file loads under node through
// bin/lib/qml-library.js, as the shell loads it.
//
// The controls at the end edit a copy of one file, one rule at a time, and
// the suite must fail on every copy. Exit 1 when a row or a control fails.
//
// The permission recorder runs under `lua` with a stub `hl`: Hyprland
// 0.57.0 on host cachy links Lua 5.5, the `lua` on PATH there. A missing
// interpreter fails the suite.
// loads: themes/catalog/*/theme.json -- the case reads every catalog theme
"use strict";
const assert = require("assert");
const childProcess = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");
const vm = require("vm");
const { load } = require("../bin/lib/qml-library.js");
const { closure } = require("../bin/lib/qml-library.js");

// A library's objects come from another realm, so they are compared as the
// JSON they write.
const same = (got, want, message) => assert.deepStrictEqual(JSON.parse(JSON.stringify(got === undefined ? null : got)), JSON.parse(JSON.stringify(want === undefined ? null : want)), message);
const lines = out => out.text.split("\n");

const logicFile = path.join(__dirname, "..", "shell", "Core", "PluginLogic.js");
const configFile = path.join(__dirname, "..", "shell", "Core", "ConfigLogic.js");
const layerFile = path.join(__dirname, "..", "shell", "Core", "HyprlandLayer.js");
const stateFile = path.join(__dirname, "..", "shell", "Core", "HyprlandState.js");
const sessionFile = path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "Session.js");
const shellFile = path.join(__dirname, "..", "shell", "shell.qml");

// VGS's renderer must never bring back the 0.57 deprecation notice. Match
// option keys in both nested Lua tables and colon-path string arguments.
const DEPRECATED_LUA = [
    ["on_created_empty", /\bon_created_empty\b/, 'hl.workspace_rule({ workspace = "1", on_created_empty = "true" })'],
    ["lock_active", /\block_active\b/, 'hl.dispatch(hl.dsp.group.lock_active({ action = "toggle" }))'],
    ["misc:layers_hog_keyboard_focus", /\blayers_hog_keyboard_focus\b/, 'hl.config({ misc = { layers_hog_keyboard_focus = true } })'],
    ["debug:invalidate_fp16", /\binvalidate_fp16\b/, 'hl.config({ debug = { invalidate_fp16 = 0 } })'],
    ["dwindle:special_scale_factor", /\bspecial_scale_factor\b/, 'hl.config({ dwindle = { special_scale_factor = 1 } })'],
    ["master:special_scale_factor", /\bspecial_scale_factor\b/, 'hl.config({ master = { special_scale_factor = 1 } })']
];

function assertCurrentLua(out) {
    for (const [name, pattern] of DEPRECATED_LUA)
        assert.doesNotMatch(out.text, pattern, "generated vgs.lua uses deprecated " + name);
}

const service = { schemaVersion: 1, id: "acme.keys", name: "K", version: "1.0.0", author: "a", description: "d", kinds: ["service"], entryPoints: { service: "S.qml" }, capabilities: ["shortcut"] };
const overlayRule = { namespace: "^vgs:overlay$", blur: true, ignoreAlpha: 0.6 };
const dockRule = { namespace: "^vgs:dock$", blur: true, ignoreAlpha: 0.7, noAnimation: true };
const toggle = { shortcut: "toggle", key: "SUPER+SPACE" };
// The border colours as Theme publishes them, `#aarrggbb`.
const colours = { accent: "#ff5a3659", border: "#80112233", borderSubtle: "#ff222222", surfaceRaised: "#ff333333", onAccent: "#ff000000", text: "#ffeeeeee" };
// Each locked group key and the unlocked key whose colour it writes.
const LOCKED_TWINS = { border_locked_active: "border_active", border_locked_inactive: "border_inactive", locked_active: "active", locked_inactive: "inactive", text_color_locked_active: "text_color", text_color_locked_inactive: "text_color_inactive" };
// A locked group looks like an unlocked one: the layer writes every locked
// key it writes, named in LOCKED_TWINS, with its twin's colour.
function assertLockedTwins(applied, label) {
    const written = {};
    for (const line of applied) {
        const match = /^\s+(\w+) = "(rgba\([0-9a-f]{8}\))",$/.exec(line);
        if (match !== null)
            written[match[1]] = (written[match[1]] || []).concat([match[2]]);
    }
    same(Object.keys(written).filter(key => key.includes("locked")).sort(), Object.keys(LOCKED_TWINS).sort(), `${label}: the layer writes each locked group key`);
    for (const [locked, twin] of Object.entries(LOCKED_TWINS)) {
        assert.equal(written[locked].length, 1, `${label}: ${locked} is written once`);
        assert.equal((written[twin] || []).length, 1, `${label}: ${twin} is written once`);
        assert.equal(written[locked][0], written[twin][0], `${label}: ${locked} has ${twin}'s colour`);
    }
}
// `groups` as Theme.appearanceState.hyprland gives it with no Appearance
// value: borders and radius written, motion, window glass and window glow
// left to the user. `glass` is Theme.glass.window, with its colour
// `#aarrggbb`; `hyprland.glow` is the glow tokens as Theme publishes them.
const glowTokens = { color: "#ff1a1020", colorEnd: "#ff202428", angle: 45, inactive: "#00101010", range: 35, renderPower: 2 };
const glassWindow = { opacity: 0.9, inactiveOpacity: 0.8, blurSize: 6, blurPasses: 3, shadowRange: 20, shadowPower: 2, shadowColor: "#73000000" };
const theme = { colours, hyprland: { border: { size: 4 }, window: { radius: 8, roundingPower: 3, groupRadius: 8 }, motion: { preset: "snappy" }, shadow: { color: "#99000088" }, glow: glowTokens }, glass: glassWindow, groups: { borders: true, radius: true, motion: false, glass: false, glow: false }, motionScale: 2, tuiMargins: { bar: 30, gutter: 10 }, tuiCell: { width: 10, height: 22 }, windowTopShare: 0.2 };

// The owner rule is admission, not a problem report. Exercise the shipped
// QML bindPlan binding, its real key judge and the renderer's registrations.
function verifyUserBindAdmission(layer) {
    const source = fs.readFileSync(path.join(__dirname, "..", "shell", "Core", "HyprlandLayer.qml"), "utf8");
    const binding = source.match(/readonly property var bindPlan: ([\s\S]*?)\n    readonly property bool touchpadsNeeded:/);
    assert.ok(binding, "production bind admission is readable");
    const logic = load(logicFile);
    const state = load(stateFile);
    const manifest = manifestOf(logic, { id: "vgs.capture", hyprland: { binds: [
        { shortcut: "screenshot-area", key: "SUPER+SHIFT+S" },
        { shortcut: "toggle", key: "SUPER+CTRL+SHIFT+S" }
    ] } });
    const incident = { submap: "", key: "S", keycode: 0, modmask: 65,
        description: "Move window down", dispatcher: "exec", arg: "private-fixture-command" };
    const cases = [
        { name: "user default clash", binds: [incident], want: ["vgs.capture:toggle"], taken: true },
        { name: "free default", binds: [], want: ["vgs.capture:screenshot-area", "vgs.capture:toggle"] },
        { name: "Settings chose the same key", binds: [incident], keys: { "screenshot-area": "SUPER+SHIFT+S" },
            want: ["vgs.capture:screenshot-area", "vgs.capture:toggle"] },
        { name: "Settings chose another occupied key", binds: [Object.assign({}, incident, { key: "P" })],
            keys: { "screenshot-area": "SUPER+SHIFT+P" }, want: ["vgs.capture:screenshot-area", "vgs.capture:toggle"] },
        { name: "null unbind", binds: [incident], keys: { "screenshot-area": null }, want: ["vgs.capture:toggle"] },
        { name: "named submap", binds: [Object.assign({}, incident, { submap: "resize" })],
            want: ["vgs.capture:screenshot-area", "vgs.capture:toggle"] },
        { name: "default spelling", binds: [Object.assign({}, incident, { submap: "default" })], want: ["vgs.capture:toggle"], taken: true },
        { name: "startup over VGS layer", binds: [Object.assign({}, incident, { description: "vgs.capture:screenshot-area" })],
            want: ["vgs.capture:screenshot-area", "vgs.capture:toggle"] },
        { name: "VGS plus user", binds: [Object.assign({}, incident, { description: "vgs.capture:screenshot-area" }), incident],
            want: ["vgs.capture:toggle"], taken: true },
        { name: "other modifiers", binds: [Object.assign({}, incident, { modmask: 64 })],
            want: ["vgs.capture:screenshot-area", "vgs.capture:toggle"] },
        { name: "physical identity", binds: [Object.assign({}, incident, { key: "", keycode: 39 })],
            identities: { "SUPER+SHIFT+S": "SUPER+SHIFT+code:39", "SUPER+SHIFT+code:39": "SUPER+SHIFT+code:39" },
            want: ["vgs.capture:toggle"], taken: true },
        { name: "pending bind read", binds: null, want: null },
        { name: "failed identity read", binds: [incident], failed: true, want: null },
        { name: "old admission revision", binds: [incident], stale: true, want: null }
    ];
    for (const row of cases) {
        const config = row.keys === undefined ? {} : { plugins: [{ id: manifest.id, keys: row.keys }] };
        const sections = [logic.hyprlandSection(config, manifest)];
        const read = row.binds === null ? null : state.foreignBinds(JSON.stringify(row.binds), []);
        if (read !== null) assert.equal(read.ok, true, row.name);
        const plan = vm.runInNewContext("(function() " + binding[1] + ")()", {
            Layer: layer, sections, bindSourcesReady: read !== null, bindAdmission: "current",
            bindSnapshot: { admission: row.stale ? "previous" : "current",
                read: row.failed ? { kind: "failed" } : { kind: "resolved",
                    identities: row.identities || { "SUPER+SHIFT+S": "SUPER+SHIFT+code:39" } } },
            Capabilities: { hyprland: { foreignKeys: read === null ? null : read.keys } }
        });
        if (row.want === null) { assert.equal(plan, null, row.name); continue; }
        const rendered = layer.render(sections, theme, "vgs", 1, null, "", "", plan);
        same(rendered.binds, row.want, row.name + ": only admitted VGS binds register");
        same(layer.shortcutKeys(sections, manifest.id, plan), {
            "screenshot-area": row.taken || row.keys && row.keys["screenshot-area"] === null ? null
                : row.keys ? row.keys["screenshot-area"] : "SUPER+SHIFT+S",
            toggle: "SUPER+CTRL+SHIFT+S"
        }, row.name + ": registration readback");
        for (const entry of plan.sections[0].binds)
            assert.equal(rendered.text.includes('hl.bind("' + layer.bindKeys(entry.bind.key || "") + '", hl.dsp.global("' + entry.global + '")'),
                entry.kind === "bound", row.name + ": actual Lua registration");
        assert.equal(rendered.conflicts.length, 0, row.name + ": no problem-list clash");
    }
    const first = logic.hyprlandSection({}, manifestOf(logic, { id: "acme.first", hyprland: { binds: [{ shortcut: "take", key: "SUPER+SHIFT+S" }] } }));
    const plan = layer.resolveBinds([first, logic.hyprlandSection({}, manifest)], null, "admitted", ["SUPER+SHIFT+S"]);
    same(plan.conflicts, [{ id: "vgs.capture", shortcut: "screenshot-area", key: "SUPER+SHIFT+S", heldBy: "acme.first" }],
        "user suppression does not hand plugin ownership to a later plugin");
}

function testUserBindAdmission() {
    verifyUserBindAdmission(load(layerFile));
    const source = fs.readFileSync(layerFile, "utf8");
    const needle = '(foreign || []).some(function (key) { return sameKey(bind.key, key, identities); })';
    assert.equal(source.split(needle).length, 2, "admission control matches once");
    const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "user-bind-admission-control-"));
    try {
        const mutant = path.join(scratch, "HyprlandLayer.js");
        for (const dependency of closure(layerFile))
            if (dependency !== layerFile)
                fs.copyFileSync(dependency, path.join(scratch, path.relative(path.dirname(layerFile), dependency)));
        fs.writeFileSync(mutant, source.replace(needle, 'false && ' + needle));
        assert.throws(() => verifyUserBindAdmission(load(mutant)), error => error.code === "ERR_ASSERTION"
            && JSON.stringify(error.actual) === '["vgs.capture:screenshot-area","vgs.capture:toggle"]'
            && JSON.stringify(error.expected) === '["vgs.capture:toggle"]');
        console.log("test-hyprland-layer: user-bind-admission pass control=killed");
    } finally {
        fs.rmSync(scratch, { recursive: true, force: true });
    }
}

function verifyUserBindLifecycle() {
    const layerSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Core", "HyprlandLayer.qml"), "utf8");
    const stateSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Core", "HyprlandState.qml"), "utf8");
    const captureSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Core", "KeyCapture.qml"), "utf8");
    const method = (source, name) => {
        const found = [...source.matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{[\\s\\S]*?^    \\}", "gm"))];
        assert.equal(found.length, 1, name + " has one production method");
        return found[0][0];
    };
    const state = load(stateFile);
    const layer = load(layerFile);
    const logic = load(logicFile);
    const calls = [];
    const context = vm.createContext({
        active: true, keymapRevision: 0, foreignKeys: ["SUPER+SHIFT+S"], configErrors: null,
        layerGlassOperation: { phase: "idle" },
        clearReload: null, clearReloadSerial: 0, clearErrorsRevision: -1, diagnosticsSerial: 0, diagnosticsPending: 0,
        written: [], appearanceWritten: [],
        foreignBindRows: [{ key: "SUPER+SHIFT+S", description: "Old bind" }], userBindRows: [],
        bindsFailure: "", bindsPending: false, userBindsPending: false, layerBinds: [], State: state, console: { error: error => calls.push(error) },
        bindsReader: { read: (...args) => calls.push(["binds", ...args]) },
        userBindsReader: { read: (...args) => calls.push(["user", ...args]) },
        configurationReloaded: () => {}, readDevices: () => {}, readOptions: () => {},
        layerGlassVerificationRequested: (...args) => calls.push(["verification", ...args]),
        userValuesReader: { read: (...args) => calls.push(["userValues", ...args]) },
        userPermissionsReader: { read: (...args) => calls.push(["permissions", ...args]) },
        readWorkspaceRules: () => calls.push(["workspaceRules"]),
        configErrorsReader: { read: (...args) => calls.push(["errors", ...args]) }, finishLayerGlassRead: () => {}
    });
    context.root = context;
    Object.defineProperty(context, "configErrorsState", { get: () => state.configErrorState(context.configErrors) });
    vm.runInContext(["same", "readBinds", "readConfigErrors", "finishConfigErrors", "currentDiagnostic",
        "beginClearReload", "finishClearReload"].map(name => method(stateSource, name)).join("\n"), context);
    const reload = stateSource.match(/function onRawEvent\(event\) \{([\s\S]*?)\n        \}\n    \}/);
    assert.ok(reload, "the production reload handler is available");
    vm.runInContext("(function(event) {" + reload[1] + "})({name:'configreloaded'})", context);
    assert.equal(context.keymapRevision, 1, "reload invalidates key identities");
    same([context.bindsPending, context.userBindsPending], [true, true],
        "reload marks both readings pending before a replacement read");
    const diagnosticRead = { revision: 1, reload: 0 };
    const nonMutating = [["binds", state.BINDS_REQUEST, null], ["workspaceRules"], ["errors", state.LAYER_GLASS_REQUESTS.errors, diagnosticRead]];
    same(calls, nonMutating, "reload reads workspace rules and errors before running Lua diagnostics");
    context.finishConfigErrors({ revision: 0, reload: 0 }, '[""]', "");
    assert.equal(context.configErrors, null, "an earlier clean read cannot settle the current reload");
    same(calls, nonMutating, "an earlier clean read starts no Lua diagnostics");
    context.finishConfigErrors(diagnosticRead, '["syntax error"]', "");
    same(calls, nonMutating, "Lua diagnostics cannot clear the failed reload");
    assert.equal(context.userBindsPending, false, "a failed reload settles the user binds");
    assert.equal(context.userBindRows, null, "a failed reload withholds stale user binds");
    assert.equal(context.userPermissions.ok, false, "a failed reload withholds user permissions");
    vm.runInContext("(function(event) {" + reload[1] + "})({name:'configreloaded'})", context);
    const freshRead = { revision: 2, reload: 0 };
    same(calls.slice(nonMutating.length), [["binds", state.BINDS_REQUEST, null], ["workspaceRules"],
        ["errors", state.LAYER_GLASS_REQUESTS.errors, freshRead]], "a new reload reads the errors again");
    const beforeDiagnostics = calls.length;
    context.finishConfigErrors(freshRead, '[""]', "");
    const diagnostic = { serial: 1, revision: 2 };
    same(calls.slice(beforeDiagnostics), [["userValues", state.USER_VALUES_REQUEST, { written: [], ...diagnostic }],
        ["user", state.USER_BINDS_REQUEST, diagnostic], ["permissions", state.USER_PERMISSIONS_REQUEST, diagnostic],
        ["verification", true, false]], "a clean external reload allows diagnostics and asks for fenced verification");
    assert.equal(context.beginClearReload(), 0, "an outstanding eval prevents proof at reload dispatch");
    for (let i = 0; i < 3; i++) context.currentDiagnostic(diagnostic);
    assert.equal(context.clearErrorsRevision, -1, "old eval replies cannot confer proof after dispatch");
    const owned = context.beginClearReload();
    assert.notEqual(owned, 0, "drained diagnostics allow the writer's own reload to seek proof");
    const beforeOwned = calls.length;
    context.finishClearReload(owned, true);
    assert.equal(calls.length, beforeOwned, "the writer reply does not authorize a read before a new observed reload");
    vm.runInContext("(function(event) {" + reload[1] + "})({name:'configreloaded'})", context);
    const ownedRead = { revision: 3, reload: owned };
    same(calls.slice(beforeOwned), [["binds", state.BINDS_REQUEST, null], ["workspaceRules"],
        ["errors", state.LAYER_GLASS_REQUESTS.errors, ownedRead]], "the fresh reload obtains its own errors before any eval starts");
    context.finishConfigErrors({ revision: 3, reload: 0 }, '[""]', "");
    assert.equal(context.clearErrorsRevision, -1, "an unrelated errors reply cannot replace the fenced read");
    context.finishConfigErrors(ownedRead, '[""]', "");
    assert.equal(context.clearErrorsRevision, 3, "the exact fenced reply proves the current reload");
    const callback = stateSource.match(/id: bindsReader[\s\S]*?onReadDone: \(request, text, failure\) => \{([\s\S]*?)\n        \}\n    \}/);
    assert.ok(callback, "production binds callback is available");
    const bind = { submap: "", key: "S", keycode: 0, modmask: 65, description: "Move window down" };
    context.text = JSON.stringify([bind]);
    vm.runInContext("(function(request,text,failure) {" + callback[1] + "})(null,text,'')", context);
    same(context.foreignKeys, ["SUPER+SHIFT+S"], "successful refresh restores the key reading");
    same([context.bindsPending, context.userBindsPending], [false, true], "the binds answer is current; the user binds still pending");
    same(context.foreignBindRows, [{ key: "SUPER+SHIFT+S", description: "Move window down" }], "hint and admission use one reply");
    vm.runInContext("(function(request,text,failure) {" + callback[1] + "})(null,'','binds=failed')", context);
    same([context.foreignKeys, context.foreignBindRows], [null, null], "failed read grants no empty admission");
    vm.runInContext("(function(request,text,failure) {" + callback[1] + "})(null,'[]','')", context);
    same([context.foreignKeys, context.foreignBindRows, context.bindsFailure], [[], [], ""], "a cleared bind refresh removes the clash");

    const sections = [logic.hyprlandSection({}, manifestOf(logic, {
        id: "vgs.capture", hyprland: { binds: [{ shortcut: "screenshot-area", key: "SUPER+SHIFT+S" }] }
    }))];
    const plan = layer.resolveBinds(sections, null, "admitted", ["SUPER+SHIFT+S"]);
    const hintContext = vm.createContext({
        Logic: logic, Layer: layer, ConfigLogic: load(configFile), Config: { effective: {} }, bindsState: "read",
        Registry: { hyprlandSections: sections, hyprlandBindPlan: plan, hyprlandKeyIdentities: null, manifests: {} },
        bindsSource: { foreignKeys: ["SUPER+SHIFT+S"], foreignBindRows: [{ key: "SUPER+SHIFT+S", description: "Move window down" }],
            userBindsFor: () => [] }
    });
    vm.runInContext(method(captureSource, "conflictAnswer"), hintContext);
    const hint = vm.runInContext("conflictAnswer('SUPER+SHIFT+S','vgs.capture','screenshot-area')", hintContext);
    assert.equal(hint.suppressed, true, "the shared hint consumes suppressed admission");
    same(hint.userLabels, ["Move window down"], "the hint names the user action without its command");
    assert.ok(hint.hint.length > 0, "the existing hint mechanism displays the clash");

    const writer = vm.createContext({
        Layer: layer, machine: layer.initialState(), rendered: { plan: { phase: "core" }, text: "provisional core" },
        admissionReady: false, perform: action => calls.push(action), welcomeFeed: () => {}, console: { error: () => {} }
    });
    vm.runInContext(method(layerSource, "feed"), writer);
    vm.runInContext("feed({type:'loaded',content:'previous VGS layer'})", writer);
    assert.equal(writer.machine.onDisk, "previous VGS layer", "startup retains the disk layer");
    assert.equal(writer.machine.phase, "idle", "pending admission starts no disk write");
    assert.equal(calls[calls.length - 1], "none", "the loaded callback issues no provisional write");
    writer.admissionReady = true;
    writer.rendered = { plan, text: "admitted layer" };
    vm.runInContext("feed({type:'render'})", writer);
    assert.equal(writer.machine.pending, "admitted layer", "successful admission releases the writer");
    assert.equal(calls[calls.length - 1], "mkdir", "the admitted render starts the normal write cycle");
}

if (process.argv.includes("--user-bind-admission")) {
    testUserBindAdmission();
    verifyUserBindLifecycle();
    process.exit(0);
}
// The floating TUIs' window rules as the layer writes them, byte for byte:
// in the Lua literal `\\.` is the regex `\.`, a literal dot. Each size is
// the class's share of the output, at least its cells and the padding's 2
// columns and 1 row at the fixture's 10 by 22 px cell, at most the output
// less the fixture's 10 px gutter a side and, in height, less its 30 px
// bar; cells that do not fit there take the gutters, the whole width at
// most and never the bar's height. Hyprland v0.56.2 reads these fields
// back in scripts/smoke/rows/hyprland.sh.
// No window gaps as the layer writes it while its switch is on: zero gaps
// as a workspace rule on the empty selector, which matches every
// workspace, so a user's `general` gaps after the loading line leave it in
// force.
const NO_GAPS_SECTION = [
    "-- Window gaps: none on every workspace.",
    "hl.workspace_rule({ workspace = \"\", gaps_in = 0, gaps_out = 0 })"
];
const NO_GAPS_OFF = "-- Theme appearance: noGaps left to the user's config; core default is off.";
// An applied group the user's Appearance values leave to the user's own
// Hyprland configuration, by the shell.json member that decides it.
const UNWRITTEN = {
    borders: "-- Theme appearance: borders left to the user's config by shell.json appearance.borderWidth.",
    radius: "-- Theme appearance: radius left to the user's config by shell.json appearance.windowRadius.",
    motion: "-- Theme appearance: motion left to the user's config by shell.json appearance.windowAnimations.",
    glass: "-- Theme appearance: glass left to the user's config by shell.json appearance.glassSurfaces.",
    glow: "-- Theme appearance: glow left to the user's config by shell.json appearance.windowGlow."
};
const TUI_SECTION = [
    "-- Floating TUIs: each size class's app-id floats, centred, at its share of its output or its cells, inside the gutters where its cells fit there, never past the bar.",
    "hl.window_rule({ name = \"vgs:tui\", match = { class = \"^org\\\\.vgs\\\\.tui$\" }, float = true, center = true, suppress_event = \"maximize\", size = { \"min(max(monitor_w*0.4,820),max(monitor_w-20,min(820,monitor_w-8)))\", \"min(max(monitor_h*0.5,814),max(monitor_h-50,min(814,monitor_h-38)))\" } })",
    "hl.window_rule({ name = \"vgs:tui-wide\", match = { class = \"^org\\\\.vgs\\\\.tui\\\\.wide$\" }, float = true, center = true, suppress_event = \"maximize\", size = { \"min(max(monitor_w*0.55,1120),max(monitor_w-20,min(1120,monitor_w-8)))\", \"min(max(monitor_h*0.6,814),max(monitor_h-50,min(814,monitor_h-38)))\" } })",
    "hl.window_rule({ name = \"vgs:tui-tall\", match = { class = \"^org\\\\.vgs\\\\.tui\\\\.tall$\" }, float = true, center = true, suppress_event = \"maximize\", size = { \"min(max(monitor_w*0.4,1270),max(monitor_w-20,min(1270,monitor_w-8)))\", \"min(max(monitor_h*0.75,572),max(monitor_h-50,min(572,monitor_h-38)))\" } })"
];
// The size a floating TUI rule line gives a window on an output WIDTH by
// HEIGHT logical pixels, as [width, height]. Hyprland v0.56.2 hands each
// expression to muParser with `monitor_w` and `monitor_h` set; the layer
// writes only those names, numbers, `min`, `max`, `*` and `-`, which mean
// in JavaScript what they mean there, so a line with any other text is
// refused, not evaluated.
function tuiSize(line, width, height) {
    const sizes = / size = \{ "([^"]*)", "([^"]*)" \} \}\)$/.exec(line);
    assert.ok(sizes !== null, "a floating TUI rule ends with its two size expressions: " + line);
    return sizes.slice(1).map(text => {
        assert.match(text, /^(?:min\(|max\(|monitor_[wh]|[0-9]+(?:\.[0-9]+)?|[*,)-])+$/, "a size expression holds only what tuiSize evaluates: " + text);
        return Number(new Function("min", "max", "monitor_w", "monitor_h", "return " + text + ";")(Math.min, Math.max, width, height).toFixed(6));
    });
}
function verifyTuiGeometry(layer) {
    // Each class's size on an output, in the layer's order: default, wide,
    // tall, at the fixture's floors: 820, 1120 and 1270 px wide, 814, 814
    // and 572 px tall. An output less the fixture's margins is 20 px
    // narrower and 50 px shorter. Hyprland draws the fixture's 4 px border
    // outside the window, so a window that takes the gutters stops 8 px
    // short of the output's width and 38 px short of its height: its frame
    // then meets the bar's bottom edge and the output's edges.
    const tuiRules = lines(layer.render([], theme, "vgs", 1)).filter(line => line.startsWith("hl.window_rule({ name = \"vgs:tui"));
    [
        [1440, 900, [[820, 814], [1120, 814], [1270, 675]], "px13: the updater uses 75% of its logical height, leaving desktop above and below"],
        [3008, 1692, [[1203.2, 846], [1654.4, 1015.2], [1270, 1269]], "cachy: each class keeps its existing output share"],
        [1440, 2560, [[820, 1280], [1120, 1536], [1270, 1920]], "the rotated cachy output uses its tall logical height"],
        [3840, 2160, [[1536, 1080], [2112, 1296], [1536, 1620]], "a large output gets each class at its share and no more"],
        [1600, 860, [[820, 814], [1120, 814], [1270, 645]], "the btop floor takes four gutter pixels when needed"],
        [1600, 1010, [[820, 814], [1120, 814], [1270, 757.5]], "the content floors keep desktop above and below on a small output"],
        [1366, 768, [[820, 730], [1120, 730], [1270, 576]], "btop floors use the work area while Updates keeps its smaller content floor"],
        [1280, 720, [[820, 682], [1120, 682], [1270, 572]], "a short output gives btop the gutters while Updates keeps its content floor"],
        [1024, 768, [[820, 730], [1016, 730], [1016, 576]], "cells wider than the output get the whole width less the border and no more"]
    ].forEach(([width, height, want, label]) => same(tuiRules.map(line => tuiSize(line, width, height)), want, label));
    // A theme with a 1 px border keeps 2 px of each axis, not the fixture's 8.
    const thinRules = lines(layer.render([], Object.assign({}, theme, { hyprland: Object.assign({}, theme.hyprland, { border: { size: 1 } }) }), "vgs", 1)).filter(line => line.startsWith("hl.window_rule({ name = \"vgs:tui"));
    same(thinRules.map(line => tuiSize(line, 1024, 768)), [[820, 736], [1022, 736], [1022, 576]], "the border kept is the theme's border size");
}

// The shell's application window rule, byte for byte: no size, so each
// window keeps the size it asks for, and a place, so each maps centred
// across with its top at the theme's share of the output's height.
const APP_SECTION = [
    "-- Application windows: floating windows keep their requested size and sit centred across the output at the theme's top share.",
    "hl.window_rule({ name = \"vgs:window\", match = { class = \"^org\\\\.vgs\\\\.shell$\" }, float = true, move = { \"rint((monitor_w-window_w)/2)\", \"rint(monitor_h*0.2)\" } })"
];
// The place an application window rule's `move` expressions give a window
// of WIDTH on an output of MONITOR_W by MONITOR_H, as [x, y] from the
// output's corner: each expression is evaluated as muParser 2.3.5 does
// for the functions it holds, `rint` being floor(v + 0.5)
// (muParserTemplateMagic.h). An expression with any other text is refused,
// not evaluated.
function appWindowPlace(line, monitorW, monitorH, width) {
    const place = / move = \{ "([^"]*)", "([^"]*)" \} \}\)$/.exec(line);
    assert.ok(place !== null, "the application window rule ends with its two move expressions: " + line);
    return place.slice(1).map(text => {
        assert.match(text, /^(?:rint\(|monitor_[wh]|window_w|[0-9]+(?:\.[0-9]+)?|[*/()-])+$/, "a move expression holds only what appWindowPlace evaluates, and no space: " + text);
        return new Function("rint", "monitor_w", "monitor_h", "window_w", "return " + text + ";")(v => Math.floor(v + 0.5), monitorW, monitorH, width);
    });
}
// The shell's windows' opacity rule while window glass is written, byte for
// byte: an absolute 1 active and inactive, so Hyprland's window opacity
// leaves the glass they draw themselves.
const APP_GLASS_SECTION = [
    "-- Window glass: the shell's windows draw their own glass, at Hyprland's full opacity.",
    "hl.window_rule({ name = \"vgs:window-glass\", match = { class = \"^org\\\\.vgs\\\\.shell$\" }, opacity = \"1 override 1 override\" })"
];
const TAP_SECTION = [
    "-- Tap shortcuts: a lone key press and release inside Hyprland's repeat delay sends the shortcut.",
    "do",
    "    hl.__vgs_tap = { held = {}, armed = nil, gate = nil }",
    "    hl.on(\"input.keyboard.key\", function(code, ms, state)",
    "        local tap = hl.__vgs_tap",
    "        if state == 1 then",
    "            for held in pairs(tap.held) do if not hl.is_key_down(held) then tap.held[held] = nil end end",
    "            if next(tap.held) == nil then tap.armed, tap.gate = { code = code, ms = ms }, nil else tap.armed = nil end",
    "            tap.held[code] = true",
    "        elseif state == 0 then",
    "            tap.held[code] = nil",
    "            local armed, gate = tap.armed, tap.gate",
    "            tap.armed, tap.gate = nil, nil",
    "            if armed ~= nil and armed.code == code and gate ~= nil and ms - armed.ms < hl.get_config(\"input.repeat_delay\") then",
    "                hl.dispatch(hl.dsp.global(gate))",
    "            end",
    "        end",
    "    end)",
    "end"
];
// The session lock's restore, byte for byte, so a shell started after a
// crash while locked locks again.
const LOCK_SECTION = [
    "-- Session lock: a restarted shell takes over a lock whose client died.",
    "hl.config({ misc = { allow_session_lock_restore = true } })",
    "-- Hyprland wakes the panels while the shell is down.",
    "hl.config({ misc = { key_press_enables_dpms = true, mouse_move_enables_dpms = true } })"
];

// The user binds' recorder, byte for byte: it wraps hl.bind once, calls
// Hyprland's own hl.bind from a chunk at the user's file and line so a
// bind's error names them, records the file and line of each
// default-submap bind made outside the layer, and its report reads each
// line's text.
const USER_BINDS_SECTION = [
    "-- User binds: where the user's configuration binds each key, which the shell names beside a key it also binds.",
    "do",
    "    local binds = hl.__vgs_binds or {}",
    "    hl.__vgs_binds = binds",
    "    binds.layer = debug.getinfo(1, \"S\").source",
    "    binds.rows = {}",
    "    binds.sites = {}",
    "    local function json(value)",
    "        return \"\\\"\" .. string.gsub(value, \"[%c\\\"\\\\]\", function(c) return string.format(\"\\\\u%04x\", string.byte(c)) end) .. \"\\\"\"",
    "    end",
    "    if not binds.wrapped then",
    "        binds.wrapped = true",
    "        binds.bind = hl.bind",
    "        local function caller()",
    "            local level = 1",
    "            while true do",
    "                local info = debug.getinfo(level, \"Sl\")",
    "                if info == nil then return nil end",
    "                if info.what ~= \"C\" and not (info.source == binds.layer and info.what ~= \"main\") then",
    "                    if info.source == binds.layer or string.sub(info.source, 1, 1) ~= \"@\" or info.currentline < 1 then return nil end",
    "                    local site = info.source .. \":\" .. info.currentline",
    "                    if binds.sites[site] == nil then",
    "                        binds.sites[site] = assert(load(string.rep(\"\\n\", info.currentline - 1) .. \"local bind = ... return (bind(select(2, ...)))\", info.source, \"t\"))",
    "                    end",
    "                    return binds.sites[site], info",
    "                end",
    "                level = level + 1",
    "            end",
    "        end",
    "        binds.caller = caller",
    "        hl.bind = function(...)",
    "            local found, call, info = pcall(caller)",
    "            if not found or call == nil then return binds.bind(...) end",
    "            local bind = call(binds.bind, ...)",
    "            pcall(function()",
    "                if bind == nil or (bind.submap ~= \"\" and bind.submap ~= \"default\") then return end",
    "                binds.rows[#binds.rows + 1] = { file = string.sub(info.source, 2), line = info.currentline, modmask = bind.modmask, key = bind.key, keycode = bind.keycode }",
    "            end)",
    "            return bind",
    "        end",
    "    end",
    "    function binds.report()",
    "        local files, out = {}, {}",
    "        for _, row in ipairs(binds.rows) do",
    "            if files[row.file] == nil then",
    "                local lines = {}",
    "                local handle = io.open(row.file, \"rb\")",
    "                if handle ~= nil then",
    "                    for text in handle:lines() do lines[#lines + 1] = text end",
    "                    handle:close()",
    "                end",
    "                files[row.file] = lines",
    "            end",
    "            out[#out + 1] = \"{\\\"file\\\":\" .. json(row.file) .. \",\\\"line\\\":\" .. row.line .. \",\\\"text\\\":\" .. json(files[row.file][row.line] or \"\") .. \",\\\"modmask\\\":\" .. row.modmask .. \",\\\"key\\\":\" .. json(row.key) .. \",\\\"keycode\\\":\" .. row.keycode .. \"}\"",
    "        end",
    "        return \"vgs-user-binds=[\" .. table.concat(out, \",\") .. \"]\"",
    "    end",
    "end"
];
// The screen freeze's layer rule, byte for byte: its surfaces map and
// unmap with no animation, so a capture never reads the live screen
// through a fading still frame.
const FREEZE_SECTION = [
    "-- The screen freeze draws its still frame at once and leaves at once.",
    "hl.layer_rule({ name = \"vgs:freeze\", match = { namespace = \"^vgs:freeze$\" }, no_anim = true })"
];
const BAR_ORDER_SECTION = [
    "-- The bar takes its place before every other layer that reserves space.",
    "hl.layer_rule({ name = \"vgs:bar-order\", match = { namespace = \"^vgs:bar$\" }, order = 1 })"
];
// The index of the last line of the core's sections in LINES.
const coreEnd = lines => lines.indexOf(LOCK_SECTION[0]) + LOCK_SECTION.length - 1;

// The key capture pass-through, byte for byte: its submap's one bind is
// Escape, so every other key reaches the focused app or shell window.
// Hyprland leaves it on Escape, after the 10 s timer and when the layer runs
// again; captures entered through `enter` also leave on that window's close.
// `enter` refuses unless a shell window has the focus, `enterAnyWindow`
// records no window, and `leave` resets this submap alone.
// scripts/smoke/rows/key-passthrough.sh reads each exit back from the
// nested Hyprland v0.56.2.
const PASSTHROUGH_SECTION = [
    "-- Key capture pass-through: a capture takes every key but Escape.",
    "do",
    "    local passthrough = { submap = \"vgs:passthrough\", class = \"org.vgs.shell\" }",
    "    hl.__vgs_key_passthrough = passthrough",
    "    hl.define_submap(passthrough.submap, function()",
    "        hl.bind(\"Escape\", hl.dsp.submap(\"reset\"), { description = \"vgs:passthrough-cancel\" })",
    "    end)",
    "    function passthrough.leave()",
    "        if hl.get_current_submap() == passthrough.submap then hl.dispatch(hl.dsp.submap(\"reset\")) end",
    "    end",
    "    function passthrough.enter()",
    "        local window = hl.get_active_window()",
    "        if window == nil or window.class ~= passthrough.class then error(\"vgs:passthrough: the focused window is not a vgs window\") end",
    "        passthrough.window = window.address",
    "        hl.dispatch(hl.dsp.submap(passthrough.submap))",
    "    end",
    "    function passthrough.enterAnyWindow()",
    "        passthrough.window = nil",
    "        hl.dispatch(hl.dsp.submap(passthrough.submap))",
    "    end",
    "    passthrough.timer = hl.timer(function()",
    "        passthrough.timer:set_enabled(false)",
    "        passthrough.leave()",
    "    end, { timeout = 10000, type = \"repeat\" })",
    "    passthrough.timer:set_enabled(false)",
    "    hl.on(\"keybinds.submap\", function(name)",
    "        passthrough.timer:set_enabled(name == passthrough.submap)",
    "        if name ~= passthrough.submap then passthrough.window = nil end",
    "    end)",
    "    hl.on(\"window.close\", function(window)",
    "        if window ~= nil and window.address == passthrough.window then passthrough.leave() end",
    "    end)",
    "    passthrough.leave()",
    "end"
];

// The section that applies VALUES once the whole configuration has loaded,
// byte for byte: as the layer loads it reads each of PATHS, and Hyprland's
// `config.reloaded` callback reads them again, sets VALUES and keeps the
// reading between as the user's where the user's configuration changed it
// to something else.
function appliedSection(paths, values) {
    return [
        "-- Applied once the whole configuration has loaded: each value holds over the user's own line for it.",
        "do",
        "    local options = { start = {}, user = {} }",
        "    hl.__vgs_options = options",
        "    for _, path in ipairs({ " + paths.map(p => "\"" + p + "\"").join(", ") + " }) do options.start[path] = hl.get_config(path) end",
        "    local function json(value)",
        "        if type(value) ~= \"string\" then return tostring(value) end",
        "        return \"\\\"\" .. string.gsub(value, \"[%c\\\"\\\\]\", function(c) return string.format(\"\\\\u%04x\", string.byte(c)) end) .. \"\\\"\"",
        "    end",
        "    function options.report()",
        "        local rows = {}",
        "        for path, value in pairs(options.user) do rows[#rows + 1] = \"{\\\"path\\\":\\\"\" .. path .. \"\\\",\\\"value\\\":\" .. json(value) .. \"}\" end",
        "        table.sort(rows)",
        "        return \"vgs-user-values=[\" .. table.concat(rows, \",\") .. \"]\"",
        "    end",
        "    hl.on(\"config.reloaded\", function()",
        "        local theirs = {}",
        "        for path in pairs(options.start) do theirs[path] = hl.get_config(path) end",
        ...values.map(line => "        " + line),
        "        for path, start in pairs(options.start) do",
        "            if theirs[path] ~= start and theirs[path] ~= hl.get_config(path) then options.user[path] = theirs[path] end",
        "        end",
        "    end)",
        "end"
    ];
}
const APPLIED_AT = 8;
const APPLIED_OPEN = 18;
const APPLIED_CLOSE = 5;

function captureSection(pluginLines) {
    return [
        "-- Overlay keyboard capture: full-screen vgs overlays own keys through a submap.",
        "do",
        "    local capture = hl.__vgs_overlay_capture or { directions = setmetatable({}, { __mode = \"k\" }) }",
        "    hl.__vgs_overlay_capture = capture",
        "    capture.submap = \"vgs:capture\"",
        "    capture.namespaces = { [\"vgs:overlay\"] = true, [\"vgs:overlay-glass\"] = true }",
        "    capture.selection = { submap = \"vgs:selection\", namespaces = { [\"selection\"] = true } }",
        "    capture.globals = { left = \"vgs:overlay-left\", right = \"vgs:overlay-right\", up = \"vgs:overlay-up\", down = \"vgs:overlay-down\", l = \"vgs:overlay-left\", r = \"vgs:overlay-right\", u = \"vgs:overlay-up\", d = \"vgs:overlay-down\" }",
        "    hl.define_submap(capture.submap, function()",
        ...pluginLines,
        "    end)",
        "    hl.define_submap(capture.selection.submap, function()",
        ...pluginLines,
        "        hl.bind(\"mouse:273\", hl.dsp.send_key_state({ mods = \"\", key = \"Escape\", state = \"down\" }), { description = \"vgs:selection-cancel\", ignore_mods = true })",
        "        hl.bind(\"mouse:274\", hl.dsp.send_key_state({ mods = \"\", key = \"Escape\", state = \"down\" }), { description = \"vgs:selection-cancel\", ignore_mods = true })",
        "        hl.bind(\"mouse:275\", hl.dsp.send_key_state({ mods = \"\", key = \"Escape\", state = \"down\" }), { description = \"vgs:selection-cancel\", ignore_mods = true })",
        "        hl.bind(\"mouse:276\", hl.dsp.send_key_state({ mods = \"\", key = \"Escape\", state = \"down\" }), { description = \"vgs:selection-cancel\", ignore_mods = true })",
        "    end)",
        "    local function vgs_overlay_capture_open(namespaces, closing)",
        "        for _, layer in ipairs(hl.get_layers()) do",
        "            if layer ~= closing and namespaces[layer.namespace] and layer.mapped then return true end",
        "        end",
        "        return false",
        "    end",
        "    local function vgs_overlay_capture_update(closing)",
        "        local current = hl.get_current_submap()",
        "        if vgs_overlay_capture_open(capture.selection.namespaces, closing) then",
        "            hl.dispatch(hl.dsp.submap(capture.selection.submap))",
        "        elseif vgs_overlay_capture_open(capture.namespaces, closing) then",
        "            hl.dispatch(hl.dsp.submap(capture.submap))",
        "        elseif current == capture.submap or current == capture.selection.submap then",
        "            hl.dispatch(hl.dsp.submap(\"reset\"))",
        "        end",
        "    end",
        "    if not capture.wrapped then",
        "        capture.wrapped = true",
        "        capture.focus = hl.dsp.focus",
        "        capture.bind = hl.bind",
        "        hl.dsp.focus = function(opts)",
        "            local dispatcher = capture.focus(opts)",
        "            pcall(function()",
        "                if type(opts) == \"table\" and type(opts.direction) == \"string\" and capture.globals[opts.direction] ~= nil then",
        "                    capture.directions[dispatcher] = opts.direction",
        "                end",
        "            end)",
        "            return dispatcher",
        "        end",
        "        hl.bind = function(keys, dispatcher, opts)",
        "            local bind = capture.bind(keys, dispatcher, opts)",
        "            pcall(function()",
        "                local direction = capture.directions[dispatcher]",
        "                local in_default = bind ~= nil and (bind.submap == nil or bind.submap == \"\" or bind.submap == \"default\")",
        "                if direction ~= nil and in_default then",
        "                    hl.define_submap(capture.submap, function()",
        "                        capture.bind(keys, hl.dsp.global(capture.globals[direction]), { description = capture.globals[direction], repeating = true })",
        "                    end)",
        "                end",
        "            end)",
        "            return bind",
        "        end",
        "    end",
        "    if not capture.events then",
        "        capture.events = true",
        "        hl.on(\"layer.opened\", function() vgs_overlay_capture_update() end)",
        "        hl.on(\"layer.closed\", function(layer)",
        "            vgs_overlay_capture_update(layer)",
        "        end)",
        "        hl.on(\"config.reloaded\", vgs_overlay_capture_update)",
        "    end",
        "    vgs_overlay_capture_update()",
        "end"
    ];
}

// The app-id shell.qml's leading pragmas give every toplevel, read as
// Quickshell 0.3.1 reads them (src/launch/launch.cpp): each `//@ pragma`
// line up to the first line that starts with `import`, the last AppId
// winning; null when none sets it, which Quickshell reads as org.quickshell.
function pragmaAppId(text) {
    let appId = null;
    for (const raw of text.split("\n")) {
        const line = raw.trim();
        if (line.startsWith("import")) break;
        if (line.startsWith("//@ pragma AppId ")) appId = line.slice("//@ pragma AppId ".length).trim();
    }
    return appId;
}

// hyprlandKey rows: [text, want key or the start of the error].
const KEYS = [
    ["SUPER+SPACE", { key: "SUPER+SPACE" }],
    ["super + space", { key: "SUPER+SPACE" }],
    ["SHIFT+SUPER+n", { key: "SUPER+SHIFT+N" }],
    ["ALT+CTRL+SHIFT+SUPER+F1", { key: "SUPER+CTRL+ALT+SHIFT+F1" }],
    ["F12", { key: "F12" }],
    ["XF86AudioMute", { key: "XF86AUDIOMUTE" }],
    ["super + CoDe:00108", { key: "SUPER+code:108" }],
    ["SHIFT+SUPER+code:108", { key: "SUPER+SHIFT+code:108" }],
    ["code:0", { key: "code:0" }],
    ["code:4294967295", { key: "code:4294967295" }],
    ["code:4294967296", { error: "names no key" }],
    ["code:", { error: "names no key" }],
    ["code:-108", { error: "names no key" }],
    ["code:1.08", { error: "names no key" }],
    ["code:1e2", { error: "names no key" }],
    ["code:108x", { error: "names no key" }],
    ["code: 108", { error: "names no key" }],
    ["code:108+N", { error: "has the unknown modifier" }],
    ["mouse:108", { error: "names no key" }],
    [7, { error: "must be a string" }],
    ["SUPER+", { error: "has an empty part" }],
    ["SUPER++N", { error: "has an empty part" }],
    ["SUPER", { error: "ends in the modifier SUPER" }],
    ["SUPER+HYPER+N", { error: "has the unknown modifier \"HYPER\"" }],
    ["SUPER+super+N", { error: "repeats the modifier SUPER" }],
    ["SUPER+a-b", { error: "names no key" }],
    ["SUPER+\"", { error: "names no key" }]
];

// validateManifest rows over `service`: [name, patch, want error start or null].
const MANIFESTS = [
    ["binds and a layer rule", { hyprland: { binds: [toggle], layerRules: [overlayRule] } }, null],
    ["a layer rule alone, with no shortcut capability", { capabilities: [], hyprland: { layerRules: [{ namespace: "^vgs:layer$", blur: true }] } }, null],
    ["a rule setting ignoreAlpha alone", { hyprland: { layerRules: [{ namespace: "^vgs:layer$", ignoreAlpha: 0 }] } }, null],
    ["the dock controls its own motion", { hyprland: { layerRules: [dockRule] } }, null],
    ["the animation flag needs a boolean", { hyprland: { layerRules: [{ ...dockRule, noAnimation: "yes" }] } }, "hyprland.layerRules.0.noAnimation must be a boolean"],
    ["hyprland not an object", { hyprland: [] }, "hyprland must be an object"],
    ["hyprland with an unknown key", { hyprland: { binds: [toggle], windowRules: [] } }, "hyprland has unknown key \"windowRules\""],
    ["binds not a list", { hyprland: { binds: toggle } }, "hyprland.binds must be a list"],
    ["layerRules not a list", { hyprland: { layerRules: overlayRule } }, "hyprland.layerRules must be a list"],
    ["empty hyprland declaration", { hyprland: { binds: [], layerRules: [] } }, "hyprland declares no"],
    ["appearance unknown group", { capabilities: ["theme"], settings: { noGaps: true }, schema: { noGaps: { type: "boolean", label: "No gaps" } }, hyprland: { appearance: { gaps: "noGaps" } } }, "hyprland.appearance.gaps must be one of noGaps"],
    // The theme's groups follow the user's Appearance values, which no
    // manifest switch decides.
    ["a theme group is no manifest switch", { capabilities: ["theme"], settings: { setBorders: true }, schema: { setBorders: { type: "boolean", label: "Set borders" } }, hyprland: { appearance: { borders: "setBorders" } } }, "hyprland.appearance.borders must be one of noGaps"],
    ["appearance noGaps", { capabilities: ["theme"], settings: { noGaps: false }, schema: { noGaps: { type: "boolean", label: "No gaps" } }, hyprland: { appearance: { noGaps: "noGaps" } } }, null],
    ["appearance missing schema key", { capabilities: ["theme"], settings: { noGaps: true }, schema: { noGaps: { type: "boolean", label: "No gaps" } }, hyprland: { appearance: { noGaps: "missing" } } }, "hyprland.appearance.noGaps names no schema entry \"missing\""],
    ["appearance non-boolean schema key", { capabilities: ["theme"], settings: { noGaps: "yes" }, schema: { noGaps: { type: "string", label: "No gaps", presets: [{ value: "yes" }] } }, hyprland: { appearance: { noGaps: "noGaps" } } }, "hyprland.appearance.noGaps must name a boolean schema entry"],
    ["appearance without theme capability", { settings: { noGaps: true }, schema: { noGaps: { type: "boolean", label: "No gaps" } }, hyprland: { appearance: { noGaps: "noGaps" } } }, "hyprland.appearance needs capability theme"],
    ["appearance empty", { capabilities: ["theme"], hyprland: { appearance: {} } }, "hyprland.appearance must be a non-empty object"],
    ["binds without capability shortcut", { capabilities: [], hyprland: { binds: [toggle] } }, "hyprland.binds needs capability shortcut"],
    ["a bind that is no object", { hyprland: { binds: ["toggle"] } }, "hyprland.binds.0 must be an object"],
    ["a bind with an unknown key", { hyprland: { binds: [{ shortcut: "toggle", key: "SUPER+N", lua: "x" }] } }, "hyprland.binds.0 has unknown key \"lua\""],
    ["a bind naming no shortcut", { hyprland: { binds: [{ key: "SUPER+N" }] } }, "hyprland.binds.0.shortcut must be a shortcut name"],
    ["a malformed shortcut name", { hyprland: { binds: [{ shortcut: "Toggle", key: "SUPER+N" }] } }, "hyprland.binds.0.shortcut must be a shortcut name"],
    ["a shortcut bound twice", { hyprland: { binds: [toggle, { shortcut: "toggle", key: "SUPER+N" }] } }, "hyprland.binds.1.shortcut toggle is bound twice"],
    ["a key the grammar refuses", { hyprland: { binds: [{ shortcut: "toggle", key: "SUPER+" }] } }, "hyprland.binds.0.key has an empty part"],
    ["a modifier after the key", { hyprland: { binds: [toggle, { shortcut: "open", key: "space+super" }] } }, "hyprland.binds.1.key ends in the modifier SUPER"],
    ["one key bound twice", { hyprland: { binds: [toggle, { shortcut: "open", key: "super + space" }] } }, "hyprland.binds.1.key SUPER+SPACE is bound twice"],
    ["a keycode bind", { hyprland: { binds: [{ shortcut: "talk", key: "SUPER+code:108" }] } }, null],
    ["a null default key", { hyprland: { binds: [{ shortcut: "talk", key: null }] } }, null],
    ["a hold bind", { hyprland: { binds: [{ shortcut: "talk", key: "SUPER+code:108", hold: true }] } }, null],
    ["a non-hold bind", { hyprland: { binds: [{ shortcut: "talk", key: "SUPER+code:108", hold: false }] } }, null],
    ["hold is not a boolean", { hyprland: { binds: [{ shortcut: "talk", key: "SUPER+code:108", hold: "yes" }] } }, "hyprland.binds.0.hold must be a boolean"],
    ["a tap bind", { hyprland: { binds: [{ shortcut: "tap", key: "code:108", tap: true }] } }, null],
    ["a non-tap bind", { hyprland: { binds: [{ shortcut: "tap", key: "code:108", tap: false }] } }, null],
    ["tap is not a boolean", { hyprland: { binds: [{ shortcut: "tap", key: "code:108", tap: "yes" }] } }, "hyprland.binds.0.tap must be a boolean"],
    ["tap and hold conflict", { hyprland: { binds: [{ shortcut: "tap", key: "code:108", tap: true, hold: true }] } }, "hyprland.binds.0 must not set tap and hold together"],
    ["tap needs a lone key", { hyprland: { binds: [{ shortcut: "tap", key: "SUPER+code:108", tap: true }] } }, "hyprland.binds.0.key SUPER+code:108 must be a lone key for tap"],
    ["one keycode bound twice", { hyprland: { binds: [{ shortcut: "talk", key: "SUPER+code:108" }, { shortcut: "mute", key: "super+CODE:00108" }] } }, "hyprland.binds.1.key SUPER+code:108 is bound twice"],
    ["a tap default key list", { hyprland: { binds: [{ shortcut: "tap", key: ["code:108", "CODE:00105"], tap: true }] } }, null],
    ["a tap default list member with a modifier", { hyprland: { binds: [{ shortcut: "tap", key: ["code:108", "SUPER+code:105"], tap: true }] } }, "hyprland.binds.0.key.1 SUPER+code:105 must be a lone key for tap"],
    ["a default list member another bind holds", { hyprland: { binds: [{ shortcut: "talk", key: "code:105" }, { shortcut: "tap", key: ["code:108", "code:105"], tap: true }] } }, "hyprland.binds.1.key.1 code:105 is bound twice"],
    ["a default list repeating a key", { hyprland: { binds: [{ shortcut: "tap", key: ["code:108", "CODE:108"], tap: true }] } }, "hyprland.binds.0.key.1 repeats code:108"],
    ["an empty default key list", { hyprland: { binds: [{ shortcut: "tap", key: [], tap: true }] } }, "hyprland.binds.0.key must not be an empty list"],
    ["a default list member that is no string", { hyprland: { binds: [{ shortcut: "tap", key: ["code:108", 105], tap: true }] } }, "hyprland.binds.0.key.1 must be a string"],
    ["a rule that is no object", { hyprland: { layerRules: ["^vgs:overlay$"] } }, "hyprland.layerRules.0 must be an object"],
    ["a rule with an unknown key", { hyprland: { layerRules: [{ namespace: "^vgs:overlay$", blur: true, xray: true }] } }, "hyprland.layerRules.0 has unknown key \"xray\""],
    ["an unanchored namespace", { hyprland: { layerRules: [{ namespace: "vgs:overlay", blur: true }] } }, "hyprland.layerRules.0.namespace must be ^vgs:<name>$"],
    ["another application's namespace", { hyprland: { layerRules: [{ namespace: "^waybar$", blur: true }] } }, "hyprland.layerRules.0.namespace must be ^vgs:<name>$"],
    ["a namespace pattern wider than one name", { hyprland: { layerRules: [{ namespace: "^vgs:.*$", blur: true }] } }, "hyprland.layerRules.0.namespace must be ^vgs:<name>$"],
    ["a namespace with a rule already", { hyprland: { layerRules: [overlayRule, { namespace: "^vgs:overlay$", blur: false }] } }, "hyprland.layerRules.1.namespace ^vgs:overlay$ has a rule already"],
    ["a rule with no effect", { hyprland: { layerRules: [{ namespace: "^vgs:overlay$" }] } }, "hyprland.layerRules.0 sets neither blur nor ignoreAlpha"],
    ["blur not a boolean", { hyprland: { layerRules: [{ namespace: "^vgs:overlay$", blur: "yes" }] } }, "hyprland.layerRules.0.blur must be a boolean"],
    ["ignoreAlpha above 1", { hyprland: { layerRules: [{ namespace: "^vgs:overlay$", ignoreAlpha: 1.5 }] } }, "hyprland.layerRules.0.ignoreAlpha must be a number from 0 to 1"],
    ["ignoreAlpha below 0", { hyprland: { layerRules: [{ namespace: "^vgs:overlay$", ignoreAlpha: -0.1 }] } }, "hyprland.layerRules.0.ignoreAlpha must be a number from 0 to 1"],
    ["ignoreAlpha a string", { hyprland: { layerRules: [{ namespace: "^vgs:overlay$", ignoreAlpha: "0.6" }] } }, "hyprland.layerRules.0.ignoreAlpha must be a number from 0 to 1"],
    ["a default setting named keys", { settings: { keys: {} } }, "settings must not carry a keys key"]
];

// configError rows over a plugins row's `keys`: [name, keys, want error start or ""].
const CONFIG_KEYS = [
    ["a key and an unbinding null", { toggle: "super+space", inbox: null }, ""],
    ["a name no bind declares", { later: "SUPER+L" }, ""],
    ["a rebound keycode", { toggle: "super+CODE:00108" }, ""],
    ["a malformed rebound keycode", { toggle: "SUPER+code:108x" }, "plugins.0.keys.toggle names no key"],
    ["keys not an object", ["SUPER+SPACE"], "plugins.0.keys must be an object"],
    ["a malformed name", { Toggle: "SUPER+SPACE" }, "plugins.0.keys.Toggle is not a shortcut name"],
    ["a key the grammar refuses", { toggle: "SUPER+" }, "plugins.0.keys.toggle has an empty part"],
    ["a key that is a number", { toggle: 32 }, "plugins.0.keys.toggle must be a string"],
    ["an empty key list", { toggle: [] }, "plugins.0.keys.toggle must not be an empty list"],
    ["a key list entry the grammar refuses", { toggle: ["SUPER+K", "SUPER+"] }, "plugins.0.keys.toggle.1 has an empty part"]
];

function manifestOf(logic, patch) {
    const r = logic.validateManifest(Object.assign(JSON.parse(JSON.stringify(service)), patch), "/p");
    assert.ok(r.ok, "fixture manifest refused: " + r.error);
    return r.manifest;
}

// The pads' sweep, byte for byte, which ends every layer: a window in a
// pad's workspace whose pad the table does not hold, as after the pad's
// removal or its plugin's disabling, comes to the focused workspace.
// scripts/smoke/rows/scratchpads.sh reads both cases back.
const SWEEP_SECTION = [
    "-- Pads: a window in a pad's workspace that no pad holds comes to the focused workspace.",
    "do",
    "    local pads = hl.__vgs_pads ~= nil and hl.__vgs_pads.list or {}",
    "    local active = hl.get_active_workspace()",
    "    for _, window in ipairs(hl.get_windows()) do",
    "        local name = window.workspace ~= nil and string.match(window.workspace.name, \"^special:vgs%-pad%-(.+)$\") or nil",
    "        if name ~= nil and pads[name] == nil and active ~= nil then",
    "            hl.dispatch(hl.dsp.window.move({ workspace = tostring(active.id), window = \"address:\" .. window.address, follow = false }))",
    "        end",
    "    end",
    "end"
];
// The pads of a plugin's `hyprland.pads`, byte for byte, for the pads
// fixture below under the test theme: a table of each pad's judged values,
// one window rule per pad that maps its class's windows hidden, tiled and
// unfocused into its special workspace, and the functions the toggle
// request calls (Dispatch.padRequest), on the curve and speed of the
// theme's preset's workspace leaf. scripts/smoke/rows/scratchpads.sh reads
// each behaviour back from the nested Hyprland v0.56.2.
const PADS_SECTION = [
    "-- acme.pads 1.0.0: pads from its manifest",
    "do",
    "    local pads = { list = {}, before = {}, prefix = \"special:vgs-pad-\", motion = { speed = 3.2, bezier = \"vgsPad\" } }",
    "    hl.__vgs_pads = pads",
    "    hl.curve(\"vgsPad\", { type = \"bezier\", points = { { 0.15, 0 }, { 0.1, 1 } } })",
    "    pads.list[\"1\"] = { x = \"center\", y = \"start\", width = 60, height = 50, margin = 2, entry = \"top\", motion = \"slide\" }",
    "    hl.window_rule({ name = \"acme.pads:pad-1\", match = { class = \"^org\\\\.acme\\\\.pad$\" }, workspace = \"special:vgs-pad-1 silent\", tile = true, no_initial_focus = true, suppress_event = \"activate activatefocus\" })",
    "    pads.list[\"term\"] = { x = \"end\", y = \"end\", width = 40.5, height = 50, margin = 2, entry = \"left\", motion = \"none\" }",
    "    hl.window_rule({ name = \"acme.pads:pad-term\", match = { class = \"^foot\\\\.term$\" }, workspace = \"special:vgs-pad-term silent\", tile = true, no_initial_focus = true, suppress_event = \"activate activatefocus\" })",
    "    local opposite = { top = \"bottom\", bottom = \"top\", left = \"right\", right = \"left\" }",
    "    local function offset(anchor, free, margin)",
    "        if anchor == \"start\" then return math.min(margin, free) end",
    "        if anchor == \"end\" then return math.max(free - margin, 0) end",
    "        return math.floor(free / 2)",
    "    end",
    "    local function fit(name, mon)",
    "        local pad = pads.list[name]",
    "        if mon.scale == nil or mon.scale <= 0 then return end",
    "        local width, height = mon.width, mon.height",
    "        if mon.transform % 2 == 1 then width, height = height, width end",
    "        local reserved = mon.reserved",
    "        width = math.floor(width / mon.scale - reserved.left - reserved.right)",
    "        height = math.floor(height / mon.scale - reserved.top - reserved.bottom)",
    "        local w, h = math.floor(width * pad.width / 100), math.floor(height * pad.height / 100)",
    "        local margin = math.floor(math.min(width, height) * pad.margin / 100)",
    "        local left, top = offset(pad.x, width - w, margin), offset(pad.y, height - h, margin)",
    "        hl.workspace_rule({ workspace = pads.prefix .. name, gaps_in = 0, gaps_out = { top = top, right = width - w - left, bottom = height - h - top, left = left } })",
    "        hl.exec_scheduled_prop_refresh_immediately()",
    "    end",
    "    local function animate(name)",
    "        local pad = pads.list[name]",
    "        if pads.motion == nil or pad.motion == \"none\" then",
    "            hl.animation({ leaf = \"specialWorkspaceIn\", enabled = false })",
    "            hl.animation({ leaf = \"specialWorkspaceOut\", enabled = false })",
    "            return",
    "        end",
    "        local into, out = \"fade\", \"fade\"",
    "        if pad.motion == \"slide\" then into, out = \"slide \" .. pad.entry, \"slide \" .. opposite[pad.entry] end",
    "        hl.animation({ leaf = \"specialWorkspaceIn\", enabled = true, speed = pads.motion.speed, bezier = pads.motion.bezier, style = into })",
    "        hl.animation({ leaf = \"specialWorkspaceOut\", enabled = true, speed = pads.motion.speed, bezier = pads.motion.bezier, style = out })",
    "    end",
    "    local function hide(name, mon, refocus)",
    "        animate(name)",
    "        mon:set_special_workspace(nil)",
    "        local before = pads.before[name] ~= nil and hl.get_window(\"address:\" .. pads.before[name]) or nil",
    "        pads.before[name] = nil",
    "        if refocus and before ~= nil and before.workspace ~= nil and before.workspace.visible then hl.dispatch(hl.dsp.focus({ window = \"address:\" .. before.address })) end",
    "    end",
    "    local function shown(name)",
    "        local ws = hl.get_workspace(pads.prefix .. name)",
    "        if ws ~= nil and ws.visible and ws.monitor ~= nil then return ws end",
    "        return nil",
    "    end",
    "    function pads.toggle(name, screen)",
    "        return function()",
    "            if pads.list[name] == nil then error(\"vgs-pad=no-pad name=\" .. name) end",
    "            local id = pads.prefix .. name",
    "            local visible = shown(name)",
    "            if visible ~= nil then hide(name, visible.monitor, true) return \"ok\" end",
    "            local ws = hl.get_workspace(id)",
    "            if ws == nil or ws.windows == 0 then return \"vgs-pad=no-window name=\" .. name end",
    "            local mon = screen == \"\" and hl.get_active_monitor() or hl.get_monitor(screen)",
    "            if mon == nil then error(\"vgs-pad=no-screen screen=\" .. screen) end",
    "            if ws.monitor == nil or ws.monitor.name ~= mon.name then hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = mon.name })) end",
    "            fit(name, mon)",
    "            animate(name)",
    "            local active = hl.get_active_window()",
    "            pads.before[name] = active ~= nil and active.workspace ~= nil and active.workspace.name ~= id and active.address or nil",
    "            mon:set_special_workspace(ws)",
    "            hl.dispatch(hl.dsp.focus({ monitor = mon.name }))",
    "            local windows = hl.get_workspace_windows(id)",
    "            if windows[1] ~= nil then hl.dispatch(hl.dsp.focus({ window = \"address:\" .. windows[1].address })) end",
    "            return \"ok\"",
    "        end",
    "    end",
    "    hl.on(\"window.active\", function(window)",
    "        if window == nil then return end",
    "        local current = window.workspace ~= nil and window.workspace.name or \"\"",
    "        for name in pairs(pads.list) do",
    "            local visible = shown(name)",
    "            if visible ~= nil and current ~= pads.prefix .. name then hide(name, visible.monitor, false) end",
    "        end",
    "    end)",
    "    local function refit()",
    "        for name in pairs(pads.list) do",
    "            local visible = shown(name)",
    "            if visible ~= nil then fit(name, visible.monitor) end",
    "        end",
    "    end",
    "    hl.on(\"monitor.layout_changed\", refit)",
    "    refit()",
    "end"
];
// The pads fixture: a list setting of two pads, the first with its key.
function padsFixture(logic, id, pads) {
    const items = { "class": { type: "string", label: "Class", presets: [{ value: "org.acme.pad" }], allowCustom: true }, width: { type: "number", label: "Width", min: 10, max: 100 }, height: { type: "number", label: "Height", min: 10, max: 100 },
        position: { type: "enum", label: "Position", options: [{ value: "center", label: "Center" }, { value: "top", label: "Top" }, { value: "bottom-right", label: "Bottom-right" }] }, margin: { type: "number", label: "Margin", min: 0, max: 20 }, entry: { type: "enum", label: "Entry", options: [{ value: "top", label: "Top" }, { value: "left", label: "Left" }] }, motion: { type: "enum", label: "Motion", options: [{ value: "slide", label: "Slide" }, { value: "none", label: "None" }] } };
    const defaults = { "class": "org.acme.pad", width: 60, height: 50, position: "top", margin: 2, entry: "top", motion: "slide" };
    const judged = logic.validateManifest({ schemaVersion: 1, id: id, name: "P", version: "1.0.0", author: "a", description: "d", kinds: ["service"], entryPoints: { service: "S.qml" }, capabilities: ["shortcut"], settings: { pads: [] }, schema: { pads: { type: "list", label: "Pads", items: items, defaults: defaults } }, hyprland: { pads: "pads" } }, "/p");
    assert.ok(judged.ok, "the pads fixture manifest passes: " + judged.error);
    const value = pads !== undefined ? pads : [Object.assign({ name: "1" }, defaults), Object.assign({ name: "term" }, defaults, { "class": "foot.term", position: "bottom-right", width: 40.5, motion: "none", entry: "left" })];
    return logic.hyprlandSection({ plugins: [{ id: id, pads: value, keys: { "pad-1": "SUPER+ALT+P" } }] }, judged.manifest);
}

// Settings Add alternative persists symbols beside physical defaults.
// The native dispatch chain delivers one event per admitted bind (pinned
// 0.57 Key::matches / MatchResolver / Manager::processEvent); the production
// Session reducer proves why a physical press must toggle voice mute once.
function verifySameActionAliases(layer) {
    const session = load(sessionFile);
    const logic = load(logicFile);
    const physical = "SUPER+SHIFT+code:44", symbolic = "SUPER+SHIFT+J";
    const identities = { [physical]: "SHIFT+SUPER+code:44", [symbolic]: "SHIFT+SUPER+code:44" };
    for (const alternatives of [[physical, symbolic], [symbolic, physical]]) {
        const sections = [logic.hyprlandSection({}, manifestOf(logic, { id: "acme.mic", hyprland: { binds: [{ shortcut: "mute", key: alternatives }] } }))];
        const plan = layer.resolveBinds(sections, identities);
        let state = session.reduce(session.initial(), { type: "snapshot", at: 0, locked: false,
            engine: "chained", configured: true, settings: {} }).state;
        state = session.reduce(state, { type: "indicator", at: 1, gen: state.gen, shown: true, bar: "gone" }).state;
        assert.equal(state.capture.kind, "closed", "ready idle Mute has no asynchronous capture-close guard");
        for (const global of layer.boundDescriptions(plan))
            if (global === "acme.mic:mute") state = session.reduce(state, { type: "voice-mute-toggle", at: 2 }).state;
        assert.equal(state.voiceMute.kind, "on", "one physical press leaves voice mute on");
        same(layer.boundDescriptions(plan), ["acme.mic:mute"], "one physical press publishes one Mute activation");
        same(plan.keys["acme.mic"], { mute: physical }, "physical alternative wins in either stored order");
        same(layer.shortcutKeys(sections, "acme.mic", plan), { mute: physical }, "readback consumes the publication plan");
        const text = layer.render(sections, theme, "aliases", 1, null, "", "", plan).text;
        const defaultBinds = text.split("\n").filter(line => line.startsWith("hl.bind(") && line.includes('hl.dsp.global("acme.mic:mute")'));
        assert.equal(defaultBinds.length, 1, "default map dispatches Mute once");
        assert.ok(defaultBinds[0].includes("code:44"), "generated layer retains the physical key");
    }
}

function verifyDifferentActionAliases(layer) {
    const logic = load(logicFile);
    const decision = plan => ({ sections: plan.sections, keys: plan.keys, conflicts: plan.conflicts });
    const physical = "SUPER+code:44", symbolic = "SUPER+J";
    const sections = [{ id: "acme.first", binds: [{ shortcut: "talk", key: physical }] },
        { id: "acme.other", binds: [{ shortcut: "toggle", key: symbolic }] }];
    const identities = { [physical]: "SUPER+code:44", [symbolic]: "SUPER+code:44" };
    same(decision(layer.resolveBinds(sections, identities)), decision(layer.resolveBinds(sections)), "different actions retain main string ownership and both bind");
    same(layer.boundDescriptions(layer.resolveBinds(sections, identities)), ["acme.first:talk", "acme.other:toggle"], "global alias handling does not skip another action");
    same(logic.keyConflicts(symbolic, sections, [], "acme.other", "toggle", layer.resolveBinds(sections, identities)),
        { plugins: [], user: false }, "different-action hints retain main's string decision");
    const samePlugin = [{ id: "acme.first", binds: [{ shortcut: "talk", key: physical }, { shortcut: "other", key: symbolic }] }];
    same(decision(layer.resolveBinds(samePlugin, identities)), decision(layer.resolveBinds(samePlugin)), "different actions in one plugin also retain main ownership");
}

function verifyRefusedAliasMap(layer) {
    const sections = [{ id: "acme.mic", binds: [{ shortcut: "mute", key: "SUPER+SHIFT+J" },
        { shortcut: "mute", key: "SUPER+SHIFT+code:44" }] }];
    const keys = layer.requestedBindKeys(sections);
    for (const cause of ["custom-file", "rules", "model", "native-rules", "native-model", "keysym-unresolved", "keysym-ambiguous", "keycode-unresolved"]) {
        const read = layer.bindIdentities(keys, { ok: false, error: "refused: keymap=" + cause });
        assert.equal(read.kind, "unresolved", "policy refusal preserves user bindings: " + cause);
        same(layer.resolveBinds(sections, read.identities), layer.resolveBinds(sections), "refused global map publishes main's exact result: " + cause);
    }
    for (const cause of ["busy", "timeout", "resolver-failed", "unresolved", "reply", "translation"])
        assert.equal(layer.bindIdentities(keys, { ok: false, error: "refused: keymap=" + cause }).kind, "failed", "operational missing evidence cannot invoke unsupported-map policy: " + cause);
    same(layer.bindIdentities(keys, { ok: false, error: "refused: keymap=layout-changed" }), { kind: "superseded" },
        "a read the layout changed under is superseded: no failure, no identities");
    const resolved = layer.bindIdentities(keys, { ok: true, translation: keys.map(() => ({ modifiers: ["SUPER", "SHIFT"], keycode: 44 })) });
    same(resolved.identities, { "SUPER+SHIFT+J": "SUPER+SHIFT+code:44", "SUPER+SHIFT+code:44": "SUPER+SHIFT+code:44" }, "publication consumes the existing global translation facts");
}

// Only a shortcut holding both a physical and a symbolic alternative can
// merge, so only its keys hold admission while the reader runs.
function verifyMergeKeys(layer) {
    const pair = [{ shortcut: "talk", key: "SUPER+J" }, { shortcut: "talk", key: "SUPER+code:44" }];
    for (const [name, sections, want] of [
        ["no section", [], []],
        ["a physical key alone", [{ id: "acme.a", binds: [{ shortcut: "talk", key: "SUPER+code:30" }] }], []],
        ["a symbolic key alone", [{ id: "acme.a", binds: [{ shortcut: "talk", key: "SUPER+J" }] }], []],
        ["one action's physical and symbolic keys", [{ id: "acme.a", binds: pair }], ["SUPER+J", "SUPER+code:44"]],
        ["two actions' keys", [{ id: "acme.a", binds: [{ shortcut: "talk", key: "SUPER+J" }, { shortcut: "mute", key: "SUPER+code:44" }] }], []],
        ["unbound and refused alternatives", [{ id: "acme.a", binds: [{ shortcut: "talk", key: "SUPER+J" }, { shortcut: "talk", key: null },
            { shortcut: "talk", key: "SUPER+code:44", error: "refused" }] }], []],
        ["two sections' pairs", [{ id: "acme.b", binds: pair }, { id: "acme.a", binds: [{ shortcut: "mute", key: "SUPER+SHIFT+U" },
            { shortcut: "mute", key: "SUPER+SHIFT+code:30" }, { shortcut: "mute", key: "SUPER+SHIFT+code:31" }] }],
            ["SUPER+J", "SUPER+SHIFT+U", "SUPER+SHIFT+code:30", "SUPER+SHIFT+code:31", "SUPER+code:44"]]
    ]) same(layer.mergeKeys(sections), want, "merge keys: " + name);
}

function verifyCorePhase(layer) {
    const logic = load(logicFile);
    const manifest = manifestOf(logic, { id: "acme.core", capabilities: ["shortcut", "hyprland"],
        settings: { speed: 0, touchpad: true }, schema: {
            speed: { type: "number", label: "Speed", min: -1, max: 1 },
            touchpad: { type: "boolean", label: "Touchpad" }
        }, hyprland: { binds: [
            { shortcut: "talk", key: ["SUPER+J", "SUPER+code:44"], hold: true },
            { shortcut: "tap", key: "code:44", tap: true }
        ], layerRules: [overlayRule], options: { speed: "input.sensitivity", touchpad: "device.touchpad.enabled" } } });
    const sections = [logic.hyprlandSection({ plugins: [{ id: manifest.id, speed: 0.35, touchpad: false }] }, manifest),
        padsFixture(logic, "acme.pads")];
    const out = layer.render(sections, theme, "core", 1, null, "", "", null);
    assert.equal(out.plan.phase, "core");
    same(out.plan.sections.map(row => row.section), sections, "core retains complete judged sections");
    same(out.plan.identities, null);
    same(out.binds, [], "core advertises no plugin shortcut");
    same(layer.shortcutKeys(sections, "acme.core", out.plan), { talk: null, tap: null });
    same(out.plan.conflicts, [], "withheld keys claim no ownership");
    assert.doesNotMatch(out.text, /hl\.dsp\.global\("acme\./, "no plugin bind in default, overlay or selection submaps");
    assert.doesNotMatch(out.text, /hl\.__vgs_tap =/, "core withholds tap tracker and gates");
    for (const needle of ["hl.__vgs_key_passthrough", "enterAnyWindow", "hl.__vgs_pads", "acme.pads:pad-1", "vgs:freeze", "vgs:window", "vgs:tui", "sensitivity = 0.35", "^vgs:overlay$"])
        assert.ok(out.text.includes(needle), "core keeps " + needle);
    for (const line of [...PASSTHROUGH_SECTION, ...LOCK_SECTION, ...SWEEP_SECTION])
        assert.ok(out.text.split("\n").includes(line), "core retains fixed capture, lock and pad cleanup: " + line);
    assert.ok(out.text.includes("Hyprland's touchpads are not read yet"), "unread devices defer only their option");
    const read = layer.render(sections, theme, "core", 1, ["fixture-touchpad"], "", "", null);
    assert.ok(read.text.includes('hl.device({ name = "fixture-touchpad", enabled = false })'), "known device option joins core without keys");
    same(read.binds, []);
    assert.equal(layer.render(sections, theme, "offline", 1).plan.phase, "admitted", "omitted plan retains offline compilation");
    assert.throws(() => layer.resolveBinds(sections, null, "unknown"), /unknown bind phase/);
}

function verifyAutomaticHdr(logic, layer) {
    const raw = JSON.parse(fs.readFileSync(path.join(__dirname, "..", "shell", "plugins", "vgs.displays", "manifest.json"), "utf8"));
    const judged = logic.validateManifest(raw, "/displays");
    assert.equal(judged.ok, true, judged.error);
    const manifest = judged.manifest;
    assert.equal(manifest.settings.automaticHdr, false, "Automatic HDR defaults off");
    assert.equal(manifest.hyprland.options.automaticHdr, "render.cm_auto_hdr");
    const candidate = [{ hdrCandidate: true }];
    for (const [label, row, outputs, want] of [
        ["startup without a plugin row", undefined, candidate, 0],
        ["startup with other saved display settings", { brightnessStep: 10 }, candidate, 0],
        ["off", { automaticHdr: false }, candidate, 0],
        ["on", { automaticHdr: true }, candidate, 1],
        ["SDR output", { automaticHdr: true }, [{ hdrCandidate: false }], 0],
        ["no connected output", { automaticHdr: true }, [], 0],
        ["unread outputs", { automaticHdr: true }, null, 0],
        ["mixed outputs", { automaticHdr: true }, [{ hdrCandidate: false }, ...candidate], 1]
    ]) {
        const config = { plugins: row === undefined ? [] : [Object.assign({ id: manifest.id }, row)] };
        const section = logic.hyprlandSection(config, manifest, outputs);
        const out = layer.render([section], theme, "hdr");
        same(out.options, [{ id: manifest.id, setting: "automaticHdr", path: "render.cm_auto_hdr", value: want }], "Automatic HDR: " + label);
        assert.ok(out.text.includes("        hl.config({ render = { cm_auto_hdr = " + want + " } })"), "Automatic HDR emits the native integer: " + label);
        assert.ok(!out.text.includes("supports_hdr") && !out.text.includes("supports_wide_color"), "Automatic HDR preserves native admission");
        assert.equal(logic.settingsFor(config, manifest).automaticHdr, !!row && row.automaticHdr === true, "Automatic HDR preserves the saved choice");
    }
    same(layer.render([], theme, "disabled").options, [], "a disabled plugin supplies no HDR option");
    const bad = JSON.parse(JSON.stringify(raw));
    bad.schema.automaticHdr = { type: "number", label: "HDR", min: 0, max: 1, step: 1 };
    bad.settings.automaticHdr = 0;
    assert.equal(logic.validateManifest(bad, "/displays").ok, false, "HDR maps a boolean setting, not an independent native mode picker");
}

function verifyWindowShadows(layer) {
    const logic = load(logicFile);
    const raw = JSON.parse(fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.windows/manifest.json"), "utf8"));
    const judged = logic.validateManifest(raw, "/windows");
    assert.ok(judged.ok, judged.error);
    const bad = JSON.parse(JSON.stringify(raw));
    bad.hyprland.shadows.floating = bad.hyprland.shadows.range;
    assert.equal(logic.validateManifest(bad, "/windows").ok, false, "floating shadows need a boolean setting");

    const themed = { ...theme, groups: { ...theme.groups, glass: true } };
    const render = (settings, look = themed) => layer.render(
        [logic.hyprlandSection({ plugins: [{ id: raw.id, ...settings }] }, judged.manifest)], look, "vgs", 1);
    const shadowBlocks = out => out.text.match(/^\s+shadow = \{[^}]*\},$/gm) || [];
    const rules = out => lines(out).filter(line => line.includes("no_shadow ="));
    assert.equal(shadowBlocks(render({})).length, 2, "theme default keeps border and glass shadows");
    assert.deepEqual(rules(render({})), [], "theme default adds no window rules");

    const settings = { shadowMode: "custom", shadowRange: 24, shadowPower: 4, shadowSharp: true,
        shadowOffsetX: -3, shadowOffsetY: 7, shadowScale: 0.75 };
    const tiled = `hl.window_rule({ name = "${raw.id}:shadow-tiled", match = { float = false }, no_shadow = `;
    const floating = `hl.window_rule({ name = "${raw.id}:shadow-floating", match = { float = true }, no_shadow = `;
    for (const [label, patch, expectedRules, active, inactive] of [
        ["floating off", { shadowFloating: false }, [tiled + "false })", floating + "true })"], "00000073", "00000073"],
        ["tiled off", { shadowTiled: false, shadowColor: "#352945" }, [tiled + "true })", floating + "false })"], "352945ff", "352945ff"],
        ["separate colour and opacity", { shadowColor: "#35294570", shadowInactiveColor: "#12001a42" },
            [tiled + "false })", floating + "false })"], "35294570", "12001a42"],
        ["global shadows off", { shadowEnabled: false }, [], "00000073", "00000073"]
    ]) {
        const out = render({ ...settings, ...patch });
        const blocks = shadowBlocks(out);
        assert.equal(blocks.length, 1, `${label}: custom shadows replace the border and glass shadows`);
        const fields = blocks[0].trim().split(/\n/).slice(1, -1).map(line => line.trim());
        assert.deepEqual(fields, [`enabled = ${patch.shadowEnabled !== false},`, "range = 24,", "render_power = 4,",
            "sharp = true,", 'offset = "-3 7",', "scale = 0.75,", `color = "rgba(${active})",`, `color_inactive = "rgba(${inactive})",`], label);
        assert.deepEqual(rules(out), expectedRules, label);
    }

    assert.match(shadowBlocks(render(settings, theme))[0], /color = "rgba\(00008899\)"/, "without glass, custom shadows still follow the theme");
    const restored = render({ ...settings, shadowMode: "hyprland" });
    assert.deepEqual([shadowBlocks(restored), rules(restored)], [[], []], "leaving shadows to Hyprland removes both writes");
    assert.match(restored.text, /active_opacity = 0\.9/, "leaving shadows to Hyprland does not turn off VGlass");
    const invalid = render({ ...settings, shadowColor: '"; hl.config({})' });
    same(invalid.optionRefusals.map(({ path, error }) => ({ path, error })),
        [{ path: "decoration.shadow", error: "want=hex-colour" }], "invalid colours never reach Lua");
    assert.deepEqual(rules(invalid), [], "invalid saved shadow settings do not install rules");
}

function verify(logic, configLogic, layer, shellText) {
    verifyAutomaticHdr(logic, layer);
    verifyCorePhase(layer);
    for (const [text, want] of KEYS) {
        const got = configLogic.hyprlandKey(text);
        if (want.key !== undefined) same(got, { ok: true, key: want.key }, "hyprlandKey " + JSON.stringify(text));
        else assert.ok(!got.ok && got.error.startsWith(want.error), "hyprlandKey " + JSON.stringify(text) + " refused with " + JSON.stringify(want.error) + ", got " + JSON.stringify(got));
    }
    for (const [name, patch, want] of MANIFESTS) {
        const r = logic.validateManifest(Object.assign(JSON.parse(JSON.stringify(service)), patch), "/p");
        if (want === null) assert.ok(r.ok, "manifest " + name + " accepted, got " + r.error);
        else assert.ok(!r.ok && r.error.startsWith(want), "manifest " + name + " refused with " + JSON.stringify(want) + ", got " + JSON.stringify(r.ok ? "accepted" : r.error));
    }
    const declared = manifestOf(logic, { settings: { size: 0 }, hyprland: { binds: [{ shortcut: "toggle", key: "super + space" }, { shortcut: "inbox", key: "SUPER+N" }], layerRules: [overlayRule] } });
    const keycode = manifestOf(logic, { hyprland: { binds: [{ shortcut: "talk", key: "super+CODE:00108" }] } });
    same(keycode.hyprland.binds, [{ shortcut: "talk", key: "SUPER+code:108" }], "manifest keycode normalized");
    const other = Object.assign({}, keycode, { id: "acme.other" });
    for (const [label, config, want] of [
        ["default", {}, { talk: "SUPER+code:108" }],
        ["rebound", { plugins: [{ id: "acme.keys", keys: { talk: "shift+super+CODE:00108", ghost: "SUPER+F1" } }] }, { talk: "SUPER+SHIFT+code:108" }],
        ["unbound", { plugins: [{ id: "acme.keys", keys: { talk: null } }] }, { talk: null }]
    ]) {
        const sections = [logic.hyprlandSection(config, keycode)];
        same(layer.shortcutKeys(sections, keycode.id), want, "shortcut keys " + label);
        const read = layer.shortcutKeys(sections, keycode.id);
        read.talk = "planted";
        read.ghost = "planted";
        same(layer.shortcutKeys(sections, keycode.id), want, "shortcut keys mutation " + label);
        assert.strictEqual(layer.shortcutKeys(sections, keycode.id).missing, undefined, "undeclared shortcut absent");
        assert.strictEqual(layer.shortcutKeys(sections, keycode.id).constructor, undefined, "inherited names are no shortcuts");
        same(layer.shortcutKeys(sections, other.id), {}, "other plugin cannot read keys");
    }
    const colliding = [logic.hyprlandSection({}, other), logic.hyprlandSection({}, keycode)];
    same(layer.shortcutKeys(colliding, other.id), { talk: null }, "conflicting key is not an effective bind");
    same(layer.shortcutKeys(colliding, keycode.id), { talk: "SUPER+code:108" }, "first id owns the keycode");
    same(layer.shortcutKeys([], keycode.id), {}, "no enabled section has no keys");
    const unbound = colliding.map(section => Object.assign({}, section, { binds: [{ shortcut: "talk", key: null }] }));
    same(layer.resolveBinds(unbound).conflicts, [], "unbound shortcuts claim no key");
    same(layer.shortcutKeys([logic.hyprlandSection({}, manifestOf(logic, {}))], keycode.id), {}, "manifest without binds has no keys");
    const keycodeText = layer.render(colliding, theme, "probe").text;
    assert.ok(keycodeText.includes('hl.bind("SUPER + code:108", hl.dsp.global("acme.keys:talk"), { description = "acme.keys:talk" })'), "renderer preserves lower-case code prefix");
    assert.ok(keycodeText.includes("-- skipped SUPER+code:108: already bound by acme.keys"), "renderer shares the keycode conflict judge");
    const holdManifest = manifestOf(logic, { hyprland: { binds: [{ shortcut: "talk", key: "super+CODE:00108", hold: true }] } });
    same(holdManifest.hyprland.binds, [{ shortcut: "talk", key: "SUPER+code:108", hold: true }], "manifest retains hold");
    const tapManifest = manifestOf(logic, { hyprland: { binds: [{ shortcut: "tap", key: "CODE:00108", tap: true }] } });
    same(tapManifest.hyprland.binds, [{ shortcut: "tap", key: "code:108", tap: true }], "manifest retains tap");
    const nullManifest = manifestOf(logic, { hyprland: { binds: [{ shortcut: "tap", key: null, tap: true }] } });
    same(nullManifest.hyprland.binds, [{ shortcut: "tap", key: null, tap: true }], "manifest retains a null default key");
    const tapDefaults = manifestOf(logic, { hyprland: { binds: [{ shortcut: "tap", key: ["CODE:00108", "code:105"], tap: true }] } });
    same(tapDefaults.hyprland.binds, [{ shortcut: "tap", key: ["code:108", "code:105"], tap: true }], "manifest normalises a default key list");
    same(manifestOf(logic, { hyprland: { binds: [{ shortcut: "tap", key: ["CODE:00108"], tap: true }] } }).hyprland.binds, [{ shortcut: "tap", key: "code:108", tap: true }], "a one-key default list is one key");
    for (const [label, keys, want] of [
        ["default list", {}, [{ shortcut: "tap", key: "code:108", tap: true }, { shortcut: "tap", key: "code:105", tap: true }]],
        ["row key over the default list", { tap: "code:97" }, [{ shortcut: "tap", key: "code:97", tap: true }]],
        ["row null over the default list", { tap: null }, [{ shortcut: "tap", key: null, tap: true }]]
    ]) same(logic.hyprlandSection({ plugins: [{ id: "acme.keys", keys }] }, tapDefaults).binds, want, "hyprlandSection " + label);
    same(layer.shortcutKeys([logic.hyprlandSection({}, tapDefaults)], "acme.keys"), { tap: "code:108" }, "shortcut keys read the first default key");
    assert.equal(layer.releaseShortcutName("talk"), "talk.release", "companion cannot be a public registration name");
    const tapList = logic.hyprlandSection({ plugins: [{ id: "acme.keys", keys: { tap: ["code:108", "code:105"] } }] }, tapManifest);
    same(tapList.binds, [{ shortcut: "tap", key: "code:108", tap: true }, { shortcut: "tap", key: "code:105", tap: true }], "tap list expands to one bind per key");
    same(layer.shortcutKeys([tapList], "acme.keys"), { tap: "code:108" }, "shortcut keys read the first tap key");
    const tapListLines = lines(layer.render([tapList], theme, "tap-list"));
    assert.equal(tapListLines.filter(line => line === 'hl.bind("code:108", function() hl.__vgs_tap.gate = "acme.keys:tap" end, { description = "acme.keys:tap", non_consuming = true, transparent = true, ignore_mods = true })').length, 1, "tap list writes the first gate");
    assert.equal(tapListLines.filter(line => line === 'hl.bind("code:105", function() hl.__vgs_tap.gate = "acme.keys:tap" end, { description = "acme.keys:tap", non_consuming = true, transparent = true, ignore_mods = true })').length, 1, "tap list writes the second gate");
    assert.equal(tapListLines.filter(line => line === "    hl.__vgs_tap = { held = {}, armed = nil, gate = nil }").length, 1, "tap list writes one tracker");
    for (const [label, keys, key] of [
        ["default", {}, "SUPER+code:108"],
        ["rebound", { talk: "SUPER+SHIFT+code:108" }, "SUPER+SHIFT+code:108"],
        ["unbound", { talk: null }, null]
    ]) {
        const section = logic.hyprlandSection({ plugins: [{ id: "acme.keys", keys }] }, holdManifest);
        same(section.binds, [{ shortcut: "talk", key, hold: true }], "effective hold " + label);
        const text = layer.render([section], theme, "hold").text;
        const releaseLine = 'hl.bind("' + (key || "").split("+").join(" + ") + '", hl.dsp.global("acme.keys:talk.release"), { description = "acme.keys:talk.release", release = true, non_consuming = true, transparent = true, ignore_mods = true })';
        if (key === null) assert.ok(!text.includes("talk.release"), "unbound hold writes neither companion");
        else {
            assert.ok(text.split("\n").includes(releaseLine), "default map release flags " + label);
            assert.ok(text.split("\n").includes("    " + releaseLine), "overlay map release flags " + label);
        }
    }
    const holdList = logic.hyprlandSection({ plugins: [{ id: "acme.keys", keys: { talk: ["SUPER+code:108", "CTRL+code:105"] } }] }, holdManifest);
    same(holdList.binds, [{ shortcut: "talk", key: "SUPER+code:108", hold: true }, { shortcut: "talk", key: "CTRL+code:105", hold: true }], "hold list expands to one bind per key");
    same(layer.shortcutKeys([holdList], "acme.keys"), { talk: "SUPER+code:108" }, "shortcut keys read the first hold key");
    const holdListLines = lines(layer.render([holdList], theme, "hold-list"));
    const holdPress108 = 'hl.bind("SUPER + code:108", hl.dsp.global("acme.keys:talk"), { description = "acme.keys:talk" })';
    const holdPress105 = 'hl.bind("CTRL + code:105", hl.dsp.global("acme.keys:talk"), { description = "acme.keys:talk" })';
    const holdRelease108 = 'hl.bind("SUPER + code:108", hl.dsp.global("acme.keys:talk.release"), { description = "acme.keys:talk.release", release = true, non_consuming = true, transparent = true, ignore_mods = true })';
    const holdRelease105 = 'hl.bind("CTRL + code:105", hl.dsp.global("acme.keys:talk.release"), { description = "acme.keys:talk.release", release = true, non_consuming = true, transparent = true, ignore_mods = true })';
    assert.equal(holdListLines.filter(line => line === holdPress108).length, 1, "hold list writes the first press");
    assert.equal(holdListLines.filter(line => line === holdPress105).length, 1, "hold list writes the second press");
    assert.equal(holdListLines.filter(line => line === holdRelease108).length, 1, "hold list writes the first release");
    assert.equal(holdListLines.filter(line => line === holdRelease105).length, 1, "hold list writes the second release");
    const losingHold = Object.assign({}, logic.hyprlandSection({}, holdManifest), { id: "acme.other" });
    assert.ok(!layer.render([logic.hyprlandSection({}, holdManifest), losingHold], theme, "hold").text.includes("acme.other:talk.release"), "conflict skips both hold binds");
    assert.ok(!keycodeText.includes("talk.release"), "ordinary bind has no release companion");
    const tapSection = logic.hyprlandSection({}, tapManifest);
    const tapText = layer.render([tapSection], theme, "tap").text.split("\n");
    const tapBind = 'hl.bind("code:108", function() hl.__vgs_tap.gate = "acme.keys:tap" end, { description = "acme.keys:tap", non_consuming = true, transparent = true, ignore_mods = true })';
    assert.ok(tapText.indexOf(TAP_SECTION[0]) > tapText.indexOf(APP_SECTION[0]), "the tap tracker follows application windows");
    same(tapText.slice(tapText.indexOf(TAP_SECTION[0]), tapText.indexOf(TAP_SECTION[0]) + TAP_SECTION.length), TAP_SECTION, "the tap tracker is written byte for byte");
    assert.ok(tapText.indexOf(TAP_SECTION[0]) < tapText.indexOf("    " + tapBind), "the tap tracker precedes overlay tap binds");
    assert.ok(tapText.indexOf(TAP_SECTION[0]) < tapText.indexOf(tapBind), "the tap tracker precedes default tap binds");
    assert.equal(tapText.filter(line => line === TAP_SECTION[0]).length, 1, "the tap tracker is written once");
    assert.ok(tapText.includes(tapBind), "default map tap bind records the gate");
    assert.ok(tapText.includes("    " + tapBind), "overlay map tap bind records the gate");
    assert.ok(!tapText.some(line => line.includes('hl.dsp.global("acme.keys:tap")')), "tap binds do not dispatch on press");
    assert.ok(!layer.render([logic.hyprlandSection({}, nullManifest)], theme, "tap").text.split("\n").includes(TAP_SECTION[0]), "an unbound tap writes no tracker");
    const tapOverride = logic.hyprlandSection({ plugins: [{ id: "acme.keys", keys: { tap: "SUPER+code:108" } }] }, tapManifest);
    const tapOverrideText = layer.render([tapOverride], theme, "tap").text.split("\n");
    assert.ok(tapOverrideText.includes("-- skipped SUPER+code:108: tap key must be a lone key with no modifiers"), "a tap override with modifiers is a visible comment");
    assert.ok(!tapOverrideText.some(line => line.includes('function() hl.__vgs_tap.gate = "acme.keys:tap"')), "a tap override with modifiers writes no bind");
    same(layer.shortcutKeys([tapOverride], "acme.keys"), { tap: null }, "a refused tap override is not an effective key");
    same(declared.hyprland, { binds: [{ shortcut: "toggle", key: "SUPER+SPACE" }, { shortcut: "inbox", key: "SUPER+N" }], layerRules: [overlayRule], appearance: {}, options: {} }, "a normalised manifest holds normalised keys");
    same(manifestOf(logic, { hyprland: { layerRules: [overlayRule] } }).hyprland.binds, [], "a normalised manifest without binds holds none");
    assert.strictEqual(manifestOf(logic, {}).hyprland, undefined, "a manifest declaring no hyprland key carries none");

    for (const [name, keys, want] of CONFIG_KEYS) {
        const got = configLogic.configError({ plugins: [{ id: "acme.keys", keys: keys }] });
        assert.ok(want === "" ? got === "" : got.startsWith(want), "configError " + name + ": want " + JSON.stringify(want) + ", got " + JSON.stringify(got));
    }
    const config = { plugins: [{ id: "acme.keys", keys: { toggle: "ctrl+super+t", inbox: null, later: "SUPER+L", early: null }, size: 3 }] };
    same(logic.settingsFor(config, declared), { size: 3 }, "a plugins row's keys are no setting");
    same(logic.hyprlandSection(config, declared), {
        id: "acme.keys", version: "1.0.0",
        chosenKeys: ["toggle", "inbox", "later", "early"],
        binds: [{ shortcut: "toggle", key: "SUPER+CTRL+T" }, { shortcut: "inbox", key: null }],
        layerRules: [overlayRule],
        appearance: {},
        options: [],
        monitors: null,
        permissions: null,
        pads: null,
        padRefusals: [],
        unknownKeys: ["early", "later"]
    }, "hyprlandSection takes the row's keys over the manifest's and names the unknown ones");
    same(logic.hyprlandSection({}, declared).binds, declared.hyprland.binds, "hyprlandSection keeps the manifest's keys without a row");
    same(logic.hyprlandSection(config, manifestOf(logic, {})), { id: "acme.keys", version: "1.0.0", chosenKeys: ["toggle", "inbox", "later", "early"], binds: [], layerRules: [], appearance: {}, options: [], monitors: null, permissions: null, pads: null, padRefusals: [], unknownKeys: ["early", "inbox", "later", "toggle"] }, "a manifest asking nothing leaves every row name unknown");
    const gapsManifest = manifestOf(logic, { capabilities: ["theme"], settings: { noGaps: false }, schema: { noGaps: { type: "boolean", label: "No gaps" } }, hyprland: { appearance: { noGaps: "noGaps" } } });
    same(logic.hyprlandSection({ plugins: [{ id: "acme.keys", noGaps: true }] }, gapsManifest).appearance, { noGaps: { setting: "noGaps", enabled: true } }, "hyprlandSection resolves the gaps switch from the plugins row");
    same(logic.hyprlandSection({}, gapsManifest).appearance, { noGaps: { setting: "noGaps", enabled: false } }, "the gaps switch defaults to the manifest's off");

    const section = (id, binds, layerRules, version, appearance) => ({ id: id, version: version || "1.0.0", binds: binds, layerRules: layerRules, appearance: appearance || {}, options: [], monitors: null, unknownKeys: [] });
    // The values a layer applies once the configuration has loaded: the
    // lines inside its callback, without their indent. The section starts
    // after the header and its end is the first line that closes a block
    // at no indent.
    const applied = out => {
        const all = lines(out);
        const end = all.indexOf("end", APPLIED_AT);
        const frame = appliedSection([], []);
        same(all.slice(APPLIED_AT, APPLIED_AT + APPLIED_OPEN).filter((line, i) => i !== 4), frame.slice(0, APPLIED_OPEN).filter((line, i) => i !== 4), "the applied section opens after the header");
        same(all.slice(end + 1 - APPLIED_CLOSE, end + 2), [...frame.slice(frame.length - APPLIED_CLOSE), ""], "the applied section closes before the next section");
        return all.slice(APPLIED_AT + APPLIED_OPEN, end + 1 - APPLIED_CLOSE).map(line => {
            assert.ok(line.startsWith("        "), "an applied line sits inside the callback: " + line);
            return line.slice(8);
        });
    };
    const placed = out => lines(out).slice(lines(out).indexOf("end", APPLIED_AT) + 1);
    same(layer.USER_VALUES, { table: "__vgs_options", verb: "report", key: "vgs-user-values" }, "the applied section names its Lua table, its report and the key of its answer");
    const bare = layer.render([], theme, "vgs", 2);
    const bareLines = lines(bare);
    assert.ok(bareLines.includes('hl.on("hyprland.start", function () hl.exec_cmd("vgshell start") end)'), "the layer starts VGS by its command name when Hyprland starts");
    const groupsOf = (borders, radius, motion, glass = false, glow = false) => Object.assign({}, theme, { groups: { borders: borders, radius: radius, motion: motion, glass: glass, glow: glow } });
    const quietOut = layer.render([], groupsOf(false, false, false), "vgs", 1);
    const quiet = lines(quietOut);
    same(quiet.slice(APPLIED_AT, quiet.indexOf(TUI_SECTION[0])), [
        ...appliedSection([], []),
        "",
        UNWRITTEN.borders,
        "",
        UNWRITTEN.radius,
        "",
        UNWRITTEN.motion,
        "",
        UNWRITTEN.glass,
        "",
        UNWRITTEN.glow,
        "",
        NO_GAPS_OFF,
        ""
    ], "with every group left to the user the applied section sets nothing, byte for byte, and each group is a comment after it naming its member");
    same(quietOut.appearance, [], "a group the layer leaves to the user reports no option written");
    same(bare.appearance, [{ id: "", setting: "borderWidth", path: "general.border_size", value: 4 }, { id: "", setting: "windowRadius", path: "decoration.rounding", value: 8 }], "each written group reports its option, its member and the value written");
    same(bareLines[APPLIED_AT + 4], "    for _, path in ipairs({ \"general.border_size\", \"decoration.rounding\" }) do options.start[path] = hl.get_config(path) end", "the recorder reads each written group's option");
    same(lines(layer.render([], groupsOf(true, false, true), "vgs", 1))[APPLIED_AT + 4], "    for _, path in ipairs({ \"general.border_size\", \"animations.enabled\" }) do options.start[path] = hl.get_config(path) end", "the recorder reads only the groups written");
    same(layer.render([], groupsOf(true, false, true), "vgs", 1).appearance.map(row => row.value), [4, true], "a written motion group reports animations on");
    same(layer.render([], Object.assign(groupsOf(false, false, true), { motionScale: 0 }), "vgs", 1).appearance, [{ id: "", setting: "windowAnimations", path: "animations.enabled", value: false }], "a still theme's motion group reports animations off");
    // Window glass, written: Hyprland's blur, opacity and shadow from
    // Theme.glass.window, after the other groups, its colour converted
    // from `#aarrggbb`; its option is the active opacity, reported as
    // written.
    const glassy = layer.render([], groupsOf(true, false, false, true), "vgs", 1);
    const GLASS_SECTION = [
        "-- Theme appearance: window glass.",
        "hl.config({",
        "    decoration = {",
        "        active_opacity = 0.9,",
        "        inactive_opacity = 0.8,",
        "        blur = {",
        "            enabled = true,",
        "            size = 6,",
        "            passes = 3,",
        "        },",
        "        shadow = {",
        "            enabled = true,",
        "            range = 20,",
        "            render_power = 2,",
        "            color = \"rgba(00000073)\",",
        "        },",
        "    },",
        "})"
    ];
    const glassApplied = applied(glassy);
    same(glassApplied.slice(glassApplied.indexOf(GLASS_SECTION[0]), glassApplied.indexOf(GLASS_SECTION[0]) + GLASS_SECTION.length), GLASS_SECTION, "window glass writes Hyprland's blur, opacity and shadow, byte for byte");
    assert.ok(glassApplied.indexOf("-- Theme vgs: window, group and group bar borders.") < glassApplied.indexOf(GLASS_SECTION[0]), "window glass follows the borders, so its shadow colour holds");
    same(glassy.appearance, [{ id: "", setting: "borderWidth", path: "general.border_size", value: 4 }, { id: "", setting: "glassSurfaces", path: "decoration.active_opacity", value: 0.9 }], "a written glass group reports the active opacity it wrote");
    same(lines(glassy)[APPLIED_AT + 4], "    for _, path in ipairs({ \"general.border_size\", \"decoration.active_opacity\" }) do options.start[path] = hl.get_config(path) end", "the recorder reads the active opacity while window glass is written");
    assert.ok(!lines(glassy).includes(UNWRITTEN.glass), "written window glass leaves no comment");
    const windows = [
        ["acme.work", "Work", "tiled"],
        ["acme.tool", 'A.*|"B\\C\n', "tiled"],
        ["acme.panel", "Panel", "floating"]
    ].map(([id, name, windowMode]) => logic.hyprlandSection({}, manifestOf(logic, {
        id, name, windowMode, kinds: ["window"], entryPoints: { window: "Window.qml" }, capabilities: []
    })));
    const rules = lines(layer.render(windows, groupsOf(true, false, false, true), "vgs", 1))
        .filter(line => line.startsWith('hl.window_rule({ name = "vgs:window'));
    same(rules, [
        String.raw`hl.window_rule({ name = "vgs:window", match = { class = "^org\\.vgs\\.shell$", initial_title = "negative:^(Work|A\\.\\*\\|\"B\\\\C\\x0a)$" }, float = true, move = { "rint((monitor_w-window_w)/2)", "rint(monitor_h*0.2)" } })`,
        APP_GLASS_SECTION[1]
    ], "only tiled titles are excluded from floating, with literal titles and class-wide glass");
    const glassyLines = lines(glassy);
    same(glassyLines.slice(glassyLines.indexOf(APP_SECTION[0]), glassyLines.indexOf(APP_SECTION[0]) + APP_SECTION.length + APP_GLASS_SECTION.length + 1), [...APP_SECTION, ...APP_GLASS_SECTION, ""], "written window glass holds the shell's windows at full opacity, after their window rule, at the top level, byte for byte");
    assert.ok(!bareLines.some(line => /vgs:window-glass|override/.test(line)), "unwritten window glass writes no opacity rule for the shell's windows");
    assert.ok(!bareLines.some(line => /active_opacity|blur = \{|render_power/.test(line)), "unwritten window glass sets nothing of Hyprland's decoration");
    same(layer.readType("decoration.active_opacity"), "float", "getoption reads the active opacity as a float");
    // Window glow, written: Hyprland's decoration.glow from the theme's
    // hyprland.glow tokens, after window glass, a gradient from `color` to
    // `colorEnd` at `angle`; its option is the switch, reported on.
    const glowing = layer.render([], groupsOf(true, false, false, true, true), "vgs", 1);
    const GLOW_SECTION = [
        "-- Theme appearance: window glow.",
        "hl.config({",
        "    decoration = {",
        "        glow = {",
        "            enabled = true,",
        "            range = 35,",
        "            render_power = 2,",
        "            color = { colors = { \"rgba(1a1020ff)\", \"rgba(202428ff)\" }, angle = 45 },",
        "            color_inactive = \"rgba(10101000)\",",
        "        },",
        "    },",
        "})"
    ];
    const glowApplied = applied(glowing);
    same(glowApplied.slice(glowApplied.indexOf(GLOW_SECTION[0]), glowApplied.indexOf(GLOW_SECTION[0]) + GLOW_SECTION.length), GLOW_SECTION, "window glow writes Hyprland's glow from the theme's tokens, byte for byte");
    assert.ok(glowApplied.indexOf(GLASS_SECTION[0]) !== -1 && glowApplied.indexOf(GLASS_SECTION[0]) < glowApplied.indexOf(GLOW_SECTION[0]), "window glow follows window glass");
    same(glowing.appearance, [{ id: "", setting: "borderWidth", path: "general.border_size", value: 4 }, { id: "", setting: "glassSurfaces", path: "decoration.active_opacity", value: 0.9 }, { id: "", setting: "windowGlow", path: "decoration.glow.enabled", value: true }], "a written glow group reports its switch on");
    same(lines(glowing)[APPLIED_AT + 4], "    for _, path in ipairs({ \"general.border_size\", \"decoration.active_opacity\", \"decoration.glow.enabled\" }) do options.start[path] = hl.get_config(path) end", "the recorder reads the glow switch while window glow is written");
    assert.ok(!lines(glowing).includes(UNWRITTEN.glow), "written window glow leaves no comment");
    same([lines(glassy).includes(UNWRITTEN.glow), lines(glassy).some(line => /glow = \{|decoration\.glow/.test(line))], [true, false], "unwritten window glow is a comment and sets nothing, so the user's own glow stays");
    same(layer.readType("decoration.glow.enabled"), "bool", "getoption reads the glow switch as a bool");
    ["borders", "radius", "motion", "glass", "glow"].forEach(group => {
        const broken = Object.assign({}, theme, { groups: Object.assign({}, theme.groups, { [group]: undefined }) });
        assert.throws(() => layer.render([], broken, "vgs", 1), new RegExp("theme\\.groups\\." + group + " must be a boolean"), "a group the theme does not state is refused: " + group);
    });
    same(applied(bare).filter(line => line.startsWith("-- ")), ["-- Theme vgs: window, group and group bar borders.", "-- Theme appearance: corner radius.", "-- Group tabs use the window radius times the highest monitor scale (2), bounded to 20."], "the groups that are on are applied in order");
    same(placed(bare).filter(line => /hl\.config\(\{$|border_size|rounding|hl\.animation|hl\.curve|animations = /.test(line)), [], "a group that is on writes none of its values where a user's line would replace them");
    assert.ok(applied(bare).indexOf("-- Theme vgs: window, group and group bar borders.") < applied(bare).indexOf("-- Theme appearance: corner radius."), "borders are before radius");
    assert.ok(lines(bare).indexOf("end", APPLIED_AT) < lines(bare).indexOf(UNWRITTEN.motion), "the applied groups are before the motion comment");
    assert.ok(bareLines.indexOf(UNWRITTEN.motion) < bareLines.indexOf(NO_GAPS_OFF), "motion is before the gaps switch");
    assert.ok(bareLines.indexOf(NO_GAPS_OFF) !== -1 && bareLines.indexOf(NO_GAPS_OFF) < bareLines.indexOf(TUI_SECTION[0]), "theme appearance, gaps last, is before floating TUIs");
    assert.ok(!bareLines.some(line => line.indexOf("hl.workspace_rule(") !== -1), "with no owner the layer writes no gap rule");
    // No window gaps: on, the two lines after motion and before the
    // floating TUIs; off, one comment and no rule, whatever the theme.
    const gapsSection = on => section("vgs.themes", [], [], "1.0.0", { noGaps: { setting: "noWindowGaps", enabled: on } });
    const gapsOn = lines(layer.render([gapsSection(true)], theme, "vgs", 1));
    const gapsAt = gapsOn.indexOf(NO_GAPS_SECTION[0]);
    same(gapsOn.slice(gapsAt, gapsAt + NO_GAPS_SECTION.length + 2), [...NO_GAPS_SECTION, "", TUI_SECTION[0]], "no window gaps writes its workspace rule just before the floating TUIs");
    assert.ok(gapsAt > gapsOn.indexOf(UNWRITTEN.motion), "no window gaps follows motion");
    const gapsOff = lines(layer.render([gapsSection(false)], theme, "vgs", 1));
    assert.ok(gapsOff.includes("-- Theme appearance: noGaps left to the user's config; noWindowGaps is off."), "the gaps switch off names its setting");
    assert.ok(!gapsOff.some(line => line.indexOf("hl.workspace_rule(") !== -1 || line.indexOf("gaps_") !== -1), "the gaps switch off writes no gaps");
    const otherTheme = JSON.parse(JSON.stringify(theme));
    otherTheme.hyprland.border.size = 1;
    const gapsOther = lines(layer.render([gapsSection(true)], otherTheme, "dusk", 1));
    same(gapsOther.slice(gapsOther.indexOf(NO_GAPS_SECTION[0]), gapsOther.indexOf(NO_GAPS_SECTION[0]) + NO_GAPS_SECTION.length), NO_GAPS_SECTION, "another theme leaves the gap rule as it was");
    assert.ok(bareLines.indexOf(TUI_SECTION[0]) < bareLines.indexOf(APP_SECTION[0]), "floating TUIs are before application windows");
    same(bareLines.slice(bareLines.indexOf(TUI_SECTION[0])), [...TUI_SECTION, "", ...APP_SECTION, "", ...FREEZE_SECTION, "", ...BAR_ORDER_SECTION, "", ...USER_BINDS_SECTION, "", ...captureSection([]), "", ...PASSTHROUGH_SECTION, "", ...LOCK_SECTION, "", ...SWEEP_SECTION, ""], "a layer with no plugin section ends with the floating TUIs window rules, the application window rule, the freeze and bar layer rules, the user binds' recorder, overlay capture, the key capture pass-through, the session lock's restore, then the pads' sweep");
    // Pads: the section of the first plugin by id whose pads are declared,
    // after its binds, its motion from the theme.
    same(layer.PADS, { table: "__vgs_pads", verb: "toggle", workspace: "special:vgs-pad-", curve: "vgsPad", answers: ["no-pad", "no-window", "no-screen"] }, "the pads name their Lua table, toggle, workspace prefix, curve and the keys of their refusals");
    const padsLines = lines(layer.render([padsFixture(logic, "acme.pads")], theme, "vgs", 1, null, ""));
    const padsAt = padsLines.indexOf(PADS_SECTION[0]);
    same(padsLines.slice(padsAt, padsAt + PADS_SECTION.length), PADS_SECTION, "the pads section is written byte for byte");
    assert.ok(padsAt > padsLines.indexOf("hl.bind(\"SUPER + ALT + P\", hl.dsp.global(\"acme.pads:pad-1\"), { description = \"acme.pads:pad-1\" })") && padsAt > coreEnd(padsLines), "the pads follow the plugin's binds and the core's sections");
    const padsOf = (out, line) => lines(out).filter(l => l.startsWith(line));
    const stillTheme = Object.assign({}, theme, { motionScale: 0 });
    same(padsOf(layer.render([padsFixture(logic, "acme.pads")], stillTheme, "vgs", 1, null, ""), "    local pads = { list"), ["    local pads = { list = {}, before = {}, prefix = \"special:vgs-pad-\", motion = nil }"], "a theme that moves nothing gives the pads no motion");
    same(padsOf(layer.render([padsFixture(logic, "acme.pads")], stillTheme, "vgs", 1, null, ""), "    hl.curve("), [], "a theme that moves nothing writes no pad curve");
    const noneTheme = Object.assign({}, theme, { hyprland: Object.assign({}, theme.hyprland, { motion: { preset: "none" } }) });
    same(padsOf(layer.render([padsFixture(logic, "acme.pads")], noneTheme, "vgs", 1, null, ""), "    local pads = { list"), ["    local pads = { list = {}, before = {}, prefix = \"special:vgs-pad-\", motion = nil }"], "the none preset gives the pads no motion");
    const smoothTheme = Object.assign({}, theme, { motionScale: 1, hyprland: Object.assign({}, theme.hyprland, { motion: { preset: "smooth" } }) });
    same(padsOf(layer.render([padsFixture(logic, "acme.pads")], smoothTheme, "vgs", 1, null, ""), "    hl.curve(").concat(padsOf(layer.render([padsFixture(logic, "acme.pads")], smoothTheme, "vgs", 1, null, ""), "    local pads = { list")),
        ["    hl.curve(\"vgsPad\", { type = \"bezier\", points = { { 0.23, 1 }, { 0.32, 1 } } })", "    local pads = { list = {}, before = {}, prefix = \"special:vgs-pad-\", motion = { speed = 3.5, bezier = \"vgsPad\" } }"], "the smooth preset's workspace leaf gives the pads its curve and speed");
    const emptyPads = lines(layer.render([padsFixture(logic, "acme.pads", [])], theme, "vgs", 1, null, ""));
    same([emptyPads.includes(PADS_SECTION[0]), emptyPads.filter(l => l.startsWith("    pads.list[")), emptyPads.includes("    function pads.toggle(name, screen)")], [true, [], true], "a plugin with no pads still defines the pads' functions");
    const twoOwners = lines(layer.render([padsFixture(logic, "acme.zpads"), padsFixture(logic, "acme.pads")], theme, "vgs", 1, null, ""));
    same([twoOwners.filter(l => l === "    hl.__vgs_pads = pads").length, twoOwners.includes("-- pads of acme.zpads skipped: acme.pads defines them"), twoOwners.includes(PADS_SECTION[0])], [1, true, true], "the first plugin by id defines the pads and a later one's are a comment");
    same(lines(layer.render([section("acme.keys", [toggle], [])], theme, "vgs", 1, null, "")).some(l => l.includes("hl.__vgs_pads = pads")), false, "a plugin without pads writes no pads");
    same(layer.render([padsFixture(logic, "acme.zpads"), padsFixture(logic, "acme.pads")], theme, "vgs", 1, null, "").padConflicts, [{ id: "acme.zpads", heldBy: "acme.pads" }], "a plugin whose pads another defines is reported");
    same(layer.render([padsFixture(logic, "acme.pads")], theme, "vgs", 1, null, "").padConflicts, [], "one plugin's pads report nothing");
    const sweptLines = lines(layer.render([padsFixture(logic, "acme.pads")], theme, "vgs", 1, null, ""));
    same(sweptLines.slice(sweptLines.length - SWEEP_SECTION.length - 1), [...SWEEP_SECTION, ""], "the pads' sweep ends a layer with pads, after them");
    same(layer.KEY_PASSTHROUGH, { submap: "vgs:passthrough", cancel: "Escape", description: "vgs:passthrough-cancel", timeoutMs: 10000, table: "__vgs_key_passthrough", verbs: { enter: "enter", enterAnyWindow: "enterAnyWindow", leave: "leave" } }, "the key capture pass-through names its submap, cancel key, bind description, timeout, Lua table and verbs");
    // Monitor rules: only the declared owner writes the one section.
    const monitorCalls = out => lines(out).filter(line => /hl\.monitor\s*\(/.test(line));
    same(monitorCalls(bare), [], "a layer with no plugin section writes no monitor rule");
    const monitorSection = Object.assign(section("vgs.displays", [], []), { monitors: { kind: "set", setting: "outputs", value: { "DP-2": { mode: { width: 3840, height: 2160, refresh: 60 }, position: { x: 0, y: 0 }, scale: 2, transform: 0 } } } });
    const monitorOut = layer.render([monitorSection], theme, "vgs", 1, null, "", "vgs.displays");
    for (const out of [bare, { text: padsLines.join("\n") }, monitorOut,
        layer.render([padsFixture(logic, "acme.pads"), monitorSection], groupsOf(true, true, true, true, true), "vgs", 2, null, "", "vgs.displays")])
        assertCurrentLua(out);
    same(monitorCalls(monitorOut), ['hl.monitor({ output = "DP-2", mode = "3840x2160@60", position = "0x0", scale = 2, transform = 0 })'], "the monitors section writes the judged rule");
    assert.ok(lines(monitorOut).indexOf("-- vgs.displays 1.0.0: monitor rules from its settings") > coreEnd(lines(monitorOut)), "the monitors section follows the core sections");
    const refusedMonitor = Object.assign(section("vgs.displays", [], []), { monitors: { kind: "set", setting: "outputs", value: { "DP-2\"": {} } } });
    same([monitorCalls(layer.render([refusedMonitor], theme, "vgs", 1, null, "", "vgs.displays")).length, layer.render([refusedMonitor], theme, "vgs", 1, null, "", "vgs.displays").monitorRefusals.length], [0, 1], "a refused monitor rule writes no hl.monitor");
    const otherMonitor = Object.assign(section("acme.monitors", [], []), { monitors: { kind: "set", setting: "outputs", value: { "DP-3": { scale: 1 } } } });
    const monitorConflict = layer.render([otherMonitor, monitorSection], theme, "vgs", 1, null, "", "vgs.displays");
    same([monitorCalls(monitorConflict), monitorConflict.monitorConflicts], [['hl.monitor({ output = "DP-2", mode = "3840x2160@60", position = "0x0", scale = 2, transform = 0 })'], [{ id: "acme.monitors", heldBy: "vgs.displays" }]], "the shared owner chooses the rendered monitors section");
    const offSection = Object.assign(section("vgs.displays", [], []), { monitors: { kind: "set", setting: "outputs", value: { "eDP-1": { scale: 1, disabled: true }, "DP-2": { scale: 2 } } } });
    const offLines = lines(layer.render([offSection], theme, "vgs", 1, null, "", "vgs.displays"));
    const offStart = offLines.indexOf("-- vgs.displays 1.0.0: monitor rules from its settings") + 3;
    const offEnd = offLines.indexOf("end", offStart);
    const turnsOff = offLines.map((line, index) => /disabled = true/.test(line) ? index : -1).filter(index => index !== -1);
    same([offLines.slice(offStart - 2, offStart + 1), offLines.slice(offStart, offEnd).includes('    local vgs_monitors_off = { "eDP-1" }'), turnsOff.length > 0 && turnsOff.every(index => index > offStart && index < offEnd)],
        [['hl.monitor({ output = "DP-2", scale = 2 })', 'hl.monitor({ output = "eDP-1", scale = 1 })', "do"], true, true],
        "an output a rule turns off is turned off only inside the guard block after the rules");
    same(layer.OVERLAY_CAPTURE, { submap: "vgs:capture", namespaces: ["vgs:overlay", "vgs:overlay-glass"], appid: "vgs", shortcuts: { left: "overlay-left", right: "overlay-right", up: "overlay-up", down: "overlay-down" } }, "the overlay capture names its submap, namespace and shortcuts");
    same(layer.overlayCaptureDirections(), ["left", "right", "up", "down"], "the overlay capture direction list");
    assert.equal(layer.overlayCaptureGlobal("left"), "vgs:overlay-left", "the overlay capture global is derived");
    assert.throws(() => layer.overlayCaptureGlobal("next"), /overlay direction/, "unknown overlay directions are refused");
    same(layer.APP_WINDOW, { appId: "org.vgs.shell", rule: "vgs:window", glassRule: "vgs:window-glass" }, "the application windows' app-id and rule names");
    same(pragmaAppId(shellText), layer.APP_WINDOW.appId, "shell.qml's AppId pragma is the application windows' app-id");
    assert.ok(lines(bare).some(line => line.includes("`" + layer.REGENERATE + "`")), "the header names the regenerate command");
    assert.strictEqual(layer.REGENERATE, "vgshell hypr render", "the regenerate command is the runner's verb");
    assert.ok(applied(bare).includes("-- Theme vgs: window, group and group bar borders."), "the border block names its theme");
    assert.ok(applied(bare).includes("            active_border = \"rgba(5a3659ff)\","), "a #aarrggbb accent is written rgba(rrggbbaa)");
    assert.ok(applied(bare).includes("            inactive_border = \"rgba(11223380)\","), "the border keeps its alpha last");
    assert.ok(applied(bare).includes("            text_color_locked_active = \"rgba(000000ff)\","), "the group bar's text colour is written");
    assertLockedTwins(applied(bare), "fixture");
    const lockedCaption = "            text_color_locked_active = \"rgba(000000ff)\",";
    assert.throws(() => assertLockedTwins(applied(bare).map(line => line === lockedCaption ? line.replace("000000ff", "010101ff") : line), "control"), { code: "ERR_ASSERTION" });
    assert.ok(applied(bare).includes("        border_size = 4,"), "the border block writes the theme's border size");
    assert.ok(applied(bare).includes("            color = \"rgba(00008899)\","), "the border block writes the theme's shadow colour");
    assert.ok(applied(bare).includes("        rounding = 8,"), "the radius block writes the theme's window radius");
    assert.ok(applied(bare).includes("        rounding_power = 3,"), "the radius block writes the theme's rounding power");
    assert.ok(applied(bare).includes("            rounding = 16,"), "the radius block scales group bar rounding");
    assert.throws(() => layer.render([], Object.assign({}, theme, { colours: Object.assign({}, colours, { accent: "#5a36" }) }), "vgs", 1), /colour accent must be #aarrggbb/, "a colour Theme never publishes is refused");
    // A margin Theme never publishes is refused by name, never written.
    [
        ["absent margins", undefined, /tuiMargins\.gutter must be a finite number of at least 0, got undefined/],
        ["absent bar", { gutter: 10 }, /tuiMargins\.bar must be a finite number of at least 0, got undefined/],
        ["negative bar", { bar: -1, gutter: 10 }, /tuiMargins\.bar must be a finite number of at least 0, got -1/],
        ["negative gutter", { bar: 30, gutter: -0.5 }, /tuiMargins\.gutter must be a finite number of at least 0, got -0\.5/],
        ["infinite gutter", { bar: 30, gutter: Infinity }, /tuiMargins\.gutter must be a finite number of at least 0, got null/],
        ["NaN bar", { bar: NaN, gutter: 10 }, /tuiMargins\.bar must be a finite number of at least 0, got null/],
        ["string bar", { bar: "28", gutter: 10 }, /tuiMargins\.bar must be a finite number of at least 0, got "28"/]
    ].forEach(([label, margins, error]) => {
        assert.throws(() => layer.render([], Object.assign({}, theme, { tuiMargins: margins }), "vgs", 1), error, label + " is refused");
    });
    assert.ok(lines(layer.render([], Object.assign({}, theme, { tuiMargins: { bar: 0, gutter: 0 } }), "vgs", 1)).includes("hl.window_rule({ name = \"vgs:tui-tall\", match = { class = \"^org\\\\.vgs\\\\.tui\\\\.tall$\" }, float = true, center = true, suppress_event = \"maximize\", size = { \"min(max(monitor_w*0.4,1270),max(monitor_w-0,min(1270,monitor_w-8)))\", \"min(max(monitor_h*0.75,572),max(monitor_h-0,min(572,monitor_h-8)))\" } })"), "zero margins clamp to the whole output");
    // A cell HyprlandLayer.qml could not measure is refused by name, never
    // written as a floor.
    [
        ["absent cell", undefined, /tuiCell\.width must be a finite number above 0, got undefined/],
        ["absent height", { width: 10 }, /tuiCell\.height must be a finite number above 0, got undefined/],
        ["zero width", { width: 0, height: 22 }, /tuiCell\.width must be a finite number above 0, got 0/],
        ["negative height", { width: 10, height: -22 }, /tuiCell\.height must be a finite number above 0, got -22/],
        ["infinite width", { width: Infinity, height: 22 }, /tuiCell\.width must be a finite number above 0, got null/],
        ["NaN height", { width: 10, height: NaN }, /tuiCell\.height must be a finite number above 0, got null/],
        ["string width", { width: "10", height: 22 }, /tuiCell\.width must be a finite number above 0, got "10"/]
    ].forEach(([label, cell, error]) => {
        assert.throws(() => layer.render([], Object.assign({}, theme, { tuiCell: cell }), "vgs", 1), error, label + " is refused");
    });
    // A top share Theme never publishes is refused by name, never written.
    [
        ["absent share", undefined, /windowTopShare must be a finite number from 0 to 1, got undefined/],
        ["negative share", -0.1, /windowTopShare must be a finite number from 0 to 1, got -0\.1/],
        ["share past the output", 1.5, /windowTopShare must be a finite number from 0 to 1, got 1\.5/],
        ["NaN share", NaN, /windowTopShare must be a finite number from 0 to 1, got null/],
        ["string share", "0.2", /windowTopShare must be a finite number from 0 to 1, got "0\.2"/]
    ].forEach(([label, share, error]) => {
        assert.throws(() => layer.render([], Object.assign({}, theme, { windowTopShare: share }), "vgs", 1), error, label + " is refused");
    });
    // The application window rule's place on outputs, worked by hand: a
    // 600 px window on 1920 by 1080 sits at x (1920 - 600) / 2 = 660 with
    // its top at 0.2 * 1080 = 216; a 601 px window on 1366 by 1067 at
    // (1366 - 601) / 2 = 382.5, rounded to 383, with its top at 213.4,
    // rounded to 213, so neither is a half pixel; at a 0.25 share, 1366
    // by 768 puts it at 192.
    const appRule = height => lines(layer.render([], Object.assign({}, theme, { windowTopShare: height }), "vgs", 1)).find(line => line.startsWith("hl.window_rule({ name = \"vgs:window\""));
    same(appWindowPlace(appRule(0.2), 1920, 1080, 600), [660, 216], "a window maps centred across with its top at 0.2 of a 1080 px output");
    same(appWindowPlace(appRule(0.2), 1366, 1067, 601), [383, 213], "an odd room and a fractional top round to whole pixels");
    same(appWindowPlace(appRule(0.25), 1366, 768, 600), [383, 192], "the top follows the theme's share");
    // The default class's 80 columns and 2 of padding at 8.2 px are 672.4
    // px, and its 36 rows and 1 of padding at 19.5 px are 721.5 px.
    assert.ok(lines(layer.render([], Object.assign({}, theme, { tuiCell: { width: 8.2, height: 19.5 } }), "vgs", 1)).includes("hl.window_rule({ name = \"vgs:tui\", match = { class = \"^org\\\\.vgs\\\\.tui$\" }, float = true, center = true, suppress_event = \"maximize\", size = { \"min(max(monitor_w*0.4,673),max(monitor_w-20,min(673,monitor_w-8)))\", \"min(max(monitor_h*0.5,722),max(monitor_h-50,min(722,monitor_h-38)))\" } })"), "a floor is its cells and the padding's at the cell, rounded up to a whole pixel");
    verifyTuiGeometry(layer);

    const switched = layer.render([], groupsOf(false, false, true), "vgs", 1.5);
    const switchedLines = lines(switched);
    same(applied(switched)[0], "-- Theme appearance: window animations.", "with borders and radius off the motion group is the first value applied");
    assert.ok(!switchedLines.some(line => line.indexOf("border_size = 4") !== -1), "a disabled border group writes no border size");
    assert.ok(!switchedLines.some(line => line.indexOf("rounding = 8") !== -1), "a disabled radius group writes no radius");
    assert.ok(switchedLines.includes(UNWRITTEN.borders), "an unwritten border group names its member");
    const motionRows = [
        {
            name: "snappy",
            scale: 2,
            present: [
                "hl.curve(\"vgsSnappy\", { type = \"bezier\", points = { { 0.15, 0 }, { 0.1, 1 } } })",
                "hl.curve(\"vgsLinear\", { type = \"bezier\", points = { { 0, 0 }, { 1, 1 } } })",
                "hl.animation({ leaf = \"windows\", enabled = true, speed = 3.6, bezier = \"vgsSnappy\" })"
            ],
            absent: []
        },
        {
            name: "smooth",
            scale: 1,
            present: [
                "hl.curve(\"vgsEaseOutQuint\", { type = \"bezier\", points = { { 0.23, 1 }, { 0.32, 1 } } })",
                "hl.curve(\"vgsAlmostLinear\", { type = \"bezier\", points = { { 0.5, 0.5 }, { 0.75, 1 } } })",
                "hl.curve(\"vgsQuick\", { type = \"bezier\", points = { { 0.15, 0 }, { 0.1, 1 } } })",
                "hl.curve(\"vgsLinear\", { type = \"bezier\", points = { { 0, 0 }, { 1, 1 } } })",
                "hl.animation({ leaf = \"windows\", enabled = true, speed = 3.79, bezier = \"vgsEaseOutQuint\" })",
                "hl.animation({ leaf = \"windowsIn\", enabled = true, speed = 4.1, bezier = \"vgsEaseOutQuint\", style = \"popin 87%\" })"
            ],
            absent: []
        },
        {
            name: "none",
            scale: 1,
            present: ["hl.config({ animations = { enabled = false } })"],
            absent: ["hl.animation({ "]
        }
    ];
    for (const row of motionRows) {
        const motionTheme = JSON.parse(JSON.stringify(groupsOf(false, false, true)));
        motionTheme.hyprland.motion.preset = row.name;
        motionTheme.motionScale = row.scale;
        const motionLines = applied(layer.render([], motionTheme, "vgs", 1));
        for (const want of row.present)
            assert.ok(motionLines.includes(want), `motion preset ${row.name} writes ${want}`);
        for (const forbidden of row.absent)
            assert.ok(!motionLines.some(line => line.indexOf(forbidden) !== -1), `motion preset ${row.name} omits ${forbidden}`);
    }
    const switchOn = layer.render([], groupsOf(true, false, false), "vgs", 1);
    const switchOff = layer.render([], groupsOf(false, false, false), "vgs", 1);
    assert.notStrictEqual(switchOn.text, switchOff.text, "a group change changes the rendered layer text");
    assert.ok(applied(switchOn).includes("        border_size = 4,"), "a written border group applies the theme border value");
    assert.ok(!switchOff.text.includes("border_size ="), "an unwritten border group writes no border value");
    const still = layer.render([], Object.assign(groupsOf(true, true, true), { motionScale: 0 }), "vgs", 1);
    assert.ok(applied(still).includes("hl.config({ animations = { enabled = false } })"), "motion scale 0 disables animations");
    const firstOwner = layer.render([
        section("vgs.themes", [], [], "1.0.0", { noGaps: { setting: "b", enabled: false } }),
        section("acme.theme", [], [], "1.0.0", { noGaps: { setting: "a", enabled: true } })
    ], theme, "vgs", 1);
    same(firstOwner.appearanceConflicts, [{ id: "vgs.themes", heldBy: "acme.theme" }], "the first appearance owner by id wins");
    assert.ok(!lines(firstOwner).includes("-- Theme appearance: noGaps left to the user's config; b is off."), "a later appearance owner is ignored");
    // Group tabs take their own radius, which a user's corner radius sets
    // to half the window's.
    const halfTabs = JSON.parse(JSON.stringify(theme));
    halfTabs.hyprland.window.radius = 12;
    halfTabs.hyprland.window.groupRadius = 6;
    const halfLines = applied(layer.render([], halfTabs, "vgs", 1.5));
    same(halfLines.filter(line => /rounding = |Group tabs/.test(line)), [
        "-- Group tabs use the group tab radius (6) times the highest monitor scale (1.5), bounded to 20.",
        "        rounding = 12,",
        "            rounding = 9,",
        "            gradient_rounding = 9,"
    ], "group tabs use their own radius times the highest scale");

    const out = layer.render([
        section("vgs.notes", [{ shortcut: "inbox", key: "SUPER+N" }, { shortcut: "open", key: "SUPER+SPACE" }], [{ namespace: "^vgs:layer$", blur: true, ignoreAlpha: 0.6 }, overlayRule]),
        section("acme.keys", [{ shortcut: "toggle", key: "SUPER+SPACE" }, { shortcut: "gone", key: null }], [overlayRule, { namespace: "^vgs:layer$", blur: false }], "2\nos.exit()"),
        section("acme.quiet", [], [])
    ], theme, "night\nos.exit()", 1);
    const text = lines(out);
    const tail = text.slice(text.indexOf(TUI_SECTION[0]));
    same(tail, [
        ...TUI_SECTION,
        "",
        ...APP_SECTION,
        "",
        ...FREEZE_SECTION,
        "",
        ...BAR_ORDER_SECTION,
        "",
        ...USER_BINDS_SECTION,
        "",
        ...captureSection([
            "    hl.bind(\"SUPER + SPACE\", hl.dsp.global(\"acme.keys:toggle\"), { description = \"acme.keys:toggle\" })",
            "    hl.bind(\"SUPER + N\", hl.dsp.global(\"vgs.notes:inbox\"), { description = \"vgs.notes:inbox\" })",
        ]),
        "",
        ...PASSTHROUGH_SECTION,
        "",
        ...LOCK_SECTION,
        "",
        "-- acme.keys 2?os.exit(): binds and layer rules from its manifest",
        "hl.layer_rule({ name = \"acme.keys:overlay\", match = { namespace = \"^vgs:overlay$\" }, blur = true, ignore_alpha = 0.6 })",
        "hl.layer_rule({ name = \"acme.keys:layer\", match = { namespace = \"^vgs:layer$\" }, blur = false })",
        "hl.bind(\"SUPER + SPACE\", hl.dsp.global(\"acme.keys:toggle\"), { description = \"acme.keys:toggle\" })",
        "-- unbound acme.keys:gone: no key is set",
        "",
        "-- vgs.notes 1.0.0: binds and layer rules from its manifest",
        "hl.layer_rule({ name = \"vgs.notes:layer\", match = { namespace = \"^vgs:layer$\" }, blur = true, ignore_alpha = 0.6 })",
        "-- layer rule for ^vgs:overlay$ already written by acme.keys",
        "hl.bind(\"SUPER + N\", hl.dsp.global(\"vgs.notes:inbox\"), { description = \"vgs.notes:inbox\" })",
        "-- skipped SUPER+SPACE: already bound by acme.keys",
        "",
        ...SWEEP_SECTION,
        ""
    ], "the floating TUIs' rules, then sections by id, rules then binds, a key to the first id, an identical rule once, a differing one twice");
    assert.ok(applied(out).includes("-- Theme night?os.exit(): window, group and group bar borders."), "a theme name cannot leave its comment");
    same(out.conflicts, [{ id: "vgs.notes", shortcut: "open", key: "SUPER+SPACE", heldBy: "acme.keys" }], "the skipped bind is the one conflict");

    // Input options: what hyprlandSection lists from the plugins row, and the
    // section the layer writes from it.
    const optionManifest = manifestOf(logic, {
        capabilities: ["shortcut", "hyprland"],
        settings: { sensitivity: 0, natural: false, tap: true, layouts: "us", rate: 25, touchpad: true },
        schema: {
            sensitivity: { type: "number", label: "S", min: -1, max: 1, step: 0.05 },
            natural: { type: "boolean", label: "N" },
            tap: { type: "boolean", label: "T" },
            layouts: { type: "string", label: "L", presets: [{ value: "us" }, { value: "us,de" }], allowCustom: true },
            rate: { type: "number", label: "R", min: 0, max: 200, step: 1 },
            touchpad: { type: "boolean", label: "P" }
        },
        hyprland: { binds: [toggle], options: { sensitivity: "input.sensitivity", natural: "input.natural_scroll", tap: "input.touchpad.tap_to_click", layouts: "input.kb_layout", rate: "input.repeat_rate", touchpad: "device.touchpad.enabled" } }
    });
    const optionConfig = row => ({ plugins: [Object.assign({ id: "acme.keys" }, row)] });
    same(logic.hyprlandSection(optionConfig({ sensitivity: 0.35, tap: false, layouts: "us,de" }), optionManifest).options, [
        { kind: "set", setting: "sensitivity", path: "input.sensitivity", value: 0.35, lua: "0.35" },
        { kind: "set", setting: "tap", path: "input.touchpad.tap_to_click", value: false, lua: "false" },
        { kind: "set", setting: "layouts", path: "input.kb_layout", value: "us,de", lua: "\"us,de\"" }
    ], "hyprlandSection lists only the options the plugins row sets, in the manifest's order");
    const enumOptionManifest = manifestOf(logic, {
        capabilities: ["hyprland"],
        settings: { layouts: "us" },
        schema: { layouts: { type: "enum", label: "L", options: [{ value: "us", label: "Us" }, { value: "us\nos.exit()", label: "L" }] } },
        hyprland: { options: { layouts: "input.kb_layout" } }
    });
    same(logic.hyprlandSection(optionConfig({ layouts: "us\nos.exit()" }), enumOptionManifest).options,
        [{ kind: "unfit", setting: "layouts", path: "input.kb_layout", error: "want=characters:^[A-Za-z0-9_.,:()+-]*$" }],
        "hyprlandSection judges an enum value through the Lua literal judge");
    same(logic.hyprlandSection({}, optionManifest).options, [], "a plugin with no plugins row sets no option");
    same(logic.hyprlandSection(optionConfig({ sensitivity: 3 }), optionManifest).options,
        [{ kind: "set", setting: "sensitivity", path: "input.sensitivity", value: optionManifest.settings.sensitivity, lua: String(optionManifest.settings.sensitivity) }],
        "a set value outside its schema entry writes the manifest default the plugin receives");
    const optionSection = row => logic.hyprlandSection(optionConfig(row), optionManifest);
    const optionText = (sections, touchpads) => layer.render(sections, theme, "vgs", 1, touchpads);
    const optionsOut = optionText([optionSection({ sensitivity: 0.35, tap: false, layouts: "us,de" })], null);
    assertCurrentLua(optionsOut);
    const optionsTail = lines(optionsOut).slice(coreEnd(lines(optionsOut)) + 1);
    same(applied(optionsOut).slice(-2), [
        "-- acme.keys 1.0.0: input options its settings set",
        "hl.config({ input = { sensitivity = 0.35, touchpad = { tap_to_click = false }, kb_layout = \"us,de\" } })"
    ], "the set options are one hl.config, in the manifest's order, applied after the theme's groups");
    same(lines(optionsOut)[APPLIED_AT + 4], "    for _, path in ipairs({ \"input.sensitivity\", \"input.touchpad.tap_to_click\", \"input.kb_layout\", \"general.border_size\", \"decoration.rounding\" }) do options.start[path] = hl.get_config(path) end", "the layer reads each written option and written group's option as it loads");
    const quietOptions = lines(layer.render([optionSection({ sensitivity: 0.35, touchpad: false })], Object.assign({}, theme, { groups: { borders: false, radius: false, motion: false, glass: false, glow: false } }), "vgs", 1, ["elan-touchpad"]));
    same(quietOptions.slice(APPLIED_AT, quietOptions.indexOf(UNWRITTEN.borders) - 1),
        appliedSection(["input.sensitivity"], ["-- acme.keys 1.0.0: input options its settings set", "hl.config({ input = { sensitivity = 0.35 } })"]),
        "the applied section holds the options line, byte for byte, and reads no per-device option");
    same(quietOptions.slice(coreEnd(quietOptions) + 1, coreEnd(quietOptions) + 4), ["", "-- acme.keys 1.0.0: input options its settings set", "hl.device({ name = \"elan-touchpad\", enabled = false })"], "a touchpad's line stays with its plugin's section");
    same(optionsTail, [
        "",
        "-- acme.keys 1.0.0: binds and layer rules from its manifest",
        "hl.bind(\"SUPER + SPACE\", hl.dsp.global(\"acme.keys:toggle\"), { description = \"acme.keys:toggle\" })",
        "",
        ...SWEEP_SECTION,
        ""
    ], "a section whose options are all applied writes no options heading before its binds");
    assert.ok(!optionsOut.text.includes("tap-to-click"), "the layer writes the Lua name tap_to_click, never the hyphenated option name");
    assert.ok(!optionsOut.text.includes("natural_scroll") && !optionsOut.text.includes("repeat_rate"), "an option the plugins row does not set is not written");
    same(layer.optionLiteral(layer.OPTIONS["input.repeat_rate"], 2.5), { ok: false, error: "want=whole-number" }, "the option literal judge refuses a fractional int");
    same(layer.optionLiteral(layer.OPTIONS["input.kb_layout"], "us\nos.exit()"), { ok: false, error: "want=characters:^[A-Za-z0-9_.,:()+-]*$" }, "the option literal judge refuses a string that can leave Lua");
    const injectedOptionComment = optionText([Object.assign({}, optionSection({}), { options: [{ kind: "unfit", setting: "bad\nos.exit()", path: "input.kb_layout", error: "want=one\nos.exit()" }] })], null).text;
    assert.ok(injectedOptionComment.includes("-- skipped input.kb_layout for acme.keys:bad?os.exit(): want=one?os.exit()"), "option comments replace newlines in setting names and errors");
    assert.ok(!injectedOptionComment.includes("\nos.exit()"), "option comments cannot start Lua on another line");
    same(optionsOut.options, [
        { id: "acme.keys", setting: "sensitivity", path: "input.sensitivity", value: 0.35 },
        { id: "acme.keys", setting: "tap", path: "input.touchpad.tap_to_click", value: false },
        { id: "acme.keys", setting: "layouts", path: "input.kb_layout", value: "us,de" }
    ], "the render lists each option it wrote");
    same(optionsOut.binds, ["acme.keys:toggle"], "the render lists the description of each bind it wrote");
    same([optionsOut.optionConflicts, optionsOut.optionRefusals], [[], []], "a clean options section reports nothing");
    assert.ok(!optionText([optionSection({})], null).text.includes("-- acme.keys 1.0.0: input options its settings set"), "a plugins row that sets no option writes no options section");
    // rows: [name, plugins row, touchpads, lines the options section ends with, refusals]
    const optionRows = [
        ["a fractional int is refused", { rate: 2.5 }, null, ["-- skipped input.repeat_rate for acme.keys:rate: want=whole-number"], [{ id: "acme.keys", setting: "rate", path: "input.repeat_rate", error: "want=whole-number" }]],
        ["a string that would end the Lua string is refused", { layouts: "us\"), os.exit(" }, null, ["-- skipped input.kb_layout for acme.keys:layouts: want=characters:^[A-Za-z0-9_.,:()+-]*$"], [{ id: "acme.keys", setting: "layouts", path: "input.kb_layout", error: "want=characters:^[A-Za-z0-9_.,:()+-]*$" }]],
        ["the touchpad is written per touchpad Hyprland lists", { touchpad: false }, ["elan0676:00-04f3:3195-touchpad", "apple-trackpad\"x"], ["hl.device({ name = \"elan0676:00-04f3:3195-touchpad\", enabled = false })", "-- skipped touchpad apple-trackpad\"x for acme.keys:touchpad: its name holds a quote, a backslash or a control character"], [{ id: "acme.keys", setting: "touchpad", path: "device.touchpad.enabled", error: "touchpad name refused" }]],
        ["no touchpad listed writes none", { touchpad: false }, [], ["-- device.touchpad.enabled for acme.keys:touchpad: Hyprland lists no touchpad", "-- skipped device.touchpad.enabled for acme.keys:touchpad: Hyprland lists no touchpad"], [{ id: "acme.keys", setting: "touchpad", path: "device.touchpad.enabled", error: "Hyprland lists no touchpad" }]],
        ["unread touchpads write none", { touchpad: true }, null, ["-- device.touchpad.enabled for acme.keys:touchpad: Hyprland's touchpads are not read yet"], []]
    ];
    for (const [name, row, touchpads, want, refusals] of optionRows) {
        const out = optionText([optionSection(row)], touchpads);
        const text = lines(out);
        const start = text.indexOf("-- acme.keys 1.0.0: input options its settings set") + 1;
        same(text.slice(start, start + want.length), want, "options: " + name);
        same(out.optionRefusals, refusals, "options: " + name + ": refusals");
    }
    const rival = Object.assign({}, optionSection({ sensitivity: -0.5 }), { id: "acme.other" });
    const contested = optionText([optionSection({ sensitivity: 0.35 }), rival], null);
    const contestedLines = lines(contested);
    same(applied(contested).slice(-2), ["-- acme.keys 1.0.0: input options its settings set", "hl.config({ input = { sensitivity = 0.35 } })"], "the first plugin by id applies the path two plugins set");
    same(contestedLines.slice(contestedLines.indexOf("-- acme.keys 1.0.0: binds and layer rules from its manifest")), [
        "-- acme.keys 1.0.0: binds and layer rules from its manifest",
        "hl.bind(\"SUPER + SPACE\", hl.dsp.global(\"acme.keys:toggle\"), { description = \"acme.keys:toggle\" })",
        "",
        "-- acme.other 1.0.0: input options its settings set",
        "-- skipped input.sensitivity for acme.other:sensitivity: already set by acme.keys",
        "",
        "-- acme.other 1.0.0: binds and layer rules from its manifest",
        "-- skipped SUPER+SPACE: already bound by acme.keys",
        "",
        ...SWEEP_SECTION,
        ""
    ], "sections by id, and a path two plugins set stays with the first by id");
    same(contested.optionConflicts, [{ id: "acme.other", setting: "sensitivity", path: "input.sensitivity", heldBy: "acme.keys" }], "the skipped option is the one option conflict");
    same([layer.wantsTouchpads([optionSection({ touchpad: false })]), layer.wantsTouchpads([optionSection({ tap: false })]), layer.wantsTouchpads([])], [true, false, false], "only a set touchpad option asks for the touchpads");
    assert.throws(() => optionText([Object.assign({}, optionSection({}), { options: [{ kind: "set", setting: "x", path: "input.nope", value: true, lua: "true" }] })], null), /option path "input.nope" is not one of OPTIONS/, "a path outside the table never reaches the text");
    for (const [name, events, wantActions, wantState] of SEQUENCES) {
        let state = layer.initialState();
        const actions = [];
        for (const [event, text] of events) {
            let next;
            try {
                next = layer.step(state, event, text);
            } catch (e) {
                e.message = "step " + name + ": " + e.message;
                throw e;
            }
            state = next.state;
            actions.push(next.action);
        }
        same(actions, wantActions, "step " + name + ": actions");
        const picked = {};
        for (const key of Object.keys(wantState)) picked[key] = state[key];
        same(picked, wantState, "step " + name + ": state");
    }
    assert.throws(() => layer.step(layer.initialState(), { type: "saved" }, "T1"), /event saved arrived in phase reading, want writing/, "a step result out of its phase is refused");
    assert.throws(() => layer.step(layer.initialState(), { type: "later" }, "T1"), /unknown event "later"/, "an unknown event is refused");
    same(layer.consentView({ phase: "asking", queued: "connect", failure: "reload=failed" }).busy, true, "a queued consent answer makes the dialog busy");
    same(layer.consentView({ phase: "asking", queued: "", failure: "" }).busy, false, "an unanswered consent dialog is not busy");
}

// HyprlandLayer.step rows: [name, [[event, text]...], actions, state subset].
// T0 is what the file held, T1 and T2 what the shell renders.
const loaded = content => ({ type: "loaded", content: content });
const absent = { type: "loadFailed", notFound: true, detail: "" };
const render = { type: "render" };
const force = { type: "force" };
const mkdirOk = { type: "mkdirDone", failure: "" };
const saved = { type: "saved" };
const saveFailed = { type: "saveFailed", failure: "write=failed error=4" };
const reloaded = { type: "reloadDone", failure: "" };
const probeUnwired = { type: "probeDone", answer: "unwired", failure: "" };
const probeWired = { type: "probeDone", answer: "wired", failure: "" };
const probeAbsent = { type: "probeDone", answer: "absent", failure: "" };
const probeFailed = { type: "probeDone", answer: "", failure: "probe=failed status=1" };
const notDeclined = { type: "declineChecked", declined: false, failure: "" };
const declined = { type: "declineChecked", declined: true, failure: "" };
const trialOn = { type: "trial", running: true };
const trialOff = { type: "trial", running: false };
const fallbackOn = { type: "fallback", lit: true };
const fallbackOff = { type: "fallback", lit: false };
// A wired layer at T1 after its first cycle.
const WIRED = [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeWired, "T1"]];
const WIRED_ACTIONS = ["mkdir", "write", "reload", "probe", "none"];
const SEQUENCES = [
    ["renders while Hyprland lists FALLBACK write and reload nothing, then the last text writes once it goes",
        [...WIRED, [fallbackOn, "T1"], [render, "T2"], [render, "T3"], [fallbackOff, "T3"], [mkdirOk, "T3"], [saved, "T3"], [reloaded, "T3"]],
        [...WIRED_ACTIONS, "none", "none", "none", "mkdir", "write", "reload", "none"], { phase: "idle", onDisk: "T3", fallbackHeld: false }],
    ["a write that lands while Hyprland lists FALLBACK owes its reload, and one reload runs once a real output returns",
        [...WIRED, [render, "T2"], [mkdirOk, "T2"], [fallbackOn, "T2"], [saved, "T2"], [fallbackOff, "T2"], [reloaded, "T2"]],
        [...WIRED_ACTIONS, "mkdir", "write", "none", "none", "reload", "none"], { phase: "idle", onDisk: "T2", reloadOwed: "", fallbackHeld: false }],
    ["a trial that ends while Hyprland lists FALLBACK starts nothing until FALLBACK goes",
        [...WIRED, [trialOn, "T1"], [render, "T2"], [fallbackOn, "T2"], [trialOff, "T2"], [render, "T3"], [fallbackOff, "T3"], [mkdirOk, "T3"], [saved, "T3"], [reloaded, "T3"]],
        [...WIRED_ACTIONS, "none", "none", "none", "none", "none", "mkdir", "write", "reload", "none"], { phase: "idle", onDisk: "T3", trialHeld: false, fallbackHeld: false }],
    ["FALLBACK that goes while a trial runs starts nothing until the trial ends",
        [...WIRED, [fallbackOn, "T1"], [render, "T2"], [trialOn, "T2"], [fallbackOff, "T2"], [trialOff, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"]],
        [...WIRED_ACTIONS, "none", "none", "none", "none", "mkdir", "write", "reload", "none"], { phase: "idle", onDisk: "T2", trialHeld: false, fallbackHeld: false }],
    ["renders while a display trial runs wait for its end, then write the last text once",
        [...WIRED, [trialOn, "T1"], [render, "T2"], [render, "T3"], [trialOff, "T3"], [mkdirOk, "T3"], [saved, "T3"], [reloaded, "T3"], [trialOff, "T3"]],
        [...WIRED_ACTIONS, "none", "none", "none", "mkdir", "write", "reload", "none", "none"], { phase: "idle", onDisk: "T3", trialHeld: false }],
    ["a trial that ends with the text on disk starts no cycle",
        [...WIRED, [trialOn, "T1"], [render, "T1"], [trialOff, "T1"]],
        [...WIRED_ACTIONS, "none", "none", "none"], { phase: "idle", onDisk: "T1", trialHeld: false }],
    ["a force while a trial runs reads and reloads once the trial ends",
        [...WIRED, [trialOn, "T1"], [force, "T1"], [trialOff, "T1"], [loaded("T1"), "T1"], [mkdirOk, "T1"], [reloaded, "T1"]],
        [...WIRED_ACTIONS, "none", "none", "read", "mkdir", "reload", "none"], { phase: "idle", queuedForce: false, forcing: false, trialHeld: false }],
    ["a cycle preparing when a trial starts stops before its write, and the trial's end writes the last text",
        [...WIRED, [render, "T2"], [trialOn, "T2"], [mkdirOk, "T2"], [render, "T3"], [trialOff, "T3"], [mkdirOk, "T3"], [saved, "T3"], [reloaded, "T3"]],
        [...WIRED_ACTIONS, "mkdir", "none", "none", "none", "mkdir", "write", "reload", "none"], { phase: "idle", onDisk: "T3", reloadOwed: "", trialHeld: false }],
    ["a write that lands while a trial runs owes its reload until the trial ends",
        [...WIRED, [render, "T2"], [mkdirOk, "T2"], [trialOn, "T2"], [saved, "T2"], [trialOff, "T2"], [reloaded, "T2"]],
        [...WIRED_ACTIONS, "mkdir", "write", "none", "none", "reload", "none"], { phase: "idle", onDisk: "T2", reloadOwed: "", trialHeld: false }],
    ["a write that lands while a trial runs, then Keep's text at its end, writes and reloads once",
        [...WIRED, [render, "T2"], [mkdirOk, "T2"], [trialOn, "T2"], [saved, "T2"], [trialOff, "T3"], [mkdirOk, "T3"], [saved, "T3"], [reloaded, "T3"]],
        [...WIRED_ACTIONS, "mkdir", "write", "none", "none", "mkdir", "write", "reload", "none"], { phase: "idle", onDisk: "T3", reloadOwed: "", trialHeld: false }],
    ["a Connect owed its reload, then a write at the trial's end, settles consent with that write's reload",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [trialOn, "T1"], [{ type: "wireDone", failure: "" }, "T1"], [trialOff, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"]],
        ["probe", "checkDecline", "none", "wire", "none", "none", "mkdir", "write", "reload", "none"], { phase: "idle", onDisk: "T2", reloadOwed: "", consent: { phase: "wired", queued: "", failure: "" } }],
    ["a reload sent before a trial ends as it would, and the next render waits for the trial",
        [...WIRED, [render, "T2"], [mkdirOk, "T2"], [saved, "T2"], [trialOn, "T2"], [reloaded, "T2"], [render, "T3"], [trialOff, "T3"]],
        [...WIRED_ACTIONS, "mkdir", "write", "reload", "none", "none", "none", "mkdir"], { phase: "preparing", pending: "T3", trialHeld: false }],
    ["a Connect whose wiring ends while a trial runs reloads once the trial ends",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [trialOn, "T1"], [{ type: "wireDone", failure: "" }, "T1"], [trialOff, "T1"], [reloaded, "T1"]],
        ["probe", "checkDecline", "none", "wire", "none", "none", "reload", "none"], { phase: "idle", reloadOwed: "", consent: { phase: "wired", queued: "", failure: "" } }],
    ["a trial end during a running step starts the held cycle when that step ends",
        [...WIRED, [render, "T2"], [trialOn, "T2"], [render, "T3"], [trialOff, "T3"], [mkdirOk, "T3"], [saved, "T3"], [reloaded, "T3"]],
        [...WIRED_ACTIONS, "mkdir", "none", "none", "none", "write", "reload", "mkdir"], { phase: "preparing", pending: "T3", onDisk: "T2", trialHeld: false }],
    ["a first completed write and reload probes and asks when unwired",
        [[absent, "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none"], { phase: "idle", onDisk: "T1", failure: "", consent: { phase: "asking", queued: "", failure: "" } }],
    ["a wired probe settles",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeWired, "T1"]],
        ["mkdir", "write", "reload", "probe", "none"], { phase: "idle", consent: { phase: "wired", queued: "", failure: "" } }],
    ["an absent hyprland.lua probe settles",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeAbsent, "T1"]],
        ["mkdir", "write", "reload", "probe", "none"], { phase: "idle", consent: { phase: "settled", queued: "", failure: "" } }],
    ["a probe failure is reported and raises no question",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeFailed, "T1"]],
        ["mkdir", "write", "reload", "probe", "none"], { phase: "idle", failure: "probe=failed status=1", consent: { phase: "settled", queued: "", failure: "" } }],
    ["a Hyprland-session decline marker suppresses the question",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [declined, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none"], { phase: "idle", consent: { phase: "declined", queued: "", failure: "" } }],
    ["decline writes the marker and closes the question",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "decline" }, "T1"], [{ type: "declineDone", failure: "" }, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "decline", "none"], { phase: "idle", consent: { phase: "declined", queued: "", failure: "" } }],
    ["a marker write failure is reported but still closes the question",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "decline" }, "T1"], [{ type: "declineDone", failure: "decline-marker-write=failed path=p" }, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "decline", "none"], { phase: "idle", failure: "decline-marker-write=failed path=p", consent: { phase: "declined", queued: "", failure: "" } }],
    ["connect wires and reloads",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [{ type: "wireDone", failure: "" }, "T1"], [reloaded, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "wire", "reload", "none"], { phase: "idle", consent: { phase: "wired", queued: "", failure: "" } }],
    ["a reload failure after wire keeps asking and Connect retries",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [{ type: "wireDone", failure: "" }, "T1"], [{ type: "reloadDone", failure: "reload=failed status=1" }, "T1"], [{ type: "connect" }, "T1"], [{ type: "wireDone", failure: "" }, "T1"], [reloaded, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "wire", "reload", "none", "wire", "reload", "none"], { phase: "idle", failure: "", consent: { phase: "wired", queued: "", failure: "" } }],
    ["a wire failure keeps the question open",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [{ type: "wireDone", failure: "wire=failed status=1" }, "T1"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "wire", "none"], { phase: "idle", failure: "wire=failed status=1", consent: { phase: "asking", queued: "", failure: "wire=failed status=1" } }],
    ["Not now after Connect is ignored while wire runs",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [{ type: "decline" }, "T1"], [{ type: "wireDone", failure: "" }, "T1"], [reloaded, "T1"]],
        ["probe", "checkDecline", "none", "wire", "none", "reload", "none"], { phase: "idle", consent: { phase: "wired", queued: "", failure: "" } }],
    ["Not now cannot replace a running Connect",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [{ type: "decline" }, "T1"]],
        ["probe", "checkDecline", "none", "wire", "none"], { phase: "wiring", consent: { phase: "asking", queued: "connect", failure: "" } }],
    ["Connect after Not now is ignored while marker write runs",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "decline" }, "T1"], [{ type: "connect" }, "T1"], [{ type: "declineDone", failure: "" }, "T1"]],
        ["probe", "checkDecline", "none", "decline", "none", "none"], { phase: "idle", consent: { phase: "declined", queued: "", failure: "" } }],
    ["Connect cannot replace a running Not now",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "decline" }, "T1"], [{ type: "connect" }, "T1"]],
        ["probe", "checkDecline", "none", "decline", "none"], { phase: "declining", consent: { phase: "asking", queued: "decline", failure: "" } }],
    ["connect during a write waits for the step to end",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [force, "T2"], [loaded("T1"), "T2"], [{ type: "connect" }, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"], [{ type: "wireDone", failure: "" }, "T2"], [reloaded, "T2"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "read", "mkdir", "none", "write", "reload", "wire", "reload", "none"], { phase: "idle", onDisk: "T2", consent: { phase: "wired", queued: "", failure: "" } }],
    ["decline during a write waits for the step to end",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [force, "T2"], [loaded("T1"), "T2"], [{ type: "decline" }, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"], [{ type: "declineDone", failure: "" }, "T2"]],
        ["mkdir", "write", "reload", "probe", "checkDecline", "none", "read", "mkdir", "none", "write", "reload", "decline", "none"], { phase: "idle", onDisk: "T2", consent: { phase: "declined", queued: "", failure: "" } }],
    ["a render during the probe writes before the marker check",
        [[loaded("T1"), "T1"], [render, "T2"], [probeUnwired, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"]],
        ["probe", "none", "mkdir", "write", "reload", "checkDecline"], { phase: "checkingDecline", onDisk: "T2", consent: { phase: "unwired", queued: "", failure: "" } }],
    ["a force during the probe reads before the marker check",
        [[loaded("T1"), "T1"], [force, "T1"], [probeUnwired, "T1"], [loaded("T1"), "T1"], [mkdirOk, "T1"], [reloaded, "T1"]],
        ["probe", "none", "read", "mkdir", "reload", "checkDecline"], { phase: "checkingDecline", onDisk: "T1", consent: { phase: "unwired", queued: "", failure: "" } }],
    ["a render during the marker check writes before asking",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [render, "T2"], [notDeclined, "T2"]],
        ["probe", "checkDecline", "none", "mkdir"], { phase: "preparing", pending: "T2", consent: { phase: "asking", queued: "", failure: "" } }],
    ["a force during marker write reads after the marker is written",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "decline" }, "T1"], [force, "T1"], [{ type: "declineDone", failure: "" }, "T1"]],
        ["probe", "checkDecline", "none", "decline", "none", "read"], { phase: "reading", consent: { phase: "declined", queued: "", failure: "" } }],
    ["a render during wire writes after the wire reload",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [notDeclined, "T1"], [{ type: "connect" }, "T1"], [render, "T2"], [{ type: "wireDone", failure: "" }, "T2"], [reloaded, "T2"]],
        ["probe", "checkDecline", "none", "wire", "none", "reload", "mkdir"], { phase: "preparing", pending: "T2", consent: { phase: "wired", queued: "", failure: "" } }],
    ["an unchanged layer at start is probed", [[loaded("T1"), "T1"]], ["probe"], { phase: "probing", onDisk: "T1", consent: { phase: "pending", queued: "", failure: "" } }],
    // A shell stopped between the rename and the reload left T1 on disk and
    // out of Hyprland: the next run reloads once, then rests.
    ["an unchanged layer is reloaded once a run, and a later settle rests",
        [[loaded("T1"), "T1"], [probeWired, "T1"], [reloaded, "T1"], [render, "T1"]],
        ["probe", "reload", "none", "none"], { phase: "idle", onDisk: "T1", reloadOwner: "", reloaded: true, consent: { phase: "wired", queued: "", failure: "" } }],
    // Only a wired hyprland.lua loads the layer, and a start reload that
    // worked would end the run's report of an earlier failure.
    ["an unchanged start whose probe fails keeps the failure and reloads nothing",
        [[loaded("T1"), "T1"], [probeFailed, "T1"], [render, "T1"]],
        ["probe", "none", "none"], { phase: "idle", failure: "probe=failed status=1", reloaded: false, consent: { phase: "settled", queued: "", failure: "" } }],
    ["an unchanged start whose decline marker read fails keeps the failure and reloads nothing",
        [[loaded("T1"), "T1"], [probeUnwired, "T1"], [{ type: "declineChecked", declined: false, failure: "decline-marker-read=failed path=p status=1" }, "T1"], [render, "T1"]],
        ["probe", "checkDecline", "none", "none"], { phase: "idle", failure: "decline-marker-read=failed path=p status=1", reloaded: false, consent: { phase: "settled", queued: "", failure: "" } }],
    ["an unchanged start with no hyprland.lua reloads nothing",
        [[loaded("T1"), "T1"], [probeAbsent, "T1"], [render, "T1"]],
        ["probe", "none", "none"], { phase: "idle", failure: "", reloaded: false, consent: { phase: "settled", queued: "", failure: "" } }],
    ["a wired start whose forced cycle failed keeps the failure and reloads nothing",
        [[loaded("T1"), "T1"], [force, "T1"], [probeWired, "T1"], [loaded("T1"), "T1"], [{ type: "mkdirDone", failure: "mkdir=failed status=1" }, "T1"], [render, "T1"]],
        ["probe", "none", "read", "mkdir", "none", "none"], { phase: "idle", failure: "mkdir=failed status=1", reloaded: false, consent: { phase: "wired", queued: "", failure: "" } }],
    ["a changed file is written and reloaded, not wired",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"]],
        ["mkdir", "write", "reload"], { phase: "reloading", onDisk: "T1" }],
    ["a render during a cycle waits for it, then writes its text",
        [[loaded("T0"), "T1"], [render, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"], [mkdirOk, "T2"]],
        ["mkdir", "none", "write", "reload", "mkdir", "write"], { phase: "writing", pending: "T2", onDisk: "T1" }],
    ["a failed save reads the file before another write and retries its text only once the text changes",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saveFailed, "T1"], [loaded("T0"), "T1"], [render, "T1"], [render, "T2"], [mkdirOk, "T2"], [saved, "T2"], [reloaded, "T2"]],
        ["mkdir", "write", "read", "none", "none", "mkdir", "write", "reload", "probe"], { phase: "probing", onDisk: "T2", failedText: null, stale: false, failure: "", consent: { phase: "pending", queued: "", failure: "" } }],
    ["a render after a failed save rereads and writes the same text again",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saveFailed, "T1"], [loaded("T0"), "T1"], [force, "T1"], [loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"]],
        ["mkdir", "write", "read", "none", "read", "mkdir", "write", "reload", "probe"], { phase: "probing", onDisk: "T1", forcing: false, failedText: null, consent: { phase: "pending", queued: "", failure: "" } }],
    ["a failed mkdir tries its text once",
        [[loaded("T0"), "T1"], [{ type: "mkdirDone", failure: "mkdir=failed status=1" }, "T1"], [render, "T1"]],
        ["mkdir", "none", "none"], { phase: "idle", failedText: "T1", failure: "mkdir=failed status=1" }],
    ["a render during a reload, after the file was removed, writes it again",
        [[loaded("T0"), "T1"], [mkdirOk, "T1"], [saved, "T1"], [force, "T1"], [reloaded, "T1"], [absent, "T1"], [mkdirOk, "T1"], [saved, "T1"], [reloaded, "T1"]],
        ["mkdir", "write", "reload", "none", "read", "mkdir", "write", "reload", "probe"], { phase: "probing", onDisk: "T1", queuedForce: false, forcing: false, consent: { phase: "pending", queued: "", failure: "" } }],
    ["a render of unchanged bytes reloads without a write",
        [[loaded("T1"), "T1"], [probeWired, "T1"], [reloaded, "T1"], [force, "T1"], [loaded("T1"), "T1"], [mkdirOk, "T1"], [reloaded, "T1"]],
        ["probe", "reload", "none", "read", "mkdir", "reload", "none"], { phase: "idle", onDisk: "T1", forcing: false, consent: { phase: "wired", queued: "", failure: "" } }],
    ["a first read before the text waits, and wires after the first write",
        [[absent, null], [render, "T1"], [mkdirOk, "T1"], [saved, "T1"]],
        ["none", "mkdir", "write", "reload"], { phase: "reloading" }],
    ["an unreadable file is reported and written",
        [[{ type: "loadFailed", notFound: false, detail: "error=3" }, "T1"]],
        ["mkdir"], { onDisk: null, failure: "read=failed error=3" }],
    ["a reread that finds no file is no first run",
        [[loaded("T1"), "T1"], [probeWired, "T1"], [reloaded, "T1"], [force, "T1"], [absent, "T1"], [mkdirOk, "T1"], [saved, "T1"]],
        ["probe", "reload", "none", "read", "mkdir", "write", "reload"], { phase: "reloading" }]
];

const monitorStateFile = path.join(__dirname, "..", "shell", "Core", "MonitorState.qml");
const monitorLogicFile = path.join(__dirname, "..", "shell", "Core", "MonitorLogic.js");
// A `hyprctl -j monitors all` reply listing NAMES, each lit.
const outputsReply = names => JSON.stringify(names.map((name, id) => ({
    id: id, name: name, description: "", make: "", model: "", serial: "", width: 1920, height: 1080,
    refreshRate: 60, x: 0, y: 0, scale: 1, transform: 0, vrr: false, disabled: false, currentFormat: "XRGB8888",
    mirrorOf: "none", availableModes: [], colorManagementPreset: "srgb", sdrBrightness: 1, sdrSaturation: 1
})));
const LAYER_WRITES = ["mkdir", "write", "reload"];

// MonitorState.qml's event handler, outputs answer, retry trigger and
// `layerHeld` binding from SOURCE, run over a stub scope whose outputs reads
// are recorded and answered here, the hold fed to the layer machine as
// HyprlandLayer.qml feeds it.
function verifyOutputsHold(source, monitors, layer) {
    const handler = source.match(/function onRawEvent\(event\) \{([\s\S]*?)\n        \}\n    \}/);
    const answer = source.match(/id: reader\n[\s\S]*?onReadDone: \(request, text, failure\) => \{([\s\S]*?)\n        \}\n    \}/);
    const hold = source.match(/readonly property bool layerHeld: \{([\s\S]*?)\n    \}/);
    const temporary = source.match(/readonly property bool temporaryHeld: ([^\n]+)/);
    const retry = source.match(/id: outputsRetry\n[\s\S]*?onTriggered: ([^\n]*)\n/);
    assert.ok(handler && answer && hold && temporary && retry, "MonitorState.qml's event handler, outputs answer, holds and retry are available");
    const reads = [], logged = [], timer = [];
    const scope = vm.createContext({
        active: true, outputs: null, outputsPending: false, outputsFailure: "", support: null, supportWanted: false,
        guard: "settled", recovery: "settled", lease: null, Monitors: monitors, console: { error: line => logged.push(line) },
        outputsRetry: { restart: () => timer.push("restart"), stop: () => timer.push("stop") },
        readSupport: () => {}
    });
    const temporaryHeld = new vm.Script(temporary[1]);
    Object.defineProperty(scope, "temporaryHeld", { get: () => temporaryHeld.runInContext(scope) });
    // A QML binding evaluates again on each set of what it reads, so the
    // hold is read after every set through `root`.
    const trace = [];
    scope.root = new Proxy(scope, { set: (target, key, value) => {
        target[key] = value;
        trace.push(layerHeld());
        return true;
    } });
    // Whether the event's mark stood when each read was asked for.
    scope.readOutputs = () => reads.push(scope.outputsPending);
    const event = (name, data) => vm.runInContext("(function (event) {" + handler[1] + "})", scope)({ name: name, data: data });
    const answerRead = (text, failure) => vm.runInContext("(function (request, text, failure) {" + answer[1] + "})", scope)(null, text, failure);
    const layerHeld = () => vm.runInContext("(function () {" + hold[1] + "})", scope)();
    let machine = layer.initialState();
    const actions = [];
    const feed = (input, text) => {
        const next = layer.step(machine, input, text);
        machine = next.state;
        actions.push(next.action);
    };
    for (const [input, text] of WIRED) feed(input, text);
    answerRead(outputsReply(["DP-1"]), "");
    assert.equal(layerHeld(), false, "a read listing a real output alone holds nothing");
    feed({ type: "fallback", lit: layerHeld() }, "T1");

    // The last output goes: Hyprland posts both forms, and the layer
    // renders before the read answers.
    let from = actions.length;
    event("monitorremoved", "DP-1");
    event("monitorremovedv2", "0,DP-1,");
    feed({ type: "fallback", lit: layerHeld() }, "T2");
    feed(render, "T2");
    same(actions.slice(from).filter(action => LAYER_WRITES.includes(action)), [], "a render between a monitor event and its read writes and reloads nothing");
    same(reads.slice(-2), [true, true], "each monitor event marks the outputs unread before its read");
    const settled = trace.length;
    answerRead(outputsReply(["FALLBACK"]), "");
    assert.ok(trace.length > settled, "the answer's sets are traced");
    same(trace.slice(settled).filter(held => held !== true), [], "the hold never drops while the answer listing FALLBACK is stored");
    assert.equal(layerHeld(), true, "the answer that lists FALLBACK keeps the hold");
    feed({ type: "fallback", lit: layerHeld() }, "T2");
    feed(render, "T2");
    same(actions.slice(from).filter(action => LAYER_WRITES.includes(action)), [], "a render while FALLBACK is listed writes and reloads nothing");

    // A real output returns: the hold stands until its read answers, then
    // the last text writes once.
    event("monitoradded", "DP-1");
    event("monitoraddedv2", "1,DP-1,");
    feed({ type: "fallback", lit: layerHeld() }, "T3");
    feed(render, "T3");
    same(actions.slice(from).filter(action => LAYER_WRITES.includes(action)), [], "a render between the added event and its read writes and reloads nothing");
    answerRead(outputsReply(["DP-1"]), "");
    assert.equal(layerHeld(), false, "the read after the real output's return lifts the hold");
    from = actions.length;
    feed({ type: "fallback", lit: layerHeld() }, "T3");
    feed(mkdirOk, "T3");
    feed(saved, "T3");
    feed(reloaded, "T3");
    same(actions.slice(from).filter(action => LAYER_WRITES.includes(action)), LAYER_WRITES, "the held text writes and reloads once");
    assert.equal(machine.onDisk, "T3", "the text written is the last one rendered");

    // A failed read holds, starts the retry, and logs a repeated error
    // once; the retry reads again, and its answer lifts the hold.
    answerRead("", "outputs=failed status=1");
    assert.equal(layerHeld(), true, "a failed read holds");
    answerRead("", "outputs=failed status=1");
    same([timer.slice(-2), logged.length], [["restart", "restart"], 1], "each failed read restarts the retry, and a repeated error is logged once");
    const asked = reads.length;
    vm.runInContext(retry[1], scope);
    assert.equal(reads.length, asked + 1, "the retry reads the outputs again");
    answerRead(outputsReply(["DP-1"]), "");
    assert.equal(timer[timer.length - 1], "stop", "a successful read stops the retry");
    assert.equal(layerHeld(), false, "the retried read lifts the hold");

    // A settled output read cannot authorize a reload while a temporary
    // mode or startup recovery still owns the layout.
    from = actions.length;
    for (const [recovery, lease] of [
        ["checking", null], ["rereading", null], ["failed", null],
        ["settled", { phase: "reserving" }], ["settled", { phase: "active" }],
        ["settled", { phase: "releasing" }], ["settled", { phase: "rereading" }]
    ]) {
        scope.recovery = recovery;
        scope.lease = lease;
        feed({ type: "fallback", lit: layerHeld() }, "T4");
        feed(render, "T4");
    }
    same(actions.slice(from).filter(action => LAYER_WRITES.includes(action)), [], "recovery and temporary modes hold layer writes");
    scope.lease = null;
    assert.equal(layerHeld(), false, "a settled recovery and released lease lift the hold");
}

// The early mark's control drops it and keeps its text; the order control
// clears the mark before the outputs are stored.
function testOutputsHold() {
    const source = fs.readFileSync(monitorStateFile, "utf8");
    const monitors = load(monitorLogicFile);
    const layer = load(layerFile);
    verifyOutputsHold(source, monitors, layer);
    const needle = "            root.outputsPending = true;\n";
    assert.equal(source.split(needle).length, 2, "the early mark control matches once");
    assert.throws(() => verifyOutputsHold(source.replace(needle, () => "            if (false) root.outputsPending = true;\n"), monitors, layer),
        error => error.code === "ERR_ASSERTION" && Array.isArray(error.actual) && error.actual.includes("mkdir"));
    const stored = "                if (JSON.stringify(read.outputs) !== JSON.stringify(root.outputs)) root.outputs = read.outputs;\n";
    const cleared = "                root.outputsPending = false;\n";
    const order = stored + source.split(stored)[1].split(cleared)[0] + cleared;
    assert.equal(source.split(order).length, 2, "the order control matches once");
    assert.throws(() => verifyOutputsHold(source.replace(order, () => cleared + order.slice(0, -cleared.length)), monitors, layer),
        error => error.code === "ERR_ASSERTION" && JSON.stringify(error.actual) === "[false]");
    const leaseHold = "outputsPending || temporaryHeld";
    assert.equal(source.split(leaseHold).length, 2, "the lease control matches once");
    assert.throws(() => verifyOutputsHold(source.replace(leaseHold, "outputsPending"), monitors, layer),
        error => error.code === "ERR_ASSERTION" && Array.isArray(error.actual) && error.actual.includes("mkdir"));
    console.log("test-hyprland-layer: outputs-hold pass controls=killed,killed,killed");
}

// A plugin that denies gliff-server the screen while its `hosting` setting
// is false, rendered in Hyprland instance T.
const PERMISSION_RULES = [
    "hl.permission({ binary = \".*/gliff-server\", type = \"screencopy\", mode = \"deny\" })",
    "hl.permission({ binary = \".*/gliff-server\", type = \"cursorpos\", mode = \"deny\" })",
    "hl.permission({ binary = \"hl-virtual-keyboard-gliff-server\", type = \"keyboard\", mode = \"deny\" })",
    "hl.permission({ binary = \".*\", type = \"screencopy\", mode = \"allow\" })",
    "hl.permission({ binary = \".*\", type = \"cursorpos\", mode = \"allow\" })",
    "hl.permission({ binary = \".*\", type = \"input-capture\", mode = \"allow\" })",
    "hl.permission({ binary = \".*\", type = \"plugin\", mode = \"allow\" })"
];
const ENFORCE = "        hl.config({ ecosystem = { enforce_permissions = true } })";
const RECORDER = "-- User permissions: the permission rules and options the user's configuration sets, which decide whether VGS writes its own.";
function verifyPermissions(layer) {
    const logic = load(logicFile);
    const declare = (id, deny) => manifestOf(logic, { id, capabilities: ["hyprland"], settings: { hosting: true }, schema: { hosting: { type: "boolean", label: "Hosting" } },
        hyprland: { permissions: { deny, enforceWhen: { setting: "hosting", is: false } } } });
    const manifest = declare("acme.keys", ["gliff-server"]);
    // The record of a configuration that sets no rule and no watched option:
    // what Hyprland's own example hyprland.lua gives, whose PERMISSIONS
    // section is commented out and never runs.
    const none = { ok: true, present: true, rules: [], options: [] };
    const site = { file: "/home/u/.config/hypr/hyprland.lua", line: 76 };
    const draw = (hosting, marker, user, instance = "T", consent = "wired") => layer.render([logic.hyprlandSection({ plugins: [{ id: "acme.keys", hosting }] }, manifest)],
        theme, "vgs", 1, null, "", "", undefined, { instance, marker, consent, user });
    const rules = out => lines(out).filter(line => line.startsWith("hl.permission("));
    const callback = out => lines(out).indexOf("    hl.on(\"config.reloaded\", function()");
    const marker = out => layer.permissionMarker(out.text);
    const view = out => [out.permissions.state, rules(out).length > 0, out.text.includes("enforce_permissions = true")];
    // Every capture app starts asking: enforcement before Hyprland loaded the
    // allows. Hyprland reads the rules only when it starts, so neither the
    // first write nor a rewrite in the same instance enforces.
    const first = draw(false, "", none);
    same(rules(first), PERMISSION_RULES, "permissions: the denies come before the catch-all allows");
    same(first.permissions, { id: "acme.keys", state: "pending-restart", error: "" }, "permissions: first written");
    assert.ok(!first.text.includes("enforce_permissions = true"), "permissions: no enforcement before the rules load");
    assert.ok(lines(first).indexOf(RECORDER) > lines(first).indexOf(PERMISSION_RULES[6]), "permissions: the recorder follows the layer's own rules");
    same(view(draw(false, marker(first), none)), ["pending-restart", true, false], "permissions: a rewrite in the same instance enforces nothing");
    // A block whose rule lines differ from the ones rendered now, a changed
    // allow or a changed deny list, waits for the next start.
    const otherRules = layer.permissionDigest(PERMISSION_RULES.slice(0, 6).join("\n"));
    same(view(draw(false, "-- Permission rules since S rules " + otherRules, none)), ["pending-restart", true, false], "permissions: changed rule lines wait for the next start");
    // Hosting off still captures: in a later instance whose layer held the
    // block, hosting off enforces, inside the config.reloaded callback.
    const prior = marker(draw(true, "", none, "S"));
    const later = draw(false, prior, none);
    assert.ok(lines(later).indexOf(ENFORCE) > callback(later) && callback(later) > 0, "permissions: hosting off enforces once the rules are loaded");
    same([later.permissions.state, marker(later)], ["enforced", prior], "permissions: a later write keeps the instance the rules loaded in");
    same(view(draw(true, prior, none)), ["allowed", true, false], "permissions: hosting on enforces nothing");
    same(view(draw(false, prior, none, "T", "unknown")), ["enforced", true, true], "permissions: before the probe answers, the launch state stands");
    // A hyprland.lua that does not load the layer, or one wired in this
    // instance: Hyprland launched without the rules, so nothing enforces.
    const unwired = draw(false, prior, none, "T", "unwired");
    same(view(unwired), ["unwired", false, false], "permissions: an unwired layer writes and enforces no rule");
    same(view(draw(false, marker(unwired), none)), ["pending-restart", true, false], "permissions: a layer wired in this instance waits for the next start");
    same(view(draw(false, marker(draw(false, marker(unwired), none)), none, "U")), ["enforced", true, true], "permissions: the next start enforces");
    // Until Hyprland holds the recorder the block waits, without a problem.
    same(draw(false, prior, { ok: true, present: false }).permissions, { id: "acme.keys", state: "reading", error: "" }, "permissions: no record yet");
    // The user's own permission rules are overridden: the layer's rules load
    // first, so a user's rule, enforcement setting or renamed virtual
    // keyboard, or an unread record, withholds the whole block.
    const withheld = [
        ["a rule", { rules: [site], options: [] }, "your Hyprland configuration sets permission rules at /home/u/.config/hypr/hyprland.lua:76"],
        ["enforcement", { rules: [], options: [Object.assign({}, site, { path: "ecosystem.enforce_permissions", value: false })] }, "your Hyprland configuration sets ecosystem:enforce_permissions at /home/u/.config/hypr/hyprland.lua:76"],
        ["a virtual keyboard named without its program", { rules: [], options: [Object.assign({}, site, { path: "misc.name_vk_after_proc", value: false })] }, "your Hyprland configuration sets misc:name_vk_after_proc to false at /home/u/.config/hypr/hyprland.lua:76"]
    ];
    for (const [label, record, error] of withheld) {
        const out = draw(false, "", Object.assign({ ok: true, present: true }, record));
        same([out.permissions, rules(out), out.text.includes("enforce_permissions = true")], [{ id: "acme.keys", state: "withheld", error }, [], false], "permissions: the user's configuration sets " + label);
    }
    same(view(draw(false, prior, { ok: true, present: true, rules: [], options: [Object.assign({}, site, { path: "misc.name_vk_after_proc", value: true })] })), ["enforced", true, true],
        "permissions: a virtual keyboard named after its program keeps the block");
    same(view(draw(false, "", { ok: false, error: "refused: user-permissions=unread" })), ["withheld", false, false], "permissions: an unread record");
    // Rules Hyprland launched with stay loaded while the block is withheld:
    // the state says so until the next start.
    const loadedThenSet = draw(false, prior, { ok: true, present: true, rules: [site], options: [] });
    same([loadedThenSet.permissions.state, rules(loadedThenSet)], ["withheld-loaded", []], "permissions: user rules found while VGS's rules are loaded");
    assert.ok(loadedThenSet.permissions.error.startsWith(withheld[0][2] + "; "), "permissions: the problem names the user's rule");
    same(draw(false, marker(loadedThenSet), { ok: true, present: true, rules: [site], options: [] }).permissions.state, "withheld-loaded", "permissions: a rewrite in the same instance keeps the loaded state");
    same(view(draw(false, marker(loadedThenSet), none)), ["enforced", true, true], "permissions: rules removed in the same instance are still loaded");
    same(draw(false, marker(loadedThenSet), { ok: true, present: true, rules: [site], options: [] }, "U").permissions.state, "withheld", "permissions: the next start launched without VGS's rules");
    same(view(draw(false, marker(loadedThenSet), none, "U")), ["pending-restart", true, false], "permissions: a block withheld at launch waits for the next start");
    // The first plugin by id owns the block; a later one is a conflict.
    const later2 = layer.render([logic.hyprlandSection({}, declare("acme.later", ["other-server"])), logic.hyprlandSection({}, manifest)], theme, "vgs", 1, null, "", "", undefined,
        { instance: "T", marker: "", consent: "wired", user: none });
    same([rules(later2), later2.permissions.id, later2.permissionConflicts], [PERMISSION_RULES, "acme.keys", [{ id: "acme.later", heldBy: "acme.keys" }]], "permissions: the first plugin by id owns the block");
    same(layer.render([], theme, "vgs", 1).permissions, null, "permissions: no declaring plugin writes no block");
    verifyPermissionRecorder(layer, rules(first));
}

// The layer's recorder of the user's permission rules and options, run
// under `lua` as Hyprland runs the layer: the layer chunk under the layer's
// path, holding the applied callback's enforcement (appliedLines registers
// it before the recorders), the binds' and permission recorders and the
// layer's own rules, then the user's chunk under hyprland.lua's path, then
// the reload. HyprlandState.userPermissions judges the recorder's report.
// Each stub `hl` function prints its call, so a row also shows that every
// call still reaches Hyprland's own function.
const RECORDER_STUB = `
calls = {}
local handlers = {}
hl = {
    bind = function() calls[#calls + 1] = "bind"; return { submap = "", modmask = 64, key = "F7", keycode = 0 } end,
    permission = function(rule) calls[#calls + 1] = "permission " .. tostring(rule.binary) end,
    config = function(tree)
        local groups = {}
        for group in pairs(tree) do groups[#groups + 1] = group end
        table.sort(groups)
        for _, group in ipairs(groups) do calls[#calls + 1] = "config " .. group end
    end,
    on = function(name, fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn) end
}
assert(load(LAYER, "@/state/hypr/vgs.lua", "t"))()
assert(load(USER, "@/h/.config/hypr/hyprland.lua", "t"))()
for _, fn in ipairs(handlers["config.reloaded"] or {}) do fn() end
for _, call in ipairs(calls) do print(call) end
local found, report = pcall(hl.__vgs_permissions.report)
print(found and report or "report failed: " .. tostring(report))
`;
function luaRecorder(layer, ownRules, userLines) {
    const layerText = ["hl.on(\"config.reloaded\", function()", ENFORCE, "end)"].concat(layer.userBindLines(), layer.permissionRecorderLines(), ownRules).join("\n");
    const userText = userLines.join("\n");
    if ((layerText + userText).includes("]==]")) throw new Error("recorder text holds the long-string end");
    const program = "LAYER = [==[\n" + layerText + "\n]==]\nUSER = [==[\n" + userText + "\n]==]\n" + RECORDER_STUB;
    const run = childProcess.spawnSync("lua", ["-"], { input: program, encoding: "utf8", timeout: 10000 });
    if (run.error) throw new Error("lua=" + (run.error.code === "ENOENT" ? "absent" : run.error.message));
    if (run.status !== 0) return { status: run.status, stderr: run.stderr.trim() };
    const out = run.stdout.split("\n").filter(line => line !== "");
    return { calls: out.slice(0, -1), record: load(stateFile).userPermissions(out[out.length - 1]) };
}

function verifyPermissionRecorder(layer, ownRules) {
    const at = line => ({ file: "/h/.config/hypr/hyprland.lua", line });
    const own = ownRules.map(rule => "permission " + /binary = "([^"]*)"/.exec(rule)[1]);
    // rows: [name, the user's lines, want calls after the layer's own, want record]
    const rows = [
        ["the layer's own rules and enforcement record nothing", ["hl.config({ general = { gaps_in = 5 } })"],
            ["config general", "config ecosystem"], { ok: true, present: true, rules: [], options: [] }],
        ["a user rule is recorded at its line", ["hl.config({ general = { gaps_in = 5 } })", "hl.permission({ binary = \"/usr/bin/grim\", type = \"screencopy\", mode = \"allow\" })"],
            ["config general", "permission /usr/bin/grim", "config ecosystem"], { ok: true, present: true, rules: [at(2)], options: [] }],
        ["both watched options are recorded with their values", ["hl.config({ ecosystem = { enforce_permissions = true }, misc = { name_vk_after_proc = false } })"],
            ["config ecosystem", "config misc", "config ecosystem"],
            { ok: true, present: true, rules: [], options: [Object.assign(at(1), { path: "ecosystem.enforce_permissions", value: true }), Object.assign(at(1), { path: "misc.name_vk_after_proc", value: false })] }],
        // The PERMISSIONS section of Hyprland 0.57.0's example/hyprland.lua.
        ["a commented rule records nothing", ["-- hl.config({ ecosystem = {", "--   enforce_permissions = true,", "-- } })",
            "-- hl.permission(\"/usr/(bin|local/bin)/grim\", \"screencopy\", \"allow\")"],
            ["config ecosystem"], { ok: true, present: true, rules: [], options: [] }]
    ];
    for (const [name, userLines, wantCalls, want] of rows) {
        const run = luaRecorder(layer, ownRules, userLines);
        same(run.calls === undefined ? run : [run.calls, run.record], [own.concat(wantCalls), want], "permission recorder: " + name);
    }
}

const shellText = fs.readFileSync(shellFile, "utf8");
verify(load(logicFile), load(configFile), load(layerFile), shellText);
verifyWindowShadows(load(layerFile));
verifyPermissions(load(layerFile));

function verifyTextKeyboard(layer) {
    const lines = layer.textKeyboardLines([{ textKeyboard: "acme-typing" }]);
    const result = childProcess.spawnSync("lua", ["-"], { encoding: "utf8", input: [
        'hl = { device = function(d) assert(d.name == "hl-virtual-keyboard-acme-typing" and d.keybinds == false and d.release_pressed_on_close == true) end }',
        ...lines,
        'assert(hl.__vgs_text_keyboards["hl-virtual-keyboard-acme-typing"])'
    ].join("\n") });
    assert.equal(result.status, 0, result.stderr);
}
verifyTextKeyboard(load(layerFile));
verifySameActionAliases(load(layerFile));
verifyDifferentActionAliases(load(layerFile));
verifyRefusedAliasMap(load(layerFile));
verifyMergeKeys(load(layerFile));

// HyprlandLayer.qml supplies the group bar's fill and caption to the
// Lua renderer. Catalog themes can lift the fill above or below its palette.
const themeJudge = load(path.join(__dirname, "..", "shell", "Commons", "ThemeLogic.js"));
const tokens = load(path.join(__dirname, "..", "shell", "Commons", "Tokens.js")).TOKENS;
const themeSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Commons", "Theme.qml"), "utf8");
const conversions = [...themeSource.matchAll(/^    function toColor\(text\) \{\n[\s\S]*?^    \}/gm)];
assert.equal(conversions.length, 1);
const toColor = vm.runInNewContext("(" + conversions[0][0] + ")");
const catalog = path.join(__dirname, "..", "themes", "catalog");
const catalogIndex = themeJudge.acceptCatalogIndex(tokens, fs.readFileSync(path.join(catalog, "index.json"), "utf8"));
assert.equal(catalogIndex.ok, true);
assert.ok(catalogIndex.entries.some(entry => entry.name === "catppuccin-latte"));
assert.ok(catalogIndex.entries.some(entry => entry.name === "last-horizon"));
// Theme.glass as Theme publishes it for theme VALUES: Glass.js resolved
// against the theme's mode, accent and motion scale, its window colour
// `#aarrggbb`.
const glassTable = load(path.join(__dirname, "..", "shell", "Commons", "Glass.js"));
function glassOf(values) {
    const result = themeJudge.acceptAppearance(glassTable.TOKENS, glassTable.LIGHT, values);
    assert.equal(result.ok, true);
    return { window: Object.assign({}, result.values.window, { shadowColor: toColor(result.values.window.shadowColor) }) };
}
// What HyprlandLayer.qml's FontMetrics reads for the terminal cell, here a
// 16 px font whose glyphs are 0.6 em wide on a 1.32 em line.
const TERMINAL_CELL = { averageCharacterWidth: 9.6, lineSpacing: 21.12 };
const APPEARANCE_CAPABILITIES = { hyprland: {
    layerGlassUserFailed: false,
    layerGlassRequest: { generation: 0, enabled: null },
    layerGlassPermission: { kind: "unread" },
    layerGlassUser: ""
} };
const APPEARANCE_ROOT = { layerGlassPermit: false };
function verifyStatusAppearance(source, layer = load(layerFile)) {
    const bindings = [...source.matchAll(/^    readonly property var themeAppearance: (\(\{[\s\S]*?^    \}\))/gm)];
    assert.equal(bindings.length, 1);
    for (const entry of catalogIndex.entries) {
        const result = themeJudge.accept(tokens, fs.readFileSync(path.join(catalog, entry.name, "theme.json"), "utf8"));
        assert.equal(result.ok, true);
        const published = Object.assign({}, result.values);
        for (const group of ["color", "palette"])
            published[group] = Object.fromEntries(Object.entries(result.values[group]).map(([key, value]) => [key, toColor(value)]));
        published.hyprland = Object.assign({}, result.values.hyprland, {
            shadow: Object.assign({}, result.values.hyprland.shadow, { color: toColor(result.values.hyprland.shadow.color) })
        });
        published.appearanceState = themeJudge.published(tokens, result, "").appearance;
        published.themeGlass = glassOf(result.values);
        published.glassStyle = themeJudge.glassStyle(published.appearanceState.values, result.values.scheme.mode);
        const appearance = vm.runInNewContext(bindings[0][1], { root: APPEARANCE_ROOT, Theme: published, terminalCell: TERMINAL_CELL, Capabilities: APPEARANCE_CAPABILITIES, Paths: { configHome: "/fixture/config" } });
        same(appearance.tuiCell, { width: 10, height: 22 }, `${entry.name}: the floating TUIs' cell is whole pixels`);
        const lines = layer.borderLines(appearance, entry.name, true).join("\n");
        assert.match(lines, /^\s+gradients = true,$/m);
        assertLockedTwins(lines.split("\n"), entry.name);
        const fills = [...lines.matchAll(/^\s+active = "rgba\(([0-9a-f]{8})\)",$/gm)];
        const captions = [...lines.matchAll(/^\s+text_color = "rgba\(([0-9a-f]{8})\)",$/gm)];
        assert.equal(fills.length, 1);
        assert.equal(captions.length, 1);
        const fill = themeJudge.parseColor("#" + fills[0][1]);
        const caption = themeJudge.parseColor("#" + captions[0][1]);
        assert.notEqual(fill, null);
        assert.notEqual(caption, null);
        const ratio = themeJudge.contrastRatio(caption, fill);
        assert.ok(ratio >= themeJudge.READABILITY_FLOOR, `${entry.name} group bar caption: ${ratio}`);
    }
}
const appearanceSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Core", "HyprlandLayer.qml"), "utf8");
verifyStatusAppearance(appearanceSource);
// Controls: a cell side handed to the layer as Qt measured it, a fraction.
for (const side of ["Math.ceil(terminalCell.averageCharacterWidth)", "Math.ceil(terminalCell.lineSpacing)"]) {
    assert.equal(appearanceSource.split(side).length, 2);
    assert.throws(() => verifyStatusAppearance(appearanceSource.replace(side, side.slice("Math.ceil(".length, -1))), { code: "ERR_ASSERTION" });
}

// The applied block the layer wrote for the shipped theme before
// Appearance values existed, byte for byte (main at 6210e945, vgs.themes'
// default switches: borders and radius on, motion off, highest scale 1.5).
// With no `appearance` key the layer writes it unchanged.
const VGS_APPLIED = [
    "-- Theme vgs: window, group and group bar borders.",
    "hl.config({",
    "    general = {",
    "        col = {",
    "            active_border = \"rgba(ff5a36ff)\",",
    "            inactive_border = \"rgba(292929ff)\",",
    "            nogroup_border_active = \"rgba(ff5a36ff)\",",
    "            nogroup_border = \"rgba(1c1c1cff)\",",
    "        },",
    "        border_size = 2,",
    "    },",
    "    group = {",
    "        col = {",
    "            border_active = \"rgba(ff5a36ff)\",",
    "            border_inactive = \"rgba(292929ff)\",",
    "            border_locked_active = \"rgba(ff5a36ff)\",",
    "            border_locked_inactive = \"rgba(292929ff)\",",
    "        },",
    "        groupbar = {",
    "            col = {",
    "                active = \"rgba(ff5a36ff)\",",
    "                inactive = \"rgba(101010ff)\",",
    "                locked_active = \"rgba(ff5a36ff)\",",
    "                locked_inactive = \"rgba(101010ff)\",",
    "            },",
    "            text_color = \"rgba(000000ff)\",",
    "            text_color_inactive = \"rgba(d7d7d9ff)\",",
    "            text_color_locked_active = \"rgba(000000ff)\",",
    "            text_color_locked_inactive = \"rgba(d7d7d9ff)\",",
    "            gradients = true,",
    "        },",
    "    },",
    "    decoration = {",
    "        shadow = {",
    "            color = \"rgba(0000008c)\",",
    "        },",
    "    },",
    "})",
    "-- Theme appearance: corner radius.",
    "-- Group tabs use the window radius times the highest monitor scale (1.5), bounded to 20.",
    "hl.config({",
    "    decoration = {",
    "        rounding = 0,",
    "        rounding_power = 2,",
    "    },",
    "    group = {",
    "        groupbar = {",
    "            rounding = 0,",
    "            gradient_rounding = 0,",
    "        },",
    "    },",
    "})"
];

// The user's Appearance values from shell.json to the layer: Theme's
// publication (ThemeLogic.published), HyprlandLayer.qml's themeAppearance
// binding over it, and the render, for the shipped theme.
function verifyAppearanceLayer(layer) {
    const binding = [...appearanceSource.matchAll(/^    readonly property var themeAppearance: (\(\{[\s\S]*?^    \}\))/gm)][0][1];
    const shipped = themeJudge.defaults(tokens);
    const render = (user, scale) => {
        const result = themeJudge.published(tokens, shipped, user === undefined ? "" : JSON.stringify(user));
        const published = Object.assign({}, result.values, { appearanceState: result.appearance, themeGlass: glassOf(result.values),
            glassStyle: themeJudge.glassStyle(result.appearance.values, result.values.scheme.mode) });
        for (const group of ["color", "palette"])
            published[group] = Object.fromEntries(Object.entries(result.values[group]).map(([key, value]) => [key, toColor(value)]));
        const glow = result.values.hyprland.glow;
        published.hyprland = Object.assign({}, result.values.hyprland, {
            shadow: { color: toColor(result.values.hyprland.shadow.color) },
            glow: Object.assign({}, glow, { color: toColor(glow.color), colorEnd: toColor(glow.colorEnd), inactive: toColor(glow.inactive) })
        });
        const gaps = { id: "vgs.themes", version: "0.1.0", binds: [], layerRules: [], appearance: { noGaps: { setting: "noWindowGaps", enabled: false } }, options: [], monitors: null, permissions: null, pads: null, padRefusals: [], unknownKeys: [] };
        return layer.render([gaps], vm.runInNewContext(binding, { root: APPEARANCE_ROOT, Theme: published, terminalCell: TERMINAL_CELL, Capabilities: APPEARANCE_CAPABILITIES, Paths: { configHome: "/fixture/config" } }), "vgs", scale === undefined ? 1.5 : scale, null, "", "");
    };
    const block = out => {
        const all = out.text.split("\n");
        return all.slice(all.indexOf("        -- Theme vgs: window, group and group bar borders."), all.indexOf("        for path, start in pairs(options.start) do")).map(line => line.slice(8));
    };
    const recorder = out => out.text.split("\n")[APPLIED_AT + 4];
    const shippedOut = render();
    same(block(shippedOut), VGS_APPLIED, "with no Appearance value the applied block is today's, byte for byte");
    assertLockedTwins(block(shippedOut), "vgs");
    same(recorder(shippedOut), "    for _, path in ipairs({ \"general.border_size\", \"decoration.rounding\" }) do options.start[path] = hl.get_config(path) end", "the recorder reads exactly the two written groups' options");
    assert.ok(shippedOut.text.split("\n").includes(UNWRITTEN.motion), "with no Appearance value the user's own animations stay");
    same(render({}).text, shippedOut.text, "an empty appearance key renders as none");
    // A user's corner radius: windows the base, group tabs half of it times
    // the highest scale, round(6 * 1.5) = 9.
    const rounded = block(render({ windowRadius: 12 }));
    same(rounded.filter(line => /rounding = |Group tabs/.test(line)), [
        "-- Group tabs use the group tab radius (6) times the highest monitor scale (1.5), bounded to 20.",
        "        rounding = 12,",
        "            rounding = 9,",
        "            gradient_rounding = 9,"
    ], "a user's corner radius reaches the windows and half of it the group tabs");
    same(render({ windowRadius: 12 }).appearance, [{ id: "", setting: "borderWidth", path: "general.border_size", value: 2 }, { id: "", setting: "windowRadius", path: "decoration.rounding", value: 12 }], "the layer reports the user's radius as written");
    same(block(render({ borderWidth: 5 })).filter(line => /border_size/.test(line)), ["        border_size = 5,"], "a user's border width reaches the border group");
    const ownRadius = render({ windowRadius: "hyprland" });
    same([block(ownRadius).some(line => /rounding/.test(line)), ownRadius.text.split("\n").includes(UNWRITTEN.radius), ownRadius.appearance.map(row => row.path), recorder(ownRadius)],
        [false, true, ["general.border_size"], "    for _, path in ipairs({ \"general.border_size\" }) do options.start[path] = hl.get_config(path) end"],
        "Use my Hyprland value for the radius writes no radius, names the member and records no radius");
    const ownBorders = render({ borderWidth: "hyprland" });
    same([block(ownBorders).some(line => /border_size|active_border|shadow/.test(line)), ownBorders.text.split("\n").includes(UNWRITTEN.borders)], [false, true], "Use my Hyprland value for the border writes no border, colour or shadow");
    const moving = block(render({ windowAnimations: true }));
    same(moving.filter(line => /animations = |leaf = "windows"/.test(line)), ["hl.config({ animations = { enabled = true } })", "hl.animation({ leaf = \"windows\", enabled = true, speed = 3.79, bezier = \"vgsEaseOutQuint\" })"], "window animations move with the theme's preset and scale");
    const snappy = block(render({ windowAnimations: true, motionStyle: "snappy", motionSpeed: 2 }));
    same(snappy.filter(line => /leaf = "windows"/.test(line)), ["hl.animation({ leaf = \"windows\", enabled = true, speed = 0.9, bezier = \"vgsSnappy\" })"], "Snappy at twice the speed: the snappy preset at half its time, 1.8 * 0.5");
    same(block(render({ windowAnimations: true, motion: false })).filter(line => /animations = /.test(line)), ["hl.config({ animations = { enabled = false } })"], "Motion off stills the windows the user moves with the shell");
    // Window glass from the shipped Glass.js: the tight shadow's colour,
    // alpha 0.45, round(114.75) = 115 = 0x73.
    const glassLines = out => block(out).filter(line => /active_opacity|inactive_opacity|^\s+size = |passes = |range = |render_power|color = "rgba\(00000073\)"/.test(line));
    const WINDOW_GLASS = ["        active_opacity = 0.92,", "        inactive_opacity = 0.86,", "            size = 8,", "            passes = 2,", "            range = 30,", "            render_power = 3,", "            color = \"rgba(00000073)\","];
    assert.ok(shippedOut.text.split("\n").includes(UNWRITTEN.glass), "with no Appearance value the user's own window decoration stays");
    same(glassLines(render({ glassSurfaces: { windows: "on" } })), WINDOW_GLASS, "the windows' own glass writes Glass.js's window values");
    same(glassLines(render({ glassSurfaces: { windows: "on", tooltips: "on", flyouts: "on", menus: "on", dialogs: "on", indicators: "on", clipboard: "on" } })), WINDOW_GLASS, "glass on everywhere writes window glass");
    // Glass on everywhere also blurs toplevel popups, the shell's own layers
    // and their popups, and the bar's popups alone, each below a pixel alpha
    // of 0.7, above the scrim's 0.6 and under the glass fill's 0.8; the
    // windows' own glass alone does none of it.
    const SURFACE_RULE = "hl.layer_rule({ name = \"vgs:glass\", match = { namespace = \"^vgs:(panel|menu|overlay|layer|edge|notice|dialog)$\" }, blur = true, blur_popups = true, ignore_alpha = 0.7 })";
    const BAR_RULE = "hl.layer_rule({ name = \"vgs:glass-bar\", match = { namespace = \"^vgs:bar$\" }, blur_popups = true, ignore_alpha = 0.7 })";
    const surfaceLines = out => block(out).filter(line => /popups/.test(line)).concat(out.text.split("\n").filter(line => /^hl\.layer_rule\(\{ name = "vgs:glass/.test(line)));
    same(surfaceLines(render({ glassSurfaces: { windows: "on", tooltips: "on", flyouts: "on", menus: "on", dialogs: "on", indicators: "on", clipboard: "on" } })), ["            popups = true,", "            popups_ignorealpha = 0.7,", SURFACE_RULE, BAR_RULE], "glass on everywhere blurs toplevel popups and, at the top level, the shell's own layers, their popups and the bar's popups");
    same(surfaceLines(render({ glassSurfaces: { windows: "on" } })), [], "the windows' own glass blurs no popup and no shell layer");
    same(surfaceLines(render({ glassEnabled: false, glassSurfaces: { windows: "on" } })), [], "glass off everywhere blurs no popup and no shell layer");
    const offEverywhere = render({ glassEnabled: false, glassSurfaces: { windows: "on" } });
    same([glassLines(offEverywhere), offEverywhere.text.split("\n").includes(UNWRITTEN.glass)], [[], true], "glass off everywhere leaves window decoration to the user, whatever the windows' own choice");
    // The shell's windows' opacity rule comes and goes with window glass.
    const shellOpacity = out => out.text.split("\n").filter(line => /vgs:window-glass/.test(line));
    for (const [values, want, label] of [[{ glassSurfaces: { windows: "on" } }, [APP_GLASS_SECTION[1]], "the windows' own glass"], [{ glassSurfaces: { windows: "on", tooltips: "on", flyouts: "on", menus: "on", dialogs: "on", indicators: "on", clipboard: "on" } }, [APP_GLASS_SECTION[1]], "glass on everywhere"], [undefined, [], "no Appearance value"], [{ glassEnabled: false, glassSurfaces: { windows: "on" } }, [], "glass off everywhere"]])
        same(shellOpacity(render(values)), want, label + ": the shell's windows' opacity rule");
    // Window glow from the shipped Tokens.js, written only while window
    // glass is: the vgs palette's background mixed toward its accent and
    // its foreground, and a transparent inactive colour.
    const glowLines = out => { const all = block(out); const at = all.indexOf("-- Theme appearance: window glow."); return at === -1 ? [] : all.slice(at, at + 12); };
    const WINDOW_GLOW = [
        "-- Theme appearance: window glow.",
        "hl.config({",
        "    decoration = {",
        "        glow = {",
        "            enabled = true,",
        "            range = 40,",
        "            render_power = 4,",
        "            color = { colors = { \"rgba(2e100aff)\", \"rgba(161616ff)\" }, angle = 90 },",
        "            color_inactive = \"rgba(00000000)\",",
        "        },",
        "    },",
        "})"
    ];
    same(glowLines(render({ glassSurfaces: { windows: "on" }, windowGlow: true })), WINDOW_GLOW, "the windows' glow writes Tokens.js's hyprland.glow values");
    same(glowLines(render({ glassSurfaces: { windows: "on", menus: "on" }, windowGlow: true })), WINDOW_GLOW, "glass on everywhere lets the windows' glow write");
    for (const user of [{ glassSurfaces: { windows: "on" } }, { windowGlow: true }, { glassEnabled: false, glassSurfaces: { windows: "on" }, windowGlow: true }]) {
        const out = render(user);
        same([glowLines(out), out.text.split("\n").includes(UNWRITTEN.glow), out.appearance.some(row => row.setting === "windowGlow")], [[], true, false], "no window glow is written, so the user's own glow stays: " + JSON.stringify(user));
    }
}
verifyAppearanceLayer(load(layerFile));
{
    const layer = load(layerFile);
    same(layer.ruleLine("vgs.dock", dockRule), 'hl.layer_rule({ name = "vgs.dock:dock", match = { namespace = "^vgs:dock$" }, blur = true, ignore_alpha = 0.7, no_anim = true })',
        "only the dock's layer disables compositor animation");
    assert.notEqual(layer.ruleKey(dockRule), layer.ruleKey({ ...dockRule, noAnimation: false }));
}
function verifyLayerGlass(layer) {
    const input = (enabled, load, permit) => Object.assign({}, theme, { layerGlass: enabled, layerGlassLoad: load, layerGlassPermit: permit, layerGlassUser: "test-user" });
    const render = (enabled, load, permit) => layer.render([], input(enabled, load, permit), "vgs", 1);
    for (const enabled of [undefined, false]) assert.doesNotMatch(render(enabled).text, /hyprglass/, "Off leaves no VGS plugin declaration");
    const on = render(true, true, true).text;
    const block = layer.layerGlassBlock(input(true, true, true)).lines.join("\n");
    const blockAt = on.indexOf(block);
    const callbackAt = on.indexOf('    hl.on("config.reloaded", function()\n');
    assert.ok(blockAt >= 0 && blockAt < callbackAt, "the emitted block runs during parsing before the general reload callback");
    const preparing = render(true, false, true).text;
    assert.doesNotMatch(preparing, /hl\.plugin\.load\(/, "a reload during preparation never loads a binary");
    assert.doesNotMatch(on, /hyprglass_enabled|hyprglass\.window|hyprglass\.preset/, "VGS never writes foreign tags or window presets");
    // Execute only the emitted block. The declaration-only loader and
    // explicit namespaces prove its calls, not Hyprland's native lifetime.
    const program = [[false, true, true], [true, false, true], [false, false, true], [true, true, false]].map(([present, permit, loading]) => `
do
    local declarations, callbacks, seen = {}, {}, {}
    local function module(prefix)
        return {
            config = function(value)
                assert(value.enabled == false and value.layers.enabled == true)
                seen[#seen + 1] = prefix .. "config"
            end,
            layer = function(namespace, value)
                assert(value.mask_mode == "contour" and value.preset == "glass")
                assert((namespace == "vgs:layer" and value.mask_threshold == 0.7)
                    or ((namespace == "vgs:layer-glass" or namespace == "vgs:overlay-glass" or namespace == "vgs:panel-glass") and value.mask_threshold == 0.04))
                seen[#seen + 1] = prefix .. "layer"
            end
        }
    end
    hl = {
        plugin = { load = function(path)
            assert(path == "/var/cache/hyprpm/test-user/HyprGlass/hyprglass.so")
            declarations[#declarations + 1] = path
        end },
        on = function(event, callback)
            assert(event == "config.reloaded")
            callbacks[#callbacks + 1] = callback
        end
    }
    ${present ? 'hl.plugin.hyprglass = module("parse-")' : ""}
    ${layer.layerGlassBlock(input(true, loading, permit)).lines.join("\n")}
    assert(#declarations == ${loading && (present || permit) ? 1 : 0})
    assert((hl.plugin.hyprglass ~= nil) == ${present})
    assert(table.concat(seen, ",") == "${present ? "parse-config,parse-layer,parse-layer,parse-layer,parse-layer" : ""}")
    assert(#callbacks == 1)
    seen = {}
    hl.plugin.hyprglass = module("reload-")
    callbacks[1]()
    callbacks[1]()
    assert(table.concat(seen, ",") == "reload-config,reload-layer,reload-layer,reload-layer,reload-layer,reload-config,reload-layer,reload-layer,reload-layer,reload-layer")
end`).join("\n");
    const run = childProcess.spawnSync("lua", ["-"], { input: program, encoding: "utf8", timeout: 10000,
        env: { PATH: process.env.PATH, VGS_TEST_RUN: "1" } });
    assert.ifError(run.error);
    assert.equal(run.status, 0, "layer-glass emitted declaration/configuration calls: " + run.stderr);
}
verifyLayerGlass(load(layerFile));
// The namespaces layer glass reaches follow the main switch and the style:
// off lists one namespace no surface uses, so no layer gets glass; Clear
// defines its preset and hands it to the material namespaces alone.
function verifyGlassNamespaces(layer) {
    const block = values => layer.layerGlassBlock(Object.assign({}, theme, { layerGlass: true, layerGlassLoad: true, layerGlassPermit: true, layerGlassUser: "test-user" }, values));
    const lines = values => block(values).lines.filter(line => /^        hg\.(layer|preset)\(/.test(line)).map(line => line.trim());
    const material = preset => ["vgs:layer-glass", "vgs:overlay-glass", "vgs:panel-glass"].map(namespace => 'hg.layer("' + namespace + '", { mask_mode = "contour", mask_threshold = 0.04, preset = "' + preset + '" })');
    const passive = 'hg.layer("vgs:layer", { mask_mode = "contour", mask_threshold = 0.7, preset = "glass" })';
    same(lines({ glassEnabled: true, glassStyle: "dark" }), [passive, ...material("glass")], "Dark: the passive layer and the material layers on the glass preset");
    same(lines({ glassEnabled: true, glassStyle: "light" }), [passive, ...material("glass")], "Light: the same namespaces");
    same(lines({ glassEnabled: true, glassStyle: "clear" }), ['hg.preset("vgs-clear", { inherits = "glass", brightness = 1, contrast = 1, saturation = 0.8, vibrancy = 0, adaptive_dim = 0.53, adaptive_boost = 0, noise_strength = 0, refraction_strength = 0.4, tint_color = 0xffffff00 })',
        passive, ...material("vgs-clear")], "Clear: its tone preset, on the material layers alone");
    same(lines({ glassEnabled: false, glassStyle: "clear" }), ['hg.layer("vgs:glass-off")'], "the main switch off lists no surface's namespace");
    same(block({ glassEnabled: false, glassStyle: "clear" }).application, null, "an excluded draw cannot be acknowledged");
    const text = block({ glassStyle: "clear" }).lines.join("\n") + "\n";
    for (const [label, files, reason] of [
        ["healthy", { wiring: "wired", activeConfig: true, sourcesClear: true, text }, ""],
        ["unwired", { wiring: "unwired", activeConfig: false, sourcesClear: false, text: null }, "wiring"],
        ["absent", { wiring: "absent", activeConfig: false, sourcesClear: false, text: null }, "wiring"],
        ["active config missing in reply", { wiring: "wired", sourcesClear: true, text }, "probe"],
        ["different config", { wiring: "wired", activeConfig: false, sourcesClear: true, text }, "active-config"],
        ["excluded", { wiring: "wired", activeConfig: true, sourcesClear: false, text }, "sources"],
        ["changed bytes", { wiring: "wired", activeConfig: true, sourcesClear: true, text: text.slice(0, -1) }, "layer-bytes"],
        ["missing bytes", { wiring: "wired", activeConfig: true, sourcesClear: true, text: null }, "layer-bytes"],
        ["unreadable", null, "probe"]
    ]) same(layer.layerGlassFilesReason(text, JSON.stringify(files)), reason, "layer-glass file evidence: " + label);
    same(layer.layerGlassFilesReason(text, "bad reply"), "probe", "malformed JSON cannot authorize Clear");
    const stockFiles = JSON.stringify({ wiring: "wired", activeConfig: "default", sourcesClear: true, text });
    same(layer.layerGlassFilesReason(text, stockFiles, false), "active-config", "the stock launch path alone cannot authorize Clear");
    same(layer.layerGlassFilesReason(text, stockFiles, true), "", "the stock path can authorize Clear with a current main-chunk witness");
    const linked = JSON.stringify({ wiring: "wired", activeConfig: "linked", sourcesClear: true, text });
    same(layer.layerGlassFilesReason(text, linked, true, true), "", "linked folder with matching main bytes");
    same(layer.layerGlassFilesReason(text, linked, true, false), "active-config", "retargeted folder");
    same(layer.layerGlassFilesReason(text, linked, false, true), "active-config", "alternate main chunk");
    const expected = "/config/hypr/hyprland.lua";
    for (const [label, args, selector] of [
        ["explicit default", ["--config", expected], expected],
        ["short explicit default", ["--watchdog-fd", "8", "-c", expected], expected],
        ["plain startup", [], ""],
        ["watchdog without a selector", ["--watchdog-fd", "8"], ""],
        ["alternate profile", ["--config", "/other/hyprland.lua"], "/other/hyprland.lua"],
        ["operand of another option", ["--locked-cmd", "--config", expected], null],
        ["missing path", ["--config"], null],
        ["conflicting paths", ["--config", expected, "-c", "/other/hyprland.lua"], null],
        ["safe mode", ["--safe-mode", "--config", expected], null]
    ]) same(layer.configArgument(args), selector, "config selector: " + label);
    // Clear's tone, transcribed from hyprglass's shader: white dims to
    // 255 * 0.47 = 119.85; black stays black; a mid grey under the curve's
    // start, 0.2, keeps its value; magenta keeps 80% of its colour.
    const toned = rgb => Object.values(layer.clearTone({ r: rgb[0], g: rgb[1], b: rgb[2], a: 1 })).slice(0, 3).map(c => Math.round(c * 1000) / 1000);
    same(toned([1, 1, 1]), [0.47, 0.47, 0.47], "white dims by the adaptive dim");
    same(toned([0, 0, 0]), [0, 0, 0], "black stays black");
    same(toned([0.2, 0.2, 0.2]), [0.2, 0.2, 0.2], "a dark grey is left");
    same(toned([1, 0, 1]), [0.84, 0.056, 0.84], "saturated magenta keeps 80% of its colour and dims a little");
}
verifyGlassNamespaces(load(layerFile));

function verifyClearMainSource(layer) {
    // The interpreter runs the main file from native code, just as the
    // pinned compositor does. The generated code must decide from the stack.
    const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "vgs-main-config-"));
    try {
        const folder = path.join(scratch, "hypr");
        const main = path.join(folder, "hyprland.lua");
        fs.mkdirSync(folder);
        const generated = path.join(scratch, "vgs.lua");
        fs.writeFileSync(generated, layer.userBindLines(main).join("\n"));
        fs.writeFileSync(main, `assert(pcall(dofile, arg[1]))\nprint(hl.__vgs_binds.report())\n`);
        for (const [label, content, proved] of [
            ["direct load", null, true],
            ["alternate main", "dofile(arg[2])\n", false],
            ["tail call hides alternate main", "return assert(loadfile(arg[2]))()\n", false],
            ["coroutine hides alternate main", "assert(coroutine.resume(coroutine.create(assert(loadfile(arg[2])))))\n", false]
        ]) {
            const script = content === null ? main : path.join(scratch, "alternate.lua");
            if (content !== null) fs.writeFileSync(script, content);
            const run = childProcess.spawnSync("lua", ["-e", "hl = {}", script, generated, main], {
                encoding: "utf8", timeout: 10000, env: { PATH: process.env.PATH, VGS_TEST_RUN: "1" }
            });
            assert.ifError(run.error);
            assert.equal(run.status, 0, "generated Lua reports the main config: " + run.stderr);
            same(run.stdout.trim().split("\n"), ["vgs-user-binds=[]", "vgs-main-config=" + proved, "vgs-main-match=" + proved], label);
        }
        fs.renameSync(folder, path.join(scratch, "first"));
        fs.symlinkSync("first", folder);
        fs.mkdirSync(path.join(scratch, "second"));
        fs.writeFileSync(path.join(scratch, "second", "hyprland.lua"), "-- changed\n");
        fs.symlinkSync("second", path.join(scratch, "next"));
        fs.writeFileSync(main, 'dofile(arg[1])\nprint(hl.__vgs_binds.report())\nassert(os.rename(arg[2], arg[3]))\nprint(hl.__vgs_binds.report())\nassert(os.remove(arg[3]))\nprint(hl.__vgs_binds.report())\n');
        const linked = childProcess.spawnSync("lua", ["-e", "hl = {}", main, generated, path.join(scratch, "next"), folder], {
            encoding: "utf8", timeout: 10000, env: { PATH: process.env.PATH, VGS_TEST_RUN: "1" }
        });
        assert.equal(linked.status, 0, linked.stderr);
        same(linked.stdout.trim().split("\n"), ["vgs-user-binds=[]", "vgs-main-config=true", "vgs-main-match=true",
            "vgs-user-binds=[]", "vgs-main-config=true", "vgs-main-match=false",
            "vgs-user-binds=[]", "vgs-main-config=true", "vgs-main-match=false"], "the same literal chunk after a linked folder moves or disappears");
    } finally {
        fs.rmSync(scratch, { recursive: true, force: true });
    }
}
verifyClearMainSource(load(layerFile));

const clearReloadReady = load(stateFile).clearReloadReady;
same(clearReloadReady({ revision: 5, acknowledged: false }, 6), false, "a reload event cannot authorize before the writer's own reply");
same(clearReloadReady({ revision: 5, acknowledged: true }, 5), false, "the writer's reply cannot authorize a stale reload revision");
same(clearReloadReady({ revision: 5, acknowledged: true }, 6), true, "both signs allow a non-mutating configerrors read");
function verifyLayerReadAdmission(layer) {
    let state = layer.initialState();
    const feed = (event, text) => {
        const decision = layer.step(state, event, text);
        state = decision.state;
        return decision.action;
    };
    const verifyReload = { type: "verifyReload" };
    for (const [event, text] of WIRED.slice(0, -1)) feed(event, text);
    same(layer.currentLayerReadyForRead(state, "T1"), false, "the writer is still probing");
    feed(probeWired, "T1");
    same(layer.currentLayerReadyForRead(state, "T1"), true, "a settled writer can read evidence from the compositor");
    same(layer.currentLayerReadyForRead(state, "T2"), false, "the writer's bytes must match the request");
    same(feed(verifyReload, "T2"), "none", "verification cannot reload different bytes");
    feed(trialOn, "T1");
    same(layer.currentLayerReadyForRead(state, "T1"), false, "a held writer cannot start confirmation");
    same(feed(verifyReload, "T1"), "none", "verification leaves a held writer alone");
    feed(trialOff, "T1");
    same(feed(verifyReload, "T1"), "reload", "verification reloads the settled layer without a write");
    same(feed(verifyReload, "T1"), "none", "verification cannot start a second reload in flight");
    same(feed(reloaded, "T1"), "none", "a completed verification owes no further reload");
    for (const [event, text, ready] of [
        [render, "T2", false],
        [mkdirOk, "T2", false],
        [trialOn, "T2", false],
        [saved, "T2", false],
        [trialOff, "T2", false],
        [reloaded, "T2", true]
    ]) {
        feed(event, text);
        same(layer.currentLayerReadyForRead(state, text), ready, "replacement layer read admission at " + event.type);
    }
}
verifyLayerReadAdmission(load(layerFile));
for (const [member, row] of Object.entries(themeJudge.APPEARANCE).filter(([, row]) => row.hyprland !== undefined))
    same(load(layerFile).APPEARANCE_PATHS[row.hyprland].member, member, "the layer names the member ThemeLogic gives group " + row.hyprland);
// Control: a caption drawn in its fill's own colour.
const captionNeedle = "onAccent: Theme.color.onAccent,";
assert.equal(appearanceSource.split(captionNeedle).length, 2);
assert.throws(() => verifyStatusAppearance(appearanceSource.replace(captionNeedle, "onAccent: Theme.palette.accent,")), { code: "ERR_ASSERTION" });

// Each control removes one rule from a copy of one file and keeps the text
// around it. The suite must fail on every copy.
const CONTROLS = [
    [layerFile, "different on-disk bytes cannot be confirmed", 'state.reloadOwed === "" && state.failure === "" && state.onDisk === text;', 'state.reloadOwed === "" && state.failure === "";', verifyLayerReadAdmission],
    [layerFile, "preparation withholds the loader", "theme.layerGlassLoad === false ? [] :", "false ? [] :", verifyLayerGlass],
    [layerFile, "layer glass precedes the reload commit", "].concat(layerGlass.lines, appliedLines(applied, paths), lines);", "].concat(appliedLines(applied.concat(layerGlass.lines), paths), lines);", verifyLayerGlass],
    [layerFile, "layer glass retains its declaration with a namespace", "if hl.plugin.hyprglass or ", "if not hl.plugin.hyprglass and ", verifyLayerGlass],
    [layerFile, "layer glass reseeds the reload queue", "hl.on(\"config.reloaded\", configure)", "hl.on(\"config.reloaded\", function() end)", verifyLayerGlass],
    [layerFile, "layer glass requires the running config", 'files.activeConfig === "default" && activeDefaultConfig === true', 'files.activeConfig === "default"', verifyGlassNamespaces],
    [layerFile, "layer glass refuses an exclusion", 'if (!files.sourcesClear) return "sources";', 'if (false) return "sources";', verifyGlassNamespaces],
    [layerFile, "layer glass can confirm healthy files", 'if (files.wiring !== "wired") return "probe";', 'if (true) return "probe";', verifyGlassNamespaces],
    [layerFile, "layer glass verifies the outer main source", String.raw`if info.what ~= \"C\" then mainSource = info.what == \"main\" and info.source or nil end`, String.raw`if info.what == \"main\" and mainSource == nil then mainSource = info.source end`, verifyClearMainSource],
    [layerFile, "layer glass keeps windows globally disabled", "hg.config({ enabled = false, layers = { enabled = true } })", "hg.config({ enabled = true, layers = { enabled = true } })", verifyLayerGlass],
    [logicFile, "HDR no-capable veto", 'value = value === true && (outputs || []).some(function (output) { return output.hdrCandidate; }) ? 1 : 0;', 'value = value === true ? 1 : 0;'],
    [logicFile, "HDR core off before first choice", 'if (!set && optionRow.hdr !== true) return;', 'if (!set) return;'],
    [logicFile, "HDR on uses mode one", 'value = value === true && (outputs || []).some(function (output) { return output.hdrCandidate; }) ? 1 : 0;', 'value = value === true && (outputs || []).some(function (output) { return output.hdrCandidate; }) ? 2 : 0;'],
    [layerFile, "core withholds section shortcut keys", 'if (phase === "core") return { kind: "withheld", bind: bind, global: global };', 'if (false) return { kind: "withheld", bind: bind, global: global };', verifyCorePhase],
    [layerFile, "same-action Mute alias merge", 'if (physical !== undefined) entry.kind = "merged";', 'if (false) entry.kind = "merged";', verifySameActionAliases],
    [layerFile, "different actions retain main ownership", 'other.global === entry.global', 'true', verifyDifferentActionAliases],
    [layerFile, "only merge pairs hold admission", "if (!group.some(isPhysicalKey) || group.every(isPhysicalKey)) return;", "if (false) return;", verifyMergeKeys],
    [layerFile, "custom-map preservation rejects a planted refusal", 'return { kind: "unresolved", identities: null, error: answer.error };', 'return { kind: "failed", error: answer.error };', verifyRefusedAliasMap],
    [logicFile, "hyprland is a manifest key", "\"appearance\", \"hyprland\", ", "\"appearance\", "],
    [configFile, "key parts upper case", "return part.trim().toUpperCase();", "return part.trim();"],
    [configFile, "modifier order", "var ordered = HYPRLAND_MODIFIERS.filter(function (mod) { return mods.indexOf(mod) !== -1; });", "var ordered = mods;"],
    [configFile, "key string", "if (typeof text !== \"string\")\n        return { ok: false, error: \"must be a string", "if (false)\n        return { ok: false, error: \"must be a string"],
    [configFile, "key empty part", "if (parts.some(function (part) { return part.length === 0; }))", "if (false)"],
    [configFile, "key not a modifier", "if (HYPRLAND_MODIFIERS.indexOf(name) !== -1)\n        return", "if (false)\n        return"],
    [configFile, "key name", "if (!HYPRLAND_KEY_NAME.test(name))", "if (false)"],
    [configFile, "known modifier", "if (HYPRLAND_MODIFIERS.indexOf(mods[i]) === -1)", "if (false)"],
    [configFile, "modifier once", "if (mods.indexOf(mods[i]) !== i)", "if (false)"],
    [logicFile, "hyprland object", "if (!isPlainObject(hyprland))", "if (false)"],
    [logicFile, "hyprland keys", "if (HYPRLAND_KEYS.indexOf(keys[u]) === -1)", "if (false)"],
    [logicFile, "binds list", "if (!Array.isArray(binds))", "if (false)"],
    [logicFile, "rules list", "if (!Array.isArray(rules))", "if (false)"],
    [logicFile, "declares something", "if (binds.length === 0 && rules.length === 0 && appearance === undefined && options === undefined && hyprland.pads === undefined && monitors === undefined && hyprland.permissions === undefined && hyprland.shadows === undefined && hyprland.textKeyboard === undefined)", "if (false)"],
    [logicFile, "binds need shortcut", "if (binds.length > 0 && capabilities.indexOf(\"shortcut\") === -1)", "if (false)"],
    [logicFile, "bind object", "if (!isPlainObject(bind))", "if (false)"],
    [logicFile, "bind keys", "if (HYPRLAND_BIND_KEYS.indexOf(bindKeys[k]) === -1)", "if (false)"],
    [logicFile, "shortcut name", "if (typeof bind.shortcut !== \"string\" || !ConfigLogic.NAME_PATTERN.test(bind.shortcut))", "if (typeof bind.shortcut !== \"string\")"],
    [logicFile, "shortcut once", "if (shortcuts.indexOf(bind.shortcut) !== -1)", "if (false)"],
    [logicFile, "hold boolean", "if (bind.hold !== undefined && typeof bind.hold !== \"boolean\")", "if (false)"],
    [logicFile, "tap boolean", "if (bind.tap !== undefined && typeof bind.tap !== \"boolean\")", "if (false)"],
    [logicFile, "tap excludes hold", "if (bind.tap === true && bind.hold === true)", "if (false)"],
    [logicFile, "tap manifest key is lone", "if (bind.tap === true && ConfigLogic.keyHasModifiers(values[v]))\n                return keyAt + \" \" + values[v] + \" must be a lone key for tap\";", "if (false)\n                return keyAt + \" \" + values[v] + \" must be a lone key for tap\";"],
    [logicFile, "hold retained", "if (bind.hold === true) result.hold = true;", "if (false) result.hold = true;"],
    [logicFile, "tap retained", "if (bind.tap === true) result.tap = true;", "if (false) result.tap = true;"],
    [layerFile, "hold release emitted", "return entry.bind.hold === true ? releaseShortcutName", "return false ? releaseShortcutName"],
    [layerFile, "release ignores live modifiers", "release = true, non_consuming = true, transparent = true, ignore_mods = true", "release = true, non_consuming = true, transparent = true, ignore_mods = false"],
    [layerFile, "release does not consume input", "release = true, non_consuming = true, transparent = true, ignore_mods = true", "release = true, non_consuming = false, transparent = true, ignore_mods = true"],
    [layerFile, "release is not shadowed", "release = true, non_consuming = true, transparent = true, ignore_mods = true", "release = true, non_consuming = true, transparent = false, ignore_mods = true"],
    [layerFile, "release runs on key up", "release = true, non_consuming = true, transparent = true, ignore_mods = true", "release = false, non_consuming = true, transparent = true, ignore_mods = true"],
    [logicFile, "bind key judged", "if (keyBad !== \"\")\n            return keyBad;", "if (false)\n            return keyBad;"],
    [logicFile, "key once", "if (boundKeys.indexOf(values[v]) !== -1)", "if (false)"],
    [logicFile, "each default list member judged", "for (var v = 0; v < values.length; v++) {", "for (var v = 0; v < Math.min(values.length, 1); v++) {"],
    [logicFile, "rule object", "if (!isPlainObject(rule))\n            return where + \" must be an object\";", "if (false)\n            return where + \" must be an object\";"],
    [logicFile, "rule keys", "if (HYPRLAND_RULE_KEYS.indexOf(ruleKeys[q]) === -1)", "if (false)"],
    [logicFile, "namespace anchored", "var HYPRLAND_NAMESPACE = /^\\^vgs:[a-z][a-z0-9-]*\\$$/;", "var HYPRLAND_NAMESPACE = /vgshell:/;"],
    [logicFile, "namespace once", "if (namespaces.indexOf(rule.namespace) !== -1)", "if (false)"],
    [logicFile, "rule has an effect", "if (rule.blur === undefined && rule.ignoreAlpha === undefined && rule.noAnimation === undefined)", "if (false)"],
    [logicFile, "blur boolean", "if (rule.blur !== undefined && typeof rule.blur !== \"boolean\")", "if (false)"],
    [logicFile, "ignoreAlpha range", "rule.ignoreAlpha < 0 || rule.ignoreAlpha > 1))", "false))"],
    [logicFile, "appearance object", "if (!isPlainObject(appearance) || Object.keys(appearance).length === 0)", "if (false)"],
    [logicFile, "appearance needs theme", "if (capabilities.indexOf(\"theme\") === -1)", "if (false)"],
    [logicFile, "appearance known group", "if (HYPRLAND_APPEARANCE_GROUPS.indexOf(group) === -1)", "if (false)"],
    [logicFile, "appearance schema key", "if (!hasOwn(schema, setting))", "if (false)"],
    [logicFile, "appearance boolean setting", "if (schema[setting].type !== \"boolean\")", "if (false)"],
    [logicFile, "keys setting reserved", "if (hasOwn(settings, \"keys\"))", "if (false)"],
    [logicFile, "manifest keys normalised", "var result = { shortcut: bind.shortcut, key: keyRowValue(bind.key) };", "var result = { shortcut: bind.shortcut, key: bind.key };"],
    [logicFile, "a one-key default list is one key", "var result = { shortcut: bind.shortcut, key: keyRowValue(bind.key) };", "var result = { shortcut: bind.shortcut, key: Array.isArray(bind.key) ? keyValues(bind.key) : keyRowValue(bind.key) };"],
    [configFile, "config keys judged", "if (config.plugins[p].keys !== undefined && (bad = keysError(", "if (false && (bad = keysError("],
    [configFile, "keys object", "if (!isPlainObject(keys))\n        return at + \" must be an object\";", "if (false)\n        return at + \" must be an object\";"],
    [configFile, "keys names", "if (!NAME_PATTERN.test(names[i]))", "if (false)"],
    [configFile, "keys null unbinds", "if (keys[names[i]] === null)\n            continue;", "if (false)\n            continue;"],
    [configFile, "keys values", "if (!key.ok)\n            return itemAt + \" \" + key.error;", "if (false)\n            return itemAt + \" \" + key.error;"],
    [configFile, "keys empty lists", "if (Array.isArray(value) && value.length === 0)\n        return at + \" must not be an empty list\";", "if (false)\n        return at + \" must not be an empty list\";"],
    [logicFile, "keys no setting", "return copyEntrySettings(clone(out), pluginRow(config, manifest.id), manifest, false);", "return copyEntrySettings(clone(out), pluginRow(config, manifest.id), manifest, true);"],
    [logicFile, "row key wins", "var given = hasOwn(keys, bind.shortcut) ? keys[bind.shortcut] : bind.key;", "var given = bind.key;"],
    [logicFile, "null unbinds", "var given = hasOwn(keys, bind.shortcut) ? keys[bind.shortcut] : bind.key;", "var given = hasOwn(keys, bind.shortcut) && keys[bind.shortcut] !== null ? keys[bind.shortcut] : bind.key;"],
    [logicFile, "key lists expand to binds", "keyValues(given).forEach(function (value) {", "[keyValues(given)[0]].forEach(function (value) {"],
    [logicFile, "row key normalised", "var result = Object.assign({}, bind, { key: key.key });", "var result = Object.assign({}, bind, { key: keys[bind.shortcut] });"],
    [logicFile, "tap override key is refused", "if (bind.tap === true && ConfigLogic.keyHasModifiers(key.key))\n                result.error = \"tap key must be a lone key with no modifiers\";", "if (false)\n                result.error = \"tap key must be a lone key with no modifiers\";"],
    [logicFile, "unknown keys", "return names.indexOf(name) === -1 && !Pads.isPadShortcut(declared, name, ConfigLogic.NAME_PATTERN); }).sort()", "return false; }).sort()"],
    [logicFile, "appearance setting resolved", "appearance[group] = { setting: setting, enabled: settings[setting] === true };", "appearance[group] = { setting: setting, enabled: true };"],
    [layerFile, "sections by id", "var rows = sections.slice().sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; }).map(", "var rows = sections.slice().map("],
    [layerFile, "empty section unwritten", "if (section.binds.length === 0 && section.layerRules.length === 0 && !Array.isArray(section.pads)) return;", ""],
    [layerFile, "first id keeps a key", "if (held[bind.key] !== undefined) {", "if (false) {"],
    [layerFile, "unbound bind", "if (bind.key === null) return { kind: \"unbound\"", "if (false) return { kind: \"unbound\""],
    [layerFile, "refused bind", "if (bind.error !== undefined) return { kind: \"refused\"", "if (false) return { kind: \"refused\""],
    [configFile, "keycode grammar", "/^CODE:[0-9]+$/", "/^CODE:.+$/"],
    [configFile, "keycode uint32", " && Number(name.slice(5)) <= 4294967295", ""],
    [configFile, "keycode lower-case prefix", 'name = "code:" + String(Number(name.slice(5)));', 'name = "CODE:" + String(Number(name.slice(5)));'],
    [configFile, "keycode leading zeros", 'String(Number(name.slice(5)))', 'name.slice(5)'],
    [layerFile, "shortcut read respects conflicts", 'if (entry.kind === "bound" && keys[row.section.id][entry.bind.shortcut] === null)', 'if ((entry.kind === "bound" || entry.kind === "skipped") && keys[row.section.id][entry.bind.shortcut] === null)'],
    [layerFile, "shortcut read keeps the first key", 'if (entry.kind === "bound" && keys[row.section.id][entry.bind.shortcut] === null)', 'if (entry.kind === "bound")'],
    [layerFile, "shortcut map has no inherited names", 'Object.assign(Object.create(null), resolved === null ? {} : resolved.keys[id] || {})', 'Object.assign({}, resolved === null ? {} : resolved.keys[id] || {})'],
    [layerFile, "tap tracker emitted", "if (tapTrackerWanted(plan)) lines = lines.concat([\"\"], tapTrackerLines());", "if (false) lines = lines.concat([\"\"], tapTrackerLines());"],
    [layerFile, "tap bind gates", "function() hl.__vgs_tap.gate = \\\"\" + global + \"\\\" end", "hl.dsp.global(\\\"\" + global + \"\\\")"],
    [layerFile, "tap bind is non-consuming", "function() hl.__vgs_tap.gate = \\\"\" + global + \"\\\" end, { description = \\\"\" + global + \"\\\", non_consuming = true, transparent = true, ignore_mods = true", "function() hl.__vgs_tap.gate = \\\"\" + global + \"\\\" end, { description = \\\"\" + global + \"\\\", non_consuming = false, transparent = true, ignore_mods = true"],
    [layerFile, "tap press disarms chords", " else tap.armed = nil end", " end"],
    [layerFile, "tap arms only a lone press", "if next(tap.held) == nil then", "if true then"],
    [layerFile, "tap checks repeat delay", "ms - armed.ms < hl.get_config(\\\"input.repeat_delay\\\")", "true"],
    [layerFile, "identical rule once", "if (written[key] !== undefined) {", "if (false) {"],
    [layerFile, "rule effects compared", "return JSON.stringify([rule.namespace, rule.blur", "return JSON.stringify([rule.namespace]); ([rule.namespace, rule.blur"],
    [layerFile, "comment text", "return String(text).replace(/[^\\x20-\\x7e]/g, \"?\");", "return String(text);"],
    [layerFile, "colour order", "return \"rgba(\" + value.slice(3, 9) + value.slice(1, 3) + \")\";", "return \"rgba(\" + value.slice(1, 9) + \")\";"],
    [layerFile, "colour judged", "if (typeof value !== \"string\" || !/^#[0-9a-fA-F]{8}$/.test(value))", "if (false)"],
    [layerFile, "bind keys spaced", "return key.split(\"+\").join(\" + \");", "return key;"],
    [layerFile, "border size written", "tree.general.border_size = theme.hyprland.border.size;", "tree.general.border_size = 2;"],
    [layerFile, "shadow colour written", "tree.decoration = { shadow: { color: hyprColour(\"hyprland.shadow.color\", theme.hyprland.shadow.color) } };", "tree.decoration = { shadow: { color: hyprColour(\"hyprland.shadow.color\", theme.colours.border) } };"],
    [layerFile, "tiled and floating shadow switches are independent", "+ !values[kind]", "+ !values.tiled", verifyWindowShadows],
    [layerFile, "groupbar radius scaled", "var groupbar = boundedWhole(groupRadius * scale, 0, 20);", "var groupbar = groupRadius;"],
    [layerFile, "group tabs read their own radius", "var groupRadius = theme.hyprland.window.groupRadius;", "var groupRadius = radius;"],
    [layerFile, "the theme's groups gate the applied groups", "if (!theme.groups[group]) {", "if (false) {"],
    [layerFile, "an unwritten group is a comment", "groups.push(unwrittenGroupLine(group), \"\");", "groups.push(\"\");"],
    [layerFile, "the recorder reads the written groups' options", "var paths = options.written.concat(appearance).filter(", "var paths = options.written.filter("],
    [layerFile, "a written group reports its option", "appearance.push({ id: \"\", setting: APPEARANCE_PATHS[group].member, path: APPEARANCE_PATHS[group].path, value: appearanceValue(group, theme) });", ""],
    [layerFile, "window glass is an applied group", "var APPLIED_GROUPS = [\"borders\", \"radius\", \"motion\", \"glass\", \"glow\"];", "var APPLIED_GROUPS = [\"borders\", \"radius\", \"motion\", \"glow\"];"],
    [layerFile, "window glass reads its active opacity as a float", "glass: { path: \"decoration.active_opacity\", type: \"float\", member: \"glassSurfaces\" }", "glass: { path: \"decoration.active_opacity\", type: \"int\", member: \"glassSurfaces\" }"],
    [layerFile, "window glass reads its active opacity", "glass: { path: \"decoration.active_opacity\", type: \"float\", member: \"glassSurfaces\" }", "glass: { path: \"decoration.blur.enabled\", type: \"float\", member: \"glassSurfaces\" }"],
    [layerFile, "window glass writes the inactive opacity", "\"        inactive_opacity = \" + luaNumber(glass.inactiveOpacity) + \",\",", "\"        inactive_opacity = \" + luaNumber(glass.opacity) + \",\","],
    [layerFile, "window glass writes its own shadow colour", "hyprColour(\"glass.window.shadowColor\", glass.shadowColor)", "hyprColour(\"hyprland.shadow.color\", theme.hyprland.shadow.color)"],
    [layerFile, "window glass enables the blur", "\"            enabled = true,\",\n        \"            size = \"", "\"            enabled = false,\",\n        \"            size = \""],
    [layerFile, "a written glass group reports the opacity it wrote", "case \"glass\": return theme.glass.opacity;", "case \"glass\": return theme.glass.inactiveOpacity;"],
    [layerFile, "window glow is an applied group", "var APPLIED_GROUPS = [\"borders\", \"radius\", \"motion\", \"glass\", \"glow\"];", "var APPLIED_GROUPS = [\"borders\", \"radius\", \"motion\", \"glass\"];"],
    [layerFile, "window glow follows window glass", "var APPLIED_GROUPS = [\"borders\", \"radius\", \"motion\", \"glass\", \"glow\"];", "var APPLIED_GROUPS = [\"borders\", \"radius\", \"motion\", \"glow\", \"glass\"];"],
    [layerFile, "glass on everywhere blurs popups", "if (surfaces)\n        lines.push(\"            popups = true,\"", "if (false)\n        lines.push(\"            popups = true,\""],
    [layerFile, "glass on everywhere blurs the shell's layers", "if (theme.groups.surfaceBlur === true) lines", "if (false) lines"],
    [layerFile, "window glass holds the shell's windows opaque", "    if (glass)\n        lines.push(", "    if (false)\n        lines.push("],
    [layerFile, "the shell's windows stay opaque without window glass", "    if (glass)\n        lines.push(", "    if (true)\n        lines.push("],
    [layerFile, "the shell's opacity is absolute", "opacity = \\\"1 override 1 override\\\"", "opacity = \\\"1 1\\\""],
    [layerFile, "the windows' own glass blurs no shell layer", "if (theme.groups.surfaceBlur === true) lines", "if (theme.groups.glass) lines"],
    [layerFile, "the windows' own glass leaves popups and shell layers", "var surfaces = theme.groups.surfaceBlur === true;", "var surfaces = true;"],
    [layerFile, "the shell's layers blur their popups", "blur = true, blur_popups = true, \" + alpha", "blur = true, \" + alpha"],
    [layerFile, "the bar's popups take the blur", "        \"hl.layer_rule({ name = \\\"vgs:glass-bar\\\"", "        \"-- hl.layer_rule({ name = \\\"vgs:glass-bar\\\""],
    [layerFile, "the bar itself takes no blur", "\"\\\" }, blur_popups = true, \" + alpha", "\"\\\" }, blur = true, blur_popups = true, \" + alpha"],
    [layerFile, "the bar rule matches the bar alone", "popupsOnly: \"^vgs:bar$\"", "popupsOnly: \"^vgs:(bar|panel)$\""],
    [layerFile, "the blur ignores pixels at the scrim's alpha", "ignoreAlpha: 0.7 };", "ignoreAlpha: 0.6 };"],
    [layerFile, "window glow reads its switch as a bool", "glow: { path: \"decoration.glow.enabled\", type: \"bool\", member: \"windowGlow\" }", "glow: { path: \"decoration.glow.enabled\", type: \"int\", member: \"windowGlow\" }"],
    [layerFile, "window glow reads its switch", "glow: { path: \"decoration.glow.enabled\", type: \"bool\", member: \"windowGlow\" }", "glow: { path: \"decoration.glow.range\", type: \"bool\", member: \"windowGlow\" }"],
    [layerFile, "window glow enables the glow", "\"            enabled = true,\",\n        \"            range = \" + luaNumber(glow.range)", "\"            enabled = false,\",\n        \"            range = \" + luaNumber(glow.range)"],
    [layerFile, "window glow writes its range", "\"            range = \" + luaNumber(glow.range) + \",\",", "\"            range = \" + luaNumber(glow.renderPower) + \",\","],
    [layerFile, "window glow writes its render power", "\"            render_power = \" + luaNumber(glow.renderPower) + \",\",", "\"            render_power = 3,\","],
    [layerFile, "window glow ends its gradient on its own colour", "hyprColour(\"hyprland.glow.colorEnd\", glow.colorEnd)", "hyprColour(\"hyprland.glow.colorEnd\", glow.color)"],
    [layerFile, "window glow writes its angle", "angle = \" + luaNumber(glow.angle)", "angle = \" + luaNumber(90)"],
    [layerFile, "window glow writes its inactive colour", "hyprColour(\"hyprland.glow.inactive\", glow.inactive)", "hyprColour(\"hyprland.glow.inactive\", glow.color)"],
    [layerFile, "a written glow group reports its switch on", "case \"glow\": return true;", "case \"glow\": return false;"],
    [layerFile, "a written motion group reports whether it moves", "case \"motion\": return !(theme.motionScale === 0 || theme.hyprland.motion.preset === \"none\");", "case \"motion\": return true;"],
    [layerFile, "a group names the member that decides it", "radius: { path: \"decoration.rounding\", type: \"int\", member: \"windowRadius\" },", "radius: { path: \"decoration.rounding\", type: \"int\", member: \"cornerRadius\" },"],
    [layerFile, "motion scale zero disables", "if (scale === 0 || preset === \"none\")", "if (preset === \"none\")"],
    [layerFile, "motion speed scales", "var speed = Math.max(0.01, animation.speed * scale);", "var speed = Math.max(0.01, animation.speed);"],
    [layerFile, "smooth motion preset", "    smooth: {\n        curves: {", "    silky: {\n        curves: {"],
    [layerFile, "no window gaps defaults off", "var APPEARANCE_DEFAULTS = { noGaps: false };", "var APPEARANCE_DEFAULTS = { noGaps: true };"],
    [layerFile, "no window gaps is an appearance group", "var APPEARANCE_GROUPS = [\"noGaps\"];", "var APPEARANCE_GROUPS = [];"],
    [layerFile, "no window gaps is written while on", "if (switches.groups.noGaps.enabled) groups = groups.concat(noGapsLines());", "if (false) groups = groups.concat(noGapsLines());"],
    [layerFile, "zero gaps are a workspace rule", "\"hl.workspace_rule({ workspace = \\\"\\\", gaps_in = 0, gaps_out = 0 })\"", "\"hl.config({ general = { gaps_in = 0, gaps_out = 0 } })\""],
    [layerFile, "the gap rule matches every workspace", "workspace = \\\"\\\", gaps_in", "workspace = \\\"s[false]\\\", gaps_in"],
    [layerFile, "appearance owner sorted", "}).sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });", "});"],
    [layerFile, "floating TUI rules written", "[\"\"], tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size), [\"\"], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));", "[\"\"], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));"],
    [layerFile, "floating TUI rules after appearance", "var lines = [\"\"].concat(groups, [\"\"], tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size), [\"\"], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));", "var lines = [\"\"].concat(tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size), [\"\"], groups, [\"\"], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));"],
    [layerFile, "floating TUI width keeps the gutter", "var across = luaNumber(2 * tuiMargin(margins, \"gutter\"));", "var across = luaNumber(0 * tuiMargin(margins, \"gutter\"));"],
    [layerFile, "floating TUI height keeps the bar", "var down = luaNumber(tuiMargin(margins, \"bar\") + 2 * tuiMargin(margins, \"gutter\"));", "var down = luaNumber(0 * tuiMargin(margins, \"bar\") + 2 * tuiMargin(margins, \"gutter\"));"],
    [layerFile, "floating TUI size is clamped", "return \"\\\"min(max(\" + axis + \"*\" + luaNumber(share) + \",\" + floor + \"),max(\" + axis + \"-\" + margin + \",min(\" + floor + \",\" + axis + \"-\" + hard + \")))\\\"\";", "return \"\\\"max(\" + axis + \"*\" + luaNumber(share) + \",\" + floor + \")\\\"\";"],
    [layerFile, "floating TUI cells over the gutters take them", "\"),max(\" + axis + \"-\" + margin + \",min(\" + floor + \",\" + axis + \"-\" + hard + \")))\\\"\";", "\"),\" + axis + \"-\" + margin + \")\\\"\";"],
    [layerFile, "floating TUI cells take no more than the gutters", "\",min(\" + floor + \",\" + axis + \"-\" + hard + \")))\\\"\";", "\",\" + floor + \"))\\\"\";"],
    [layerFile, "floating TUI height never gives up the bar", "var keptDown = luaNumber(tuiMargin(margins, \"bar\") + 2 * border);", "var keptDown = luaNumber(2 * border);"],
    [layerFile, "floating TUI width gives up both gutters", "tuiCell(cell, \"width\"), across, keptAcross);", "tuiCell(cell, \"width\"), across, across);"],
    [layerFile, "floating TUI width keeps its border on the output", "var keptAcross = luaNumber(2 * border);", "var keptAcross = \"0\";"],
    [layerFile, "floating TUI height keeps its border off the bar", "var keptDown = luaNumber(tuiMargin(margins, \"bar\") + 2 * border);", "var keptDown = luaNumber(tuiMargin(margins, \"bar\"));"],
    [layerFile, "floating TUI border is the theme's", "theme.tuiCell, theme.hyprland.border.size)", "theme.tuiCell, 2)"],
    [layerFile, "floating TUI sizes are no fixed pixels", "        var width = tuiLength(\"monitor_w\", row.widthShare, row.columns + TUI_PADDING.columns, tuiCell(cell, \"width\"), across, keptAcross);\n        var height = tuiLength(\"monitor_h\", row.heightShare, row.rows + TUI_PADDING.rows, tuiCell(cell, \"height\"), down, keptDown);\n", "        var fixed = { \"default\": [875, 600], wide: [1200, 720], tall: [875, 900] }[size];\n        var width = \"\\\"min(\" + fixed[0] + \",monitor_w-\" + across + \")\\\"\";\n        var height = \"\\\"min(\" + fixed[1] + \",monitor_h-\" + down + \")\\\"\";\n"],
    [layerFile, "Updates keeps its content floor on px13", "heightShare: 0.75, columns: 125, rows: 25", "heightShare: 0.75, columns: 125, rows: 54", verifyTuiGeometry],
    [layerFile, "wide keeps the btop floor", "heightShare: 0.6, columns: 110, rows: 36", "heightShare: 0.6, columns: 110, rows: 43", verifyTuiGeometry],
    [layerFile, "floating TUI takes its share of the output", "axis + \"*\" + luaNumber(share)", "axis + \"*0\""],
    [layerFile, "floating TUI is never under its cells", "luaNumber(Math.ceil(cells * cell))", "\"0\""],
    [layerFile, "a TUI floor rounds up to a whole pixel", "Math.ceil(cells * cell)", "Math.round(cells * cell)"],
    [layerFile, "a TUI floor counts the padding's columns", "row.columns + TUI_PADDING.columns", "row.columns"],
    [layerFile, "a TUI floor counts the padding's rows", "row.rows + TUI_PADDING.rows", "row.rows"],
    [layerFile, "a TUI cell of no size is refused", "|| value <= 0)", "|| value < 0)"],
    [layerFile, "a TUI cell that is no number is refused", "if (typeof value !== \"number\" || !isFinite(value) || value <= 0)", "if (value <= 0)"],
    [layerFile, "a negative TUI margin is refused", "if (typeof value !== \"number\" || !isFinite(value) || value < 0)", "if (typeof value !== \"number\" || !isFinite(value))"],
    [layerFile, "floating TUI class escapes each dot", ".join(\"\\\\\\\\.\")", ".join(\".\")"],
    [layerFile, "floating TUI class anchored", "return \"\\\"^\" + appId.split(\".\").join(\"\\\\\\\\.\") + \"$\\\"\";", "return \"\\\"\" + appId.split(\".\").join(\"\\\\\\\\.\") + \"\\\"\";"],
    [layerFile, "floating TUI refuses a client's maximize", "center = true, suppress_event = \\\"maximize\\\", size = { ", "center = true, size = { "],
    [layerFile, "application window rule written", "tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size), [\"\"], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));", "tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size));"],
    [layerFile, "application window rule after the TUIs", "tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size), [\"\"], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));", "appWindowLines(theme.groups.glass, theme.windowTopShare, sections), [\"\"], tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size));"],
    [layerFile, "the screen freeze's layer rule written", "    lines = lines.concat([\"\"], freezeLines());\n", ""],
    [layerFile, "the screen freeze maps with no animation", " }, no_anim = true })\"", " })\""],
    [layerFile, "session lock restore written", "keyPassthroughLines(), [\"\"], sessionLockLines());", "keyPassthroughLines());"],
    [layerFile, "user binds' recorder written", "[\"\"], userBindLines(theme.layerGlass === true ? theme.layerGlassConfigPath : null), [\"\"], overlayCaptureLines(plan)", "[\"\"], overlayCaptureLines(plan)"],
    [layerFile, "user binds' recorder records the user's call sites", "binds.rows[#binds.rows + 1] = { file = ", "local _ = { file = "],
    [layerFile, "user binds' recorder calls hl.bind at the user's call site", "local bind = call(binds.bind, ...)", "local bind = binds.bind(...)"],
    [layerFile, "monitor rules rendered", "return [\"-- \" + section.id + \" \" + commentText(section.version) + \": monitor rules from its settings\"].concat(rendered.lines);", "return [];"],
    [layerFile, "the monitors section drops the guard block", ": monitor rules from its settings\"].concat(rendered.lines);", ": monitor rules from its settings\"].concat(rendered.lines.filter(function (line) { return line.indexOf(\"hl.monitor\") === 0; }));"],
    [layerFile, "refused monitor rules skipped", "if (!rendered.ok) {", "if (false) {"],
    [layerFile, "monitor rules use the shared owner", "var owner = owners.filter(function (section) { return section.id === ownerId; })[0] || null;", "var owner = owners[0] || null;"],
    [layerFile, "key pass-through written", "[\"\"], keyPassthroughLines(), [\"\"], sessionLockLines()", "[\"\"], sessionLockLines()"],
    [layerFile, "key pass-through before the lock restore", "[\"\"], overlayCaptureLines(plan), [\"\"], keyPassthroughLines(), [\"\"], sessionLockLines());", "[\"\"], overlayCaptureLines(plan), [\"\"], sessionLockLines(), [\"\"], keyPassthroughLines());"],
    [layerFile, "key pass-through cancels on Escape", "hl.dsp.submap(\\\"reset\\\"), { description = ", "hl.dsp.exec_cmd(\\\"true\\\"), { description = "],
    [layerFile, "key pass-through leaves only its submap", "        \"        if hl.get_current_submap() == passthrough.submap then hl.dispatch(hl.dsp.submap(\\\"reset\\\")) end\",", "        \"        hl.dispatch(hl.dsp.submap(\\\"reset\\\"))\","],
    [layerFile, "key pass-through enters only from a shell window", "if window == nil or window.class ~= passthrough.class then error(", "if window == nil then error("],
    [layerFile, "key pass-through records the entering window", "        \"        passthrough.window = window.address\",", ""],
    [layerFile, "key pass-through window-free enter forgets the window", "        \"        passthrough.window = nil\",", ""],
    [layerFile, "key pass-through times out", "        \"        passthrough.timer:set_enabled(name == passthrough.submap)\",", "        \"        passthrough.timer:set_enabled(false)\","],
    [layerFile, "key pass-through timer stops as it fires", "        \"        passthrough.timer:set_enabled(false)\",\n        \"        passthrough.\" + p.verbs.leave + \"()\",", "        \"        passthrough.\" + p.verbs.leave + \"()\","],
    [layerFile, "key pass-through leaves on its window's close", "if window ~= nil and window.address == passthrough.window then passthrough.\" + p.verbs.leave + \"() end", "local _ = window"],
    [layerFile, "key pass-through leaves when the layer runs", "        \"    passthrough.\" + p.verbs.leave + \"()\",\n        \"end\"", "        \"end\""],
    [layerFile, "key pass-through timeout", "timeoutMs: 10000,", "timeoutMs: 60000,"],
    [layerFile, "key input wakes panels", "key_press_enables_dpms = true", "key_press_enables_dpms = false"],
    [layerFile, "pointer input wakes panels", "mouse_move_enables_dpms = true", "mouse_move_enables_dpms = false"],
    [layerFile, "session lock restore allowed", "misc = { allow_session_lock_restore = true }", "misc = { allow_session_lock_restore = false }"],
    [layerFile, "application windows map at the theme's top share", "rint(monitor_h*\" + windowTopShare(top) + \")", "rint(monitor_h*0.2)"],
    [layerFile, "application windows' top is a whole pixel", "rint(monitor_h*\" + windowTopShare(top) + \")", "(monitor_h*\" + windowTopShare(top) + \")"],
    [layerFile, "application windows centre across", "rint((monitor_w-window_w)/2)", "0"],
    [layerFile, "an application window's top share is judged", "if (typeof value !== \"number\" || !isFinite(value) || value < 0 || value > 1)", "if (false)"],
    [layerFile, "application window class is the shell's app-id", "match = { class = \" + classLiteral(APP_WINDOW.appId)", "match = { class = \" + classLiteral(\"org.quickshell\")"],
    [shellFile, "shell.qml sets the shell's app-id", "//@ pragma AppId org.vgs.shell\n", ""],
    [shellFile, "shell.qml's app-id is the layer's", "//@ pragma AppId org.vgs.shell\n", "//@ pragma AppId org.vgs.other\n"],
    [shellFile, "the app-id pragma comes before the imports", "//@ pragma AppId org.vgs.shell\nimport QtQuick\n", "import QtQuick\n//@ pragma AppId org.vgs.shell\n"],
    [layerFile, "overlay capture section written", "userBindLines(theme.layerGlass === true ? theme.layerGlassConfigPath : null), [\"\"], overlayCaptureLines(plan), [\"\"], keyPassthroughLines(),", "userBindLines(theme.layerGlass === true ? theme.layerGlassConfigPath : null), [\"\"], keyPassthroughLines(),"],
    [layerFile, "capture binds enabled plugin shortcuts", "].concat(overlayCapturePluginBindLines(plan), [", "].concat([], ["],
    [layerFile, "capture wraps focus dispatchers", "hl.dsp.focus = function(opts)", "hl.dsp.focus = capture.focus --"],
    [layerFile, "capture wraps binds", "hl.bind = function(keys, dispatcher, opts)", "hl.bind = capture.bind --"],
    [layerFile, "capture tracks overlay layers", "namespaces[layer.namespace] and layer.mapped", "false"],
    [layerFile, "capture tracks a glass material overlay", "namespaces: [\"vgs:overlay\", \"vgs:overlay-glass\"],", "namespaces: [\"vgs:overlay\"],"],
    [layerFile, "the main switch off lists no surface's namespace", "if (!layerGlassHasDraw(theme.glassEnabled))", "if (false)", verifyGlassNamespaces],
    [layerFile, "Clear's preset reaches the material layers", "preset = \"' + (clear ? CLEAR_PRESET.name : \"glass\") + '\" })';", "preset = \"glass\" })';", verifyGlassNamespaces],
    [layerFile, "Clear's tone dims bright backdrops", "var dim = CLEAR_TONE.brightness * (1 - CLEAR_TONE.adaptive_dim * curve);", "var dim = CLEAR_TONE.brightness;", verifyGlassNamespaces],
    [layerFile, "Clear's tone takes colour away", "(luminance + (c - luminance) * CLEAR_TONE.saturation)", "c", verifyGlassNamespaces],
    [layerFile, "the selection submap turns every button but the left into Escape", "\"mouse:273\", \"mouse:274\", \"mouse:275\", \"mouse:276\"", "\"mouse:274\", \"mouse:275\", \"mouse:276\""],
    [layerFile, "the selection submap leaves when the selection closes", "current == capture.submap or current == capture.selection.submap", "current == capture.submap"],
    [layerFile, "capture resets only its submap", "elseif current == capture.submap or current == capture.selection.submap then", "else"],
    [layerFile, "capture listens for layer close", "hl.on(\\\"layer.closed\\\", function(layer)", "-- no layer close"],
    [layerFile, "capture listens for config reload", "hl.on(\\\"config.reloaded\\\", vgs_overlay_capture_update)", "-- no config reload"],
    [layerFile, "a stale view is read first", "if (state.queuedForce || state.stale)", "if (state.queuedForce)"],
    [layerFile, "a queued render reads first", "if (state.queuedForce || state.stale)", "if (state.stale)"],
    [layerFile, "a queued render forces its cycle", "forcing: state.forcing || state.queuedForce,", "forcing: state.forcing,"],
    [layerFile, "a failed text waits for a change", "text !== state.failedText", "true"],
    [layerFile, "a forced cycle writes whatever the bytes", "state.forcing || (text !== state.onDisk", "(text !== state.onDisk"],
    [layerFile, "a failed save leaves the view stale", "withChanges(state, { stale: true, failedText: state.pending })", "withChanges(state, { failedText: state.pending })"],
    [layerFile, "a failed mkdir keeps its text", "return idleDecision(withChanges(state, { failedText: state.pending }), event.failure, text, true);", "return idleDecision(state, event.failure, text, true);"],
    [layerFile, "the hold ignores FALLBACK", "return state.trialHeld || state.fallbackHeld;", "return state.trialHeld;"],
    [layerFile, "held bytes skip the write", "if (state.pending === state.onDisk) return written(", "if (false) return written("],
    [layerFile, "a write clears the failed text", "{ onDisk: state.pending, failedText: null, reloadOwed: \"\" }", "{ onDisk: state.pending, reloadOwed: \"\" }"],
    [layerFile, "an unchanged wired start reloads", "state.consent.phase === \"wired\" && state.failure === \"\" && text !== null && text === state.onDisk && !state.reloaded", "false"],
    [layerFile, "a start reload waits for wired consent", "state.consent.phase === \"wired\" && state.failure === \"\" && text !== null && text === state.onDisk && !state.reloaded", "state.failure === \"\" && text !== null && text === state.onDisk && !state.reloaded"],
    [layerFile, "a start reload leaves an earlier failure reported", "state.consent.phase === \"wired\" && state.failure === \"\" && text !== null && text === state.onDisk && !state.reloaded", "state.consent.phase === \"wired\" && text !== null && text === state.onDisk && !state.reloaded"],
    [layerFile, "an unchanged layer reloads once a run", "state.consent.phase === \"wired\" && state.failure === \"\" && text !== null && text === state.onDisk && !state.reloaded", "state.consent.phase === \"wired\" && state.failure === \"\" && text !== null && text === state.onDisk"],
    [layerFile, "an unchanged layer probes once", "state.consent.phase === \"pending\" && text !== null && text === state.onDisk", "false"],
    [layerFile, "an unwired probe checks the decline marker", "return idleDecision(consentChanges(state, { phase: \"unwired\", queued: \"\", failure: \"\" }), state.failure, text);", "return idleDecision(consentChanges(state, { phase: \"asking\", queued: \"\", failure: \"\" }), state.failure, text);"],
    [layerFile, "a declined marker suppresses the question", "if (event.declined) return idleDecision(consentChanges(state, { phase: \"declined\", queued: \"\", failure: \"\" }), state.failure, text);", "if (false) return idleDecision(consentChanges(state, { phase: \"declined\", queued: \"\", failure: \"\" }), state.failure, text);"],
    [layerFile, "decline records the marker", "return state.phase === \"idle\" ? begin(consentChanges(state, { queued: \"decline\", failure: \"\" }), text) : { state: consentChanges(state, { queued: \"decline\", failure: \"\" }), action: \"none\" };", "return idleDecision(consentChanges(state, { phase: \"declined\", queued: \"\", failure: \"\" }), state.failure, text);"],
    [layerFile, "connect during a step waits", "return state.phase === \"idle\" ? begin(consentChanges(state, { queued: \"connect\", failure: \"\" }), text) : { state: consentChanges(state, { queued: \"connect\", failure: \"\" }), action: \"none\" };", "return begin(consentChanges(state, { queued: \"connect\", failure: \"\" }), text);"],
    [layerFile, "first consent answer keeps connect", "case \"decline\":\n        if (state.consent.phase !== \"asking\")\n            throw new Error(\"HyprlandLayer.step: event decline arrived in consent phase \" + state.consent.phase + \", want asking\");\n        if (state.consent.queued !== \"\") return { state: state, action: \"none\" };", "case \"decline\":\n        if (state.consent.phase !== \"asking\")\n            throw new Error(\"HyprlandLayer.step: event decline arrived in consent phase \" + state.consent.phase + \", want asking\");\n        if (false) return { state: state, action: \"none\" };"],
    [layerFile, "first consent answer keeps decline", "case \"connect\":\n        if (state.consent.phase !== \"asking\")\n            throw new Error(\"HyprlandLayer.step: event connect arrived in consent phase \" + state.consent.phase + \", want asking\");\n        if (state.consent.queued !== \"\") return { state: state, action: \"none\" };", "case \"connect\":\n        if (state.consent.phase !== \"asking\")\n            throw new Error(\"HyprlandLayer.step: event connect arrived in consent phase \" + state.consent.phase + \", want asking\");\n        if (false) return { state: state, action: \"none\" };"],
    [layerFile, "a queued connect runs after the step", "state.consent.phase === \"asking\" && state.consent.queued === \"connect\"", "false"],
    [layerFile, "wire failure keeps asking", "return idleDecision(consentChanges(state, { phase: \"asking\", queued: \"\", failure: event.failure }), event.failure, text);", "return idleDecision(consentChanges(state, { phase: \"settled\", queued: \"\", failure: \"\" }), event.failure, text);"],
    [layerFile, "wire reload failure keeps asking", "if (event.failure !== \"\")\n                return idleDecision(consentChanges(state, { phase: \"asking\", queued: \"\", failure: event.failure }), event.failure, text, true);\n            return idleDecision(consentChanges(state, { phase: \"wired\", queued: \"\", failure: \"\" }), \"\", text, true);", "if (event.failure !== \"\")\n                return idleDecision(consentChanges(state, { phase: \"wired\", queued: \"\", failure: event.failure }), event.failure, text, true);\n            return idleDecision(consentChanges(state, { phase: \"wired\", queued: \"\", failure: \"\" }), \"\", text, true);"],
    [layerFile, "probe failure is reported", "case \"probeDone\":\n        expectPhase(state, event, \"probing\");\n        if (event.failure !== undefined && event.failure !== \"\")\n            return idleDecision(consentChanges(state, { phase: \"settled\", queued: \"\", failure: \"\" }), event.failure, text);", "case \"probeDone\":\n        expectPhase(state, event, \"probing\");\n        if (event.failure !== undefined && event.failure !== \"\")\n            return idleDecision(consentChanges(state, { phase: \"settled\", queued: \"\", failure: \"\" }), state.failure, text);"],
    [layerFile, "a settled cycle stops forcing", "forcing: clearForcing ? false : state.forcing", "forcing: state.forcing"],
    [layerFile, "a render waits for the step", "return state.phase === \"idle\" ? begin(state, text) : { state: state, action: \"none\" };", "return begin(state, text);"],
    [layerFile, "a render request starts when idle", "return state.phase === \"idle\" ? begin(queued, text) : { state: queued, action: \"none\" };", "return { state: queued, action: \"none\" };"],
    [layerFile, "a result out of its phase is refused", "if (state.phase !== phase)", "if (false)"],
    [logicFile, "only a set option is listed", "if (!set && optionRow.hdr !== true) return;", "if (!set && row === undefined) return;"],
    [logicFile, "an option value is the delivered value", "var value = set ? settings[setting] : false;", "var value = set ? row[setting] : false;"],
    [logicFile, "an option value is judged by its Lua literal", "var literal = HyprlandLayer.optionLiteral(optionRow, value);", "var literal = { ok: true, lua: JSON.stringify(value) };"],
    [layerFile, "the options section is written", "if (section.options.length > 0) {", "if (false) {"],
    [layerFile, "the applied section is written", "appliedLines(applied, paths), lines", "lines"],
    [layerFile, "the values are applied after the configuration, not inline", "appliedLines(applied, paths), lines", "applied, lines"],
    [layerFile, "the applied section follows the header", "appliedLines(applied, paths), lines", "lines, appliedLines(applied, paths)"],
    [layerFile, "the layer starts VGS when Hyprland starts", "        START_LINE,\n", ""],
    [layerFile, "the login start uses the start verb", 'hl.exec_cmd(\\"vgshell start\\")', 'hl.exec_cmd(\\"vgshell run\\")'],
    [layerFile, "the values sit inside the callback", "].concat(values.map(function (line) { return \"        \" + line; }), [", "].concat(["],
    [layerFile, "a written group is applied", "        applied = applied.concat(groupLines[group]());", "        groups = groups.concat(groupLines[group](), [\"\"]);"],
    [layerFile, "an options line is applied", "if (optionText.applied.length > 0) applied = applied.concat([heading], optionText.applied);", "if (optionText.applied.length > 0) lines = lines.concat([\"\", heading], optionText.applied);"],
    [layerFile, "a per-device option is not read as a user value", ".filter(function (option) { return readType(option.path) !== null; })", ".filter(function (option) { return true; })"],
    [layerFile, "getoption reads no per-device option", "return OPTIONS[path].device === undefined ? OPTIONS[path].type : null;", "return OPTIONS[path].type;"],
    [layerFile, "the user's value is read before the layer's", ",\n        \"        for path in pairs(options.start) do theirs[path] = hl.get_config(path) end\"\n    ].concat(", "\n    ].concat("],
    [layerFile, "a value the user's configuration left alone is no user value", "if theirs[path] ~= start and theirs[path] ~= hl.get_config(path) then", "if theirs[path] ~= hl.get_config(path) then"],
    [layerFile, "the options section precedes the binds", "    plan.sections.forEach(function (row) {\n        var section = row.section;\n        if (section.options.length > 0) {", "    plan.sections.slice().reverse().forEach(function (row) {\n        var section = row.section;\n        if (section.options.length > 0) {"],
    [layerFile, "options keep the manifest's order", "return Object.keys(tree).map(function (key) {", "return Object.keys(tree).sort().map(function (key) {"],
    [layerFile, "the Lua name, not the hyphenated option name", "\"input.touchpad.tap_to_click\": { type: \"bool\" },", "\"input.touchpad.tap-to-click\": { type: \"bool\" },"],
    [layerFile, "a path outside the table is refused", "if (!Object.prototype.hasOwnProperty.call(OPTIONS, option.path))\n            throw", "if (false)\n            throw"],
    [layerFile, "the first plugin by id keeps a path", "if (held[option.path] !== undefined) {", "if (false) {"],
    [layerFile, "an unfit option is reported", "case \"unfit\":\n            refuse(option.error);", "case \"unfit\":\n            void (option.error);"],
    [layerFile, "an int is whole", "if (typeof value === \"number\" && Number.isInteger(value)) return { ok: true, lua: String(value) };", "if (typeof value === \"number\") return { ok: true, lua: String(value) };"],
    [layerFile, "a string keeps to its characters", "return OPTION_STRING.test(value) ?", "return true ?"],
    [layerFile, "the touchpad option is per device", "if (row.device === \"touchpad\") {", "if (false) {"],
    [layerFile, "a touchpad name is judged", "if (DEVICE_NAME.test(touchpad))", "if (true)"],
    [layerFile, "the written options are listed", "out.written.push({ id: section.id, setting: option.setting, path: option.path, value: option.value });", ""],
    [layerFile, "the written binds are listed", "            out.push(entry.global);\n", ""],
    [layerFile, "a set touchpad option asks for the touchpads", "return OPTIONS[option.path].device === \"touchpad\"; });", "return false; });"],
    [layerFile, "the pads section is written", "lines = lines.concat([\"\"], padLines(section, padMotion(theme)));", ""],
    [layerFile, "the first plugin by id defines the pads", "if (padsOwner !== null) {", "if (false) {"],
    [layerFile, "a pads-only section is written", " && !Array.isArray(section.pads)) return;", ") return;"],
    [layerFile, "a pad's window maps into its workspace hidden", " silent\\\", tile = true", "\\\", tile = true"],
    [layerFile, "a pad's window tiles", "tile = true, no_initial_focus", "tile = false, no_initial_focus"],
    [layerFile, "a pad's window takes no focus as it maps", "no_initial_focus = true", "no_initial_focus = false"],
    [layerFile, "a pad's class is anchored and escaped", "match = { class = \" + classLiteral(pad[\"class\"]) + \" }", "match = { class = \\\"\" + pad[\"class\"] + \"\\\" }"],
    [layerFile, "a pad's toggle answers a function", "        \"        return function()\",", "        \"        do\","],
    [layerFile, "an empty pad answers no-window", "            if ws == nil or ws.windows == 0 then return", "            if ws == nil then return"],
    [layerFile, "a hidden pad moves to its screen first", "then hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = mon.name })) end", "then end"],
    [layerFile, "a pad shows with its resolved workspace object", "mon:set_special_workspace(ws)", "mon:set_special_workspace(id)"],
    [layerFile, "a pad focuses its selected monitor before its window", "hl.dispatch(hl.dsp.focus({ monitor = mon.name }))", "hl.dispatch(hl.dsp.focus({ monitor = hl.get_active_monitor().name }))"],
    [layerFile, "a pad hides with nil", "mon:set_special_workspace(nil)", "mon:set_special_workspace({})"],
    [layerFile, "a shown pad hides and gives the focus back", "if visible ~= nil then hide(name, visible.monitor, true)", "if visible ~= nil then hide(name, visible.monitor, false)"],
    [layerFile, "a pad hides when the focus leaves it", "            if visible ~= nil and current ~= pads.prefix .. name then hide(name, visible.monitor, false) end", "            if false then hide(name, visible.monitor, false) end"],
    [layerFile, "a layout change fits the shown pads", "        \"    hl.on(\\\"monitor.layout_changed\\\", refit)\",", ""],
    [layerFile, "the work area leaves the reserved space", "width = math.floor(width / mon.scale - reserved.left - reserved.right)", "width = math.floor(width / mon.scale)"],
    [layerFile, "the work area is logical", "width = math.floor(width / mon.scale - reserved.left", "width = math.floor(width - reserved.left"],
    [layerFile, "a quarter turn swaps the work area", "        \"        if mon.transform % 2 == 1 then width, height = height, width end\",", ""],
    [layerFile, "an anchored side keeps its margin", "if anchor == \\\"start\\\" then return math.min(margin, free) end", "if anchor == \\\"start\\\" then return 0 end"],
    [layerFile, "a pad leaves toward its entry side", "\"slide \\\" .. opposite[pad.entry]", "\"slide \\\" .. pad.entry"],
    [layerFile, "a still theme moves no pad", "if (theme.motionScale === 0 || preset === \"none\") return null;", "if (preset === \"none\") return null;"],
    [layerFile, "a pad moves on the preset's workspace leaf", "return animation.leaf === \"workspaces\"; })[0];", "return animation.leaf === \"windows\"; })[0];"],
    [layerFile, "a pad's speed follows the motion scale", "speed: Math.max(0.01, leaf.speed * theme.motionScale)", "speed: Math.max(0.01, leaf.speed)"],
    [layerFile, "the focus a pad gives back is never its own window", "active.workspace ~= nil and active.workspace.name ~= id and active.address", "active.address"],
    [layerFile, "a hidden pad gives the focus back only to a shown window", "before.workspace ~= nil and before.workspace.visible then", "true then"],
    [layerFile, "the pads' sweep is written", "    lines = lines.concat([\"\"], padSweepLines());\n", ""],
    [layerFile, "the sweep moves only a pad the table does not hold", "if name ~= nil and pads[name] == nil and active ~= nil then", "if name ~= nil and active ~= nil then"],
    [layerFile, "the sweep reads the pads' workspaces", "string.match(window.workspace.name, \\\"^\" + PADS.workspace", "string.match(window.workspace.name, \\\"^special:\" + PADS.workspace"],
    [layerFile, "a skipped plugin's pads are reported", "padConflicts.push({ id: section.id, heldBy: padsOwner });", ""],
    [layerFile, "a no-window answer names its key", "return \\\"vgs-pad=no-window name=\\\" .. name", "return \\\"vgs-pad: holds no window \\\" .. name"],
    [layerFile, "an unreadable file is reported", "event.notFound ? state.failure : \"read=failed \" + event.detail, text", "state.failure, text"],
    [layerFile, "the rules act only from the next Hyprland start", " && prior[1] !== instance && (prior[3]", " && (prior[3]", verifyPermissions],
    [layerFile, "the typing keyboard skips shortcuts", "keybinds = false, release_pressed_on_close = true", "keybinds = true, release_pressed_on_close = true", verifyTextKeyboard],
    [layerFile, "enforcement follows the declared setting", "var enforced = launched && owner.permissions.enforce;", "var enforced = launched;", verifyPermissions],
    [layerFile, "a later write keeps the instance the rules loaded in", ": launched ? prior[1] : instance || \"unknown\";", ": instance || \"unknown\";", verifyPermissions],
    [layerFile, "an unwired layer writes no rule", "var state = permissions.consent === \"unwired\" ? \"unwired\" : ", "var state = ", verifyPermissions],
    [layerFile, "rules written while unwired count from no instance", "var since = permissions.consent === \"unwired\" ? \"unwired\" : ", "var since = ", verifyPermissions],
    [layerFile, "changed rule lines wait for the next start", "prior[2] === digest", "true", verifyPermissions],
    [layerFile, "a block withheld before this instance was not launched with", "(prior[3] === undefined || prior[3] === instance)", "true", verifyPermissions],
    [layerFile, "the user's own permission rule withholds the block", "if (user.rules.length > 0) return", "if (false) return", verifyPermissions],
    [layerFile, "the user's own enforcement withholds the block", "if (enforce.length > 0) return", "if (false) return", verifyPermissions],
    [layerFile, "a virtual keyboard named without its program withholds the block", "row.path === \"misc.name_vk_after_proc\" && row.value !== true; });", "false; });", verifyPermissions],
    [layerFile, "loaded rules withheld say so", "if (state === \"withheld\" && launched) {", "if (false) {", verifyPermissions],
    [layerFile, "no record yet writes no rule", "!user.present ? \"reading\"", "!user.present ? \"\"", verifyPermissions],
    [layerFile, "a later declaring plugin is a conflict", "var conflicts = owners.slice(1).map(", "var conflicts = [].map(", verifyPermissions],
    [layerFile, "the recorder keeps the user's rules", "record.rules[#record.rules + 1] = { file = file, line = line } ", "", verifyPermissions],
    [layerFile, "the recorder keeps the user's watched options", "record.options[#record.options + 1] = { file = file, line = line, path = path, value = tree[group][key] }", "", verifyPermissions],
    [layerFile, "the recorder skips the layer's own calls", "if not found or call == nil then return original(...) end", "if not found then return original(...) end", verifyPermissions]
];

// A copy sits at its file's own place in a temporary tree, beside the icon
// set, the package-manager table, the configuration judge and the layer
// PluginLogic.js imports.
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "hyprland-layer-control-"));
try {
    fs.mkdirSync(path.join(temp, "shell", "Core"), { recursive: true });
    fs.mkdirSync(path.join(temp, "shell", "Commons"), { recursive: true });
    fs.mkdirSync(path.join(temp, "shell", "Ui", "icons"), { recursive: true });
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Commons", "SettingValues.js"), path.join(temp, "shell", "Commons", "SettingValues.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Commons", "TuiArguments.js"), path.join(temp, "shell", "Commons", "TuiArguments.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Commons", "PageReference.js"), path.join(temp, "shell", "Commons", "PageReference.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Ui", "icons", "Lucide.js"), path.join(temp, "shell", "Ui", "icons", "Lucide.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Ui", "icons", "Own.js"), path.join(temp, "shell", "Ui", "icons", "Own.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Core", "PackageManagers.js"), path.join(temp, "shell", "Core", "PackageManagers.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Core", "PackageReview.js"), path.join(temp, "shell", "Core", "PackageReview.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Core", "ConfigLogic.js"), path.join(temp, "shell", "Core", "ConfigLogic.js"));
    fs.symlinkSync(layerFile, path.join(temp, "shell", "Core", "HyprlandLayer.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Core", "MonitorLogic.js"), path.join(temp, "shell", "Core", "MonitorLogic.js"));
    fs.symlinkSync(path.join(__dirname, "..", "shell", "Core", "Pads.js"), path.join(temp, "shell", "Core", "Pads.js"));
    const fillSource = fs.readFileSync(layerFile, "utf8");
    const fillNeedle = "    tree.group.groupbar.gradients = true;\n";
    assert.equal(fillSource.split(fillNeedle).length, 2);
    const unfilledFile = path.join(temp, "shell", "Core", "unfilled-HyprlandLayer.js");
    fs.writeFileSync(unfilledFile, fillSource.replace(fillNeedle, ""));
    const unfilledLayer = load(unfilledFile);
    assert.throws(() => verifyStatusAppearance(appearanceSource, unfilledLayer), { code: "ERR_ASSERTION" });
    // Inject executable deprecated forms into the real generator's result,
    // retaining all its ordinary output. Each guard must reject its form.
    for (const [name, pattern, emitted] of DEPRECATED_LUA) {
        const needle = 'text: lines.join("\\n") + "\\n",';
        assert.equal(fillSource.split(needle).length, 2);
        const mutant = path.join(temp, "shell", "Core", name.replace(/:/g, "-") + "-HyprlandLayer.js");
        fs.writeFileSync(mutant, fillSource.replace(needle, 'text: lines.concat([' + JSON.stringify(emitted) + ']).join("\\n") + "\\n",'));
        const generated = load(mutant).render([], theme, "vgs", 1);
        assert.match(generated.text, pattern, "the mutated generator emits " + name);
        assert.throws(() => assertCurrentLua(generated), { code: "ERR_ASSERTION" }, "the generated output guard rejects " + name);
    }
    CONTROLS.forEach(([file, label, needle, replacement, scopedVerify], index) => {
        const source = fs.readFileSync(file, "utf8");
        assert.equal(source.split(needle).length, 2, `control "${label}": the text to replace must occur once in ${path.basename(file)}`);
        const mutant = path.join(temp, "shell", "Core", `${index}-${path.basename(file)}`);
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        // Loaded outside the try, so a copy that does not evaluate fails the
        // suite instead of passing for a control.
        const logic = load(file === logicFile ? mutant : logicFile);
        const configLogic = load(file === configFile ? mutant : configFile);
        const layer = load(file === layerFile ? mutant : layerFile);
        let failed = false;
        try {
            if (scopedVerify) scopedVerify(layer);
            else {
                verify(logic, configLogic, layer, file === shellFile ? fs.readFileSync(mutant, "utf8") : shellText);
                verifyAppearanceLayer(layer);
            }
        } catch (e) {
            failed = true;
            console.log("hyprland-control " + JSON.stringify({ control: label,
                file: path.basename(file), needle: needle, replacement: replacement,
                outcome: e.code === "ERR_ASSERTION" ? "killed" : "error",
                code: e.code || null, assertion: e.message, actual: e.actual, expected: e.expected }));
        }
        assert.ok(failed, `control "${label}": the suite passed on ${path.basename(file)} without that rule`);
    });
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}
console.log(`test-hyprland-layer: ok keys=${KEYS.length} manifests=${MANIFESTS.length} config=${CONFIG_KEYS.length} steps=${SEQUENCES.length} controls=${CONTROLS.length}`);
testUserBindAdmission();
verifyUserBindLifecycle();
testOutputsHold();
