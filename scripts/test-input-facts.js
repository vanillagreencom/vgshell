#!/usr/bin/env node
// Core input observations against synthetic Hyprland batch replies. No
// compositor, device, network or authentication is used. Controls retain
// each guard's surrounding code and remove one independent rule in a copy.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const tree = path.resolve(__dirname, "..");
const stateFile = path.join(tree, "shell/Core/HyprlandState.js");
const dispatchFile = path.join(tree, "shell/Core/Dispatch.js");
const compositorFile = path.join(tree, "shell/Core/Compositor.qml");
const same = (got, want, name) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, name);
const answer = (call, name) => {
    let result;
    assert.doesNotThrow(() => { result = call(); }, name + ": malformed observations return a refusal");
    return result;
};

const keyboard = extra => Object.assign({ name: "wl_keyboard", layout: "us,de", variant: ",", options: "caps:escape",
    activeLayoutIndex: 1, activeKeymap: "German", main: true }, extra);
const devices = keyboards => ({ mice: [], keyboards });
const key = extra => Object.assign({ modifiers: ["SUPER"], keycode: 29, keysym: "z", codepoint: 122 }, extra);

function stateChecks(state) {
    const request = state.keyRequest(devices([keyboard({ main: false, layout: "fr" }), keyboard()]), ["shift+super+y", "CTRL+code:36"]);
    same(request, { ok: true, request: { keyboard: { layout: "us,de", variant: ",", options: "caps:escape", activeLayoutIndex: 1 },
        keys: ["SUPER+SHIFT+Y", "CTRL+code:36"] } }, "the current main keyboard and normalized keys feed XKB");
    const requests = [
        ["unread devices", null, ["Y"], "refused: keymap=unavailable"],
        ["keys must be a list", devices([keyboard()]), "Y", "refused: keymap=unavailable"],
        ["empty keys", devices([keyboard()]), [], "refused: keymap=unavailable"],
        ["no main keyboard", devices([keyboard({ main: false })]), ["Y"], "refused: keymap=main-keyboard"],
        ["two main keyboards", devices([keyboard(), keyboard()]), ["Y"], "refused: keymap=main-keyboard"],
        ["no active layout", devices([keyboard({ activeLayoutIndex: null })]), ["Y"], "refused: keymap=main-keyboard"],
        ["malformed key", devices([keyboard()]), ["SUPER+Y;exec"], "refused: keymap=key "]
    ];
    for (const [name, input, keys, error] of requests) {
        const result = answer(() => state.keyRequest(input, keys), name);
        assert.equal(result.ok, false, name);
        assert.ok(result.error.startsWith(error), name + " cause: " + result.error);
    }
    assert.equal(state.keyRequest(devices([keyboard()]), Array(65).fill("Y")).ok, true, "a whole publication is not limited to one tool's key count");
    const reply = { ok: true, keys: [key()] };
    same(state.resolvedKeys(JSON.stringify(reply), 1, true), { ok: false, error: "refused: keymap=translation" }, "core dual requests require both maps");
    same(state.resolvedKeys(JSON.stringify(reply), 1), reply, "a complete resolver reply survives narrowing");
    const dual = { ok: true, keys: [key()], translation: [key({ keysym: "y" })] };
    same(state.resolvedKeys(JSON.stringify(dual), 1), dual, "native and translation maps remain separate in the API reply");
    // us,ru with Russian active, as scripts/test-xkb-keys.py pins the helper's answer.
    const j = key({ keycode: 44, keysym: "j", codepoint: 106 });
    const russian = { ok: true, keysRefused: "keysym-unresolved", translation: [j, j] };
    same(state.resolvedKeys(JSON.stringify(russian), 2, true), russian, "a refused native map leaves the translation answer standing");
    same(state.pluginKeys(russian), { ok: false, error: "refused: keymap=keysym-unresolved" }, "plugins receive the native refusal");
    same(state.pluginKeys(dual), dual, "a resolved native map reaches plugins unchanged");
    const pair = ["SUPER+J", "SUPER+code:44"];
    const sections = [{ id: "acme.talk", binds: pair.map(key => ({ shortcut: "talk", key })) }];
    const plan = state.Layer.resolveBinds(sections, state.Layer.bindIdentities(pair, state.resolvedKeys(JSON.stringify(russian), 2, true)).identities);
    same(state.Layer.boundDescriptions(plan), ["acme.talk:talk"], "the layer binds the merged pair once with Russian active");
    const responses = [
        ["malformed JSON", "ok", 1, "refused: keymap=unresolved"],
        ["resolver refusal", JSON.stringify({ ok: false, keys: [key()] }), 1, "refused: keymap=unresolved"],
        ["named resolver refusal", JSON.stringify({ ok: false, error: "keysym-ambiguous" }), 1, "refused: keymap=keysym-ambiguous"],
        ["missing key list", JSON.stringify({ ok: true }), 1, "refused: keymap=unresolved"],
        ["partial result", JSON.stringify(reply), 2, "refused: keymap=unresolved"],
        ["unknown modifier", JSON.stringify({ ok: true, keys: [key({ modifiers: ["META"] })] }), 1, "refused: keymap=reply"],
        ["missing modifiers", JSON.stringify({ ok: true, keys: [key({ modifiers: null })] }), 1, "refused: keymap=reply"],
        ["fractional code", JSON.stringify({ ok: true, keys: [key({ keycode: 29.5 })] }), 1, "refused: keymap=reply"],
        ["evdev code instead of XKB", JSON.stringify({ ok: true, keys: [key({ keycode: 7 })] }), 1, "refused: keymap=reply"],
        ["missing symbol", JSON.stringify({ ok: true, keys: [key({ keysym: "" })] }), 1, "refused: keymap=reply"],
        ["non-string symbol", JSON.stringify({ ok: true, keys: [key({ keysym: 1 })] }), 1, "refused: keymap=reply"],
        ...[undefined, null, -1, 0.5, 0x110000, 0xd800, 0xdfff].map(codepoint =>
            ["invalid symbol character " + codepoint, JSON.stringify({ ok: true, keys: [key({ codepoint })] }), 1, "refused: keymap=reply"]),
        ["translation is not a list", JSON.stringify({ ok: true, keys: [key()], translation: null }), 1, "refused: keymap=translation"],
        ["translation is incomplete", JSON.stringify({ ok: true, keys: [key()], translation: [] }), 1, "refused: keymap=translation"],
        ["translation independently judges modifiers", JSON.stringify({ ok: true, keys: [key()], translation: [key({ modifiers: ["META"] })] }), 1, "refused: keymap=reply"],
        ["translation independently judges code", JSON.stringify({ ok: true, keys: [key()], translation: [key({ keycode: 7 })] }), 1, "refused: keymap=reply"],
        ["translation independently judges symbol", JSON.stringify({ ok: true, keys: [key()], translation: [key({ keysym: "" })] }), 1, "refused: keymap=reply"],
        ["native keys beside their refusal", JSON.stringify({ ok: true, keys: [key()], keysRefused: "keysym-unresolved", translation: [key()] }), 1, "refused: keymap=unresolved"],
        ["unnamed native refusal", JSON.stringify({ ok: true, keysRefused: "", translation: [key()] }), 1, "refused: keymap=unresolved"],
        ["native refusal without translation", JSON.stringify({ ok: true, keysRefused: "keysym-unresolved" }), 1, "refused: keymap=unresolved"],
        ["refused native still judges translation", JSON.stringify({ ok: true, keysRefused: "keysym-unresolved", translation: [] }), 1, "refused: keymap=translation"]
    ];
    for (const [name, text, count, error] of responses)
        same(answer(() => state.resolvedKeys(text, count), name), { ok: false, error }, name);
}

