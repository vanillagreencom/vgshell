#!/usr/bin/env node
// Manager replies and Registry errors retain their machine contracts.
// This suite runs the Settings display mapper and its actual QML callers;
// controls remove mapping or success handling in disposable source copies.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const dir = path.join(__dirname, "..", "shell", "plugins", "vgs.settings");
const file = path.join(__dirname, "..", "shell", "Commons", "Reply.js");
const windowSource = fs.readFileSync(path.join(dir, "Window.qml"), "utf8");
const pageSource = fs.readFileSync(path.join(dir, "PluginPage.qml"), "utf8");
const same = (got, want) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want);

function verifyBindFailures() {
    const source = fs.readFileSync(path.join(dir, "KeyField.qml"), "utf8");
    const world = { life: { gone: false }, found: { key: "SUPER+SPACE" }, console: { warn() {} } };
    world.root = world;
    vm.runInNewContext(source.slice(source.indexOf("    function removeLine("), source.indexOf("    function pickAnotherKey(")), world);
    const undo = { token: "fixture-private" };
    for (const [restore, error, expected] of [
        [false, "refused: user-bind=busy", /remove.*another.*wait/i],
        [true, "refused: user-bind=busy", /put.*back.*another.*wait/i],
        [true, "refused: user-bind=no-undo token=fixture-private", /Undo.*no longer.*manually/],
        [true, "refused: hypr=user-bind path=/fixture-private/user.lua moved line=4 places=0", /put.*back.*original.*manually/],
        [false, "refused: hypr=user-bind path=/fixture-private/user.lua not-whole line=2 key=F7", /remove.*line.*shortcut.*check/i],
        [false, "refused: user-bind=lines count=2 key=F7", /remove.*more than one.*check/i],
        [false, 'refused: user-bind=unread reply="fixture-private"', /removed.*Undo.*manually/],
        [false, "refused: user-bind=edit-failed", /remove.*why.*check/i],
        [false, "refused: hypr=unreadable path=/fixture-private/user.lua error=EACCES", /remove.*read.*check/i],
        [true, "refused: hypr=unwritable path=/fixture-private/user.lua error=EROFS", /put.*back.*write.*check/i],
        [false, "refused: hypr=changed path=/fixture-private/user.lua", /remove.*changed.*check/i],
        [true, "refused: hypr=outside-config path=/fixture-private/user.lua", /put.*back.*outside.*manually/i],
        [false, "refused: hypr=wiring-file-absent path=/fixture-private/user.lua", /remove.*missing.*check/i],
        [true, "fixture-private", /put.*back.*why.*check/i]
    ]) {
        const fail = (_, done) => done({ ok: false, error });
        world.capture = { removeUserBind: fail, restoreUserBind: fail };
        world.removed = restore ? undo : null;
        if (restore) world.undoRemoval();
        else world.removeLine({});
        assert.match(world.problem, expected, error);
        assert.doesNotMatch(world.problem, /fixture-private/);
        assert.equal(world.removed, restore ? undo : null);
    }
}
verifyBindFailures();

