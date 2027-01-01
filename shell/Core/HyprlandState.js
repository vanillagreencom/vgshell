.pragma library
.import "ConfigLogic.js" as ConfigLogic
.import "HyprlandLayer.js" as Layer
.import "Dispatch.js" as Dispatch

// Pure readings behind the `hyprland` capability: Hyprland's input devices,
// the options the layer wrote that read back otherwise, the values the
// user's configuration gave them, the keys bound by something other than
// the layer, the user's workspace rules, the file and line where the
// user's configuration binds each key,
// and the edit that takes such a line out of its file and puts it back,
// which bin/vgshell-hypr-judge runs. HyprlandState.qml runs each request
// and holds what these answer; scripts/test-hyprland-state.js runs this file
// under node. Each reply is in the shape Hyprland v0.56.2 prints
// (src/debug/HyprCtl.cpp).

var DEVICES_REQUEST = ["hyprctl", "-j", "devices"];
var BINDS_REQUEST = ["hyprctl", "-j", "binds"];
var KEY_OPTIONS = ["kb_file", "kb_rules", "kb_model", "kb_layout", "kb_variant", "kb_options"];
var KEYS_REQUEST = ["hyprctl", "--batch", "j/devices;" + KEY_OPTIONS.map(function (name) { return "j/getoption input:" + name; }).join(";")];

// The device owner supplies the resolver's layout. Missing or ambiguous main
// keyboards cannot establish the keycode used by a compositor binding.
function keyRequest(devices, keys) {
    if (devices === null || !Array.isArray(keys) || keys.length === 0)
        return { ok: false, error: "refused: keymap=unavailable" };
    var mains = devices.keyboards.filter(function (keyboard) { return keyboard.main; });
    if (mains.length !== 1 || mains[0].activeLayoutIndex === null)
        return { ok: false, error: "refused: keymap=main-keyboard" };
    var normalized = [];
    for (var key of keys) {
        var read = ConfigLogic.hyprlandKey(key);
        if (!read.ok) return { ok: false, error: "refused: keymap=key " + read.error };
        normalized.push(read.key);
    }
    var kb = mains[0];
    return { ok: true, request: { keyboard: { layout: kb.layout, variant: kb.variant,
        options: kb.options, activeLayoutIndex: kb.activeLayoutIndex }, keys: normalized } };
}

// A string option as getoption prints it, STR, as its value: getoption
// prints an empty one as `[[EMPTY]]`.
function optionString(str) {
    return str === "[[EMPTY]]" ? "" : str;
}

// Native codes use the active main keyboard. Hyprland's virtual-keyboard
// translation uses the global input map's first group instead. Both maps
// come from one compositor snapshot; unsupported custom maps are refused.
function keyFacts(text, keys) {
    var parts = Dispatch.batchReplies(text, KEY_OPTIONS.length + 1, "key facts");
    if (!parts.ok) return parts;
    var devices = devicesState(parts.parts[0]);
    if (!devices.ok) return devices;
    var native = keyRequest(devices.devices, keys);
    if (!native.ok) return native;
    var main = devicesRead(parts.parts[0]).value.keyboards.find(function (row) { return row.main; });
    if (main.rules !== "" && main.rules !== "evdev") return { ok: false, error: "refused: keymap=native-rules" };
    if (main.model !== "" && main.model !== "pc105") return { ok: false, error: "refused: keymap=native-model" };
    var global = {};
    for (var i = 0; i < KEY_OPTIONS.length; i++) {
        var read = parsed(parts.parts[i + 1]);
        if (!read.ok || read.value === null || typeof read.value !== "object" || Array.isArray(read.value)
                || read.value.option !== "input:" + KEY_OPTIONS[i] || typeof read.value.str !== "string")
            return { ok: false, error: "refused: keymap=option name=" + KEY_OPTIONS[i] };
        global[KEY_OPTIONS[i]] = optionString(read.value.str);
    }
    if (global.kb_file !== "") return { ok: false, error: "refused: keymap=custom-file" };
    if (global.kb_rules !== "" && global.kb_rules !== "evdev") return { ok: false, error: "refused: keymap=rules" };
    if (global.kb_model !== "" && global.kb_model !== "pc105") return { ok: false, error: "refused: keymap=model" };
    if (global.kb_layout === "") return { ok: false, error: "refused: keymap=layout" };
    var translation = { keyboard: { layout: global.kb_layout, variant: global.kb_variant,
        options: global.kb_options, activeLayoutIndex: 0 }, keys: native.request.keys };
    return { ok: true, devices: devices.devices, request: { keyboard: native.request.keyboard,
        keys: native.request.keys, translation: translation } };
}