const rawKeyboard = { name: "wl_keyboard", rules: "evdev", model: "pc105", layout: "us,de", variant: ",", options: "caps:escape",
    active_layout_index: 1, active_keymap: "German", main: true };
const factsReplies = (options = {}) => {
    const values = Object.assign({ kb_file: "[[EMPTY]]", kb_rules: "evdev", kb_model: "pc105", kb_layout: "us,de", kb_variant: "[[EMPTY]]", kb_options: "[[EMPTY]]" }, options);
    return [JSON.stringify({ mice: [], keyboards: [rawKeyboard] }), ...["kb_file", "kb_rules", "kb_model", "kb_layout", "kb_variant", "kb_options"].map(name =>
        JSON.stringify({ option: "input:" + name, str: values[name], set: true }))];
};

function keyFactsChecks(state) {
    same(state.KEYS_REQUEST, ["hyprctl", "--batch", "j/devices;j/getoption input:kb_file;j/getoption input:kb_rules;j/getoption input:kb_model;j/getoption input:kb_layout;j/getoption input:kb_variant;j/getoption input:kb_options"], "devices and the global input map use one complete snapshot");
    const keys = ["super+y", "SUPER+code:29"];
    const want = { ok: true, devices: devices([keyboard()]), request: { keyboard: { layout: "us,de", variant: ",", options: "caps:escape", activeLayoutIndex: 1 },
        keys: ["SUPER+Y", "SUPER+code:29"], translation: { keyboard: { layout: "us,de", variant: "", options: "", activeLayoutIndex: 0 }, keys: ["SUPER+Y", "SUPER+code:29"] } } };
    same(state.keyFacts(factsReplies().join("\n\n\n"), keys), want, "native German and global group zero stay independent");
    same(state.keyFacts(factsReplies({ kb_file: "", kb_rules: "", kb_model: "" }).join("\n\n\n"), keys), want, "empty rules and model use the supported standard map");
    same(state.keyFacts(factsReplies({ kb_rules: "[[EMPTY]]", kb_model: "[[EMPTY]]" }).join("\n\n\n"), keys), want, "Hyprland empty sentinels normalize before resolver input");
    const configured = JSON.parse(JSON.stringify(want));
    configured.request.translation.keyboard = { layout: "us,de", variant: ",nodeadkeys", options: "caps:escape", activeLayoutIndex: 0 };
    same(state.keyFacts(factsReplies({ kb_variant: ",nodeadkeys", kb_options: "caps:escape" }).join("\n\n\n"), keys), configured, "global variant and options reach only the translation map");
    const refusals = [
        ["custom keymap file", { kb_file: "/fixture/custom.xkb" }, "custom-file"],
        ["unsupported rules", { kb_rules: "base" }, "rules"],
        ["unsupported model", { kb_model: "custom" }, "model"],
        ["unknown empty layout", { kb_layout: "" }, "layout"],
        ["empty sentinel cannot establish a layout", { kb_layout: "[[EMPTY]]" }, "layout"]
    ];
    for (const [name, options, cause] of refusals)
        same(state.keyFacts(factsReplies(options).join("\n\n\n"), keys), { ok: false, error: "refused: keymap=" + cause }, name);
    const malformed = [
        ["not JSON", "ok"],
        ["null option", "null"],
        ["list in place of an option", "[]"],
        ["wrong option", JSON.stringify({ option: "input:kb_model", str: "evdev" })],
        ["missing option name", JSON.stringify({ str: "evdev" })],
        ["missing string", JSON.stringify({ option: "input:kb_rules" })],
        ["non-string option", JSON.stringify({ option: "input:kb_rules", str: false })]
    ];
    for (const [name, text] of malformed) {
        const replies = factsReplies();
        replies[2] = text;
        same(answer(() => state.keyFacts(replies.join("\n\n\n"), keys), name), { ok: false, error: "refused: keymap=option name=kb_rules" }, name);
    }
    for (const field of ["kb_file", "kb_rules", "kb_model", "kb_layout", "kb_variant", "kb_options"])
        same(state.keyFacts(factsReplies({ [field]: null }).join("\n\n\n"), keys), { ok: false, error: "refused: keymap=option name=" + field }, "every global option must be read: " + field);
    const missing = factsReplies().slice(0, -1);
    same(state.keyFacts(missing.join("\n\n\n"), keys), { ok: false, error: "refused: key facts=parts count=6 want=7" }, "a partial snapshot refuses");
    const badDevices = factsReplies();
    badDevices[0] = JSON.stringify({ mice: [], keyboards: [] });
    same(state.keyFacts(badDevices.join("\n\n\n"), keys), { ok: false, error: "refused: keymap=main-keyboard" }, "global facts cannot stand in for the missing native keyboard");
    badDevices[0] = "{}";
    same(state.keyFacts(badDevices.join("\n\n\n"), keys), { ok: false, error: "refused: devices=shape want=mice,keyboards" }, "malformed native device facts refuse");
    for (const [field, value, cause] of [["rules", "base", "native-rules"], ["model", "custom", "native-model"], ["rules", null, "native-rules"], ["model", null, "native-model"]]) {
        const replies = factsReplies();
        replies[0] = JSON.stringify({ mice: [], keyboards: [Object.assign({}, rawKeyboard, { [field]: value })] });
        same(state.keyFacts(replies.join("\n\n\n"), keys), { ok: false, error: "refused: keymap=" + cause }, "unsupported native " + field);
    }
    const emptyNative = factsReplies();
    emptyNative[0] = JSON.stringify({ mice: [], keyboards: [Object.assign({}, rawKeyboard, { rules: "", model: "" })] });
    same(state.keyFacts(emptyNative.join("\n\n\n"), keys), want, "empty native rules and model use the standard map");
    assert.equal(state.keyFacts(factsReplies().join("\n\n\n"), ["SUPER+Y;exec"]).ok, false, "global facts use the existing key judge");
}