// Real producers: Plugins/Config, PluginLogic's setting/key/action/secret
// judges, SecretWriter, Registry.managerRows and HyprlandLayer.problems.
// The expected cause stays independent of the mapper's pattern table.
const CASES = [
    ["unknown: acme.missing", /plugin is no longer available/],
    ["refused: user-config=pending path=/fixture", /loading your settings/],
    ["refused: user-config=unparseable path=/fixture", /^Not saved\. Your settings file has an error, so VGS keeps the last working settings\.$/],
    ["refused: user-config=malformed path=/fixture", /^Not saved\. Your settings file has an error, so VGS keeps the last working settings\.$/],
    ["refused: user-config=unreadable path=/fixture", /could not read your settings file.*shell\.json.*Try again/],
    ["refused: user-config=unwritable path=/fixture error=permission denied\nsecond line", /could not save this change.*why.*Try again/],
    ["refused: user-config=newer path=/fixture", /newer.*Update VGS/],
    ["refused: user-config=migration-blocked path=/fixture", /backup.*Try again/],
    ["refused: user-config=future path=/fixture", /could not save this setting.*why.*Try again/],
    ...["refused: disabled=acme.example", ...["action", "secret", "placed", "tui"].map(kind => `refused: ${kind}=example reason=disabled`)].map(raw => [raw, /Turn on this plugin/]),
    ["refused: bundled=acme.example", /included with VGS/],
    ["refused: setting=example undeclared", /setting is no longer available/],
    ["refused: setting=example want=number", /Enter a number/],
    ["refused: setting=example want=string", /Enter text/],
    ["refused: setting=example want=boolean", /Use the switch/],
    ["refused: setting=starred want=list", /list.*try again/],
    ["refused: setting=example want=object", /invalid.*Try again/],
    ["refused: setting=example want=null", /Clear.*value/],
    ["refused: setting=example want=color-code", /color.*#3366FF/],
    ["refused: setting=trustedNetworks item=1 name=fixture want=unique", /different name/],
    ["refused: setting=trustedNetworks item=0 want=name", /name.*entry/],
    ["refused: setting=trustedNetworks item=0 field=network missing", /missing.*entry/],
    ["refused: setting=trustedNetworks item=0 field=network want=string", /invalid.*entry/],
    ["refused: setting=trustedNetworks item=0 want=object", /invalid.*entry/],
    ["refused: setting=trustedNetworks item=0 field=network undeclared", /unsupported.*entry/],
    ["refused: setting=example want=future", /could not save this setting.*why.*Try again/],
    ["refused: setting=x want=number trailing", /could not save this setting.*why.*Try again/],
    ["refused: setting=trustedNetworks item=0 field=network want=future", /could not save this setting.*why.*Try again/],
    // ThemeLogic.appearanceRefusal, Sounds.choose and Voice's feedback holder.
    ["refused: appearance=example unknown", /setting is no longer available/],
    ["refused: interfaceFont=\"fixture\" want=family", /font.*list/],
    ["refused: windowRadius=1.5 want=whole 0..32|hyprland", /whole number.*0.*32/],
    ["refused: motionSpeed=3 want=0.5..2", /number.*0.5.*2/],
    ["refused: motion=\"fixture\" want=boolean", /Use the switch/],
    ["refused: windowGlow=false want=true", /system.*setting/],
    ["refused: glassStyle=\"fixture\" want=auto|light|dark|clear", /Choose.*list/],
    ["refused: glassSurfaces={\"fixture\":true} want={windows|tooltips: on|off}", /glass.*Try again/],
    ["refused: sound=fixture reason=undeclared", /sound.*no longer available/],
    ["refused: sound=fixture reason=value", /sound.*list/],
    ["refused: sound=fixture reason=unheld", /plugin.*try again/],
    ["refused: sound=fixture reason=reply", /could not save this setting.*why.*Try again/],
    ["refused: feedback=\"fixture\" reason=value", /sound.*list/],
    ["refused: feedback=\"fixture\" reason=voxtype-missing", /Voice.*try again/],
    ...["one-of-presets", "one-of:a|b"].map(want => [`refused: setting=example want=${want}`, /Choose a value from the list/]),
    ...["empty", "multiline", "too-long", "unclosed-quote", "no-field"].map(reason => [`refused: setting=example want=datetime-format reason=${reason}`, /date or time format is invalid/]),
    ["refused: setting=example want=at-least:0", /at least 0/],
    ["refused: setting=example want=at-most:40", /at most 40/],
    ["refused: key=example undeclared", /shortcut is no longer available/],
    ...["want=string-or-null", "must be a string such as SUPER+SPACE"].map(reason => [`refused: key=example ${reason}`, /Select the shortcut field/]),
    ...['has an empty part: "SUPER+"', "ends in the modifier SUPER and names no key", 'names no key: ""'].map(reason => [`refused: key=example ${reason}`, /shortcut needs a key/]),
    ['refused: key=example has the unknown modifier "META", want one of SUPER, SHIFT, CTRL, ALT, MOD2, MOD3, MOD5', /could not use this shortcut/],
    ["refused: key=example repeats the modifier SUPER", /shortcut repeats a key/],
    ["refused: placed=acme.example reason=no-bar-widget", /no bar item/],
    ...["refused: action=example reason=undeclared", "refused: tui=example reason=undeclared", "refused: tui=example reason=args"].map(raw => [raw, /action is no longer available/]),
    ["refused: action=example reason=not-offered", /setup step is not needed/],
    ["refused: action=example reason=row-changed", /row has changed/],
    ["refused: tui=remove reason=busy-other", /Finish the open window first/],
    ["refused: requirements=acme.example reason=satisfied", /All the requested programs are up to date/],
    ["refused: notices=full limit=8", /Close an open setup notice/],
    ["refused: tui=core/plugin-add reason=launcher-missing", /needs xdg-terminal-exec to open the setup window/],
    ...["unread", "none", "ambiguous", "failed", "unconfirmed"].map(reason =>
        [`refused: tui=core/ssh reason=focus-${reason}`, /Select your terminal before you type.*session opened there.*could not focus it/]),
    ["refused: tui=core/ssh reason=launcher-failed", /could not open your terminal.*try again/i],
    ["refused: tui=core/ssh reason=launcher-reply", /could not confirm.*session.*Check your terminal before trying again/],
    ["refused: secret=slack:T0ACME reason=busy", /saving another account/],
    ...["undeclared", "unlisted"].map(reason => [`refused: secret=slack:T0ACME reason=${reason}`, /account is no longer available/]),
    ["refused: secret=slack:T0ACME reason=not-offered", /account has changed/],
    ["refused: secret=slack:T0ACME reason=value", /key on one line/],
    ["refused: secret write failed start-failed", /could not open your keyring/],
    ["refused: secret write failed exit=1", /could not change the saved account/],
    ["refused: secret write failed locked", /keyring is locked/],
    ["build failed: service: refused: capability=notifications held-by=acme.other", /Another plugin uses this feature/],
    ["refused: capability=lock held-by=acme.other", /Another plugin uses this feature/],
    ["refused: hyprland.monitors=acme.example held-by=acme.other", /Another plugin already sets up the displays/],
    ["refused: idle-setting=lock reason=stale", /changed on another page/],
    ["refused: idle-setting=lock owner=vgs.lock reason=off", /Turn on the plugin that locks the screen to change this time/],
    ["refused: idle-setting=lock owner=none", /No plugin that locks the screen is installed/],
    ["refused: preview=voice reason=none", /cannot play a preview now/],
    ["refused: add-choice=voiceAccount reason=undeclared", /no longer offers that entry/],
    ["build failed: service: file:///fixture/Service.qml:12: No such type", /plugin could not start/],
    ["refused: restart=owed", /Restart VGS/],
    ["refused: page-open=cancelled", /cancelled/],
    ["refused: page-open=unsaved", /could not be saved.*Check your edits.*try again/],
    ["hyprland: appearance declaration ignored for acme.example: already owned by acme.other", /Another plugin controls the window appearance/],
    ["hyprland: input:scroll_factor for acme.example:speed skipped: already set by acme.other:speed", /Another plugin controls this setting/],
    ["hyprland: input:scroll_factor for acme.example:speed skipped: want=whole-number", /saved setting is invalid/],
    ["hyprland: shell.json keys.old names no bind of acme.example", /ignored a saved shortcut/],
    ["hyprland: pad 2 of vgs.scratchpads skipped: class=org.vgs.pad held by pad 1", /same window class/],
    ["hyprland: pad 2 of vgs.scratchpads skipped: class=\"org vgs\" want=^[A-Za-z0-9_.-]+$", /cannot use this window class/],
    ["hyprland: pads of acme.pads skipped: already defined by vgs.scratchpads", /Another plugin already has these pads/],
    ["menu: style.bar for acme.example skipped: already listed by acme.other", /Another plugin adds this launcher row/]
];
// Already parsed device facts only. No device or compositor command runs.
const core = path.join(__dirname, "..", "shell", "Core");
const producer = load(path.join(core, "PluginLogic.js"));
const keyLogic = load(path.join(core, "..", "Ui", "foundation", "KeyNavLogic.js"));
const keyNames = Object.assign(keyLogic.symbolNames(producer.CAPTURE_KEY_NAMES), {
    "CODE:44": { keysym: "Cyrillic_zhe", codepoint: 0x0436 }
});
const shortcutText = shortcut => keyLogic.shortcutText(shortcut, keyNames);
const layer = load(path.join(core, "HyprlandLayer.js"));
const manifest = JSON.parse(fs.readFileSync(path.join(__dirname, "smoke", "fixtures", "plugins", "acme.hyprland", "manifest.json"), "utf8"));
const problemsSource = fs.readFileSync(path.join(core, "HyprlandLayer.qml"), "utf8");
const problemBlocks = [...problemsSource.matchAll(/readonly property var problems: \{\n([\s\S]*?)^    \}/gm)];
assert.equal(problemBlocks.length, 1, "extractor: one actual HyprlandLayer.problems binding");
const HYPRLAND = [
    ["touchpad", false, ["fixture-touchpad"], "", null, null, null],
    ["touchpad", false, null, "", null, null, null],
    ["touchpad", false, [], "", null, "Hyprland finds no touchpad", /could not complete this action/],
    ["touchpad", false, null, "fixture-read-failed", null, "touchpads unread: fixture-read-failed", /could not complete this action/],
    ["touchpad", false, ['fixture-"touchpad'], "", null, "touchpad name refused", /could not complete this action/],
    ["touchpad", false, ["fixture-\\touchpad"], "", null, "touchpad name refused", /could not complete this action/],
    ["touchpad", false, ["fixture-\ntouchpad"], "", null, "touchpad name refused", /could not complete this action/],
    ["touchpad", false, ["fixture-touchpad"], "", "acme.other:touchpad", "already set by acme.other:touchpad", /Another plugin controls this setting/],
    ["repeatRate", 25.5, [], "", null, "want=whole-number", /saved setting is invalid/],
    ["layouts", 'us"', [], "", null, "want=characters:" + layer.OPTION_STRING.source, /saved setting is invalid/]
];
for (const [setting, value, touchpads, failure, heldBy, reason, cause] of HYPRLAND) {
    const section = producer.hyprlandSection({ plugins: [{ id: manifest.id, [setting]: value }] }, manifest);
    const out = { written: [], conflicts: [], refusals: [] };
    const held = heldBy === null ? {} : { [manifest.hyprland.options[setting]]: heldBy };
    layer.optionLines(section, held, touchpads, failure, out);
    const errors = vm.runInNewContext("(() => {" + problemBlocks[0][1] + "})()", {
        Logic: producer, Registry: { manifests: {} }, sections: [section], monitorDocument: null, bindSnapshot: null, permissionsWanted: false,
        machine: { failure: "" }, rendered: { conflicts: [], appearanceConflicts: [], padConflicts: [], optionConflicts: out.conflicts, optionRefusals: out.refusals, permissions: null, permissionConflicts: [] }
    });
    if (reason === null) {
        same(errors, []);
        assert.equal(out.written.length, touchpads === null ? 0 : 1, "a valid touchpad value is not refused");
    } else {
        assert.equal(errors.length, 1, "the shipped producer must reach the display");
        assert.equal(errors[0].error, `hyprland: ${manifest.hyprland.options[setting]} for ${manifest.id}:${setting} skipped: ${reason}`);
        CASES.push([errors[0].error, cause]);
    }
}
// The withheld-setting line, as PluginLogic.deliveredSettings states it for
// a backup-model item a hand edit left without its name, the item list the
// core's list type refuses.
const jarvisDir = path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis");
const jarvis = producer.validateManifest(JSON.parse(fs.readFileSync(path.join(jarvisDir, "manifest.json"), "utf8")), jarvisDir).manifest;
const nameless = producer.deliveredSettings({ plugins: [{ id: jarvis.id, fallbacks: [{ brain: "cli:fixture", model: "" }] }] }, jarvis);
assert.equal(nameless.withheld.length, 1, "the shipped producer must reach the display");
CASES.push([nameless.withheld[0], /cannot use a saved setting/]);
// The permission block's problems, as HyprlandLayer.permissionLines states
// them: a withheld block and a loaded one withheld each name their cause
// under the declaring plugin, a later declaring plugin is a conflict, and a
// block in force is no problem, and a layer held for Hyprland's record says
// so. rows: [name, permissions, conflicts, want, waiting]
const PERMISSION_PROBLEMS = [
    ["withheld", { id: "acme.remote", state: "withheld", error: "fixture cause" }, [],
        [{ id: "acme.remote", dir: "acme.remote", error: "hyprland: permission rules of acme.remote withheld: fixture cause" }]],
    ["withheld while loaded", { id: "acme.remote", state: "withheld-loaded", error: "fixture cause; loaded" }, [],
        [{ id: "acme.remote", dir: "acme.remote", error: "hyprland: permission rules of acme.remote withheld: fixture cause; loaded" }]],
    ["a later declaring plugin", { id: "acme.remote", state: "enforced", error: "" }, [{ id: "acme.later", heldBy: "acme.remote" }],
        [{ id: "acme.later", dir: "acme.later", error: "hyprland: permission rules of acme.later skipped: already declared by acme.remote" }]],
    ["in force", { id: "acme.remote", state: "enforced", error: "" }, [], []],
    ["waiting for Hyprland's record", null, [], [{ id: "", dir: "/state/hypr/vgs.lua", error: "hyprland: the layer waits for Hyprland's record of your permission rules" }], true]
];
for (const [name, permissions, permissionConflicts, want, waiting] of PERMISSION_PROBLEMS) {
    const errors = vm.runInNewContext("(() => {" + problemBlocks[0][1] + "})()", {
        Logic: producer, Registry: { manifests: {} }, sections: [], monitorDocument: null, bindSnapshot: null, machine: { failure: "" },
        permissionsWanted: waiting === true, permissionsReady: waiting !== true, path: "/state/hypr/vgs.lua",
        rendered: { conflicts: [], appearanceConflicts: [], padConflicts: [], optionConflicts: [], optionRefusals: [], permissions, permissionConflicts }
    });
    same(errors, want, "permission problems: " + name);
}
const UNKNOWN = [
    "hyprland: input.repeat_rate for acme.hyprland:repeatRate skipped: future failure",
    "hyprland: input.repeat_rate for acme.hyprland:repeatRate skipped: want=future",
    "hyprland: input.repeat_rate for acme.hyprland:repeatRate skipped: want=number trailing",
    "hyprland: input.repeat_rate for acme.hyprland:repeatRate skipped: want=at-most:unknown",
    "hyprland: device.touchpad.enabled for acme.hyprland:touchpad skipped: touchpads unread: want=boolean",
    "someone quoted hyprland: input.repeat_rate for acme.hyprland:repeatRate skipped: want=number",
    "", "unexpected diagnostic=failed", "refused: secret=x reason=future", "refused: tui=core/x reason=launcher-missing-extra", "someone quoted refused: user-config=unwritable", "build failed: service: script says reason=launcher-missing"];

function verify(logic) {
    for (const raw of ["ok", "ok hidden=acme.widget"]) assert.equal(logic.line(raw), "");
    for (const [raw, cause] of CASES) {
        const text = logic.line(raw);
        assert.match(text, cause, raw);
        assert.notEqual(text, raw);
        assert.doesNotMatch(text, /fixture|permission denied|second line/, raw);
        assert.doesNotMatch(text, /(?:refused:|build failed:|hyprland:|\b[a-z][a-z-]*=|file:\/\/)/, raw);
    }
    for (const raw of UNKNOWN.slice(0, -1)) {
        const text = logic.line(raw);
        assert.match(text, /could not complete this action/, raw);
        assert.doesNotMatch(text, /(?:hyprland:|refused:|\b[a-z][a-z-]*=)/, raw);
    }
    assert.match(logic.line(UNKNOWN.at(-1)), /plugin could not start/, "embedded unrelated codes must not change the failure cause");
    // The problem explanation is the product result: key spelling, display
    // name and actionable page reference, not the raw diagnostic ids.
    const pages = load(path.join(core, "..", "Commons", "PageReference.js"));
    const unsaved = logic.line("refused: page-open=unsaved", [], shortcutText, { page: "vgs.voice", tab: "Settings" });
    same([pages.parse(unsaved).page, pages.parse(unsaved).tab], ["vgs.voice", "Settings"]);
    assert.match(unsaved, /Check your edits.*try again/);
    for (const [shortcut, displayed] of [["SUPER+COMMA", "Super+Comma"], ["SUPER+PERIOD", "Super+Period"], ["SUPER+code:44", "Super+Ж"]])
    for (const holder of ["acme.other", "acme.other:toggle"]) {
        const text = logic.line("hyprland: " + shortcut + " for acme.example:toggle skipped: already bound by " + holder,
            [{ id: "acme.other", name: "Other app" }], shortcutText);
        assert.ok(text.includes(displayed), "the shared formatter supplies printable symbols and the active layout name");
        assert.match(text, /Other app/);
        assert.doesNotMatch(pages.plain(text), /acme\./);
        const reference = pages.parse(text);
        same([reference.page, reference.tab], ["acme.example", "Settings/Keys"]);
    }
    // A withheld setting is named by its Settings label and links its field.
    const withheld = logic.line(nameless.withheld[0], [{ id: jarvis.id, name: jarvis.name, schema: jarvis.schema }], shortcutText);
    assert.ok(pages.plain(withheld).includes(jarvis.schema.fallbacks.label), "the withheld setting is named by its label");
    same([pages.parse(withheld).page, pages.parse(withheld).tab], [jarvis.id, "Settings/fallbacks"]);
}

// Like the Dev Tools handler test, execute the QML source under Node with
// capability doubles. No second implementation or QML parsing library.
function windowContext(logic, source) {
    const names = ["stepKey", "replyOf", "keep", "secretStep", "listStep", "addPlugin", "resetVgs", "storeSecret", "clearSecret", "actSource", "sourceKey", "tuiKey", "openTui", "settingPage", "openPage", "openPane"];
    const functions = names.map(name => {
        const found = [...source.matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
        assert.equal(found.length, 1, `extractor: one actual Window.${name}`);
        return found[0][0];
    });
    const logs = [];
    const ctx = { Reply: logic, replies: {}, writing: null, notice: "", plugins: [], shell: { manager: {} }, console: { warn: line => logs.push(line) } };
    ctx.root = ctx;
    vm.createContext(ctx);
    vm.runInContext(functions.join("\n"), ctx);
    return { ctx, logs };
}

function verifyCallers(logic, source, page) {
    const { ctx, logs } = windowContext(logic, source);
    for (const [raw] of CASES) {
        assert.equal(ctx.keep("plugin", raw), raw, "keep returns the unchanged machine reply");
        assert.equal(ctx.replyOf("plugin"), logic.line(raw), "page reads the mapped manager reply");
        assert.equal(logs.at(-1), "settings: plugin " + raw, "logs retain the original diagnostic");
        ctx.shell.manager.add = () => raw;
        assert.equal(ctx.addPlugin(), raw, "add returns the unchanged machine reply");
        assert.equal(ctx.notice, logic.line(raw), "the list reads the mapped refusal");
        assert.equal(logs.at(-1), "settings: add " + raw);
        ctx.shell.manager.reset = () => raw;
        assert.equal(ctx.resetVgs(), raw, "reset returns the unchanged machine reply");
        assert.equal(ctx.notice, logic.line(raw), "the list reads the mapped refusal");
        assert.equal(logs.at(-1), "settings: reset " + raw);
    }
    for (const raw of ["ok", "ok hidden=acme.widget"]) {
        const before = logs.length;
        assert.equal(ctx.keep("plugin", raw), raw);
        assert.equal(ctx.replyOf("plugin"), "");
        ctx.shell.manager.add = () => raw;
        assert.equal(ctx.addPlugin(), raw);
        assert.equal(ctx.notice, "");
        ctx.shell.manager.reset = () => raw;
        assert.equal(ctx.resetVgs(), raw);
        assert.equal(ctx.notice, "");
        assert.equal(logs.length, before, "success clears the message without a refusal log");
    }
    for (const reason of ["start-failed", "exit=1", "locked", "future=unknown"]) {
        let done;
        ctx.shell.manager.storeSecret = (id, key, account, value, callback) => { same([id, key, account, value], ["plugin", "accounts", "account", "fixture-key"]); done = callback; return "ok"; };
        assert.equal(ctx.storeSecret("plugin", "accounts", "account", "fixture-key"), "ok");
        same(ctx.writing, { step: "plugin/accounts/account", verb: "store" });
        done({ ok: false, reason });
        assert.equal(ctx.writing, null);
        assert.equal(ctx.replyOf("plugin", "accounts", "account"), logic.line("refused: secret write failed " + reason));
        assert.equal(logs.at(-1), "settings: plugin/accounts/account refused: secret write failed " + reason);
    }
    let done;
    ctx.shell.manager.clearSecret = (id, key, account, callback) => { done = callback; return "ok"; };
    assert.equal(ctx.clearSecret("plugin", "accounts", "account"), "ok");
    same(ctx.writing, { step: "plugin/accounts/account", verb: "clear" }, "a clear names its verb");
    done({ ok: true, reason: null });
    assert.equal(ctx.writing, null);
    assert.equal(ctx.replyOf("plugin", "accounts", "account"), "");
    const other = { step: "other", verb: "store" };
    ctx.writing = other;
    ctx.secretStep("plugin", "store", callback => { done = callback; return "refused: secret=account reason=busy"; });
    assert.equal(ctx.writing, other, "a refused write leaves the current owner alone");
    done({ ok: false, reason: "exit=1" });
    assert.equal(ctx.writing, other, "another owner's completion cannot clear this owner");
    ctx.writing = null;

    // A key's source action and its writes keep their replies apart: a
    // refused source reads under its own key, and a write's success or
    // failure leaves it, as the source's success leaves the write's.
    const refusedSource = "refused: tui=make reason=busy-other";
    ctx.shell.manager.act = (id, key, row, rowAction) => { same([id, key, row, rowAction], ["plugin", "accounts", "account", "source"]); return refusedSource; };
    assert.equal(ctx.actSource("plugin", "accounts", "account"), refusedSource);
    assert.equal(ctx.replyOf("plugin", "accounts", ctx.sourceKey("account")), logic.line(refusedSource));
    ctx.keep(ctx.stepKey("plugin", "accounts", "account"), "refused: secret write failed locked");
    ctx.keep(ctx.stepKey("plugin", "accounts", "account"), "ok");
    assert.equal(ctx.replyOf("plugin", "accounts", ctx.sourceKey("account")), logic.line(refusedSource), "a write's success leaves the source's refusal");
    ctx.keep(ctx.stepKey("plugin", "accounts", "account"), "refused: secret write failed locked");
    ctx.shell.manager.act = () => "ok";
    ctx.actSource("plugin", "accounts", "account");
    assert.equal(ctx.replyOf("plugin", "accounts", ctx.sourceKey("account")), "");
    assert.equal(ctx.replyOf("plugin", "accounts", "account"), logic.line("refused: secret write failed locked"), "the source's success leaves the write's failure");
    ctx.keep(ctx.stepKey("plugin", "accounts", "account"), "ok");

    // A setup screen and a status entry can have one name, as Jarvis's
    // `accounts` are: each keeps its own reply.
    const refusedScreen = "refused: tui=accounts reason=disabled";
    ctx.shell.manager.openTui = (id, name) => { same([id, name], ["plugin", "accounts"]); return refusedScreen; };
    ctx.keep("plugin/accounts", "ok");
    assert.equal(ctx.openTui("plugin", "accounts"), refusedScreen, "a setup screen's open returns the unchanged machine reply");
    assert.equal(ctx.replyOf("plugin", ctx.tuiKey("accounts")), logic.line(refusedScreen), "the page reads the mapped refusal under the screen's step");
    assert.equal(ctx.replyOf("plugin", "accounts"), "", "a setup screen's refusal reads under the status entry of its name");
    ctx.shell.manager.openTui = () => "ok";
    assert.equal(ctx.openTui("plugin", "accounts"), "ok");
    assert.equal(ctx.replyOf("plugin", ctx.tuiKey("accounts")), "", "an opened screen clears its refusal");

    const bindings = [...page.matchAll(/Callout \{\s+required property string modelData\n\s+text: ([^\n]+)/g)];
    assert.equal(bindings.length, 1, "extractor: the Registry error delegate has one display binding");
    for (const [modelData] of [
        ...CASES.filter(([raw]) => raw.startsWith("build failed:") || raw.startsWith("hyprland:")),
        ["hyprland: SUPER+code:44 for acme.example:toggle skipped: already bound by acme.other"]
    ]) {
        const drawn = vm.runInNewContext(bindings[0][1], { Reply: logic, modelData, page: { panel: { plugins: [] } }, ShortcutLabels: { shortcutText } });
        assert.equal(drawn, logic.line(modelData, [], shortcutText), "the actual delegate maps its current error with the shared formatter");
    }
}

// Save handlers must show the cause returned by their own write. A stale
// message or the first result of a two-write reset can hide a failed save.
const saveSources = {};
saveSources["vgs.capture/Options.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.capture/Options.qml"), "utf8");
saveSources["vgs.fonts/Pane.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.fonts/Pane.qml"), "utf8");
saveSources["vgs.glass/Pane.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.glass/Pane.qml"), "utf8");
saveSources["vgs.keyboard/KeyboardControls.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.keyboard/KeyboardControls.qml"), "utf8");
saveSources["vgs.motion/Pane.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.motion/Pane.qml"), "utf8");
saveSources["vgs.mouse/MouseControls.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.mouse/MouseControls.qml"), "utf8");
saveSources["vgs.sounds/Pane.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.sounds/Pane.qml"), "utf8");
saveSources["vgs.tailscale/TailscaleBody.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.tailscale/TailscaleBody.qml"), "utf8");
saveSources["vgs.ui/Pane.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.ui/Pane.qml"), "utf8");
saveSources["vgs.vpn/AutoConnect.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.vpn/AutoConnect.qml"), "utf8");
saveSources["vgs.vpn/Service.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.vpn/Service.qml"), "utf8");
saveSources["vgs.vpn/VpnBody.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.vpn/VpnBody.qml"), "utf8");
saveSources["vgs.windows/Pane.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.windows/Pane.qml"), "utf8");
saveSources["vgs.windows/ShadowSettings.qml"] = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.windows/ShadowSettings.qml"), "utf8");
const saveCommons = { "qs.Commons 1.0": { SettingValues: load(path.join(core, "..", "Commons", "SettingValues.js")) } };
const keyboard = load(path.join(__dirname, "../shell/plugins/vgs.keyboard/KeyboardLogic.js"));
const tailscale = load(path.join(__dirname, "../shell/plugins/vgs.tailscale/TailscaleLogic.js"), saveCommons);
const vpn = load(path.join(__dirname, "../shell/plugins/vgs.vpn/VpnLogic.js"), saveCommons);