// bin/lib/xkb-keys.py's answer to COUNT keys. A dual answer carries the
// native map as exactly one of `keys` or `keysRefused`, the helper's refusal
// key: only the translation map decides whether the answer stands.
function resolvedKeys(text, count, requireTranslation) {
    var read = parsed(text);
    if (read.ok && read.value && read.value.ok === false && typeof read.value.error === "string")
        return { ok: false, error: "refused: keymap=" + read.value.error };
    var has = function (field) { return Object.prototype.hasOwnProperty.call(read.value, field); };
    if (!read.ok || !read.value || read.value.ok !== true || (has("keysRefused")
            ? has("keys") || !has("translation") || typeof read.value.keysRefused !== "string" || read.value.keysRefused === ""
            : !Array.isArray(read.value.keys) || read.value.keys.length !== count))
        return { ok: false, error: "refused: keymap=unresolved" };
    if (requireTranslation && !has("translation"))
        return { ok: false, error: "refused: keymap=translation" };
    var lists = has("keys") ? [read.value.keys] : [];
    if (has("translation")) {
        if (!Array.isArray(read.value.translation) || read.value.translation.length !== count)
            return { ok: false, error: "refused: keymap=translation" };
        lists.push(read.value.translation);
    }
    for (var list of lists) {
        for (var key of list) {
            if (!key || !Array.isArray(key.modifiers) || !key.modifiers.every(function (m) { return ConfigLogic.HYPRLAND_MODIFIERS.indexOf(m) !== -1; })
                    || !Number.isInteger(key.keycode) || key.keycode < 8 || typeof key.keysym !== "string" || key.keysym.length === 0
                    || !Number.isInteger(key.codepoint) || key.codepoint < 0 || key.codepoint > 0x10ffff
                    || key.codepoint >= 0xd800 && key.codepoint <= 0xdfff)
                return { ok: false, error: "refused: keymap=reply" };
        }
    }
    return read.value;
}

// The `resolveKeys` answer a plugin receives for VALUE, resolvedKeys'
// result. The plugin API promises native identities, so a refused native map
// refuses there as the helper named it; only the layer reads `keysRefused`.
function pluginKeys(value) {
    return value.ok && value.keysRefused !== undefined ? { ok: false, error: "refused: keymap=" + value.keysRefused } : value;
}

// hyprctl names no device class, so a pointer is a touchpad when its name
// says so.
var TOUCHPAD = /touchpad|trackpad/i;

// The modifier bits of a bind's `modmask` a Hyprland key can name, in
// src/devices/IKeyboard.hpp; Caps Lock, Num Lock (MOD2), MOD3 and MOD5 have
// no name in ConfigLogic.hyprlandKey.
var MODIFIER_BITS = [["SHIFT", 1], ["CTRL", 4], ["ALT", 8], ["SUPER", 64]];
var NAMED_BITS = 1 | 4 | 8 | 64;

function parsed(text) {
    try {
        return { ok: true, value: JSON.parse(text) };
    } catch (e) {
        return { ok: false, error: String(e.message || e) };
    }
}

// All consumers accept Hyprland's bare inactive-layout sentinel through
// this reader, including the raw main-device fields keyFacts needs.
function devicesRead(text) {
    return parsed(String(text).replace(/("active_layout_index": )none\b/g, "$1null"));
}

// `hyprctl -j devices` as the capability's `devices`: { mice: [{ name,
// touchpad }], keyboards: [{ name, layout, variant, options, activeKeymap,
// activeLayoutIndex, main }] }, in Hyprland's order, or { ok: false, error }
// with a keyed line. Hyprland prints a keyboard with no active layout's
// index as a bare `none`, which is no JSON, so it reads as null.
function devicesState(text) {
    var read = devicesRead(text);
    if (!read.ok) return { ok: false, error: "refused: devices=unparsed " + read.error };
    var d = read.value;
    if (d === null || typeof d !== "object" || !Array.isArray(d.mice) || !Array.isArray(d.keyboards))
        return { ok: false, error: "refused: devices=shape want=mice,keyboards" };
    var mice = [];
    for (var m = 0; m < d.mice.length; m++) {
        if (typeof d.mice[m].name !== "string") return { ok: false, error: "refused: devices=shape mouse=" + m };
        mice.push({ name: d.mice[m].name, touchpad: TOUCHPAD.test(d.mice[m].name) });
    }
    var keyboards = [];
    for (var k = 0; k < d.keyboards.length; k++) {
        var kb = d.keyboards[k];
        if (typeof kb.name !== "string" || typeof kb.layout !== "string" || typeof kb.variant !== "string" || typeof kb.options !== "string"
            || typeof kb.active_keymap !== "string" || typeof kb.main !== "boolean"
            || !(kb.active_layout_index === null || Number.isInteger(kb.active_layout_index)))
            return { ok: false, error: "refused: devices=shape keyboard=" + k };
        keyboards.push({ name: kb.name, layout: kb.layout, variant: kb.variant, options: kb.options, activeKeymap: kb.active_keymap, activeLayoutIndex: kb.active_layout_index, main: kb.main });
    }
    return { ok: true, devices: { mice: mice, keyboards: keyboards } };
}

// The touchpad names of DEVICES, devicesState's `devices`, in Hyprland's
// order; null while DEVICES is unread.
function touchpads(devices) {
    if (devices === null) return null;
    return devices.mice.filter(function (mouse) { return mouse.touchpad; }).map(function (mouse) { return mouse.name; });
}