const client = extra => Object.assign({ address: "0xabc", mapped: true, visible: true, class: "Editor", at: [100, 100], size: [200, 100],
    monitor: 0, workspace: { id: 1, name: "1" } }, extra);
const monitor = { id: 0, name: "WL-1", x: 0, y: 0, activeWorkspace: { id: 1 }, specialWorkspace: { id: 0 } };
const layers = (extra = {}) => ({ "WL-1": { levels: { "3": [Object.assign({ namespace: "vgs:layer", x: 0, y: 30, w: 400, h: 30 }, extra)] } } });
const lowerLayers = (level, x = 0, y = 0) => ({ "WL-1": { levels: { [level]: [{ namespace: "vgs:background", x, y, w: 800, h: 600 }] } } });
const cursor = { x: 150, y: 150 };
const entries = [{ id: "editor", startupClass: "editor", terminal: false }, { id: "terminal", startupClass: "foot", terminal: true }];
const batch = (extra = {}) => {
    const world = Object.assign({ clients: [client()], active: { address: "0xabc" }, monitors: [monitor], layers: {}, cursor }, extra);
    return [world.clients, world.active, world.monitors, world.layers, world.cursor].map(JSON.stringify).join("\n\n\n");
};
const target = (kind, id, window) => ({ ok: true, target: Object.assign({ kind, id }, window === undefined ? {} : { window }), cursor });