function verifySaves(logic, sources) {
    const ctx = { Reply: logic, console: { warn() {} }, pollChoices: [60], starred: [],
        wiredIdentity: { value: [{ subnet: "192.0.2.0/24", router: "00:11:22:33:44:55" }] },
        shell: { settings: { trustedNetworks: [] } } };
    ctx.root = ctx;
    vm.createContext(ctx);
    function handler(file, name) {
        const blocks = [...sources[file].matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
        assert.equal(blocks.length, 1, file + ": " + name);
        vm.runInContext(blocks[0][0], ctx);
        return ctx[name];
    }
    const keys = "vgs.keyboard/KeyboardControls.qml";
    const mouse = "vgs.mouse/MouseControls.qml";
    handler(mouse, "saveReply");
    handler(mouse, "openSettingsFile");
    const setMouse = handler(mouse, "setValue");
    const unsetMouse = handler(mouse, "useHyprlandValue");
    const tail = "vgs.tailscale/TailscaleBody.qml";
    const body = "vgs.vpn/VpnBody.qml";
    const resetLayout = handler(keys, "useSystemLayout");
    handler(keys, "saved");
    ctx.firstFocus = { forceActiveFocus() {} };
    ctx.Qt = { TabFocusReason: "tab" };
    function poll(file) {
        const action = sources[file].match(/objectName: "(?:vpn|tailscale)-poll"[^{}]*onActivated: (index => [^\n]+(?:\n[\s\S]*?\n                        \})?)/);
        assert.ok(action, file + ": poll choice");
        return vm.runInContext(action[1], ctx);
    }
    ctx.replied = handler(body, "answered");
    const saves = [
        [handler("vgs.capture/Options.qml", "save"), ["delay", 3], "failedSave"],
        ...["fonts", "glass", "motion", "ui", "windows"].map(id => [handler("vgs." + id + "/Pane.qml", "answer"), null, "failedSave"]),
        [handler("vgs.sounds/Pane.qml", "choose"), [{ id: "fixture", event: "ping" }, { value: "off" }], "failedSave"],
        [setMouse, ["sensitivity", 0], "failedSave"],
        [unsetMouse, ["sensitivity"], "failedSave"],
        [handler(keys, "setValue"), ["layouts", "us"], "failedSave"],
        [handler(keys, "useHyprlandValue"), ["repeatRate"], "failedSave"],
        [resetLayout, [], "failedSave"],
        [handler(tail, "star"), ["fixture"], "failedSave", tailscale],
        [poll(tail), [0], "failedSave"],
        [handler("vgs.vpn/AutoConnect.qml", "save"), ["autoConnect", ""], "localProblem"],
        [poll(body), [0], "failedSave"],
        [handler("vgs.vpn/Service.qml", "captured"), [], "wiredProblem", vpn]
    ];
    const refused = "refused: user-config=newer path=/fixture";
    const future = "refused: setting=fixture want=future";
    for (const [reply, expected] of [[refused, /newer.*Update VGS/], [future, /could not save this setting.*why.*Try again/], ["ok", /^$/]]) {
        const write = () => reply;
        ctx.shell.configure = { set: write, unset: write };
        ctx.shell.ipc = { call: write };
        ctx.sounds = { choose: write };
        for (const [save, args, field = "problem", Logic] of saves) {
            ctx.Logic = Logic;
            ctx[field] = "stale";
            save(...(args || (field === "failedSave" ? ["fixture", reply] : [reply])));
            const text = field === "failedSave" ? ctx.failedSave?.message ?? "" : ctx[field];
            assert.match(text, expected, save.name + ": " + reply);
            assert.doesNotMatch(text, /fixture/);
        }
    }
    const editorCalls = [];
    const references = load(path.join(core, "../Commons/PageReference.js"));
    let completion;
    ctx.shell.surfaces = { openPage(page, tab, done) {
        editorCalls.push([references.file(page), tab]);
        completion = done;
        return "ok";
    } };
    const row = sources[mouse].match(/\n        refusal: (.+)\n        onRefusalActivated: (.+)/);
    assert.ok(row);
    ctx.problem = "panel problem";
    for (const state of ["malformed", "unparseable"]) {
        const reply = "refused: user-config=" + state + " path=/fixture/other.json";
        ctx.shell.configure.set = ctx.shell.configure.unset = () => reply;
        setMouse("sensitivity", 0);
        ctx.setting = "sensitivity";
        const problem = vm.runInContext(row[1], ctx);
        assert.equal(problem.message, logic.line(reply));
        assert.equal(problem.action, "Open settings file");
        ctx.setting = "accelProfile";
        assert.equal(vm.runInContext(row[1], ctx), null, "an unrelated row stays silent");
        unsetMouse("accelProfile");
        assert.equal(vm.runInContext(row[1], ctx).action, "Open settings file");
        vm.runInContext(row[2], ctx);
        same(editorCalls.at(-1), ["vgshell/shell.json", ""]);
        completion("refused: file=\"/fixture/other.json\" reason=unreadable");
        assert.match(ctx.failedSave.message, /could not read the settings file/);
        assert.doesNotMatch(ctx.failedSave.message, /fixture/);
        assert.equal(ctx.problem, "panel problem");
    }
    assert.equal(editorCalls.length, 2);
    assert.match(logic.settingsFileOpenProblem("refused: file=\"/fixture/other.json\" reason=missing"), /could not find.*saving the setting again/);
    assert.match(logic.settingsFileOpenProblem("refused: file=\"/fixture/other.json\" reason=future"), /could not tell why.*Try again/);
    ctx.shell.surfaces.openPage = () => "refused: tui=core/edit reason=busy-other";
    vm.runInContext(row[2], ctx);
    assert.match(ctx.failedSave.message, /Close the other editor window/);
    completion("refused: file=\"/fixture/other.json\" reason=missing");
    assert.match(ctx.failedSave.message, /Close the other editor window/, "an earlier answer cannot replace a later refusal");
    for (const reply of [refused, future, "refused: user-config=unreadable path=/fixture",
        "refused: user-config=malformed-extra path=/fixture", "someone quoted refused: user-config=malformed"]) {
        ctx.saveReply("sensitivity", reply);
        assert.equal(ctx.failedSave.action, "", reply);
    }
    ctx.saveReply("sensitivity", "ok");
    assert.equal(ctx.failedSave, null);
    assert.equal(ctx.problem, "panel problem");
    ctx.Logic = keyboard;
    ctx.sources = [];
    ctx.held = null;
    const saveLayouts = handler(keys, "saveSources");
    handler(keys, "openSettingsFile");
    const keyboardRow = sources[keys].match(/\n        refusal: (.+)\n        onRefusalActivated: (.+)/);
    assert.ok(keyboardRow);
    for (const [method, action] of [["set", () => saveLayouts([{ code: "us", variant: "" }])], ["unset", resetLayout]]) {
        for (const [results, keys, expected] of [
            [[refused], ["variants"], /newer.*Update VGS/],
            [["ok", future], ["variants", "layouts"], /could not save this setting.*why.*Try again/],
            [["ok", "ok"], ["variants", "layouts"], /^$/]
        ]) {
            const calls = [];
            ctx.shell.configure[method] = key => {
                calls.push(key);
                return results[calls.length - 1];
            };
            ctx.problem = "panel problem";
            ctx.failedSave = null;
            action();
            same(calls, keys);
            assert.match(ctx.failedSave?.message ?? "", expected, method + " " + keys.at(-1));
            assert.equal(ctx.failedSave?.key, results.at(-1) === "ok" ? undefined : "layouts");
            assert.equal(ctx.problem, "panel problem");
        }
        for (const [state, index] of [["malformed", 0], ["unparseable", 1]]) {
            const calls = [];
            ctx.shell.configure[method] = key => {
                calls.push(key);
                return calls.length === index + 1 ? "refused: user-config=" + state + " path=/fixture/not-the-settings-file" : "ok";
            };
            action();
            same(calls, ["variants", "layouts"].slice(0, index + 1));
            assert.equal(ctx.held, null);
            ctx.setting = "variants";
            assert.equal(vm.runInContext(keyboardRow[1], ctx), null, "there is no duplicate variant error");
            ctx.setting = "layouts";
            const result = vm.runInContext(keyboardRow[1], ctx);
            assert.equal(result.message, logic.settingsFile.message);
            assert.equal(result.action, "Open settings file");
            ctx.shell.surfaces.openPage = (page, tab, done) => {
                same([references.file(page), tab], ["vgshell/shell.json", ""]);
                completion = done;
                return "ok";
            };
            vm.runInContext(keyboardRow[2], ctx);
            completion("refused: tui=core/edit reason=busy-other");
            assert.match(ctx.failedSave.message, /Close the other editor window/);
            assert.equal(ctx.failedSave.key, "layouts");
            assert.equal(ctx.problem, "panel problem");
        }
    }
    const add = handler(keys, "addSource");
    const problem = sources[keys].match(/readonly property string problem: (.+)/);
    assert.ok(problem);
    ctx.shortcutProblem = "";
    ctx.layoutChoice = ctx.variantChoice = 0;
    ctx.catalog = [{ code: "de" }];
    ctx.variants = [{ code: "" }];
    ctx.sources = ["us", "fr", "es", "it"].map(code => ({ code, variant: "" }));
    let focus = 0;
    ctx.addRow = { expanded: true, focusItem: { forceActiveFocus() { focus++; } } };
    const writes = [];
    ctx.shell.configure.set = key => {
        writes.push(key);
        return writes.length === 2 ? "refused: user-config=malformed path=/fixture" : "ok";
    };
    add();
    assert.match(vm.runInContext(problem[1], ctx), /four layouts/);
    same(writes, []);
    ctx.sources = ctx.sources.slice(0, 1);
    add();
    same(writes, ["variants", "layouts"]);
    assert.equal(ctx.failedSave.key, "layouts");
    assert.equal(ctx.addRow.expanded, true, "the second refusal leaves the picker open");
    assert.equal(focus, 0);
    add();
    same(writes, ["variants", "layouts", "variants", "layouts"]);
    assert.equal(vm.runInContext(problem[1], ctx), "", "a successful retry clears the limit");
    assert.equal(ctx.failedSave, null);
    assert.equal(ctx.addRow.expanded, false);
    assert.equal(focus, 1);

    const damaged = "refused: user-config=malformed path=/fixture/other.json";
    const capture = "vgs.capture/Options.qml";
    const saveCapture = handler(capture, "save");
    const openCaptureFile = handler(capture, "openSettingsFile");
    for (const reply of [damaged, "refused: user-config=unparseable path=/fixture"]) {
        ctx.shell.ipc.call = () => reply;
        saveCapture("delay", 3);
        same([ctx.failedSave.key, ctx.failedSave.message, ctx.failedSave.action], ["delay", logic.settingsFile.message, "Open settings file"]);
        openCaptureFile();
        same(editorCalls.at(-1), ["vgshell/shell.json", ""]);
        completion("refused: tui=core/edit reason=busy-other");
        assert.match(ctx.failedSave.message, /Close the other editor window/);
        openCaptureFile();
        ctx.shell.ipc.call = () => "ok";
        saveCapture("cursor", true);
        completion("refused: file=fixture reason=missing");
        assert.equal(ctx.failedSave, null, "a late editor reply cannot undo the latest choice");
    }
    ctx.Logic = tailscale;
    const openTailscaleFile = handler(tail, "openSettingsFile");
    const star = handler(tail, "star");
    const delay = poll(tail);
    for (const [save, key] of [[() => star("fixture"), "starred"], [() => delay(0), "pollSeconds"]]) {
        for (const reply of [damaged, "refused: user-config=unparseable path=/fixture"]) {
            ctx.shell.configure.set = () => reply;
            save();
            same([ctx.failedSave.key, ctx.failedSave.message, ctx.failedSave.action], [key, logic.settingsFile.message, "Open settings file"]);
            openTailscaleFile();
            same(editorCalls.at(-1), ["vgshell/shell.json", ""]);
            completion("refused: tui=core/edit reason=busy-other");
            assert.match(ctx.failedSave.message, /Close the other editor window/);
            assert.equal(ctx.failedSave.key, key);
            openTailscaleFile();
            ctx.shell.configure.set = () => "ok";
            save();
            completion("refused: file=fixture reason=missing");
            assert.equal(ctx.failedSave, null, "a late editor reply cannot undo a successful save");
        }
    }
    ctx.modelData = { id: "launcher" };
    for (const [id, fields] of Object.entries({
        fonts: ["interfaceFont", "terminalFont"],
        glass: ["glassEnabled", "glassStyle", "launcher", "windowGlow", "restore"],
        motion: ["motion", "motionStyle", "motionSpeed", "windowAnimations"],
        ui: ["controlRadius", "cardShape"],
        windows: ["windowRadius", "borderWidth"]
    })) {
        const file = "vgs." + id + "/Pane.qml";
        const answer = handler(file, "answer");
        handler(file, "openSettingsFile");
        const rows = [...sources[file].matchAll(/^[ \t]*refusal: (.+)\n[ \t]*onRefusalActivated: (.+)$/gm)];
        assert.equal(rows.length, fields.length, file);
        for (const [index, key] of fields.entries()) {
            answer(key, damaged);
            const visible = rows.map(row => vm.runInContext(row[1], ctx)?.message ?? "");
            same(visible, fields.map(field => field === key ? logic.settingsFile.message : ""), key);
            vm.runInContext(rows[index][2], ctx);
            completion("refused: tui=core/edit reason=busy-other");
            assert.match(ctx.failedSave.message, /Close the other editor window/);
            assert.equal(ctx.failedSave.key, key);
            answer(key, "ok");
            assert.equal(ctx.failedSave, null);
        }
    }
    const shadows = sources["vgs.windows/ShadowSettings.qml"];
    ctx.key = "shadowRange";
    ctx.failedSave = logic.saveRefusal(ctx.key, damaged);
    ctx.refusal = vm.runInContext(shadows.match(/readonly property var refusal: (.+)/)[1], ctx);
    ctx.validationProblem = "";
    const shadowProblem = shadows.match(/problem: (validationProblem.+\n.+)/)[1];
    const link = references.parse(vm.runInContext(shadowProblem, ctx));
    same([link.words, references.file(link.page)], ["Open settings file", "vgshell/shell.json"]);
    ctx.validationProblem = "Enter a whole number.";
    assert.equal(vm.runInContext(shadowProblem, ctx), ctx.validationProblem);

    const glass = "vgs.glass/Pane.qml";
    for (const name of ["answer", "write", "writeSurfaces", "setSurface", "choose", "restore"]) handler(glass, name);
    ctx.rows = [{ id: "launcher", defaultOn: true }];
    ctx.saved = {};
    ctx.remembered = { launcher: "off" };
    for (const [key, choose] of [["launcher", () => ctx.choose(ctx.rows[0], false)], ["restore", ctx.restore]]) {
        for (const failure of [1, 2]) {
            const calls = [];
            const write = name => {
                calls.push(name);
                return calls.length === failure ? damaged : "ok";
            };
            ctx.appearance = { set: write, unset: write };
            choose();
            same(calls, ["glassSurfaces", "glassRememberedChoices"].slice(0, failure));
            same([ctx.failedSave.key, ctx.failedSave.message, ctx.failedSave.action],
                [key, logic.settingsFile.message, "Open settings file"]);
        }
    }
    const sounds = "vgs.sounds/Pane.qml";
    const chooseSound = handler(sounds, "choose");
    handler(sounds, "openSettingsFile");
    handler(sounds, "test");
    const soundRow = sources[sounds].match(/refusal: (.+)\n\s*onRefusalActivated: (.+)/);
    const warning = sources[sounds].match(/warning: (.+)/)[1];
    const entry = JSON.parse(fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.notifications/manifest.json"), "utf8")).sounds.notification;
    const description = entry.description;
    const notification = { id: "vgs.notifications", event: "notification", problem: "", description };
    const played = [];
    ctx.sounds = { choose: () => damaged, test: value => { played.push(value); return "ok"; } };
    ctx.modelData = notification;
    const offer = { value: "chime", playable: true };
    chooseSound(notification, offer);
    ctx.refusal = vm.runInContext(soundRow[1], ctx);
    ctx.refusalMessage = ctx.refusal.message + " " + ctx.refusal.action;
    assert.equal(vm.runInContext(warning, ctx), description + "\n" + ctx.refusalMessage);
    same(played, []);
    ctx.modelData = { ...notification, id: "acme.other" };
    assert.equal(vm.runInContext(soundRow[1], ctx), null);
    ctx.modelData = { ...notification, event: "other" };
    assert.equal(vm.runInContext(soundRow[1], ctx), null);
    ctx.modelData = notification;
    vm.runInContext(soundRow[2], ctx);
    same(editorCalls.at(-1), ["vgshell/shell.json", ""]);
    completion("refused: file=\"/fixture/other.json\" reason=missing");
    assert.match(ctx.failedSave.message, /could not find.*saving the setting again/);
    ctx.sounds.choose = () => "refused: sound=notification reason=undeclared";
    chooseSound(notification, offer);
    assert.match(ctx.failedSave.message, /sound is no longer available/);
    assert.equal(ctx.failedSave.action, "");
    same(played, []);
    ctx.sounds.choose = () => "refused: feedback=\"off\" reason=voxtype-missing";
    ctx.modelData = { id: "vgs.voice", event: "feedback", problem: "See [Voice](page:vgs.voice/Settings)." };
    chooseSound(ctx.modelData, { value: "" });
    assert.match(ctx.failedSave.message, /Voice needs voxtype for dictation/);
    ctx.refusalMessage = vm.runInContext(soundRow[1], ctx).message;
    assert.equal(references.parse(vm.runInContext(warning, ctx)).page, "vgs.voice");
    assert.match(vm.runInContext(warning, ctx), /Voice needs voxtype for dictation/);
    ctx.sounds.choose = () => "ok";
    chooseSound(notification, offer);
    assert.equal(ctx.failedSave, null);
    same(played, ["chime"]);
    return saves.length;
}

function verifyPageRoutes(logic, source) {
    const { ctx } = windowContext(logic, source);
    const pages = load(path.join(core, "..", "Commons", "PageReference.js"));
    ctx.Qt = { OtherFocusReason: "other" };
    ctx.PageReference = pages;
    ctx.Steps = load(path.join(dir, "Steps.js"), { "qs.Commons 1.0": { SetupState: load(path.join(core, "..", "Commons", "SetupState.js")) } });
    ctx.rowOf = id => id === "vgs.sounds" ? { kinds: ["pane"], schema: { volume: {} } } : id === "acme.setup" ? { kinds: ["service"], schema: {} } : null;
    for (const [id, tab, route, reply] of [
        ["vgs.sounds", "", "pane", "ok"],
        ["vgs.sounds", "Settings", "pane", "ok"],
        ["vgs.sounds", "Settings/volume", "pane", "ok"],
        ["vgs.sounds", "Settings/wakeSources", "settings", "ok"],
        ["vgs.sounds", "Settings/tool:hdparm", "settings", "ok"],
        ["vgs.sounds", "Settings/Attention", "settings", "ok"],
        ["vgs.sounds", "Settings/Keys", "settings", "ok"],
        ["acme.setup", "", "settings", "ok"],
        ["acme.setup", "Details", "settings", "ok"],
        ["vgs.nosuch", "", "settings", "unknown: vgs.nosuch"]
    ]) {
        const calls = [];
        ctx.shell.manager.openPane = target => { calls.push(["pane", target]); return reply; };
        ctx.openPlugin = (target, reason, selectedTab) => { calls.push(["settings", target, reason, selectedTab]); return reply; };
        assert.equal(ctx.openPage(id, tab), reply);
        same(calls, route === "pane" ? [["pane", id]] : [["settings", id, "other", tab === "" ? null : tab]]);
        if (route === "pane") assert.equal(ctx.replyOf(id), logic.line(reply));
    }
    const owner = { id: "acme.source", kinds: ["service"], schema: { volume: { page: "acme.sound" } } };
    const target = { id: "acme.sound", kinds: ["pane"], schema: {}, enabled: true, paneHolder: "acme.system" };
    ctx.rowOf = id => ctx.plugins.find(plugin => plugin.id === id) ?? null;
    for (const [destination, expected] of [
        [target, ["pane", target.id]],
        [{ ...target, enabled: false }, ["settings", owner.id, "other", "Settings/volume"]],
        [null, ["settings", owner.id, "other", "Settings/volume"]]
    ]) {
        ctx.plugins = destination === null ? [owner] : [owner, destination];
        const calls = [];
        ctx.shell.manager.openPane = id => { calls.push(["pane", id]); return "ok"; };
        ctx.openPlugin = (id, reason, tab) => { calls.push(["settings", id, reason, tab]); return "ok"; };
        assert.equal(ctx.openPage(owner.id, "Settings/volume"), "ok");
        same(calls, [expected]);
    }
    // A file reference opens through the core edit route and no page.
    const filed = pages.parse("Shorten [AGENTS.md](file:~%2Fvgs%2FAGENTS.md).");
    const edits = [], opened = [];
    ctx.shell.tui = { edit: target => { edits.push(target); return "ok"; } };
    ctx.shell.manager.openPane = target => { opened.push(target); return "ok"; };
    ctx.openPlugin = target => { opened.push(target); return "ok"; };
    assert.equal(ctx.openPage(filed.page, filed.tab), "ok");
    same([edits, opened], [["~/vgs/AGENTS.md"], []]);
    const jarvis = JSON.parse(fs.readFileSync(path.join(dir, "..", "vgs.jarvis", "manifest.json"), "utf8"));
    const reference = pages.parse("[Interrupting](page:vgs.jarvis/Details/echoRoute) shows whether you can interrupt a reply.");
    assert.equal(reference.page, "vgs.jarvis");
    assert.equal(reference.tab, "Details/echoRoute");
    const calls = [];
    ctx.rowOf = id => id === jarvis.id ? { kinds: jarvis.kinds, schema: jarvis.schema } : null;
    ctx.shell.manager.openPane = id => { calls.push(["pane", id]); return "ok"; };
    ctx.openPlugin = (id, reason, tab) => { calls.push(["settings", id, reason, tab]); return "ok"; };
    assert.equal(ctx.openPage(reference.page, reference.tab), "ok");
    same(calls, [["settings", "vgs.jarvis", "other", "Details/echoRoute"]]);
}

// The actual SecretWriter functions under Node, with doubles for its two
// processes. Each row is one clear: the exit code of `secret-tool clear`,
// the state of the stub the presence search then really runs against,
// `none` for a search that must not run and `unstarted` for one that never
// starts, and the result `done` receives. The stub prints a secret on
// stdout for an item it holds, as secret-tool does, and the search's own
// stdout must stay empty.
const writerSource = fs.readFileSync(path.join(core, "SecretWriter.qml"), "utf8");
const CLEARS = [
    [0, "kept", { ok: false, reason: "locked" }],
    [0, "absent", { ok: true, reason: null }],
    [0, "failing", { ok: false, reason: "exit=1" }],
    [0, "unstarted", { ok: false, reason: "start-failed" }],
    [1, "none", { ok: false, reason: "exit=1" }],
    [null, "none", { ok: false, reason: "start-failed" }]
];
function verifyWriter(source) {
    const { spawnSync } = require("node:child_process");
    const stubs = fs.mkdtempSync(path.join(os.tmpdir(), "settings-reply-writer-"));
    try {
        fs.writeFileSync(path.join(stubs, "secret-tool"), `#!/bin/bash
printf '%s\\n' "$*" >>"$CALLS"
case $STATE in
    kept) echo "secret = fixture-secret"; echo "attribute.account = account" >&2 ;;
    failing) exit 1 ;;
esac
`, { mode: 0o755 });
        const calls = path.join(stubs, "calls");
        const request = { argv: ["secret-tool", "clear", "service", "fixture", "account", "account"], input: null };
        const lifetime = { onDispose: () => () => {} };
        const double = () => ({ exitCode: undefined, command: null, running: false, stdinEnabled: null });
        const ctx = { Logic: producer, revisions: {}, current: null, writer: double(), searcher: double(), errors: { text: "" }, found: { text: "" }, console: { info: () => {}, warn: () => {} } };
        ctx.root = ctx;
        vm.createContext(ctx);
        for (const name of ["revisionOf", "write", "written", "searched", "failure", "finish"]) {
            const found = [...source.matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
            assert.equal(found.length, 1, `extractor: one actual SecretWriter.${name}`);
            vm.runInContext(found[0][0], ctx);
        }
        for (const [code, state, want] of CLEARS) {
            const results = [];
            const ended = ctx.revisionOf("plugin");
            Object.assign(ctx.searcher, double());
            assert.equal(ctx.write(lifetime, "plugin", "account", "clear", request, result => results.push(result)), "ok");
            same(ctx.writer.command, request.argv);
            ctx.writer.exitCode = code;
            ctx.written();
            if (state === "none") {
                assert.equal(ctx.searcher.running, false, "a failed clear runs no search");
            } else {
                assert.equal(results.length, 0, `clear exit=${code} search=${state} has not ended before its search`);
                assert.equal(ctx.revisionOf("plugin"), ended, "the revision counts at the real end");
                assert.equal(ctx.write(lifetime, "plugin", "account", "clear", request), "refused: secret=account reason=busy");
                assert.equal(ctx.searcher.running, true);
                if (state !== "unstarted") {
                    fs.rmSync(calls, { force: true });
                    const run = spawnSync(ctx.searcher.command[0], ctx.searcher.command.slice(1), { env: { PATH: stubs + ":/usr/bin:/bin", LC_ALL: "C", STATE: state, CALLS: calls }, encoding: "utf8" });
                    assert.equal(fs.readFileSync(calls, "utf8"), "search service fixture account account\n", "the search asks for the clear's attributes and no unlock");
                    assert.equal(run.stdout, "", "no byte of the search's stdout reaches the shell");
                    ctx.searcher.exitCode = run.status;
                    ctx.found.text = run.stderr;
                }
                ctx.searched();
            }
            assert.equal(JSON.stringify(results), JSON.stringify([want]), `clear exit=${code} search=${state}`);
            assert.equal(ctx.current, null);
            assert.equal(ctx.revisionOf("plugin"), ended + 1);
        }
    } finally {
        fs.rmSync(stubs, { recursive: true, force: true });
    }
}

// Run the registered Launcher bind, the actual bind row label expression
// and Probe's window reader over one visual fixture. The shell snippet is
// the Settings scene's real argument list, before its Keys capture.
const shotsSource = fs.readFileSync(path.join(__dirname, "shots", "scenes", "settings.sh"), "utf8");
const keySource = fs.readFileSync(path.join(__dirname, "..", "shell", "Ui", "controls", "BindField.qml"), "utf8");
const launcherSource = fs.readFileSync(path.join(dir, "..", "vgs.launcher", "Service.qml"), "utf8");
const probeSource = fs.readFileSync(path.join(__dirname, "smoke", "Probe.qml"), "utf8");
function verifyKeys(shots, key) {
    const registrations = [...launcherSource.matchAll(/^        shell\.shortcut\.register\([^\n]+/gm)];
    assert.equal(registrations.length, 1, "extractor: one actual Launcher shortcut registration");
    let bind;
    vm.runInNewContext(registrations[0][0], { shell: { shortcut: { register: (shortcut, description) => { bind = { shortcut, description }; } } } });
    const labels = [...key.matchAll(/^    label: ([^\n]+)$/gm)];
    assert.equal(labels.length, 1, "extractor: one actual BindField label");
    const field = { label: vm.runInNewContext(labels[0][1], { bind }), children: [], visible: true, enabled: true,
        width: 300, height: 40, mapToItem: () => ({ x: 10, y: 20 }), toString: () => "KeyField_QMLTYPE_1(0xfixture)" };
    class LinkText {}
    class InfoButton extends LinkText {}
    const ctx = { Plugins: { built: { window: [{ id: "vgs.settings", instance: { children: [field] } }] } }, IpcPages: { answer: text => text },
        Ui: { LinkText, InfoButton }, Text: class {} };
    ctx.root = ctx;
    vm.createContext(ctx);
    for (const name of ["json", "instance", "buildViews", "descendants", "displayedText", "isSemanticLabel", "isDisplayedOwner",
        "reads", "labelledBox", "pointerBox", "typeName", "matchesType"]) {
        const functions = [...probeSource.matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
        assert.equal(functions.length, 1, `extractor: one actual Probe.${name}`);
        vm.runInContext(functions[0][0], ctx);
    }
    const windowReaders = [...probeSource.matchAll(/function windowGeometry\([^\n]+\n\s+return ([^\n]+);/g)];
    assert.equal(windowReaders.length, 1, "extractor: one actual Probe.windowGeometry return");
    const selections = [...shots.matchAll(/settings_section Keys KeyField [^\n]*?(?=\)"; then)/g)];
    assert.equal(selections.length, 1, "extractor: one actual Keys scene selection");
    assert.ok(selections[0].index < shots.indexOf('take "settings-$1-keys"'), "select the KeyField before capture");
    const { execFileSync } = require("node:child_process");
    const args = execFileSync("/bin/bash", ["-c", 'settings_section() { printf "%s\\n" "$@"; }\n' + selections[0][0]], { env: { PATH: "/usr/bin:/bin", LC_ALL: "C" }, encoding: "utf8" }).trimEnd().split("\n");
    same(args.slice(0, 2), ["Keys", "KeyField"]);
    Object.assign(ctx, { hostKey: "window", id: "vgs.settings", type: args[1], text: args[2] });
    assert.equal(vm.runInContext(windowReaders[0][1], ctx), "[10,20,300,40]", "Keys selection must find actual KeyField");
    ctx.text = "toggle";
    assert.equal(vm.runInContext(windowReaders[0][1], ctx), "absent", "the old toggle reader must fail");
}
verifyKeys(shotsSource, keySource);
const logic = load(file);
verify(logic);
const saves = verifySaves(logic, saveSources);
verifyCallers(logic, windowSource, pageSource);
verifyPageRoutes(logic, windowSource);
verifyWriter(writerSource);
const source = fs.readFileSync(file, "utf8");
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "settings-reply-control-"));
fs.mkdirSync(path.join(temp, "Commons"));
// A mutant of Reply.js imports the same shared files beside it as the shell.
for (const name of ["SettingValues.js", "PageReference.js"])
    fs.symlinkSync(path.join(path.dirname(file), name), path.join(temp, "Commons", name));
let controls = 0;
try {
    const reset = 'useHyprlandValue("layouts")';
    const keys = "vgs.keyboard/KeyboardControls.qml";
    assert.equal(saveSources[keys].split(reset).length, 2);
    const mutantKeys = saveSources[keys].replace(reset + ";", '{ ' + reset + '; failedSave = null; }');
    assert.throws(() => verifySaves(logic, { ...saveSources, [keys]: mutantKeys }), /unset layouts/);
    controls++;
    const paneRoute = '        if (row !== null && row.kinds.indexOf("pane") !== -1 && !ownRow && row.schema[place.key]?.page === undefined) return openPane(id);\n';
    assert.equal(windowSource.split(paneRoute).length, 2);
    assert.throws(() => verifyPageRoutes(logic, windowSource.replace(paneRoute, "")));
    assert.throws(() => verifyPageRoutes(logic, windowSource.replace(paneRoute, paneRoute.replace(" && !ownRow", ""))));
    const fieldRoute = "        if (target !== \"\") return openPane(target);";
    assert.equal(windowSource.split(fieldRoute).length, 2);
    assert.throws(() => verifyPageRoutes(logic, windowSource.replace(fieldRoute, "")));
    controls += 3;
    const patterns = source.match(/^    \[\/.*$/gm);
    assert.ok(patterns.length >= 30, "extractor: mapper pattern table incomplete");
    for (const row of patterns) {
        assert.equal(source.split(row).length, 2, "control: each mapping row is unique");
        const mutant = path.join(temp, "Commons", "Reply.js");
        const removed = row.replace(/\[\/.*?\//, "[/never-produced/");
        assert.notEqual(row, removed);
        fs.writeFileSync(mutant, source.replace(row, () => removed));
        assert.throws(() => verify(load(mutant)), undefined, "removing a cause mapping must fail its consumer test");
        controls++;
    }
    const broad = source.match(/^    \[\/\^hyprland:.*A saved setting is invalid.*$/m);
    assert.ok(broad, "extractor: one value refusal mapping");
    assert.equal(source.split(broad[0]).length, 2);
    const oldRule = '    [/^hyprland: .+ for \\S+:\\S+ skipped: /, "A saved setting is invalid. Choose another value."],';
    const mutant = path.join(temp, "Commons", "Reply.js");
    fs.writeFileSync(mutant, source.replace(broad[0], () => oldRule));
    assert.throws(() => verify(load(mutant)), /Hyprland finds no touchpad/, "the broad wrong-cause rule must fail");
    controls++;
    const reader = "settings_section Keys KeyField 'Open or close the launcher'";
    assert.equal(shotsSource.split(reader).length, 2);
    assert.throws(() => verifyKeys(shotsSource.replace(reader, "settings_section Keys KeyField toggle"), keySource), /Keys selection must find actual KeyField/, "the old screenshot reader must fail on absent geometry");
    controls++;
    for (const [needle, replacement, check] of [
        ['const key = label.kind === "resolved" ? label.text : "";', 'const key = match[1];', mutated => { const f = path.join(temp, "Commons", "Reply.js"); fs.writeFileSync(f, mutated); verify(load(f)); }],
        ['function line(reply, plugins, shortcutText, destination) {\n    if (isOk(reply)) return "";', 'function line(reply, plugins, shortcutText, destination) {', mutated => { const f = path.join(temp, "Commons", "Reply.js"); fs.writeFileSync(f, mutated); verify(load(f)); }],
        ['reply.indexOf("ok ") === 0', 'false', mutated => { const f = path.join(temp, "Commons", "Reply.js"); fs.writeFileSync(f, mutated); verify(load(f)); }]
    ]) {
        assert.equal(source.split(needle).length, 2);
        assert.throws(() => check(source.replace(needle, replacement)));
        controls++;
    }
    for (const [needle, replacement] of [
        ["next[step] = Reply.line(reply, plugins, undefined, destination);", "next[step] = reply;"],
        ["notice = Reply.line(reply);", 'notice = Reply.isOk(reply) ? "" : reply;'],
        ['root.keep(step, result.ok ? "ok" : "refused: secret write failed " + result.reason);', 'root.keep(step, "ok");'],
        ['return "tui:" + name;', 'return name;'],
        ['return keep(stepKey(id, tuiKey(name)), shell.manager.openTui(id, name));', 'return shell.manager.openTui(id, name);']
    ]) {
        assert.equal(windowSource.split(needle).length, 2);
        assert.throws(() => verifyCallers(logic, windowSource.replace(needle, replacement), pageSource));
        controls++;
    }
    // The exit-only judgement, a search whose failure reads as an absent
    // item, and a search whose stdout the shell's pipe receives.
    for (const [needle, replacement, cause] of [
        ["if (writer.exitCode !== 0 || record.presence === null) return", "if (true) return", /clear exit=0 search=kept has not ended before its search/],
        ["if (code !== 0) return finish(failure(code)", "if (false) return finish(failure(code)", /clear exit=0 search=failing/],
        ['exec "$@" >/dev/null', 'exec "$@"', /no byte of the search's stdout/]
    ]) {
        assert.equal(writerSource.split(needle).length, 2);
        assert.throws(() => verifyWriter(writerSource.replace(needle, () => replacement)), cause);
        controls++;
    }
    const needle = "text: Reply.line(modelData, page.panel.plugins, ShortcutLabels.shortcutText)";
    assert.equal(pageSource.split(needle).length, 2);
    assert.throws(() => verifyCallers(logic, windowSource, pageSource.replace(needle, "text: modelData")));
    controls++;
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}
console.log(`test-settings-reply: ok causes=${CASES.length} unknown=${UNKNOWN.length} hyprland=${HYPRLAND.length} controls=${controls} saves=${saves} keys=actual-Probe-windowGeometry actual-callers=keep,add,secret,tui,errors`);
