#!/usr/bin/env node
// Table-driven checks for key capture in shell/Core/PluginLogic.js:
// capturedKey, which names the key press the Settings key field captures as
// the key the text entry stores for the same keys; keyConflicts, which
// names who else holds a key; and conflictHint, the hint line every key
// field draws from that answer. Every expected key
// is written out by hand and also passes ConfigLogic.hyprlandKey, which
// PluginLogic.js imports, unchanged, so a capture
// stores what typing it stores. The controls at the end edit a copy of the
// judge, one rule at a time, and the suite must fail on every copy. Exit 1
// when any row or control fails.
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const { load } = require("../bin/lib/qml-library.js");

const LOGIC = path.join(__dirname, "..", "shell", "Core", "PluginLogic.js");
const LUCIDE = path.join(__dirname, "..", "shell", "Ui", "icons", "Lucide.js");
const MANAGERS = path.join(__dirname, "..", "shell", "Core", "PackageManagers.js");
const LAYER = path.join(__dirname, "..", "shell", "Core", "HyprlandLayer.js");
const SETTING_VALUES = path.join(__dirname, "..", "shell", "Commons", "SettingValues.js");

let failures = 0;
function report(name, got, want) {
    const g = JSON.stringify(got), w = JSON.stringify(want);
    if (g === w) { console.log("  ok    " + name); return; }
    failures += 1;
    console.log("  FAIL  " + name + "\n        got  " + g + "\n        want " + w);
}

// Qt 6 values from qnamespace.h, written out so a wrong table entry fails.
const KEY = {
    space: 0x20, apostrophe: 0x27, plus: 0x2b, comma: 0x2c, minus: 0x2d, zero: 0x30, five: 0x35, nine: 0x39, a: 0x41, t: 0x54, z: 0x5a, grave: 0x60, exclam: 0x21,
    tab: 0x01000001, backtab: 0x01000002, backspace: 0x01000003, ret: 0x01000004, enter: 0x01000005, del: 0x01000007, print: 0x01000009, clear: 0x0100000b, home: 0x01000010,
    left: 0x01000012, pageUp: 0x01000016, f1: 0x01000030, f5: 0x01000034, f12: 0x0100003b, f35: 0x01000052,
    shift: 0x01000020, control: 0x01000021, meta: 0x01000022, alt: 0x01000023, capsLock: 0x01000024,
    superL: 0x01000053, superR: 0x01000054, altGr: 0x01001103, menu: 0x01000055,
    volumeUp: 0x01000072, brightnessDown: 0x010000b3, unknown: 0x01ffffff
};
const MOD = { none: 0, shift: 0x02000000, ctrl: 0x04000000, alt: 0x08000000, meta: 0x10000000, keypad: 0x20000000 };