// The rows of WRITTEN, the layer's `options` and `appearance` results,
// that `getoption` reads: every one but the per-device row.
function readable(written) {
    return written.filter(function (option) { return Layer.readType(option.path) !== null; });
}

// These effective prerequisites are readings only. Layer.OPTIONS would
// also grant a manifest permission to write them, which no consumer needs.
var READ_ONLY = { "misc.key_press_enables_dpms": "bool", "misc.mouse_move_enables_dpms": "bool", "ecosystem.enforce_permissions": "bool" };

function readType(path) {
    return READ_ONLY[path] || Layer.readType(path);
}

// The paths `getoption` reads: every OPTIONS path but the per-device row,
// each applied group's Appearance path, and the read-only prerequisites.
var READABLE = Object.keys(Layer.OPTIONS).concat(Object.keys(Layer.APPEARANCE_PATHS).map(function (group) { return Layer.APPEARANCE_PATHS[group].path; }))
    .filter(function (path) { return Layer.readType(path) !== null; }).concat(Object.keys(READ_ONLY));

// The one `hyprctl --batch` argv that reads every READABLE option: the
// layer's written ones back, and the rest for a plugin that sets none.
var OPTIONS_REQUEST = ["hyprctl", "--batch", READABLE.map(function (path) { return "j/getoption " + path; }).join(";")];

// The reply field getoption prints a value of each OPTIONS type under.
var REPLY_FIELD = { bool: "bool", int: "int", float: "float", string: "str" };

// Whether READ, the value getoption printed, is not WANT, the value the
// layer wrote. getoption prints a float to six places, so two floats within
// a millionth of each other are the same value.
function differs(type, want, read) {
    if (type === "float") return typeof read !== "number" || Math.abs(read - want) > 0.000001;
    return read !== want;
}

// Hyprland's value of each READABLE option, from the reply to
// OPTIONS_REQUEST: { ok: true, values: { path: value }, errors: [...] },
// an option it could not read left out of `values` with a keyed line in
// `errors`, or { ok: false, error } with a keyed line for a whole-batch
// failure.
function optionValues(text) {
    var replies = Dispatch.batchReplies(text, READABLE.length, "options");
    if (!replies.ok) return { ok: false, error: replies.error };
    var values = {};
    var errors = [];
    for (var i = 0; i < READABLE.length; i++) {
        var path = READABLE[i];
        var read = parsed(replies.parts[i]);
        var field = REPLY_FIELD[readType(path)];
        if (!read.ok || read.value === null || typeof read.value !== "object" || read.value.option !== path || !Object.prototype.hasOwnProperty.call(read.value, field)
                || Object.prototype.hasOwnProperty.call(READ_ONLY, path) && typeof read.value[field] !== "boolean") {
            errors.push("refused: options=unread path=" + path + " reply=" + JSON.stringify(replies.parts[i].slice(0, 120)));
            continue;
        }
        values[path] = field === "str" ? optionString(read.value.str) : read.value[field];
    }
    return { ok: true, values: values, errors: errors };
}

// Generated defaults say nothing about later user configuration. Only a
// boolean from the effective getoption reading establishes a prerequisite.
function displayWake(values) {
    var state = function (path) {
        var value = values === null ? undefined : values[path];
        return value === true ? "enabled" : value === false ? "disabled" : "unreadable";
    };
    return { keyPress: state("misc.key_press_enables_dpms"), pointerMovement: state("misc.mouse_move_enables_dpms") };
}

// The options of WRITTEN whose value Hyprland reads back otherwise, from
// VALUES, optionValues' `values`: [{ id, path }] in WRITTEN's order. An
// option VALUES does not hold differs, since no written value is undefined.
function overridden(written, values) {
    return readable(written).filter(function (row) { return differs(Layer.readType(row.path), row.value, values[row.path]); })
        .map(function (row) { return { id: row.id, path: row.path }; });
}

// Hyprland's value, from VALUES, optionValues' `values`, of each option
// OPTIONS, a manifest's `hyprland.options` or undefined for none, maps a
// setting to that WRITTEN holds for no row of plugin ID, and of each
// Appearance path APPEARANCE, the layer's `appearance` result, holds no
// row for: what applies while VGS sets none. { path: value }.
function unwrittenValues(options, written, id, values, appearance) {
    var mine = written.filter(function (row) { return row.id === id; }).map(function (row) { return row.path; });
    var core = appearance.map(function (row) { return row.path; });
    var out = {};
    var take = function (path, held) {
        if (held.indexOf(path) === -1 && Object.prototype.hasOwnProperty.call(values, path)) out[path] = values[path];
    };
    Object.keys(options || {}).forEach(function (setting) { take(options[setting], mine); });
    Object.keys(Layer.APPEARANCE_PATHS).forEach(function (group) { take(Layer.APPEARANCE_PATHS[group].path, core); });
    return out;
}