function dispatchChecks(dispatch) {
    const inputTarget = (text, point, protectedKeyboard, catalog, masks = []) => dispatch.inputTarget(text, point, protectedKeyboard, catalog,
        name => entries.find(entry => [entry.id, entry.startupClass].includes(name.toLowerCase())) || null, [],
        masks.map(mask => ({ readMask: typeof mask === "function" ? mask : () => mask })));
    const overlay = { layers: layers({ pid: 42 }), clients: [client({ at: [100, 30] })] };
    const mask = { output: "WL-1", namespace: "vgs:layer", pid: 42, x: 0, y: 30, w: 400, h: 30,
        parts: [{ x: 110, y: 5, w: 20, h: 10 }, { x: 200, y: 5, w: 20, h: 10 }] };
    const gap = { x: 150, y: 40 };
    const protectedLayer = target("vgs", "vgs:layer");
    const translated = {
        monitors: [{ ...monitor, x: -500, y: 200 }, { ...monitor, id: 1, name: "WL-2" }],
        clients: [client({ at: [-400, 230] })],
        layers: { ...layers({ pid: 42, x: -500, y: 230 }), "WL-2": { levels: { "3": [] } } }
    };
    translated.layers["WL-1"].levels["2"] = [{ namespace: "vgs:bar", x: -500, y: 200, w: 400, h: 30 }];
    same(dispatch.INPUT_STATE_REQUEST, "j/clients;j/activewindow;j/monitors;j/layers;j/cursorpos", "one compositor snapshot owns every input fact");
    const rows = [
        ["bar on offset output", translated, { x: -350, y: 210 }, false, target("vgs", "vgs:bar")],
        ["card on offset output", translated, { x: -380, y: 240 }, false, protectedLayer, [mask]],
        ["gap on offset output", translated, { x: -350, y: 240 }, false, target("application", "editor", "0xabc"), [mask]],
        ["focused application", {}, null, false, target("application", "editor", "0xabc")],
        ["pointed application", {}, { x: 150, y: 150 }, false, target("application", "editor", "0xabc")],
        ...[[1000, 400], [-1000, -400]].flatMap(([x, y]) => [
            ["translated overlay " + x, { clients: [client({ at: [x + 100, y + 100] })], monitors: [{ ...monitor, x, y }],
                layers: layers({ x, y: y + 100, h: 100 }) }, { x: x + 150, y: y + 150 }, false, target("vgs", "vgs:layer")],
            ["translated lower layer under application " + x, { clients: [client({ at: [x + 100, y + 100] })], monitors: [{ ...monitor, x, y }],
                layers: lowerLayers("0", x, y) }, { x: x + 150, y: y + 150 }, false, target("application", "editor", "0xabc")],
            ["translated lower layer without application " + x, { clients: [], active: {}, monitors: [{ ...monitor, x, y }],
                layers: lowerLayers("1", x, y) }, { x: x + 150, y: y + 150 }, false, target("vgs", "vgs:background")]
        ]),
        ["application covers VGS background", { layers: lowerLayers("0") }, { x: 150, y: 150 }, false, target("application", "editor", "0xabc")],
        ["application covers VGS bottom layer", { layers: lowerLayers("1") }, { x: 150, y: 150 }, false, target("application", "editor", "0xabc")],
        ["retired overlay cannot receive input", { layers: layers({ pid: -1, y: 100, h: 100 }) }, { x: 150, y: 150 }, false, target("application", "editor", "0xabc")],
        ["retired layer geometry does not invalidate a live target", { layers: layers({ pid: -1, w: 0 }) }, { x: 150, y: 150 }, false, target("application", "editor", "0xabc")],
        ["background alone protects desktop pointer input", { clients: [], active: {}, layers: lowerLayers("0") }, { x: 150, y: 150 }, false, target("vgs", "vgs:background")],
        ["bottom layer alone protects desktop pointer input", { clients: [], active: {}, layers: lowerLayers("1") }, { x: 150, y: 150 }, false, target("vgs", "vgs:background")],
        ["desktop terminal category", { clients: [client({ class: "Foot" })] }, null, false, target("terminal", "terminal", "0xabc")],
        ["active VGS layer protects keyboard", {}, null, true, target("vgs", "keyboard")],
        ["keyboard protection does not change pointer target", {}, { x: 150, y: 150 }, true, target("application", "editor", "0xabc")],
        ["outside the passive mask reaches the application", overlay, gap, false, target("application", "editor", "0xabc"), [mask]],
        ["inside the passive mask protects the pointer", overlay, { x: 120, y: 40 }, false, protectedLayer, [mask]],
        ["no passive record protects the whole rectangle", overlay, gap, false, protectedLayer],
        ["inputAll protects the whole rectangle", overlay, gap, false, protectedLayer, [{ ...mask, parts: null }]],
        ...[
            ["wrong output", { ...mask, output: "WL-2" }],
            ["wrong namespace", { ...mask, namespace: "vgs:layer-glass" }],
            ["foreign pid", { ...mask, pid: 43 }],
            ["different geometry", { ...mask, y: 31 }],
            ["empty mask", { ...mask, parts: [] }],
            ["empty part", { ...mask, parts: [{ ...mask.parts[0], w: 0 }] }],
            ["unread part", { ...mask, parts: [null] }],
            ["unread record", () => { throw new Error("window gone"); }]
        ].map(([name, record]) => [name, overlay, gap, false, protectedLayer, [record]]),
        ["two records for one layer protect the rectangle", overlay, gap, false, protectedLayer, [mask, mask]],
        ["a notice keeps full protection", { ...overlay, layers: layers({ pid: 42, namespace: "vgs:notice" }) },
            gap, false, target("vgs", "vgs:notice"), [{ ...mask, namespace: "vgs:notice" }]],
        ["layer left boundary is protected", { layers: layers() }, { x: 0, y: 30 }, false, target("vgs", "vgs:layer")],
        ["foreign layer is not VGS", { layers: layers({ namespace: "foreign" }) }, { x: 150, y: 150 }, false, target("application", "editor", "0xabc")],
        ["shell approval window protects keyboard", { clients: [client({ class: "org.vgs.shell" })] }, null, false, target("vgs", "org.vgs.shell")],
        ["shell approval window protects pointer", { clients: [client({ class: "org.vgs.shell" })] }, { x: 150, y: 150 }, false, target("vgs", "org.vgs.shell")],
        ["VGS window protects an overlapping application", { clients: [client(), client({ address: "0xdef", class: "org.vgs.shell" })] }, { x: 150, y: 150 }, false, target("vgs", "org.vgs.shell")],
        ["TUI protects keyboard", { clients: [client({ class: "org.vgs.tui" })] }, null, false, { ok: true, target: { kind: "vgs", id: "org.vgs.tui", terminal: true }, cursor }],
        ["TUI tall protects pointer", { clients: [client({ class: "org.vgs.tui.tall" })] }, { x: 150, y: 150 }, false, { ok: true, target: { kind: "vgs", id: "org.vgs.tui.tall", terminal: true }, cursor }]
    ];
    for (const [name, world, point, keyboardProtected, want, masks] of rows)
        same(inputTarget(batch(world), point, keyboardProtected, entries, masks), want, name);
    const plate = { ...mask, x: 180, w: 100, parts: [{ x: 20, y: 5, w: 20, h: 10 }] };
    const pair = layers({ pid: 42 });
    pair["WL-1"].levels["3"].push(plate);
    const app = target("application", "editor", "0xabc");
    const check = (name, point, masks, want, world = overlay) =>
        same(inputTarget(batch(world), point, false, entries, masks), want, name);
    check("a second layer without a record protects both", gap, [mask], protectedLayer, { ...overlay, layers: pair });
    check("each layer has its own mask", gap, [mask, plate], app, { ...overlay, layers: pair });
    check("the second layer protects its own part", { x: 210, y: 40 }, [mask, plate], protectedLayer, { ...overlay, layers: pair });
    const duplicate = layers({ pid: 42 });
    duplicate["WL-1"].levels["3"].push(duplicate["WL-1"].levels["3"][0]);
    check("identical geometry is ambiguous", gap, [mask, mask], protectedLayer, { ...overlay, layers: duplicate });
    const moved = { ...mask.parts[0], x: 160 };
    const shrunk = { ...mask.parts[1], w: 5 };
    const history = dispatch.inputMaskHistory(mask.parts);
    let parts = [moved, mask.parts[1]];
    let now = 100;
    const live = [() => ({ ...mask, parts: history.read(parts, now) })];
    history.replace(parts, now);
    check("a new part protects immediately", { x: 170, y: 40 }, live, protectedLayer);
    check("the gap stays free on a move", gap, live, app);
    now = 150;
    parts = [moved, shrunk];
    history.replace(parts, now);
    for (const [at, oldPosition, oldEdge] of [[150, protectedLayer, protectedLayer], [349, protectedLayer, protectedLayer],
        [350, app, protectedLayer], [399, app, protectedLayer], [400, app, app]]) {
        now = at;
        check("moved part at " + at, { x: 120, y: 40 }, live, oldPosition);
        check("shrunk part at " + at, { x: 210, y: 40 }, live, oldEdge);
        check("unaffected point at " + at, gap, live, app);
    }
    const refused = [
        ["unread cursor", { cursor: {} }, null, false, "observation"],
        ["unknown keyboard protection", {}, null, null, "observation"],
        ["fractional point", {}, { x: 150.5, y: 150 }, false, "point"],
        ...[{ ...monitor, name: "other" }, { ...monitor, name: undefined }, { ...monitor, x: undefined },
            { ...monitor, y: null }, { ...monitor, x: "0" }].map(m =>
            ["unresolved layer output " + JSON.stringify(m), { monitors: [m], layers: layers() }, { x: 150, y: 150 }, false, "layer-output"]),
        ["ambiguous layer output", { monitors: [monitor, monitor], layers: layers() }, { x: 150, y: 150 }, false, "layer-output"],
        ["missing layer levels", { layers: { "WL-1": {} } }, { x: 150, y: 150 }, false, "layers"],
        ["missing layer output", { layers: { "WL-1": null } }, { x: 150, y: 150 }, false, "layers"],
        ["invalid layer level", { layers: { "WL-1": { levels: { "3": {} } } } }, { x: 150, y: 150 }, false, "layers"],
        ["layer levels are not an array", { layers: { "WL-1": { levels: [] } } }, { x: 150, y: 150 }, false, "layers"],
        ["layer levels are not a string", { layers: { "WL-1": { levels: "" } } }, { x: 150, y: 150 }, false, "layers"],
        ["layer levels are not a number", { layers: { "WL-1": { levels: 7 } } }, { x: 150, y: 150 }, false, "layers"],
        ["unknown layer level is not treated as bottom", { layers: lowerLayers("unknown") }, { x: 150, y: 150 }, false, "layers"],
        ["out-of-range layer level is not treated as overlay", { layers: lowerLayers("4") }, { x: 150, y: 150 }, false, "layers"],
        ["unknown layer geometry", { layers: layers({ w: 0 }) }, { x: 150, y: 150 }, false, "layer-shape"],
        ["non-numeric layer geometry", { layers: layers({ x: "0" }) }, { x: 150, y: 150 }, false, "layer-shape"],
        ["unknown layer namespace", { layers: layers({ namespace: null }) }, { x: 150, y: 150 }, false, "layer-shape"],
        ["unknown window geometry", { clients: [client({ size: [0, 100] })] }, { x: 150, y: 150 }, false, "window-shape"],
        ["overlapping windows", { clients: [client(), client({ address: "0xdef" })] }, { x: 150, y: 150 }, false, "overlap"],
        ["unknown application", { clients: [client({ class: "Unknown" })] }, null, false, "unknown-application"],
        ["unknown pointed application", { clients: [client({ class: "Unknown" })] }, { x: 150, y: 150 }, false, "unknown-application"],
        ["no focused client", { active: {} }, null, false, "target"],
        ["unmapped focused client", { clients: [client({ mapped: false })] }, null, false, "target"],
        ["hidden client", { clients: [client({ visible: false })] }, { x: 150, y: 150 }, false, "target"],
        ["other workspace", { clients: [client({ workspace: { id: 2, name: "2" } })] }, { x: 150, y: 150 }, false, "target"],
        ["outside right boundary", {}, { x: 300, y: 150 }, false, "target"],
        ["outside bottom boundary", {}, { x: 150, y: 200 }, false, "target"],
        ["no application class", { clients: [client({ class: "" })] }, null, false, "target"]
    ];
    for (const [name, world, point, keyboardProtected, reason] of refused)
        same(answer(() => inputTarget(batch(world), point, keyboardProtected, entries), name), { ok: false, error: "refused: input=" + reason }, name);
    assert.equal(inputTarget("{}", null, false, entries).ok, false, "a partial batch cannot establish a target");
    same(answer(() => inputTarget(batch(), null, false, null), "unread desktop entries"), { ok: false, error: "refused: input=observation" }, "unread desktop entries");
}