function suite(ctx, check) {
    // capturedKey rows: [name, key, modifiers, want]
    const captures = [
        ["SUPER+SPACE", KEY.space, MOD.meta, { kind: "key", key: "SUPER+SPACE" }],
        ["CTRL+ALT+T", KEY.t, MOD.ctrl | MOD.alt, { kind: "key", key: "CTRL+ALT+T" }],
        ["a bare function key", KEY.f5, MOD.none, { kind: "key", key: "F5" }],
        ["every modifier in the written order", KEY.a, MOD.shift | MOD.alt | MOD.ctrl | MOD.meta, { kind: "key", key: "SUPER+CTRL+ALT+SHIFT+A" }],
        ["the last letter", KEY.z, MOD.alt, { kind: "key", key: "ALT+Z" }],
        ["a bare letter types text", KEY.t, MOD.none, { kind: "text" }],
        ["a shifted letter types text", KEY.t, MOD.shift, { kind: "text" }],
        ["a bare digit types text", KEY.zero, MOD.none, { kind: "text" }],
        ["bare punctuation types text", KEY.comma, MOD.none, { kind: "text" }],
        ["a bare Space types text", KEY.space, MOD.none, { kind: "text" }],
        ["a bare Tab edits text", KEY.tab, MOD.none, { kind: "text" }],
        ["Shift+Tab edits text", KEY.backtab, MOD.shift, { kind: "text" }],
        ["a bare Return edits text", KEY.ret, MOD.none, { kind: "text" }],
        ["a bare Backspace edits text", KEY.backspace, MOD.none, { kind: "text" }],
        ["a bare Delete edits text", KEY.del, MOD.none, { kind: "text" }],
        ["SUPER+CTRL+T", KEY.t, MOD.meta | MOD.ctrl, { kind: "key", key: "SUPER+CTRL+T" }],
        ["SHIFT with another modifier is a combo", KEY.t, MOD.shift | MOD.ctrl, { kind: "key", key: "CTRL+SHIFT+T" }],
        ["a digit", KEY.nine, MOD.meta, { kind: "key", key: "SUPER+9" }],
        ["the first digit", KEY.zero, MOD.ctrl, { kind: "key", key: "CTRL+0" }],
        ["a keypad digit", KEY.five, MOD.keypad | MOD.ctrl, { kind: "key", key: "CTRL+KP_5" }],
        ["a bare keypad digit types text", KEY.five, MOD.keypad, { kind: "text" }],
        ["keypad Enter", KEY.enter, MOD.keypad | MOD.meta, { kind: "key", key: "SUPER+KP_ENTER" }],
        ["a bare keypad Enter edits text", KEY.enter, MOD.keypad, { kind: "text" }],
        ["keypad minus is the keypad's", KEY.minus, MOD.keypad | MOD.meta, { kind: "key", key: "SUPER+KP_SUBTRACT" }],
        ["keypad plus is the keypad's", KEY.plus, MOD.keypad | MOD.meta, { kind: "key", key: "SUPER+KP_ADD" }],
        ["a bare keypad minus types text", KEY.minus, MOD.keypad, { kind: "text" }],
        ["keypad Home with Num Lock off", KEY.home, MOD.keypad, { kind: "key", key: "KP_HOME" }],
        ["keypad 5 with Num Lock off", KEY.clear, MOD.keypad | MOD.ctrl, { kind: "key", key: "CTRL+KP_BEGIN" }],
        ["a key the keypad does not send is unnamed", KEY.a, MOD.keypad | MOD.meta, { kind: "unnamed" }],
        ["the main row's minus", KEY.minus, MOD.meta, { kind: "key", key: "SUPER+MINUS" }],
        ["Return", KEY.ret, MOD.meta, { kind: "key", key: "SUPER+RETURN" }],
        ["Tab", KEY.tab, MOD.alt, { kind: "key", key: "ALT+TAB" }],
        ["Super+Shift+Tab, which Qt reports as Backtab", KEY.backtab, MOD.shift | MOD.meta, { kind: "key", key: "SUPER+SHIFT+TAB" }],
        ["Print", KEY.print, MOD.none, { kind: "key", key: "PRINT" }],
        ["an arrow", KEY.left, MOD.meta, { kind: "key", key: "SUPER+LEFT" }],
        ["Page Up", KEY.pageUp, MOD.none, { kind: "key", key: "PAGE_UP" }],
        ["F1", KEY.f1, MOD.none, { kind: "key", key: "F1" }],
        ["F12", KEY.f12, MOD.ctrl, { kind: "key", key: "CTRL+F12" }],
        ["F35", KEY.f35, MOD.none, { kind: "key", key: "F35" }],
        ["a comma", KEY.comma, MOD.meta, { kind: "key", key: "SUPER+COMMA" }],
        ["an apostrophe", KEY.apostrophe, MOD.meta, { kind: "key", key: "SUPER+APOSTROPHE" }],
        ["the grave accent", KEY.grave, MOD.meta, { kind: "key", key: "SUPER+GRAVE" }],
        ["the Menu key", KEY.menu, MOD.none, { kind: "key", key: "MENU" }],
        ["a media key", KEY.volumeUp, MOD.none, { kind: "key", key: "XF86AUDIORAISEVOLUME" }],
        ["the last media key", KEY.brightnessDown, MOD.none, { kind: "key", key: "XF86MONBRIGHTNESSDOWN" }],
        ["Super pressed alone holds SUPER", KEY.meta, MOD.none, { kind: "held", modifiers: ["SUPER"] }],
        ["the left Super key holds SUPER", KEY.superL, MOD.none, { kind: "held", modifiers: ["SUPER"] }],
        ["the right Super key holds SUPER", KEY.superR, MOD.none, { kind: "held", modifiers: ["SUPER"] }],
        ["Control after Super holds both in order", KEY.control, MOD.meta, { kind: "held", modifiers: ["SUPER", "CTRL"] }],
        ["Alt pressed alone holds ALT", KEY.alt, MOD.none, { kind: "held", modifiers: ["ALT"] }],
        ["Shift pressed alone holds SHIFT", KEY.shift, MOD.none, { kind: "held", modifiers: ["SHIFT"] }],
        ["AltGr holds no modifier", KEY.altGr, MOD.none, { kind: "held", modifiers: [] }],
        ["Caps Lock holds no modifier", KEY.capsLock, MOD.ctrl, { kind: "held", modifiers: ["CTRL"] }],
        ["a shifted symbol Qt names by its glyph is unnamed", KEY.exclam, MOD.shift, { kind: "unnamed" }],
        ["an unknown key is unnamed", KEY.unknown, MOD.meta, { kind: "unnamed" }]
    ];
    for (const [name, key, modifiers, want] of captures) {
        const got = ctx.capturedKey(key, modifiers);
        check("capturedKey: " + name, got, want);
        if (want.kind === "key") check("capturedKey: " + name + " is the key the text entry stores", ctx.ConfigLogic.hyprlandKey(got.key === undefined ? "" : got.key), { ok: true, key: want.key });
    }

    const sections = [
        { id: "acme.keys", binds: [{ shortcut: "open", key: "SUPER+SPACE" }, { shortcut: "gone", key: null }, { shortcut: "term", key: "CTRL+ALT+T" }] },
        { id: "vgs.launcher", binds: [{ shortcut: "toggle", key: "SUPER+SPACE", hold: true }, { shortcut: "files", key: "SUPER+F", hold: true }] }
    ];
    // The keys something other than the layer binds, as HyprlandState.foreignBinds answers them.
    const foreign = ["CTRL+ALT+T", "SUPER+SPACE"];
    // keyConflicts rows: [name, key, id, shortcut, want]
    const conflicts = [
        ["a key two plugins and the user hold", "super+space", "acme.keys", "term", { plugins: [{ id: "acme.keys", shortcut: "open" }, { id: "vgs.launcher", shortcut: "toggle" }], user: true }],
        ["the plugin the layer skips for the key is named too", "SUPER+SPACE", "acme.keys", "open", { plugins: [{ id: "vgs.launcher", shortcut: "toggle" }], user: true }],
        ["a key another plugin holds", "SUPER+F", "acme.keys", "open", { plugins: [{ id: "vgs.launcher", shortcut: "files" }], user: false }],
        ["the shortcut's own key is no conflict", "CTRL+ALT+T", "acme.keys", "term", { plugins: [], user: true }],
        ["another shortcut of the same plugin is", "CTRL+ALT+T", "acme.keys", "open", { plugins: [{ id: "acme.keys", shortcut: "term" }], user: true }],
        ["a key nobody holds", "SUPER+F9", "acme.keys", "open", { plugins: [], user: false }],
        ["a malformed key names nobody", "SUPER+", "acme.keys", "open", { plugins: [], user: false }],
        ["a key the user binds is read normalised", "ctrl+alt+t", "acme.other", "x", { plugins: [{ id: "acme.keys", shortcut: "term" }], user: true }]
    ];
    for (const [name, key, id, shortcut, want] of conflicts) check("keyConflicts: " + name, ctx.keyConflicts(key, sections, foreign, id, shortcut), want);

    // A shortcut whose plugins row gives a list of keys asks for each of them.
    const voice = ctx.validateManifest({ schemaVersion: 1, id: "acme.voice", name: "V", version: "1", author: "a", description: "d", kinds: ["service"], entryPoints: { service: "S.qml" }, capabilities: ["shortcut"],
        hyprland: { binds: [{ shortcut: "tap", key: "code:108", tap: true }] } }, "/p").manifest;
    const listed = [ctx.hyprlandSection({ plugins: [{ id: "acme.voice", keys: { tap: ["code:108", "code:105"] } }] }, voice)];
    // listed keyConflicts rows: [name, key, id, shortcut, want]
    const listedConflicts = [
        ["the first key of a list is asked for", "code:108", "acme.other", "x", { plugins: [{ id: "acme.voice", shortcut: "tap" }], user: false }],
        ["the second key of a list is asked for", "code:105", "acme.other", "x", { plugins: [{ id: "acme.voice", shortcut: "tap" }], user: false }],
        ["a shortcut's own second key is no conflict", "code:105", "acme.voice", "tap", { plugins: [], user: false }]
    ];
    for (const [name, key, id, shortcut, want] of listedConflicts) check("keyConflicts: " + name, ctx.keyConflicts(key, listed, [], id, shortcut), want);

    const physical = "SUPER+code:44", symbolic = "SUPER+J";
    const aliasSections = [{ id: "acme.keys", binds: [{ shortcut: "talk", key: physical }] }];
    const identities = { [physical]: "SUPER+code:44", [symbolic]: "SUPER+code:44" };
    const plan = ctx.HyprlandLayer.resolveBinds(aliasSections, identities);
    check("foreign symbolic alias uses global facts", ctx.keyConflicts(physical, aliasSections, [symbolic], "acme.keys", "talk", plan, identities), { plugins: [], user: true });
    check("refused map retains foreign string decision", ctx.keyConflicts(physical, aliasSections, [symbolic], "acme.keys", "talk", plan, null), { plugins: [], user: false });
    check("different global positions are no alias", ctx.keyConflicts(physical, aliasSections, [symbolic], "acme.keys", "talk", plan,
        { [physical]: "SUPER+code:44", [symbolic]: "SUPER+code:45" }), { plugins: [], user: false });
    check("publication includes foreign and user-row keys once", ctx.HyprlandLayer.requestedBindKeys(aliasSections,
        [symbolic], [{ key: symbolic }, { key: "SUPER+SHIFT+J" }]), [physical, symbolic, "SUPER+SHIFT+J"]);

    const names = { "vgs.launcher": "Launcher" };
    const launcher = { id: "vgs.launcher", shortcut: "toggle" };
    const keys = { id: "acme.keys", shortcut: "open" };
    const binds = [{ place: "~/.config/hypr/binds.lua", line: 12 }, { place: "~/.config/hypr/hyprland.lua", line: 3 }];
    // conflictHint rows: [name, plugins, user, binds, want, userBinds]
    const hints = [
        ["nobody else asks", [], false, "read", ""],
        ["nobody else asks while the binds are unread", [], false, "unread", ""],
        ["a plugin by its name with its shortcut", [launcher], false, "read", "Also used by Launcher (toggle)."],
        ["a plugin with no name by its id", [keys], false, "read", "Also used by acme.keys (open)."],
        ["the user's binds after every plugin", [keys, launcher], true, "read", "Also used by acme.keys (open), Launcher (toggle), your other shortcuts."],
        ["the user's binds alone", [], true, "read", "Also used by your other shortcuts."],
        ["a failed read with nobody else", [], false, "failed", "VGS could not check your other shortcuts. Check your Hyprland configuration before assigning this key."],
        ["a failed read beside a plugin", [launcher], false, "failed", "Also used by Launcher (toggle). VGS could not check your other shortcuts. Check your Hyprland configuration before assigning this key."],
        ["the user's bind by its file and line", [], true, "read", "Also used by your Hyprland config at ~/.config/hypr/binds.lua line 12.", binds.slice(0, 1)],
        ["each of the user's binds after every plugin", [launcher], true, "read", "Also used by Launcher (toggle), your Hyprland config at ~/.config/hypr/binds.lua line 12 and ~/.config/hypr/hyprland.lua line 3.", binds],
        ["no recorded line names the user's other shortcuts", [], true, "read", "Also used by your other shortcuts.", []]
    ];
    for (const [name, plugins, user, state, want, userBinds] of hints) check("conflictHint: " + name, ctx.conflictHint(Object.assign({ plugins: plugins, user: user, binds: state }, userBinds === undefined ? {} : { userBinds: userBinds }), names), want);
}