// The one `hyprctl eval` argv that asks the layer for the user's values
// (HyprlandLayer.USER_VALUES). An eval prints only an error's text, so
// the request raises the
// layer's answer; a session whose hyprland.lua does not load the layer has
// no table and no user value.
var USER_VALUES_REQUEST = ["hyprctl", "eval", "error(hl." + Layer.USER_VALUES.table + " == nil and \"" + Layer.USER_VALUES.key + "=[]\" or hl." + Layer.USER_VALUES.table + "." + Layer.USER_VALUES.verb + "(), 0)"];

// The JavaScript type of a value of each OPTIONS type.
var VALUE_TYPE = { bool: "boolean", int: "number", float: "number", string: "string" };

// The value the user's configuration gave each option of WRITTEN, from the
// reply to USER_VALUES_REQUEST: { ok: true, values: [{ id, path, value }] }
// in WRITTEN's order, or { ok: false, error } with a keyed line. A path the
// reply names that WRITTEN does not hold belongs to a layer since replaced.
function userValues(written, text) {
    var key = Layer.USER_VALUES.key + "=";
    var line = String(text || "").split("\n").filter(function (l) { return l.indexOf(key) !== -1; })[0];
    if (line === undefined) return { ok: false, error: "refused: user-values=unread reply=" + JSON.stringify(String(text || "").slice(0, 120)) };
    var read = parsed(line.slice(line.indexOf(key) + key.length));
    if (!read.ok) return { ok: false, error: "refused: user-values=unparsed " + read.error };
    if (!Array.isArray(read.value)) return { ok: false, error: "refused: user-values=shape want=list" };
    var named = Object.create(null);
    for (var i = 0; i < read.value.length; i++) {
        var row = read.value[i];
        if (row === null || typeof row !== "object" || typeof row.path !== "string")
            return { ok: false, error: "refused: user-values=shape row=" + i };
        named[row.path] = row;
    }
    var rows = readable(written);
    var out = [];
    for (var r = 0; r < rows.length; r++) {
        var path = rows[r].path;
        if (named[path] === undefined) continue;
        if (typeof named[path].value !== VALUE_TYPE[Layer.readType(path)])
            return { ok: false, error: "refused: user-values=shape path=" + path + " want=" + Layer.readType(path) };
        out.push({ id: rows[r].id, path: path, value: named[path].value });
    }
    return { ok: true, values: out };
}

// The key ConfigLogic.hyprlandKey writes for a bind of MODMASK on KEY, the
// keysym name Hyprland prints, or on KEYCODE where KEY is empty, as a
// keycode bind has it; null where no such key names it: a modifier outside
// SHIFT, CTRL, ALT and SUPER, or a name the key judge does not take.
function boundKey(modmask, key, keycode) {
    if ((modmask & ~NAMED_BITS) !== 0) return null;
    var mods = MODIFIER_BITS.filter(function (row) { return (modmask & row[1]) !== 0; }).map(function (row) { return row[0]; });
    var name = key !== "" ? key : keycode > 0 ? "code:" + keycode : "";
    var read = ConfigLogic.hyprlandKey(mods.concat([name]).join("+"));
    return read.ok ? read.key : null;
}

// The keys `hyprctl -j binds` binds in the default submap, which it names
// "" or "default", by something
// other than the layer: each bind whose description is not one of
// DESCRIPTIONS, the layer's `binds`, as boundKey writes it, sorted, each
// once. A keycode bind, which binds -j prints with an empty key, is its
// keycode. A bind boundKey cannot name is left out: a mouse bind or a
// modifier outside SHIFT, CTRL, ALT and SUPER. `binds` names each admitted
// foreign key with its description from that same reply, never its command.
// { ok: true, keys, binds } or
// { ok: false, error } with a keyed line.
function foreignBinds(text, descriptions) {
    var read = parsed(text);
    if (!read.ok) return { ok: false, error: "refused: binds=unparsed " + read.error };
    if (!Array.isArray(read.value)) return { ok: false, error: "refused: binds=shape want=list" };
    var keys = [];
    var rows = [];
    for (var i = 0; i < read.value.length; i++) {
        var bind = read.value[i];
        if (bind === null || typeof bind !== "object" || typeof bind.submap !== "string" || typeof bind.key !== "string"
            || typeof bind.description !== "string" || !Number.isInteger(bind.modmask) || !Number.isInteger(bind.keycode))
            return { ok: false, error: "refused: binds=shape bind=" + i };
        // VGS-generated descriptions are plugin id + ":" + shortcut
        // (HyprlandLayer.shortcutBindLines); the shipped namespace is vgs.
        // Its old registrations can precede this shell's registry publication.
        if ((bind.submap !== "" && bind.submap !== "default") || descriptions.indexOf(bind.description) !== -1
                || bind.description.indexOf("vgs.") === 0 || bind.description.indexOf("vgs:") === 0) continue;
        var key = boundKey(bind.modmask, bind.key, bind.keycode);
        if (key !== null && keys.indexOf(key) === -1) keys.push(key);
        if (key !== null) rows.push({ key: key, description: bind.description });
    }
    return { ok: true, keys: keys.sort(), binds: rows };
}

var WORKSPACE_RULES_REQUEST = ["hyprctl", "-j", "workspacerules"];