function applicationChecks(dispatch) {
    const application = { id: "portal", startupClass: "portal-dialog", terminal: false, command: ["/usr/lib/portal"] };
    const terminal = { id: "ghostty", startupClass: "com.mitchellh.ghostty", terminal: true, command: ["/usr/bin/ghostty", "--new-window"] };
    const custom = client({ class: "com.ghostty.scratchpad", pid: 123 });
    const identity = { address: "0xabc", pid: 123, class: custom.class, executable: "/usr/bin/ghostty" };
    const lookup = name => name === "portal-dialog" ? application : null;
    const rows = [
        ["NoDisplay entry through the full index", client({ class: "portal-dialog" }), [], [], target("application", "portal", "0xabc")],
        ["custom terminal class through executable", custom, [terminal], [identity], target("terminal", "ghostty", "0xabc")],
        ["entry command basename", custom, [{ ...terminal, command: ["ghostty"] }], [identity], target("terminal", "ghostty", "0xabc")],
        ["application executable", custom, [{ ...application, command: ["ghostty"] }], [identity], target("application", "portal", "0xabc")],
        ["class match precedes executable", client({ class: "portal-dialog", pid: 123 }), [terminal],
            [{ ...identity, class: "portal-dialog" }], target("application", "portal", "0xabc")]
    ];
    for (const [name, window, catalog, identities, want] of rows)
        same(dispatch.inputTarget(batch({ clients: [window] }), null, false, catalog, lookup, identities), want, name);
    const refused = [
        ["unknown executable", [terminal], [{ ...identity, executable: "/usr/bin/unknown" }], custom],
        ["unresolved executable", [terminal], [], custom],
        ["reused window address", [terminal], [{ ...identity, address: "0xdef" }], custom],
        ["reused pid", [terminal], [{ ...identity, pid: 124 }], custom],
        ["changed class", [terminal], [{ ...identity, class: "old-class" }], custom],
        ["missing client pid", [terminal], [identity], { ...custom, pid: undefined }],
        ["malformed client pid", [terminal], [identity], { ...custom, pid: "123" }],
        ["unresolved executable path", [terminal], [{ ...identity, executable: "ghostty" }], custom],
        ["ambiguous terminal category", [terminal, { ...terminal, id: "application", terminal: false }], [identity], custom],
        ["executable name is case sensitive", [terminal], [{ ...identity, executable: "/usr/bin/Ghostty" }], custom]
    ];
    for (const [name, catalog, identities, window] of refused)
        same(dispatch.inputTarget(batch({ clients: [window] }), null, false, catalog, lookup, identities),
            { ok: false, error: "refused: input=unknown-application" }, name);
}