suite(load(LOGIC), report);

// Each control removes one rule from a copy of the judge and keeps the text
// around it. The suite must fail on every copy.
const CONTROLS = [
    ["capture writes modifiers in the judge's order", "return { kind: \"key\", key: ConfigLogic.hyprlandKey(held.concat([names[key]]).join(\"+\")).key };", "return { kind: \"key\", key: held.reverse().concat([names[key]]).join(\"+\") };"],
    ["capture reads the modifier flags", "return (modifiers & CAPTURE_MODIFIER_FLAGS[mod]) !== 0 || CAPTURE_MODIFIER_KEYS[key] === mod;", "return CAPTURE_MODIFIER_KEYS[key] === mod;"],
    ["a modifier key holds its own modifier", " || CAPTURE_MODIFIER_KEYS[key] === mod;", ";"],
    ["Super is the Meta flag", "SUPER: 0x10000000, CTRL: 0x04000000", "SUPER: 0x40000000, CTRL: 0x04000000"],
    ["a modifier key commits nothing", "if (hasOwn(CAPTURE_MODIFIER_KEYS, key))\n        return { kind: \"held\", modifiers: held };", ""],
    ["an unnamed key commits nothing", "if (!hasOwn(names, key))\n        return { kind: \"unnamed\" };", ""],
    ["a keypad key reads the keypad table", "(modifiers & CAPTURE_KEYPAD_FLAG) !== 0 ? CAPTURE_KEYPAD_NAMES : CAPTURE_KEY_NAMES", "CAPTURE_KEY_NAMES"],
    ["keypad digits are the keypad's", "for (var code = 0x30; code <= 0x39; code++) names[code] = \"KP_\" + String.fromCharCode(code);", ""],
    ["keypad minus is the keypad's", "0x2d: \"KP_SUBTRACT\", ", ""],
    ["a bare text key commits nothing", "if (typesText && held.every(function (mod) { return mod === \"SHIFT\"; }))", "if (false)"],
    ["SHIFT alone still types text", "return mod === \"SHIFT\"; }))", "return false; }))"],
    ["a printable key types text", "var typesText = key < CAPTURE_TEXT_BELOW || ", "var typesText = "],
    ["Tab edits text", "var CAPTURE_EDIT_KEYS = [\"TAB\", ", "var CAPTURE_EDIT_KEYS = ["],
    ["letters are in the table", "for (code = 0x41; code <= 0x5a; code++) names[code] = String.fromCharCode(code);", ""],
    ["function keys run to F35", "for (code = 1; code <= 35; code++) names[0x01000030 + code - 1] = \"F\" + code;", "for (code = 1; code <= 12; code++) names[0x01000030 + code - 1] = \"F\" + code;"],
    ["Space is named", "0x20: \"SPACE\", ", ""],
    ["the shortcut itself is no conflict", " && !(section.id === id && bind.shortcut === shortcut)", ""],
    ["each key of a list is asked for", "keyValues(given).forEach(", "keyValues(given).slice(0, 1).forEach("],
    ["the user's binds are read", "user: parsed.ok && foreign.some(", "user: false && foreign.some("],
    ["the user's binds compare normalised keys", "HyprlandLayer.sameKey(parsed.key, other, identities)", "HyprlandLayer.sameKey(key, other, identities)"],
    ["foreign aliases use admitted global facts", "HyprlandLayer.sameKey(parsed.key, other, identities)", "HyprlandLayer.sameKey(parsed.key, other, null)"],
    ["a conflict compares normalised keys", "if (bind.key === parsed.key && !(section.id", "if (bind.key === key && !(section.id"],
    ["the hint names a plugin by its name", "return (hasOwn(names, p.id) ? names[p.id] : p.id) + \" (\" + p.shortcut + \")\";", "return p.id + \" (\" + p.shortcut + \")\";"],
    ["the hint names the user's binds", ".concat(!found.user ? [] : places.length > 0 ? [\"your Hyprland config at \" + places.join(\" and \")] : [\"your other shortcuts\"]);", ";"],
    ["the hint names the user's file and line", "return row.place + \" line \" + row.line; });", "return \"\"; }).filter(Boolean);"],
    ["the hint says a failed read", "var unread = found.binds === \"failed\";", "var unread = false;"],
];