// The reply to WORKSPACE_RULES_REQUEST: { ok: true, rules: [{ workspace,
// id, monitor }] } for each enabled rule in Hyprland's order, or { ok:
// false, error } with a keyed line. Hyprland 0.57.0 through 0.57.2 prints
// a list of objects, each with the rule's `workspaceString` and `enabled`
// and with `monitor` only when the rule names one (src/ipc/s1/Commands.cpp,
// getWorkspaceRuleData). `workspace` is that string, `monitor` the rule's
// monitor, "" for none, as Hyprland names it: an output name or
// `desc:<description start>`. `id` is the numbered workspace a rule of a
// whole number names, null for a `name:`, `special:` or selector rule; a
// rule for 0 binds no workspace. Hyprland applies no disabled rule
// (src/config/shared/workspace/WorkspaceRuleManager.cpp), so none is
// listed.
function workspaceRules(text) {
    var read = parsed(text);
    if (!read.ok) return { ok: false, error: "refused: workspace-rules=unparsed " + read.error };
    if (!Array.isArray(read.value)) return { ok: false, error: "refused: workspace-rules=shape want=list" };
    var out = [];
    for (var i = 0; i < read.value.length; i++) {
        var rule = read.value[i];
        if (rule === null || typeof rule !== "object" || typeof rule.workspaceString !== "string" || typeof rule.enabled !== "boolean"
            || (rule.monitor !== undefined && typeof rule.monitor !== "string"))
            return { ok: false, error: "refused: workspace-rules=shape rule=" + i };
        if (!rule.enabled) continue;
        var numbered = /^[0-9]+$/.test(rule.workspaceString) ? Number(rule.workspaceString) : 0;
        out.push({ workspace: rule.workspaceString, id: numbered > 0 && Number.isSafeInteger(numbered) ? numbered : null, monitor: rule.monitor === undefined ? "" : rule.monitor });
    }
    return { ok: true, rules: out };
}

// The one `hyprctl eval` argv that asks the layer where the user's
// configuration binds each key (HyprlandLayer.USER_BINDS), raised as
// USER_VALUES_REQUEST raises its answer; a session whose hyprland.lua does
// not load the layer has no record.
var USER_BINDS_REQUEST = ["hyprctl", "eval", "error(hl." + Layer.USER_BINDS.table + " == nil and \"" + Layer.USER_BINDS.key + "=[]\" or hl." + Layer.USER_BINDS.table + "." + Layer.USER_BINDS.verb + "(), 0)"];

// The binds the user's configuration makes, from the reply to
// USER_BINDS_REQUEST: { ok: true, binds: [{ key, file, line, text,
// removable }] } in the order they were made, each `key` as boundKey
// writes it, or { ok: false, error } with a keyed line. A bind boundKey
// cannot name is left out. `removable` says the line is one whole call
// that binds that key (bindCall) in a file under HYPR_DIR
// (bindFileEditable), the only line `vgshell hypr remove-bind` takes.
function userBinds(text, hyprDir) {
    var lines = String(text || "").split("\n");
    var marker = Layer.USER_BINDS.key + "=";
    var line = lines.filter(function (l) { return l.indexOf(marker) !== -1; })[0];
    if (line === undefined) return { ok: false, error: "refused: user-binds=unread reply=" + JSON.stringify(String(text || "").slice(0, 120)) };
    var read = parsed(line.slice(line.indexOf(marker) + marker.length));
    if (!read.ok) return { ok: false, error: "refused: user-binds=unparsed " + read.error };
    if (!Array.isArray(read.value)) return { ok: false, error: "refused: user-binds=shape want=list" };
    var out = [];
    for (var i = 0; i < read.value.length; i++) {
        var row = read.value[i];
        if (row === null || typeof row !== "object" || typeof row.file !== "string" || !Number.isInteger(row.line) || row.line < 1
            || typeof row.text !== "string" || !Number.isInteger(row.modmask) || typeof row.key !== "string" || !Number.isInteger(row.keycode))
            return { ok: false, error: "refused: user-binds=shape row=" + i };
        var key = boundKey(row.modmask, row.key, row.keycode);
        if (key === null) continue;
        out.push({ key: key, file: row.file, line: row.line, text: row.text, removable: bindCall(row.text) === key && bindFileEditable(row.file, hyprDir) });
    }
    var sourceKey = Layer.USER_BINDS.sourceKey + "=";
    var sources = lines.filter(function (l) { return l.indexOf(sourceKey) === 0; });
    var result = { ok: true, binds: out };
    if (sources.length === 1 && sources[0] === sourceKey + "true") result.activeDefaultConfig = true;
    var matchKey = Layer.USER_BINDS.matchKey + "=";
    var matches = lines.filter(function (l) { return l.indexOf(matchKey) === 0; });
    if (matches.length === 1 && matches[0] === matchKey + "true") result.mainMatches = true;
    return result;
}