function executableChecks(dispatch) {
    const window = { address: "0xabc", pid: 123, class: "scratchpad", mapped: true };
    const identity = { address: "0xabc", pid: 123, class: "scratchpad" };
    same(dispatch.inputExecutableClients(JSON.stringify([window])), { ok: true, away: false, clients: [identity] }, "only client identity is retained per window");
    for (const input of ["not json", "null", "{}"])
        same(dispatch.inputExecutableClients(input), { ok: false }, "unread clients: " + input);
    for (const extra of [{ pid: 0 }, { pid: -1 }, { pid: "123" }, { pid: 1.5 }, { mapped: false }, { address: "bad" }, { class: null }])
        same(dispatch.inputExecutableClients(JSON.stringify([{ ...window, ...extra }])), { ok: true, away: false, clients: [] }, "invalid client: " + JSON.stringify(extra));
    const crowded = Array.from({ length: 257 }, (_, i) => ({ ...window, pid: i + 1, address: "0x" + (i + 1).toString(16) }));
    crowded[256].workspace = { address: "special:vgs-away", name: "special:vgs-away", type: "special" };
    const read = dispatch.inputExecutableClients(JSON.stringify(crowded));
    assert.equal(read.away, true, "startup sees minimized windows beyond the executable cache ceiling");
    assert.equal(read.clients.length, 256, "the retained client set has a fixed ceiling");
    assert.equal(read.clients[255].pid, 256, "the last admitted client survives");
    same(dispatch.inputExecutableReply([identity], "/usr/bin/ghostty\n"), { ok: true, clients: [{ ...identity, executable: "/usr/bin/ghostty" }] }, "readlink result retains client identity");
    same(dispatch.inputExecutableReply([identity], "\n"), { ok: true, clients: [] }, "a client exiting before readlink remains unknown");
    for (const input of ["", "/usr/bin/ghostty", "/usr/bin/ghostty\n\n"])
        same(dispatch.inputExecutableReply([identity], input), { ok: false }, "partial executable reply: " + JSON.stringify(input));
}

function executableOwnerChecks(source) {
    const method = [...source.matchAll(/^    function refreshInputExecutables\(\) \{\n[\s\S]*?^    \}/gm)];
    const handlers = [...source.matchAll(/^        id: executable(?:Clients|Paths)\n[\s\S]*?        onReadDone: \([^\n]+\) => \{\n([\s\S]*?)^        \}/gm)];
    assert.equal(method.length, 1, "one production cache invalidator");
    assert.equal(handlers.length, 2, "both production cache readers are exercised");
    const reads = [], paths = [], terminalSnapshots = [];
    const root = { inputExecutableEpoch: 1, inputExecutables: ["old"], minimizeStarted: true,
        trackTerminalWindows: clients => terminalSnapshots.push(clients) };
    const scope = vm.createContext({ root, inputExecutableEpoch: 1, inputExecutables: root.inputExecutables,
        Dispatch: load(dispatchFile), executableClients: { read: (...args) => reads.push(args) },
        executablePaths: { read: (...args) => paths.push(args) } });
    // QML methods resolve singleton properties as unqualified names.
    Object.defineProperties(scope, {
        inputExecutableEpoch: { get: () => root.inputExecutableEpoch, set: value => { root.inputExecutableEpoch = value; }, configurable: true },
        inputExecutables: { get: () => root.inputExecutables, set: value => { root.inputExecutables = value; }, configurable: true }
    });
    vm.runInContext(method[0][0], scope);
    vm.runInContext("refreshInputExecutables()", scope);
    same(root.inputExecutables, [], "window lifecycle invalidates before an asynchronous read");
    assert.equal(root.inputExecutableEpoch, 2, "lifecycle advances the observation generation");
    same(reads, [[["hyprctl", "-j", "clients"], 2]], "one client snapshot per refresh");
    const clientsDone = vm.runInContext("(epoch, text, failure) => {" + handlers[0][1] + "}", scope);
    const pathsDone = vm.runInContext("(request, text, failure) => {" + handlers[1][1] + "}", scope);
    const client = { address: "0xabc", pid: 123, class: "scratchpad", mapped: true };
    clientsDone(1, JSON.stringify([client]), "");
    clientsDone(2, JSON.stringify([client]), "failed");
    assert.equal(paths.length, 0, "stale or failed snapshots start no lookup");
    clientsDone(2, JSON.stringify([client]), "");
    assert.equal(paths.length, 1, "current clients start one executable batch");
    same(paths[0][0].slice(-1), ["/proc/123/exe"], "only validated numeric pid becomes a path argument");
    const request = paths[0][1];
    vm.runInContext("refreshInputExecutables()", scope);
    pathsDone(request, "/usr/bin/ghostty\n", "");
    same(root.inputExecutables, [], "a late executable reply cannot repopulate an invalidated cache");
    pathsDone({ ...request, epoch: 3 }, "/usr/bin/ghostty\n", "failed");
    same(root.inputExecutables, [], "a failed current lookup cannot classify a client");
    pathsDone({ ...request, epoch: 3 }, "/proc/123/exe\n", "");
    same(root.inputExecutables, [], "a client that exits or denies executable access remains unknown");
    pathsDone({ ...request, epoch: 3 }, "/usr/bin/ghostty\n", "");
    assert.equal(root.inputExecutables[0].executable, "/usr/bin/ghostty", "only the current completed batch is published");
    same(terminalSnapshots, [[], [{ address: client.address, pid: client.pid, class: client.class, executable: "/usr/bin/ghostty" }]],
        "terminal tracking receives only current resolved clients");
}