const temp = fs.mkdtempSync(path.join(os.tmpdir(), "key-capture-control-"));
try {
    fs.mkdirSync(path.join(temp, "shell", "Core"), { recursive: true });
    fs.mkdirSync(path.join(temp, "shell", "Ui", "icons"), { recursive: true });
    fs.mkdirSync(path.join(temp, "shell", "Commons"), { recursive: true });
    fs.symlinkSync(LUCIDE, path.join(temp, "shell", "Ui", "icons", "Lucide.js"));
    fs.symlinkSync(path.join(path.dirname(LUCIDE), "Own.js"), path.join(temp, "shell", "Ui", "icons", "Own.js"));
    fs.symlinkSync(MANAGERS, path.join(temp, "shell", "Core", "PackageManagers.js"));
    fs.symlinkSync(path.join(path.dirname(MANAGERS), "PackageReview.js"), path.join(temp, "shell", "Core", "PackageReview.js"));
    fs.symlinkSync(path.join(path.dirname(MANAGERS), "ConfigLogic.js"), path.join(temp, "shell", "Core", "ConfigLogic.js"));
    fs.symlinkSync(LAYER, path.join(temp, "shell", "Core", "HyprlandLayer.js"));
    fs.symlinkSync(path.join(path.dirname(LAYER), "MonitorLogic.js"), path.join(temp, "shell", "Core", "MonitorLogic.js"));
    fs.symlinkSync(path.join(path.dirname(LAYER), "Pads.js"), path.join(temp, "shell", "Core", "Pads.js"));
    fs.symlinkSync(SETTING_VALUES, path.join(temp, "shell", "Commons", "SettingValues.js"));
    fs.symlinkSync(path.join(path.dirname(SETTING_VALUES), "TuiArguments.js"), path.join(temp, "shell", "Commons", "TuiArguments.js"));
    fs.symlinkSync(path.join(path.dirname(SETTING_VALUES), "PageReference.js"), path.join(temp, "shell", "Commons", "PageReference.js"));
    const source = fs.readFileSync(LOGIC, "utf8");
    for (const [label, needle, replacement] of CONTROLS) {
        const count = source.split(needle).length - 1;
        if (count !== 1) { report("control: " + label + ": the text to replace occurs once", count, 1); continue; }
        const mutant = path.join(temp, "shell", "Core", "PluginLogic.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        // Loaded outside the try, so a copy that does not evaluate fails the
        // suite instead of passing for a control.
        const ctx = load(mutant);
        let red = 0;
        try {
            suite(ctx, (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
        } catch (e) {
            red += 1;
        }
        report("control: the suite fails without the rule: " + label, red > 0, true);
    }
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}

if (failures > 0) { console.log("test-key-capture: " + failures + " failing"); process.exit(1); }
console.log("test-key-capture: ok controls=" + CONTROLS.length);