// Read the live layer and naming option together with the device list. A
// second keyboard of the same name gets a suffix and misses the device rule.
function textKeyboardRequest(file) {
    var name = Layer.virtualKeyboardName(file);
    return ["hyprctl", "eval", [
        'local name = "' + name + '"',
        'if hl.get_config("misc.name_vk_after_proc") ~= true or not hl.__vgs_text_keyboards or not hl.__vgs_text_keyboards[name] then return end',
        'for _, device in ipairs(hl.get_devices()) do if device.name == name then return end end',
        'error("vgs-text-keyboard=" .. name, 0)'
    ].join("\n")];
}

function textKeyboardReady(file, text) {
    // Hyprland 0.57.2 ConfigManager::eval prefixes Lua errors with "error: ".
    return text.trim() === "error: vgs-text-keyboard=" + Layer.virtualKeyboardName(file);
}

// The one `hyprctl eval` argv that asks the layer for the user's own
// permission rules and options (HyprlandLayer.USER_PERMISSIONS), raised as
// USER_VALUES_REQUEST raises its answer; `absent` where Hyprland holds no
// recorder: a session whose hyprland.lua does not load the layer, or a
// layer loaded before a plugin declared permissions.
var USER_PERMISSIONS_REQUEST = ["hyprctl", "eval", "error(hl." + Layer.USER_PERMISSIONS.table + " == nil and \"" + Layer.USER_PERMISSIONS.key + "=\\\"absent\\\"\" or hl." + Layer.USER_PERMISSIONS.table + "." + Layer.USER_PERMISSIONS.verb + "(), 0)"];

// The reply to USER_PERMISSIONS_REQUEST: { ok: true, present: false },
// { ok: true, present: true, rules: [{ file, line }], options: [{ file,
// line, path, value }] } with each path one of
// HyprlandLayer.PERMISSION_OPTIONS, or { ok: false, error } with a keyed
// line.
function userPermissions(text) {
    var marker = Layer.USER_PERMISSIONS.key + "=";
    var line = String(text || "").split("\n").filter(function (l) { return l.indexOf(marker) !== -1; })[0];
    if (line === undefined) return { ok: false, error: "refused: user-permissions=unread reply=" + JSON.stringify(String(text || "").slice(0, 120)) };
    var read = parsed(line.slice(line.indexOf(marker) + marker.length));
    if (!read.ok) return { ok: false, error: "refused: user-permissions=unparsed " + read.error };
    if (read.value === "absent") return { ok: true, present: false };
    var value = read.value;
    if (value === null || typeof value !== "object" || !Array.isArray(value.rules) || !Array.isArray(value.options))
        return { ok: false, error: "refused: user-permissions=shape want=rules,options" };
    var site = function (row) { return row !== null && typeof row === "object" && typeof row.file === "string" && Number.isInteger(row.line) && row.line > 0; };
    for (var r = 0; r < value.rules.length; r++)
        if (!site(value.rules[r])) return { ok: false, error: "refused: user-permissions=shape rule=" + r };
    for (var o = 0; o < value.options.length; o++)
        if (!site(value.options[o]) || Layer.PERMISSION_OPTIONS.indexOf(value.options[o].path) === -1 || !("value" in value.options[o]))
            return { ok: false, error: "refused: user-permissions=shape option=" + o };
    return {
        ok: true, present: true,
        rules: value.rules.map(function (row) { return { file: row.file, line: row.line }; }),
        options: value.options.map(function (row) { return { file: row.file, line: row.line, path: row.path, value: row.value }; })
    };
}

function matchingUserBinds(rows, key, identities) {
    return rows === null ? [] : rows.filter(function (row) { return Layer.sameKey(row.key, key, identities); });
}

// FILE as a notice names it: under HOME, from `~`.
function bindPlace(file, home) {
    return home !== "" && file.indexOf(home + "/") === 0 ? "~" + file.slice(home.length) : file;
}

// A line that is one whole `hl.bind` call: the key string first, in quotes
// that hold no escape, then the rest of the call, then at most a `;` and a
// comment. Removing such a line removes one bind and leaves the file's
// other statements as they were.
var BIND_CALL = /^\s*hl\.bind\s*\(\s*(?:"([^"\\]*)"|'([^'\\]*)')/;