stateChecks(load(stateFile));
keyFactsChecks(load(stateFile));
dispatchChecks(load(dispatchFile));
applicationChecks(load(dispatchFile));
executableChecks(load(dispatchFile));
executableOwnerChecks(fs.readFileSync(compositorFile, "utf8"));
const controls = [
    [dispatchFile, applicationChecks, "NoDisplay lookup", "lookup(target.class) || undefined", "undefined"],
    [dispatchFile, applicationChecks, "executable matching", "entry === undefined && Array.isArray(executables)", "false"],
    [dispatchFile, executableChecks, "executable cache bound", ".slice(0, INPUT_EXECUTABLE_LIMIT)", ".slice()"],
    [compositorFile, executableOwnerChecks, "immediate cache invalidation", "inputExecutables = [];", "inputExecutables = inputExecutables;"],
    [compositorFile, executableOwnerChecks, "stale executable reply", 'request.epoch !== root.inputExecutableEpoch || failure !== ""', 'failure !== ""'],
    [stateFile, stateChecks, "required translation map", "requireTranslation && ", "false && "],
    [stateFile, stateChecks, "native keys or their refusal", '? has("keys") || ', "? "],
    [stateFile, stateChecks, "native refusal reaches plugins", "value.ok && value.keysRefused !== undefined", "false"],
    [stateFile, stateChecks, "read keyboard devices", "devices === null || ", ""],
    [stateFile, stateChecks, "key request list", "!Array.isArray(keys) || ", ""],
    [stateFile, stateChecks, "nonempty request", " || keys.length === 0", ""],
    [stateFile, stateChecks, "exactly one main keyboard", "mains.length !== 1", "mains.length === 0"],
    [stateFile, stateChecks, "active layout required", " || mains[0].activeLayoutIndex === null", ""],
    [stateFile, stateChecks, "main keyboard selection", "return keyboard.main;", "return !keyboard.main;"],
    [stateFile, stateChecks, "normalized key identity", "normalized.push(read.key);", "normalized.push(key);"],
    [stateFile, stateChecks, "invalid key refusal", 'if (!read.ok) return { ok: false, error: "refused: keymap=key " + read.error };', 'if (false) return { ok: false, error: "refused: keymap=key " + read.error };'],
    [stateFile, stateChecks, "resolver success", "read.value.ok !== true", "false"],
    [stateFile, stateChecks, "resolver key list", "!Array.isArray(read.value.keys)", "false"],
    [stateFile, stateChecks, "complete resolver reply", " || read.value.keys.length !== count", ""],
    [stateFile, stateChecks, "named modifiers", "return ConfigLogic.HYPRLAND_MODIFIERS.indexOf(m) !== -1;", "return true;"],
    [stateFile, stateChecks, "modifier list", "!Array.isArray(key.modifiers)", "false"],
    [stateFile, stateChecks, "integer native code", "!Number.isInteger(key.keycode)", "false"],
    [stateFile, stateChecks, "XKB code floor", " || key.keycode < 8", ""],
    [stateFile, stateChecks, "symbol type", 'typeof key.keysym !== "string"', "false"],
    [stateFile, stateChecks, "nonempty symbol", " || key.keysym.length === 0", ""],
    [stateFile, stateChecks, "symbol character type", "!Number.isInteger(key.codepoint)", "false"],
    [stateFile, stateChecks, "symbol character floor", " || key.codepoint < 0", ""],
    [stateFile, stateChecks, "symbol character ceiling", " || key.codepoint > 0x10ffff", ""],
    [stateFile, stateChecks, "symbol character scalar", " || key.codepoint >= 0xd800 && key.codepoint <= 0xdfff", ""],
    [stateFile, stateChecks, "translation list", "!Array.isArray(read.value.translation)", "false"],
    [stateFile, stateChecks, "translation exact count", " || read.value.translation.length !== count", ""],
    [stateFile, stateChecks, "translation independent narrowing", "lists.push(read.value.translation);", "lists.push([]);"],
    [stateFile, keyFactsChecks, "global option string", ' || typeof read.value.str !== "string"', ""],
    [stateFile, keyFactsChecks, "global option name", 'read.value.option !== "input:" + KEY_OPTIONS[i]', "false"],
    [stateFile, keyFactsChecks, "empty global sentinel", 'return str === "[[EMPTY]]" ? "" : str;', "return str;"],
    [stateFile, keyFactsChecks, "custom keymap refused", 'if (global.kb_file !== "")', "if (false)"],
    [stateFile, keyFactsChecks, "native rules supported", 'if (main.rules !== "" && main.rules !== "evdev")', "if (false)"],
    [stateFile, keyFactsChecks, "native model supported", 'if (main.model !== "" && main.model !== "pc105")', "if (false)"],
    [stateFile, keyFactsChecks, "rules supported", 'if (global.kb_rules !== "" && global.kb_rules !== "evdev")', "if (false)"],
    [stateFile, keyFactsChecks, "model supported", 'if (global.kb_model !== "" && global.kb_model !== "pc105")', "if (false)"],
    [stateFile, keyFactsChecks, "global layout available", 'if (global.kb_layout === "")', "if (false)"],
    [stateFile, keyFactsChecks, "global group zero", "options: global.kb_options, activeLayoutIndex: 0", "options: global.kb_options, activeLayoutIndex: native.request.keyboard.activeLayoutIndex"],
    [stateFile, keyFactsChecks, "global variant independent", "variant: global.kb_variant", "variant: native.request.keyboard.variant"],
    [stateFile, keyFactsChecks, "global options independent", "options: global.kb_options, activeLayoutIndex", "options: native.request.keyboard.options, activeLayoutIndex"],
    [dispatchFile, dispatchChecks, "keyboard layer activation", "point === null && keyboardProtected", "point === null && false"],
    [dispatchFile, dispatchChecks, "observed cursor", "!Number.isFinite(cursor.x) || !Number.isFinite(cursor.y)", "false"],
    [dispatchFile, dispatchChecks, "known keyboard activation", ' || typeof keyboardProtected !== "boolean"', ""],
    [dispatchFile, dispatchChecks, "read desktop entries", " || !Array.isArray(entries)", ""],
    [dispatchFile, dispatchChecks, "pointer integer coordinates", "!Number.isInteger(point.x) || !Number.isInteger(point.y)", "false"],
    [dispatchFile, dispatchChecks, "positive rectangles", " && r.w > 0 && r.h > 0", ""],
    [dispatchFile, dispatchChecks, "layer levels observed", '!layers[output] || !layers[output].levels || ', ""],
    [dispatchFile, dispatchChecks, "layer levels are an object", ' || typeof layers[output].levels !== "object"', ""],
    [dispatchFile, dispatchChecks, "layer levels are not an array", " || Array.isArray(layers[output].levels)", ""],
    [dispatchFile, dispatchChecks, "known layer level", 'if (!/^[0-3]$/.test(level)) return refusal("layers");', 'if (false) return refusal("layers");'],
    [dispatchFile, dispatchChecks, "layer level list", 'if (!Array.isArray(surfaces)) return refusal("layers");', 'if (false) return refusal("layers");'],
    [dispatchFile, dispatchChecks, "layer output identity", "origins.length !== 1", "false"],
    [dispatchFile, dispatchChecks, "layer output origin", "!Number.isFinite(origins[0].x) || !Number.isFinite(origins[0].y)", "false"],
    [dispatchFile, dispatchChecks, "mask horizontal translation", "layer.x - monitor.x", "layer.x"],
    [dispatchFile, dispatchChecks, "mask vertical translation", "layer.y - monitor.y", "layer.y"],
    [dispatchFile, dispatchChecks, "retired layers have no input recipient", "if (surface && surface.pid === -1) continue;", "if (false) continue;"],
    [dispatchFile, dispatchChecks, "numeric rectangle coordinates", "[r.x, r.y, r.w, r.h].every(Number.isFinite)", "true"],
    [dispatchFile, dispatchChecks, "layer namespace", '!rect(surface) || typeof surface.namespace !== "string"', "!rect(surface) || false"],
    [dispatchFile, dispatchChecks, "VGS layer pointer protection", 'surface.namespace.indexOf("vgs:") === 0 && contains(surface, point)', 'surface.namespace.indexOf("vgs:") === 0 && false'],
    [dispatchFile, dispatchChecks, "application covers only lower VGS layers", "if (Number(level) >= 2)", "if (true)"],
    [dispatchFile, dispatchChecks, "desktop lower-layer protection", "lowerLayer = surface.namespace;", "lowerLayer = null;"],
    [dispatchFile, dispatchChecks, "window rectangle observation", 'if (!rect(box)) return refusal("window-shape");', 'if (false) return refusal("window-shape");'],
    [dispatchFile, dispatchChecks, "pointed VGS window protection", "if (HyprlandLayer.inputProtectedClass(client.class))", "if (false)"],
    [dispatchFile, dispatchChecks, "overlap refusal", 'if (target !== null) return refusal("overlap");', 'if (false) return refusal("overlap");'],
    [dispatchFile, dispatchChecks, "focused VGS window protection", "if (HyprlandLayer.inputProtectedClass(target.class))", "if (false)"],
    [dispatchFile, dispatchChecks, "a TUI window is named a terminal", "return HyprlandLayer.tuiClass(windowClass) ? ", "return false ? "],
    [dispatchFile, dispatchChecks, "a shell window is no terminal", "return HyprlandLayer.tuiClass(windowClass) ? ", "return true ? "],
    [dispatchFile, dispatchChecks, "visible workspace filtering", "return c.mapped && onScreen(c, monitors);", "return c.mapped;"],
    [dispatchFile, dispatchChecks, "mapped focused client", "return c.mapped && c.address === active.address;", "return c.address === active.address;"],
    [dispatchFile, dispatchChecks, "unknown application refusal", 'if (entry === undefined) return refusal("unknown-application");', 'if (entry === undefined) entry = entries[0];'],
    [dispatchFile, dispatchChecks, "terminal desktop category", 'entry.terminal ? "terminal" : "application"', 'false ? "terminal" : "application"'],
    [dispatchFile, dispatchChecks, "right rectangle edge", "p.x < r.x + r.w", "p.x <= r.x + r.w"],
    [dispatchFile, dispatchChecks, "bottom rectangle edge", "p.y < r.y + r.h", "p.y <= r.y + r.h"]
];

const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "input-facts-"));
try {
    // Copies preserve the production import graph. No source is edited.
    fs.cpSync(path.join(tree, "shell/Core"), path.join(temporary, "shell/Core"), { recursive: true });
    fs.cpSync(path.join(tree, "shell/Commons"), path.join(temporary, "shell/Commons"), { recursive: true });
    fs.cpSync(path.join(tree, "shell/Ui/icons"), path.join(temporary, "shell/Ui/icons"), { recursive: true });
    for (const [file, check, name, needle, replacement] of controls) {
        const source = fs.readFileSync(file, "utf8");
        assert.equal(source.split(needle).length - 1, 1, name + ": mutation match");
        const changed = source.replace(needle, replacement);
        assert.notEqual(changed, source, name + ": mutation changes bytes");
        const copy = path.join(temporary, path.relative(tree, file));
        fs.writeFileSync(copy, changed);
        const library = file === compositorFile ? changed : load(copy);
        assert.throws(() => check(library), assert.AssertionError, name + ": must fail an assertion");
        fs.writeFileSync(copy, source);
        console.log("  ok    control: " + name);
    }
} finally { fs.rmSync(temporary, { recursive: true, force: true }); }
console.log("test-input-facts: ok");