// The key, as ConfigLogic.hyprlandKey writes it, that TEXT, one line with
// no line break, binds when it is one whole `hl.bind` call; else null. A
// long bracket or a comment inside the call, which could hide its end, is
// no whole call.
function bindCall(text) {
    var head = BIND_CALL.exec(text);
    if (head === null) return null;
    var depth = 1;
    var quote = null;
    var i = head[0].length;
    for (; i < text.length && depth > 0; i++) {
        var c = text[i];
        if (quote !== null) {
            if (c === "\\") i++;
            else if (c === quote) quote = null;
        } else if (c === "\"" || c === "'") {
            quote = c;
        } else if (c === "-" && text[i + 1] === "-" || c === "[" && /^\[=*\[/.test(text.slice(i))) {
            return null;
        } else if ("({[".indexOf(c) !== -1) {
            depth++;
        } else if (")}]".indexOf(c) !== -1) {
            depth--;
        }
    }
    if (depth !== 0 || !/^\s*;?\s*(?:--(?!\[=*\[).*)?\r?$/.test(text.slice(i))) return null;
    var key = ConfigLogic.hyprlandKey(head[1] !== undefined ? head[1] : head[2]);
    return key.ok ? key.key : null;
}

// TEXT's lines, each with its line break; a last line without one is kept
// as it is, so joining them gives TEXT back byte for byte.
function fileLines(text) {
    return text.match(/[^\n]*\n|[^\n]+$/g) || [];
}

// TEXT, a file's bytes, without line LINE, which must be one whole
// `hl.bind` call binding KEY (bindCall): { ok: true, text, undo }, or
// { ok: false, error } with a keyed line. UNDO is what restoreBindLine
// takes: { text, before, after }, the removed line and the lines on either
// side of it, each with its line break, null at the file's start or end.
function removeBindLine(text, line, key) {
    var lines = fileLines(text);
    if (!Number.isInteger(line) || line < 1 || line > lines.length)
        return { ok: false, error: "refused: user-bind=no-line line=" + line + " lines=" + lines.length };
    if (bindCall(lines[line - 1].replace(/\n$/, "")) !== key)
        return { ok: false, error: "refused: user-bind=not-whole line=" + line + " key=" + key };
    var undo = { text: lines[line - 1], before: line > 1 ? lines[line - 2] : null, after: line < lines.length ? lines[line] : null };
    lines.splice(line - 1, 1);
    return { ok: true, text: lines.join(""), undo: undo };
}

// TEXT with UNDO's line, a removeBindLine answer, back between the two
// lines it stood between: { ok: true, text, line } or { ok: false, error }
// with a keyed line. The line must still be one whole `hl.bind` call. LINE
// is where the caller expects it; it decides only among several places
// where those two lines still meet, and where they meet nowhere, or in
// several places none of them LINE, the file stays unchanged rather than
// take the line in another place.
function restoreBindLine(text, line, undo) {
    var lines = fileLines(text);
    var nullOrString = function (v) { return v === null || typeof v === "string"; };
    if (undo === null || typeof undo !== "object" || typeof undo.text !== "string" || !/^[^\n]*\n?$/.test(undo.text)
        || bindCall(undo.text.replace(/\n$/, "")) === null || !nullOrString(undo.before) || !nullOrString(undo.after))
        return { ok: false, error: "refused: user-bind=not-whole line=" + line };
    var places = [];
    for (var at = 1; at <= lines.length + 1; at++) {
        if ((undo.before === null ? at === 1 : lines[at - 2] === undo.before)
            && (undo.after === null ? at === lines.length + 1 : lines[at - 1] === undo.after))
            places.push(at);
    }
    var place = places.indexOf(line) !== -1 ? line : places.length === 1 ? places[0] : null;
    if (place === null)
        return { ok: false, error: "refused: user-bind=moved line=" + line + " places=" + places.length };
    lines.splice(place - 1, 0, undo.text);
    return { ok: true, text: lines.join(""), line: place };
}

// Whether FILE, an absolute path, names a user file a bind line may be
// taken out of: a `.lua` file under HYPR_DIR, the user's Hyprland
// directory, through no `.` or `..` segment.
function bindFileEditable(file, hyprDir) {
    return file.indexOf(hyprDir + "/") === 0 && /\.lua$/.test(file) && !/\/\.\.?(\/|$)/.test(file);
}

// Hyprglass v1.1.1 documents schema 1 at README.md#diagnostics. These
// fixed reads also establish a clean config-only reload; plugin presence
// or a successful manager process alone proves no glass.
var LAYER_GLASS_REQUESTS = {
    username: ["id", "-un"],
    plugins: ["hyprctl", "-j", "plugin", "list"],
    status: ["hyprctl", "-j", "hyprglass", "status"],
    errors: ["hyprctl", "-j", "configerrors"]
};

// An owned reload's reply and event use different sockets. Either can
// reach QML first. Wait for both while diagnostics are excluded.
function clearReloadReady(reload, revision) {
    return reload.acknowledged === true && revision > reload.revision;
}

function configErrorState(errors) {
    if (errors === null) return { kind: "pending", error: "", reason: "" };
    if (!errors.ok) return { kind: "unread", error: errors.error, reason: "VGS could not check your Hyprland config for errors. Choose Check again." };
    if (errors.value.length > 0) return { kind: "config-error", error: "refused: hyprland=config-errors",
        reason: "Your Hyprland config has an error. Correct it, then choose Check again." };
    return { kind: "clean", error: "", reason: "" };
}

function layerGlassProofReason(kind) {
    switch (kind) {
    case "active-config": return "VGS could not find out which config Hyprland uses. Choose Check again.";
    case "wiring": return "VGS is not connected to your Hyprland config. It asks again the next time Hyprland starts. Choose Connect then.";
    case "sources": return "VGS could not read all files of your Hyprland config. Choose Check again.";
    case "layer-bytes":
    case "probe":
    case "reload": return "VGS could not check that Lens effect works. Choose Check again.";
    case "writer": return "VGS could not turn on Lens effect. Look for an error in your Hyprland config.";
    case "pending":
    case "ready": return "";
    default: throw new Error("layer-glass: unknown proof " + kind);
    }
}
// A config load with ASK permission can complete outside the recursive
// reload that configures it before drawing. Reuse effective option reads
// and the layer's proof that its catch-all plugin allow rules are loaded.
// https://github.com/hyprwm/Hyprland/blob/v0.57.1/src/plugins/PluginSystem.cpp
function layerGlassPermission(values, permissions) {
    if (permissions !== null && permissions !== undefined
            && ["enforced", "allowed", "withheld-loaded"].indexOf(permissions.state) !== -1)
        return { kind: "allowed", reason: "" };
    var enforce = values === null ? undefined : values["ecosystem.enforce_permissions"];
    if (enforce === false) return { kind: "allowed", reason: "" };
    return enforce === true
        ? { kind: "blocked", reason: "Your Hyprland config does not let plugins load, so Lens effect cannot start. Allow plugins there, then choose Check again." }
        : { kind: "unread", reason: "VGS could not check if Hyprland lets plugins load. Choose Check again." };
}
function layerGlassRead(kind, text, failure) {
    if (failure !== "") return { ok: false, error: failure };
    if (kind === "username") {
        var username = text.trim();
        return Layer.layerGlassPath(username) !== null
            ? { ok: true, value: username } : { ok: false, error: "refused: layer-glass=username-shape" };
    }
    var read = parsed(text);
    if (!read.ok) return read;
    var value = read.value;
    var valid = false;
    switch (kind) {
    case "plugins":
        valid = Array.isArray(value) && value.every(function (row) {
            return row !== null && ["name", "author", "handle", "version", "description"].every(function (key) { return typeof row[key] === "string"; });
        }) && value.filter(function (row) { return row.name === "hyprglass"; }).length <= 1;
        break;
    case "errors": valid = Array.isArray(value) && value.every(function (row) { return typeof row === "string"; }); break;
    case "status":
        valid = value !== null && typeof value === "object" && !Array.isArray(value)
            && Number.isInteger(value.schema) && typeof value.version === "string" && typeof value.versionCheck === "string"
            && typeof value.active === "boolean" && typeof value.shaders === "string"
            && value.features !== null && typeof value.features === "object"
            && ["windows", "layers"].every(function (name) {
                var row = value.features[name];
                return row !== null && typeof row === "object" && typeof row.enabled === "boolean" && typeof row.active === "boolean"
                    && (row.reason === null || typeof row.reason === "string");
            });
        break;
    default: throw new Error("layer-glass: unknown read " + kind);
    }
    // Hyprland emits [""] for no errors. Validate the whole array before
    // discarding exact empty strings, preserving every nonempty error.
    if (valid && kind === "errors") return { ok: true, value: value.filter(function (line) { return line !== ""; }) };
    return valid ? read : { ok: false, error: "refused: layer-glass=" + kind + "-shape" };
}
function layerGlassSetupDisabledReason(glassEnabled) {
    return Layer.layerGlassHasDraw(glassEnabled) ? "" : "Turn on Glass first.";
}

function layerGlassObservation(facts) {
    function result(kind, reason, loaded) { return { kind: kind, reason: reason, loaded: loaded }; }
    if (!facts.plugins || !facts.plugins.ok) return result("unread", "VGS could not see which Hyprland plugins are running. Choose Check again.", null);
    var plugins = facts.plugins.value.filter(function (row) { return row.name === "hyprglass"; });
    if (plugins.length === 0) return result("not-loaded", "Off", false);
    var plugin = plugins[0];
    if (/^Paused \(/.test(plugin.description)) return result("paused", "Lens effect is paused until it is rebuilt for your version of Hyprland. Choose Rebuild.", true);
    if (!facts.status || !facts.status.ok) return result("unread", "VGS could not read the state of Lens effect. Choose Check again.", true);
    var status = facts.status.value;
    if (status.schema !== 1 || status.version !== plugin.version || status.versionCheck !== "match"
            || ["ready", "pending", "failed"].indexOf(status.shaders) === -1)
        return result("unsupported", "Lens effect was built for another version of Hyprland. Choose Rebuild.", true);
    var errors = configErrorState(facts.errors || null);
    if (errors.kind !== "clean") return result(errors.kind, errors.reason, true);
    // Foreign hyprglass_enabled tags can make windows active even while
    // globally disabled. Those tags belong to the user; VGS never clears them.
    if (!status.active || status.shaders === "failed" || status.features.windows.enabled
            || !status.features.layers.enabled || !status.features.layers.active)
        return result("layers-disabled", "Lens effect is installed but not working. Turn it on again, or choose Rebuild.", true);
    // Toasts use LayerHost's vgs:layer or vgs:layer-glass, both listed
    // by Layer.layerGlassNamespaceLines while the main switch is on.
    if (status.shaders === "pending")
        return result("shaders-pending", "Lens effect starts with the next notification. When you have seen one, choose Check again. Notifications must be turned on.", true);
    return result("eligible", "On", true);
}
function layerGlassCurrent(operation, generation, revision, intent) {
    return operation !== null && operation.generation === generation && operation.revision === revision && operation.intent === intent;
}
