.pragma library

// Pure decisions for vgs.displays: the brightness helper's answers judged,
// the order its runs go in, the assignments file judged and applied, what
// a brightness key, a scroll or a linked slider changes, what the idle dim
// sets and brings back, and the status the service publishes and every
// surface reads. QML owns the processes, the files and the timers;
// helper/brightness.py owns the devices (docs/decisions/D081-system-steps-closed-core-table.md).

// A slider, a key and a scroll never go below 1 %: a kernel backlight at
// 0 % turns its panel off.
var MIN_PERCENT = 1;
var MAX_PERCENT = 100;
// At the dark end a brightness key moves 1 % at a time: up from below
// this level and down from it or below.
var FINE_STEP_AT = 5;
// A helper run is stopped after this long, so a display that never answers
// cannot hold the queue. It is a bound, not a measured duration.
var HELPER_TIMEOUT_MS = 8000;
// Hotplug, an access change or an install lists again once this long has
// passed with no further change.
var RESCAN_DEBOUNCE_MS = 1000;
// How long Identify shows each screen's name and holds the display it
// flashes at its other level.
var IDENTIFY_MS = 3000;
// How long the on-screen display stays after the last change.
var OSD_MS = 1500;
// The assignments file holds at most this many entries; past it, the
// oldest entry of an absent device goes.
var ASSIGNMENTS_MAX = 64;
var ASSIGNMENT_TEXT_MAX = 512;

var BACKENDS = ["hidraw", "ddc", "backlight"];
var DISPLAY_STATES = ["ready", "no-access", "no-answer", "error", "unsupported"];
var BACKEND_STATES = ["ready", "missing", "module-not-loaded", "no-access", "error"];
var KEY_TARGETS = ["focused", "all"];
var ASSIGNMENT_KEYS = ["device", "label", "output"];
var RESTORE_KEYS = ["id", "percent"];
var RESTORE_KEPT_KEYS = ["detail", "path"];
var STEP_STATES = ["ready", "needed", "denied", "absent", "unknown", "nixos"];
var TRANSFORMS = [
    { value: 0, label: "Normal" },
    { value: 1, label: "90°" },
    { value: 2, label: "180°" },
    { value: 3, label: "270°" },
    { value: 4, label: "Flipped" },
    { value: 5, label: "Flipped 90°" },
    { value: 6, label: "Flipped 180°" },
    { value: 7, label: "Flipped 270°" }
];
var SCALE_CANDIDATES = [1, 1.25, 4 / 3, 1.5, 1.6, 5 / 3, 1.75, 2, 2.25, 2.5, 3];
// The colour fields of a monitor rule, as shell/Core/MonitorLogic.js
// judges them, and the labels of Hyprland's colour modes.
var COLOUR_KEYS = ["cm", "bitdepth", "sdrbrightness", "sdrsaturation"];
var HDR_MODES = ["hdr", "hdredid"];
var COLOUR_MODE_LABELS = {
    auto: "Automatic", srgb: "Standard (sRGB)", wide: "Wide (BT.2020)", edid: "The display's own",
    hdr: "HDR", hdredid: "HDR, the display's own", dcip3: "DCI-P3", dp3: "Display P3", adobe: "Adobe RGB"
};
var DEPTH_CHOICES = [{ value: 8, label: "8-bit" }, { value: 10, label: "10-bit" }];
// The HDR levels, each a multiplier Hyprland applies to SDR content on an
// HDR display. Hyprland takes any one above zero; the slider offers half
// to double.
var SDR_LEVELS = [{ key: "sdrbrightness", label: "Non-HDR brightness" }, { key: "sdrsaturation", label: "Non-HDR saturation" }];
var SDR_FROM = 0.5;
var SDR_TO = 2;
var SDR_STEP = 0.05;
var SNAP = 24;
var NUDGE = 24;
var NUDGE_BIG = 96;

function hasOwn(object, key) {
    return object !== null && typeof object === "object" && Object.prototype.hasOwnProperty.call(object, key);
}

function isPlainObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function clone(value) {
    return value === undefined ? undefined : JSON.parse(JSON.stringify(value));
}

function sameMode(a, b) {
    return a.width === b.width && a.height === b.height && Math.abs(a.refresh - b.refresh) <= 0.015;
}

function modeOf(output) {
    return { width: output.width, height: output.height, refresh: output.refreshRate };
}

function modeLabel(mode) {
    return mode.width + " × " + mode.height;
}

function refreshLabel(mode) {
    var rounded = Math.round(mode.refresh * 100) / 100;
    return String(Math.abs(rounded - Math.round(rounded)) < 0.001 ? Math.round(rounded) : rounded) + " Hz";
}

function modeKey(mode) {
    return mode.width + "x" + mode.height;
}

function outputByIdentifier(outputs, identifier) {
    for (var i = 0; i < outputs.length; i++) if (outputs[i].identifier === identifier) return outputs[i];
    return null;
}

// OUTPUT's rule as the page draws and drafts it: the DRAFT, which always
// holds a whole rule, else the SAVED one, each field Hyprland's reading
// where the rule names none. `disabled` and `mirror` are present only while
// the display is off or mirrors: as the rule says when one names the
// output, as MonitorLogic judges it, else as Hyprland lists it, the mirror
// by its connector. A colour field is present only where the rule names
// it, so a rule leaves the colour it does not set to Hyprland.
function effectiveRule(output, saved, draft) {
    var named = draft !== undefined && draft !== null ? draft : saved;
    var rule = named || {};
    var mode = rule.mode === undefined ? modeOf(output) : rule.mode;
    var out = {
        mode: { width: mode.width, height: mode.height, refresh: mode.refresh },
        position: rule.position === undefined ? { x: output.x, y: output.y } : { x: rule.position.x, y: rule.position.y },
        scale: rule.scale === undefined ? output.scale : rule.scale,
        transform: rule.transform === undefined ? output.transform : rule.transform
    };
    if (named ? rule.disabled === true : output.disabled) out.disabled = true;
    var mirror = named ? rule.mirror : output.mirrorOf === null ? undefined : output.mirrorOf;
    if (mirror !== undefined) out.mirror = mirror;
    COLOUR_KEYS.forEach(function (key) { if (rule[key] !== undefined) out[key] = rule[key]; });
    return out;
}

function ruleOf(saved, draft, output) {
    return effectiveRule(output, saved[output.name] || saved[output.identifier], draft[output.name] || draft[output.identifier]);
}

function staysOn(rule) {
    return rule.disabled !== true && rule.mirror === undefined;
}

function modeChoices(output) {
    var modes = output.availableModes.length === 0 ? [modeOf(output)] : output.availableModes;
    var seen = {};
    var choices = [];
    modes.forEach(function (mode) {
        var key = modeKey(mode);
        if (seen[key]) return;
        seen[key] = true;
        choices.push({ label: modeLabel(mode), value: key, mode: { width: mode.width, height: mode.height, refresh: mode.refresh } });
    });
    return choices;
}

function refreshChoices(output, selectedMode) {
    var modes = output.availableModes.length === 0 ? [modeOf(output)] : output.availableModes;
    return modes.filter(function (mode) { return mode.width === selectedMode.width && mode.height === selectedMode.height; })
        .map(function (mode) { return { label: refreshLabel(mode), value: mode.refresh, mode: { width: mode.width, height: mode.height, refresh: mode.refresh } }; });
}

function scaleFits(mode, scale) {
    if (typeof scale !== "number" || !isFinite(scale) || scale <= 0) return false;
    return Math.abs(mode.width / scale - Math.round(mode.width / scale)) <= 0.001
        && Math.abs(mode.height / scale - Math.round(mode.height / scale)) <= 0.001;
}

function sideSwapped(transform) {
    return [1, 3, 5, 7].indexOf(transform) !== -1;
}

function logicalSize(rule) {
    var width = rule.mode.width / rule.scale;
    var height = rule.mode.height / rule.scale;
    return sideSwapped(rule.transform) ? { width: height, height: width } : { width: width, height: height };
}

function logicalRect(rule) {
    var size = logicalSize(rule);
    return { x: rule.position.x, y: rule.position.y, width: size.width, height: size.height };
}

function scaleChoices(mode, current) {
    var out = [];
    SCALE_CANDIDATES.concat([current]).forEach(function (scale) {
        if (!scaleFits(mode, scale)) return;
        if (!out.some(function (seen) { return Math.abs(seen - scale) < 0.000001; })) out.push(scale);
    });
    return out.sort(function (a, b) { return a - b; }).map(function (scale) { return { label: scaleLabel(scale), value: scale }; });
}

function scaleLabel(scale) {
    var rounded = Math.round(scale * 1000) / 1000;
    return String(rounded).replace(/(\.[0-9]*?)0+$/, "$1").replace(/\.$/, "") + "×";
}

function indexByValue(choices, value) {
    for (var i = 0; i < choices.length; i++) if (choices[i].value === value) return i;
    return 0;
}

// One choice a display, a tiled group's connectors together.
function outputChoices(outputs) {
    return outputGroups(outputs).map(function (g) { return { label: groupLabel(g), value: g.identifier }; });
}

// Whether a display outside the group IDENTIFIER names stays on and mirrors
// nothing once SAVED and DRAFT apply, as MonitorLogic's judge requires of
// at least one.
function othersOn(outputs, saved, draft, identifier) {
    return outputs.some(function (output) {
        return output.identifier !== identifier && staysOn(ruleOf(saved, draft, output));
    });
}

// The displays outside the group IDENTIFIER names that mirror it.
function mirroredBy(outputs, saved, draft, identifier) {
    var names = outputGroup(outputs, identifier).map(function (output) { return output.name; });
    return outputs.filter(function (output) {
        var mirror = ruleOf(saved, draft, output).mirror;
        return output.identifier !== identifier && mirror !== undefined && (mirror === identifier || names.indexOf(mirror) !== -1);
    });
}

// Why the group IDENTIFIER names may not be turned off: "only-on" while no
// other display stays on, "mirrored" while another shows its picture, else
// "". MonitorLogic's judge refuses either.
function offBlock(outputs, saved, draft, identifier) {
    if (!othersOn(outputs, saved, draft, identifier)) return "only-on";
    return mirroredBy(outputs, saved, draft, identifier).length > 0 ? "mirrored" : "";
}

// The Mirror choices for the group IDENTIFIER names: Off, then each other
// single display that stays on and mirrors nothing, by identifier. A
// display another one mirrors offers Off alone, since Hyprland mirrors no
// mirror.
function mirrorChoices(outputs, saved, draft, identifier) {
    var choices = [{ label: "Off", value: "", names: [] }];
    if (mirroredBy(outputs, saved, draft, identifier).length > 0) return choices;
    outputGroups(outputs).forEach(function (g) {
        if (g.identifier === identifier || g.names.length > 1) return;
        var output = outputGroup(outputs, g.identifier)[0];
        if (staysOn(ruleOf(saved, draft, output))) choices.push({ label: groupLabel(g), value: g.identifier, names: g.names });
    });
    return choices;
}

// The index of the choice MIRROR names, by identifier or connector; 0, Off,
// for none.
function mirrorIndex(choices, mirror) {
    if (mirror === undefined) return 0;
    for (var i = 0; i < choices.length; i++) if (choices[i].value === mirror || choices[i].names.indexOf(mirror) !== -1) return i;
    return 0;
}

function outputGroup(outputs, identifier) {
    return outputs.filter(function (output) { return output.identifier === identifier; });
}

function arrangementItems(outputs, saved, draft) {
    var seen = {};
    var groups = [];
    outputs.forEach(function (output) {
        if (seen[output.identifier]) return;
        seen[output.identifier] = true;
        var members = outputGroup(outputs, output.identifier);
        var rules = members.map(function (member) { return effectiveRule(member, saved[member.name] || saved[member.identifier], draft[member.name] || draft[member.identifier]); });
        // A mirroring display shows another's picture and takes no place.
        if (rules.every(function (rule) { return rule.mirror !== undefined; })) return;
        var left = Math.min.apply(null, rules.map(function (rule) { return rule.position.x; }));
        var top = Math.min.apply(null, rules.map(function (rule) { return rule.position.y; }));
        var right = Math.max.apply(null, rules.map(function (rule) { var rect = logicalRect(rule); return rect.x + rect.width; }));
        var bottom = Math.max.apply(null, rules.map(function (rule) { var rect = logicalRect(rule); return rect.y + rect.height; }));
        groups.push({ identifier: output.identifier, label: members.map(function (m) { return m.name; }).join(" + "), product: productOf(output),
            x: left, y: top, width: right - left, height: bottom - top,
            members: members.map(function (member) { return member.name; }), off: rules.every(function (rule) { return rule.disabled === true; }) });
    });
    return groups;
}

// The rectangle around ITEMS in layout pixels: { x, y, width, height }
// from the leftmost and topmost edge, negative positions included, to the
// rightmost and bottommost. No item gives a 1 by 1 rectangle, so a fit never
// divides by zero.
function arrangementBounds(items) {
    if (items.length === 0) return { x: 0, y: 0, width: 1, height: 1 };
    var left = Math.min.apply(null, items.map(function (item) { return item.x; }));
    var top = Math.min.apply(null, items.map(function (item) { return item.y; }));
    var right = Math.max.apply(null, items.map(function (item) { return item.x + item.width; }));
    var bottom = Math.max.apply(null, items.map(function (item) { return item.y + item.height; }));
    return { x: left, y: top, width: right - left, height: bottom - top };
}

// BOUNDS fitted into a box WIDTH wide and at most MAX_HEIGHT tall with
// MARGIN on every side: { scale, x, y, height }, where an item draws at
// x + item.x * scale, y + item.y * scale and the box is HEIGHT tall. The
// drawing is centred across the box; the box takes the drawing's height
// plus both margins, so it is centred down the box too.
function arrangementFit(bounds, width, maxHeight, margin) {
    var scale = Math.max(0, Math.min((width - 2 * margin) / bounds.width, (maxHeight - 2 * margin) / bounds.height));
    return {
        scale: scale,
        x: (width - bounds.width * scale) / 2 - bounds.x * scale,
        y: margin - bounds.y * scale,
        height: bounds.height * scale + 2 * margin
    };
}

function snappedPosition(item, items, x, y) {
    var candidatesX = [0], candidatesY = [0];
    items.forEach(function (other) {
        if (other.identifier === item.identifier) return;
        candidatesX.push(other.x, other.x + other.width, other.x - item.width, other.x + other.width - item.width / 2 - other.width / 2);
        candidatesY.push(other.y, other.y + other.height, other.y - item.height, other.y + other.height - item.height / 2 - other.height / 2);
    });
    candidatesX.forEach(function (candidate) { if (Math.abs(x - candidate) <= SNAP) x = candidate; });
    candidatesY.forEach(function (candidate) { if (Math.abs(y - candidate) <= SNAP) y = candidate; });
    return { x: Math.round(x), y: Math.round(y) };
}

function moveGroup(outputs, saved, draft, identifier, x, y) {
    var items = arrangementItems(outputs, saved, draft);
    var item = items.filter(function (row) { return row.identifier === identifier; })[0];
    if (item === undefined) return draft;
    var snapped = snappedPosition(item, items, x, y);
    var next = clone(draft || {});
    outputGroup(outputs, identifier).forEach(function (output) {
        var rule = effectiveRule(output, saved[output.name] || saved[output.identifier], next[output.name] || next[output.identifier]);
        var dx = rule.position.x - item.x;
        var dy = rule.position.y - item.y;
        rule.position = { x: snapped.x + dx, y: snapped.y + dy };
        next[output.name] = rule;
    });
    return next;
}

function nudgeGroup(outputs, saved, draft, identifier, dx, dy) {
    var item = arrangementItems(outputs, saved, draft).filter(function (row) { return row.identifier === identifier; })[0];
    return item === undefined ? draft : moveGroup(outputs, saved, draft, identifier, item.x + dx, item.y + dy);
}

// RULE with PATCH's `disabled` and `mirror`: `disabled: false` and
// `mirror: ""` clear them, so a rule holds each only while it applies.
function withState(rule, patch) {
    var out = Object.assign({}, rule);
    if (patch.disabled !== undefined) out.disabled = patch.disabled;
    if (patch.mirror !== undefined) out.mirror = patch.mirror;
    if (out.disabled !== true) delete out.disabled;
    if (out.mirror === "" || out.mirror === undefined) delete out.mirror;
    return out;
}

// DRAFT with PATCH applied to the display IDENTIFIER names: its mode,
// scale and orientation on its first connector, turning it off, its mirror
// and its colour on every connector of a tiled group. A size change moves the
// displays past its right or bottom edge that stay on by the difference.
function withOutputDraft(outputs, saved, draft, identifier, patch) {
    var output = outputByIdentifier(outputs, identifier);
    if (output === null) return draft;
    var next = clone(draft || {});
    var current = effectiveRule(output, saved[output.name] || saved[identifier], next[output.name] || next[identifier]);
    var before = logicalSize(current);
    var merged = withState(Object.assign({}, current, patch), patch);
    merged.position = { x: current.position.x, y: current.position.y };
    // An HDR level holds only beside an HDR colour mode; a level drafted
    // alone keeps the mode Hyprland shows.
    if ((patch.sdrbrightness !== undefined || patch.sdrsaturation !== undefined) && merged.cm === undefined) merged.cm = output.colorManagementPreset;
    if (HDR_MODES.indexOf(merged.cm) === -1) SDR_LEVELS.forEach(function (level) { delete merged[level.key]; });
    if (patch.mode !== undefined && patch.scale === undefined && !scaleFits(patch.mode, merged.scale)) merged.scale = scaleChoices(patch.mode, output.scale)[0].value;
    var after = logicalSize(merged);
    next[output.name] = merged;
    var colourPatch = COLOUR_KEYS.some(function (key) { return patch[key] !== undefined; });
    outputGroup(outputs, identifier).forEach(function (member) {
        if (member.name === output.name || (patch.disabled === undefined && patch.mirror === undefined && !colourPatch)) return;
        var rule = withState(ruleOf(saved, next, member), patch);
        if (colourPatch) COLOUR_KEYS.forEach(function (key) {
            if (merged[key] === undefined) delete rule[key];
            else rule[key] = merged[key];
        });
        next[member.name] = rule;
    });
    outputs.forEach(function (other) {
        var key = other.name;
        if (key === output.name) return;
        var otherRule = effectiveRule(other, saved[key] || saved[other.identifier], next[key] || next[other.identifier]);
        if (!staysOn(otherRule)) return;
        var moved = false;
        if (otherRule.position.x >= current.position.x + before.width) {
            otherRule.position.x += after.width - before.width;
            moved = true;
        }
        if (otherRule.position.y >= current.position.y + before.height) {
            otherRule.position.y += after.height - before.height;
            moved = true;
        }
        if (moved) next[key] = otherRule;
    });
    return next;
}

// The colour RULE sets on OUTPUT, each field Hyprland's reading where the
// rule names none, and an HDR level 1 beside a colour mode the rule names
// without it, as the trial writes it.
function colourOf(output, rule) {
    var named = rule.cm !== undefined;
    var live = { sdrbrightness: output.sdrBrightness, sdrsaturation: output.sdrSaturation };
    var out = {
        cm: named ? rule.cm : output.colorManagementPreset,
        bitdepth: rule.bitdepth !== undefined ? rule.bitdepth : output.bitdepth
    };
    SDR_LEVELS.forEach(function (level) { out[level.key] = rule[level.key] !== undefined ? rule[level.key] : named ? 1 : live[level.key]; });
    return out;
}

// The global VRR choice applies when any panel reports the capability.
// SUPPORT comes from the pane-held systeminfo read, not the active VRR state.
function hasVrrPanel(support) {
    return support !== null && Object.keys(support).some(function (name) { return support[name].vrr === true; });
}

// The `support` entry of OUTPUT's panel, which Hyprland keys by connector,
// or null while SUPPORT, null until read, lists none.
function panelOf(support, output) {
    return support !== null && hasOwn(support, output.name) ? support[output.name] : null;
}

// The Colour mode choices: those PANEL, panelOf's entry, offers, sRGB
// alone while none is read, and the mode CURRENT names.
function colourModeChoices(panel, current) {
    var modes = panel === null ? ["srgb"] : panel.colourModes.slice();
    if (modes.indexOf(current) === -1) modes.push(current);
    return modes.map(function (mode) { return { label: COLOUR_MODE_LABELS[mode], value: mode }; });
}

// Which colour rows the page shows for a display RULE leaves on and not
// mirroring, COLOUR as colourOf reads it and PANEL panelOf's entry: the
// colour mode while it offers a second choice, the depth, and the HDR
// levels in an HDR mode.
function colourRows(rule, panel, colour) {
    if (rule.disabled === true || rule.mirror !== undefined) return { mode: false, depth: false, hdr: false };
    return {
        mode: colourModeChoices(panel, colour.cm).length > 1,
        depth: true,
        hdr: HDR_MODES.indexOf(colour.cm) !== -1
    };
}

function levelText(value) {
    return Math.round(value * 100) + "%";
}

function dirtyRules(draft, saved) {
    var out = {};
    Object.keys(draft || {}).forEach(function (id) {
        if (JSON.stringify(draft[id]) !== JSON.stringify((saved || {})[id] || {})) out[id] = clone(draft[id]);
    });
    return out;
}

function countdownText(seconds) {
    return "Keep these display settings? " + countdownDetail(seconds);
}

function countdownDetail(seconds) {
    return "Without an answer, the earlier settings come back in " + Math.max(0, Math.ceil(seconds)) + " s";
}

// VALUE as a refusal shows it: JSON, cut to 60 characters.
function shown(value) {
    var text = JSON.stringify(value);
    if (text === undefined) text = String(value);
    return text.length > 60 ? text.slice(0, 57) + "..." : text;
}

function parseJson(text, what) {
    try {
        return { ok: true, value: JSON.parse(text) };
    } catch (e) {
        return { ok: false, error: "refused: " + what + "=unparsed" };
    }
}

// VALUE as a whole percent from MIN_PERCENT to MAX_PERCENT, or null for a
// value that is not a finite number.
function clampPercent(value) {
    if (typeof value !== "number" || !isFinite(value)) return null;
    return Math.max(MIN_PERCENT, Math.min(MAX_PERCENT, Math.round(value)));
}

// --- The helper's answers ---------------------------------------------------

// The helper's `list` answer, judged: { ok: true, backends, displays } with
// each display { id, backend, label, state, percent, outputs, product,
// identity }, `product` and `identity` null for a display that has none,
// or { ok: false, error }. The shape is the helper header's.
function parseList(text) {
    var parsed = parseJson(text, "list");
    if (!parsed.ok) return parsed;
    var answer = parsed.value;
    if (!isPlainObject(answer)) return { ok: false, error: "refused: list=shape want=object" };
    if (hasOwn(answer, "error")) return { ok: false, error: "refused: list=helper error=" + shown(answer.error) };
    if (!isPlainObject(answer.backends)) return { ok: false, error: "refused: list=shape field=backends" };
    var backends = {};
    var names = ["ddc", "backlight"];
    for (var b = 0; b < names.length; b++) {
        var backend = answer.backends[names[b]];
        if (!isPlainObject(backend) || BACKEND_STATES.indexOf(backend.state) === -1)
            return { ok: false, error: "refused: list=shape backend=" + names[b] };
        backends[names[b]] = { state: backend.state };
    }
    if (!Array.isArray(answer.displays)) return { ok: false, error: "refused: list=shape field=displays" };
    var displays = [];
    var seen = {};
    for (var i = 0; i < answer.displays.length; i++) {
        var d = answer.displays[i];
        var bad = function (field) { return { ok: false, error: "refused: list=shape display=" + i + " field=" + field }; };
        if (!isPlainObject(d)) return bad("object");
        if (typeof d.id !== "string" || d.id === "" || hasOwn(seen, d.id)) return bad("id");
        if (BACKENDS.indexOf(d.backend) === -1) return bad("backend");
        if (typeof d.label !== "string" || d.label === "") return bad("label");
        if (DISPLAY_STATES.indexOf(d.state) === -1) return bad("state");
        if (d.state === "ready" ? !(Number.isInteger(d.percent) && d.percent >= 0 && d.percent <= 100) : d.percent !== null) return bad("percent");
        if (!Array.isArray(d.outputs) || d.outputs.some(function (o) { return typeof o !== "string" || o === ""; })) return bad("outputs");
        var identity = null;
        if (hasOwn(d, "identity")) {
            if (!isPlainObject(d.identity) || typeof d.identity.parent !== "string" || d.identity.parent === "" || typeof d.identity.serial !== "string")
                return bad("identity");
            identity = { parent: d.identity.parent, serial: d.identity.serial };
        }
        seen[d.id] = true;
        displays.push({
            id: d.id, backend: d.backend, label: d.label, state: d.state, percent: d.percent,
            outputs: d.outputs.slice(), product: typeof d.product === "string" ? d.product : null, identity: identity
        });
    }
    return { ok: true, backends: backends, displays: displays };
}

// The helper's `set` answer for ID, judged: { ok: true, percent } or
// { ok: false, error }, the helper's own failure named by its key and, for
// a display that is not ready, its state.
function parseSet(text, id) {
    var parsed = parseJson(text, "set");
    if (!parsed.ok) return parsed;
    var answer = parsed.value;
    if (!isPlainObject(answer)) return { ok: false, error: "refused: set=shape want=object" };
    if (hasOwn(answer, "error"))
        return { ok: false, error: "refused: set=helper error=" + shown(answer.error) + (hasOwn(answer, "state") ? " state=" + shown(answer.state) : "") };
    if (answer.id !== id || !Number.isInteger(answer.percent) || answer.percent < 0 || answer.percent > 100)
        return { ok: false, error: "refused: set=shape id=" + shown(answer.id) + " percent=" + shown(answer.percent) };
    return { ok: true, percent: answer.percent };
}

function restoreEntry(value, at, what) {
    if (!isPlainObject(value)) return { ok: false, error: "refused: " + what + "=" + at + " want=object" };
    var keys = Object.keys(value).sort();
    if (keys.join(",") !== RESTORE_KEYS.join(",")) return { ok: false, error: "refused: " + what + "=" + at + " keys=" + shown(keys) + " want=id,percent" };
    if (typeof value.id !== "string" || value.id === "") return { ok: false, error: "refused: " + what + "=" + at + " id=" + shown(value.id) };
    if (!Number.isInteger(value.percent) || value.percent < 0 || value.percent > 100)
        return { ok: false, error: "refused: " + what + "=" + at + " percent=" + shown(value.percent) };
    return { ok: true, entry: { id: value.id, percent: value.percent } };
}

// The levels the service still owes displays after it has dimmed or
// flashed them. A kept idle-dim level wins over Identify because it is the
// final target when a flash runs during a dim.
function owedLevels(dim, flashed) {
    var owed = [];
    var kept = {};
    if (dim.state === "dimmed") {
        dim.kept.forEach(function (entry) {
            kept[entry.id] = true;
            owed.push({ id: entry.id, percent: entry.percent });
        });
    }
    if (flashed !== null && kept[flashed.id] !== true)
        owed.push({ id: flashed.id, percent: flashed.percent });
    return owed;
}

function restoreText(entries) {
    return JSON.stringify({ restore: entries }, null, 2) + "\n";
}

function sameLevels(a, b) {
    if (a.length !== b.length) return false;
    for (var i = 0; i < a.length; i++) if (a[i].id !== b[i].id || a[i].percent !== b[i].percent) return false;
    return true;
}

// Whether the helper has no restore or set that can still write brightness.
function runsIdle(runs) {
    return runs.busy === null && runs.restore !== true && runs.sets.length === 0;
}

// Whether a dying service owes a restore that must outlive the instance.
function restoreOwedAtEnd(recorded, runs) {
    return recorded.length > 0 || runs.restore === true || (runs.busy !== null && runs.busy.verb === "restore");
}

// Whether the restore record should be replaced now. Owed levels win over
// recorded levels with the same id. While the helper is not idle, levels
// recorded only because their restoring sets have not ended stay owed.
function restoreRecordDecision(recorded, owed, helperIdle) {
    var wanted = {};
    var entries = owed.map(function (entry) {
        wanted[entry.id] = true;
        return { id: entry.id, percent: entry.percent };
    });
    if (!helperIdle) {
        recorded.forEach(function (entry) {
            if (wanted[entry.id] !== true) entries.push({ id: entry.id, percent: entry.percent });
        });
    }
    var current = {};
    recorded.forEach(function (entry) { current[entry.id] = entry.percent; });
    for (var i = 0; i < owed.length; i++)
        if (!hasOwn(current, owed[i].id) || current[owed[i].id] !== owed[i].percent)
            return { write: true, entries: entries };
    return { write: !sameLevels(recorded, entries) && helperIdle, entries: entries };
}

function restoreKept(value) {
    if (!isPlainObject(value)) return { ok: false, error: "refused: restore=kept want={path,detail}" };
    var keys = Object.keys(value).sort();
    if (keys.join(",") !== RESTORE_KEPT_KEYS.join(",")) return { ok: false, error: "refused: restore=kept keys=" + shown(keys) + " want=path,detail" };
    if (typeof value.path !== "string" || value.path === "") return { ok: false, error: "refused: restore=kept path=" + shown(value.path) };
    if (typeof value.detail !== "string" || value.detail === "") return { ok: false, error: "refused: restore=kept detail=" + shown(value.detail) };
    return { ok: true, kept: { path: value.path, detail: value.detail } };
}

function parseRestoreKept(answer) {
    if (!hasOwn(answer, "kept")) return { ok: true };
    return restoreKept(answer.kept);
}

// The helper's `restore` answer, judged: { ok: true, restored, failed } or
// { ok: false, error }. Each failed item carries a `details` suffix for
// the service's keyed warning.
function parseRestoreAnswer(text) {
    var parsed = parseJson(text, "restore");
    if (!parsed.ok) return parsed;
    var answer = parsed.value;
    if (!isPlainObject(answer)) return { ok: false, error: "refused: restore=shape want=object" };
    var kept = parseRestoreKept(answer);
    if (!kept.ok) return kept;
    if (hasOwn(answer, "error")) {
        var failure = { ok: false, error: "refused: restore=helper error=" + shown(answer.error) + (hasOwn(answer, "detail") ? " detail=" + shown(answer.detail) : "") };
        if (kept.kept !== undefined) failure.kept = kept.kept;
        return failure;
    }
    if (!Array.isArray(answer.restored) || !Array.isArray(answer.failed)) return { ok: false, error: "refused: restore=shape want={restored,failed}" };
    var restored = [];
    for (var i = 0; i < answer.restored.length; i++) {
        var judged = restoreEntry(answer.restored[i], i, "restored");
        if (!judged.ok) return judged;
        restored.push(judged.entry);
    }
    var failed = [];
    for (var f = 0; f < answer.failed.length; f++) {
        var item = answer.failed[f];
        if (!isPlainObject(item) || typeof item.id !== "string" || item.id === "" || typeof item.error !== "string" || item.error === "")
            return { ok: false, error: "refused: failed=" + f + " want={id,error,...}" };
        var fields = Object.keys(item).filter(function (key) { return key !== "id"; }).sort().map(function (key) { return key + "=" + shown(item[key]); }).join(" ");
        failed.push({ id: item.id, details: fields });
    }
    var result = { ok: true, restored: restored, failed: failed };
    if (kept.kept !== undefined) result.kept = kept.kept;
    return result;
}

// --- Runs ----------------------------------------------------------------------

// The helper's runs, one at a time: { busy, restore, sets, list }. `busy`
// is the run in flight or null; `restore` is whether the startup restore
// waits; `sets` holds at most one { id, percent } per display, the latest
// asked for, in the order each display was first asked; `list` is whether
// a list waits. Restore runs before sets, and sets go before a waiting list.
function emptyRuns() {
    return { busy: null, restore: false, sets: [], list: false };
}

// RUNS with ID's next value PERCENT: a later value replaces the waiting
// one in its place, so a drag of any length makes at most the run in
// flight and one more per display.
function queueSet(runs, id, percent) {
    var next = clone(runs);
    for (var i = 0; i < next.sets.length; i++) {
        if (next.sets[i].id === id) {
            next.sets[i].percent = percent;
            return next;
        }
    }
    next.sets.push({ id: id, percent: percent });
    return next;
}

function queueRestore(runs) {
    var next = clone(runs);
    next.restore = true;
    return next;
}

function queueList(runs) {
    var next = clone(runs);
    next.list = true;
    return next;
}

// { runs, run }: the run to start now, { verb: "restore" },
// { verb: "set", id, percent } or { verb: "list" }, marked busy in RUNS,
// or null while one is in flight or nothing waits.
function takeRun(runs) {
    if (runs.busy !== null) return { runs: runs, run: null };
    var next = clone(runs);
    var run = null;
    if (next.restore) {
        next.restore = false;
        run = { verb: "restore" };
    } else if (next.sets.length > 0) {
        var set = next.sets.shift();
        run = { verb: "set", id: set.id, percent: set.percent };
    } else if (next.list) {
        next.list = false;
        run = { verb: "list" };
    }
    next.busy = run;
    return { runs: next, run: run };
}

function endRun(runs) {
    if (runs.busy === null) throw new Error("displays: endRun with no run in flight");
    var next = clone(runs);
    next.busy = null;
    return next;
}

// The value ID shows while its runs are not done: the waiting value, else
// the one in flight, else null.
function pendingPercent(runs, id) {
    for (var i = 0; i < runs.sets.length; i++)
        if (runs.sets[i].id === id) return runs.sets[i].percent;
    if (runs.busy !== null && runs.busy.verb === "set" && runs.busy.id === id) return runs.busy.percent;
    return null;
}

// --- Assignments ------------------------------------------------------------

// The key an assignment keeps a display under: its USB parent and serial
// for an Apple display, which tells two units of one product apart, else
// its id. A unit plugged into another port reads as a new device.
function deviceKey(display) {
    if (display.identity !== null) return "usb:" + display.identity.parent + "#" + display.identity.serial;
    return display.id;
}

function isText(value) {
    return typeof value === "string" && value !== "" && value.length <= ASSIGNMENT_TEXT_MAX && !/[\u0000-\u001f\u007f]/.test(value);
}

// The assignments file, judged: { ok: true, entries } with each entry
// { device, label, output }, `device` a deviceKey and `output` an output
// identifier as the monitors capability names it, or { ok: false, error }.
// At most one entry names a device.
function parseAssignments(text) {
    var parsed = parseJson(text, "assignments");
    if (!parsed.ok) return parsed;
    var doc = parsed.value;
    if (!isPlainObject(doc) || Object.keys(doc).length !== 1 || !Array.isArray(doc.assignments))
        return { ok: false, error: "refused: assignments=shape want={\"assignments\":[...]}" };
    if (doc.assignments.length > ASSIGNMENTS_MAX)
        return { ok: false, error: "refused: assignments=too-many count=" + doc.assignments.length + " max=" + ASSIGNMENTS_MAX };
    var entries = [];
    var devices = {};
    for (var i = 0; i < doc.assignments.length; i++) {
        var e = doc.assignments[i];
        var at = "refused: assignment=" + i + " ";
        if (!isPlainObject(e)) return { ok: false, error: at + "want=object" };
        var keys = Object.keys(e).sort();
        if (keys.join(",") !== ASSIGNMENT_KEYS.join(",")) return { ok: false, error: at + "keys=" + shown(keys) + " want=" + ASSIGNMENT_KEYS.join(",") };
        for (var k = 0; k < ASSIGNMENT_KEYS.length; k++)
            if (!isText(e[ASSIGNMENT_KEYS[k]])) return { ok: false, error: at + ASSIGNMENT_KEYS[k] + "=" + shown(e[ASSIGNMENT_KEYS[k]]) };
        if (hasOwn(devices, e.device)) return { ok: false, error: at + "device=" + shown(e.device) + " reason=repeated" };
        devices[e.device] = true;
        entries.push({ device: e.device, label: e.label, output: e.output });
    }
    return { ok: true, entries: entries };
}

function assignmentsText(entries) {
    return JSON.stringify({ assignments: entries }, null, 2) + "\n";
}

// OUTPUTS, the monitors capability's list, as one group per output
// identifier in the order each was first seen: [{ identifier, names,
// product }], NAMES every output of that identifier (a tiled Pro Display
// XDR has two) and PRODUCT the first one's make and model.
function outputGroups(outputs) {
    var groups = [];
    outputs.forEach(function (o) {
        var group = groupOf(groups, o.identifier);
        if (group === null) groups.push({ identifier: o.identifier, names: [o.name], product: productOf(o) });
        else group.names.push(o.name);
    });
    return groups;
}

function productOf(output) {
    return (output.make + " " + output.model).trim();
}

function groupLabel(g) {
    return g.names.join(" + ") + (g.product === "" ? "" : ": " + g.product);
}

function groupOf(groups, identifier) {
    for (var g = 0; g < groups.length; g++) if (groups[g].identifier === identifier) return groups[g];
    return null;
}

// LISTED, the helper's displays, with the assignments ENTRIES applied over
// OUTPUTS, the monitors capability's list: { displays, assignments }.
// Each display gains `device`, its deviceKey, and `assigned`, whether an
// entry gave it its outputs. An entry applies only to a display the helper
// left unassigned, and only while its device and its output are both
// present and no other display lights that output; each entry is
// reported { device, label, output, state }, `state` `applied`, `stale`
// (its device or its output is gone; kept, never applied) or `unused`.
function resolve(listed, outputs, entries) {
    var groups = outputGroups(outputs);
    var displays = listed.map(function (d) {
        var out = clone(d);
        out.device = deviceKey(d);
        out.assigned = false;
        return out;
    });
    var lit = {};
    displays.forEach(function (d) { d.outputs.forEach(function (name) { lit[name] = true; }); });
    var reported = entries.map(function (e) {
        var display = null;
        for (var i = 0; i < displays.length; i++) if (displays[i].device === e.device) display = displays[i];
        var group = groupOf(groups, e.output);
        var state;
        if (display === null || group === null) {
            state = "stale";
        } else if (display.outputs.length > 0 || group.names.some(function (name) { return lit[name] === true; })) {
            state = "unused";
        } else {
            display.outputs = group.names.slice();
            display.assigned = true;
            display.outputs.forEach(function (name) { lit[name] = true; });
            state = "applied";
        }
        return { device: e.device, label: e.label, output: e.output, state: state };
    });
    return { displays: displays, assignments: reported };
}

// Whether a display can take a screen choice: the helper left it unplaced,
// or a user's choice placed it.
function placeable(display) {
    return display.outputs.length === 0 || display.assigned;
}

// The Screen choices for DISPLAYS, as resolve or the `displays` status
// lists them, over OUTPUTS: no choice first, then one { label, value } per
// output identifier that no display the helper placed lights, VALUE the
// identifier an assignment names and LABEL its outputs' names and product.
// An output a user's choice lit stays, since a new choice there moves it
// (setAssignment); the service's `assign` refuses any other identifier.
function screenChoices(displays, outputs) {
    var helperLit = {};
    displays.forEach(function (d) {
        if (!d.assigned) d.outputs.forEach(function (name) { helperLit[name] = true; });
    });
    var choices = [{ label: "None", value: "" }];
    outputGroups(outputs).forEach(function (g) {
        if (g.names.some(function (name) { return helperLit[name] === true; })) return;
        choices.push({ label: groupLabel(g), value: g.identifier });
    });
    return choices;
}

// ENTRIES with DEVICE, labelled LABEL, put on output identifier OUTPUT: the
// device's own entry replaced, and the entry of any other device in
// PRESENT, the device keys the helper lists now, that names the same output
// dropped, since one output shows one display. Stale entries stay; past
// ASSIGNMENTS_MAX the oldest entry whose device is not present goes.
function setAssignment(entries, device, label, output, present) {
    var next = entries.filter(function (e) {
        return e.device !== device && !(e.output === output && present.indexOf(e.device) !== -1);
    });
    next.push({ device: device, label: label, output: output });
    while (next.length > ASSIGNMENTS_MAX) {
        var gone = -1;
        for (var i = 0; i < next.length && gone === -1; i++) if (present.indexOf(next[i].device) === -1) gone = i;
        if (gone === -1) throw new Error("displays: " + next.length + " assignments name present devices, more than " + ASSIGNMENTS_MAX);
        next.splice(gone, 1);
    }
    return next;
}

function clearAssignment(entries, device) {
    return entries.filter(function (e) { return e.device !== device; });
}

// The request an instance hands the service's `assign` handler, judged:
// { ok: true, device, output } with OUTPUT "" to clear, or { ok: false,
// error }.
function parseAssignRequest(text) {
    var parsed = parseJson(text, "assign");
    if (!parsed.ok) return parsed;
    var r = parsed.value;
    if (!isPlainObject(r) || !isText(r.device) || typeof r.output !== "string" || (r.output !== "" && !isText(r.output)))
        return { ok: false, error: "refused: assign=shape want={device,output}" };
    return { ok: true, device: r.device, output: r.output };
}

// --- Changes ------------------------------------------------------------------

// The ready display of DISPLAYS whose outputs include NAME, or null.
function displayOn(displays, name) {
    for (var i = 0; i < displays.length; i++)
        if (displays[i].state === "ready" && displays[i].outputs.indexOf(name) !== -1) return displays[i];
    return null;
}

function displayById(displays, id) {
    for (var i = 0; i < displays.length; i++) if (displays[i].id === id) return displays[i];
    return null;
}

// What setting display ID to PERCENT changes: [{ id, percent }], ID first.
// While LINKED, every other ready display moves by the same amount, each
// held to MIN_PERCENT..MAX_PERCENT. A display that is not ready changes
// nothing.
function linkedChanges(displays, id, percent, linked) {
    var target = displayById(displays, id);
    var wanted = clampPercent(percent);
    if (target === null || target.state !== "ready" || wanted === null) return [];
    var changes = [{ id: id, percent: wanted }];
    if (!linked) return changes;
    var delta = wanted - target.percent;
    displays.forEach(function (d) {
        if (d.id !== id && d.state === "ready") changes.push({ id: d.id, percent: clampPercent(d.percent + delta) });
    });
    return changes;
}

// The level a brightness key moves CURRENT to: STEP up or down, but 1 at a
// time at the dark end (FINE_STEP_AT), held to MIN_PERCENT..MAX_PERCENT.
function keyStep(current, direction, step) {
    if (direction !== "up" && direction !== "down") throw new Error("displays: key direction " + JSON.stringify(direction) + " is not up or down");
    var fine = direction === "up" ? current < FINE_STEP_AT : current <= FINE_STEP_AT;
    var size = fine ? 1 : step;
    return clampPercent(current + (direction === "up" ? size : -size));
}

// CURRENT after one keyStep per entry of DIRECTIONS, in order.
function keySteps(current, directions, step) {
    return directions.reduce(function (level, direction) { return keyStep(level, direction, step); }, current);
}

// What the brightness key presses DIRECTIONS change, in order:
// [{ id, percent }]. TARGET `focused` moves the ready display on FOCUSED,
// the output Hyprland focuses, and, while LINKED, every other ready display
// by as much; `all` moves every ready display by its own steps, the one on
// FOCUSED first, so the on-screen display shows on the focused screen. No
// ready display there changes nothing.
function keyChanges(displays, focused, target, directions, step, linked) {
    if (KEY_TARGETS.indexOf(target) === -1) throw new Error("displays: keysTarget " + JSON.stringify(target) + " is not one of " + KEY_TARGETS.join(", "));
    if (target === "all") {
        return panelOrder(displays, focused).filter(function (d) { return d.state === "ready"; })
            .map(function (d) { return { id: d.id, percent: keySteps(d.percent, directions, step) }; });
    }
    var display = displayOn(displays, focused);
    if (display === null) return [];
    return linkedChanges(displays, display.id, keySteps(display.percent, directions, step), linked);
}

// The level NOTCHES of a scroll move CURRENT to, STEP a notch, up for a
// positive count.
function scrollTarget(current, notches, step) {
    return clampPercent(current + notches * step);
}

// DISPLAYS for a flyout on screen NAME: the display on that screen first,
// then the rest in the helper's order.
function panelOrder(displays, name) {
    var own = displays.filter(function (d) { return d.outputs.indexOf(name) !== -1; });
    return own.concat(displays.filter(function (d) { return d.outputs.indexOf(name) === -1; }));
}

// The request an instance hands the service's `set` handler, judged:
// { ok: true, id, percent, osd } or { ok: false, error }.
function parseSetRequest(text) {
    var parsed = parseJson(text, "set");
    if (!parsed.ok) return parsed;
    var r = parsed.value;
    if (!isPlainObject(r) || typeof r.id !== "string" || r.id === "" || clampPercent(r.percent) === null || (hasOwn(r, "osd") && typeof r.osd !== "boolean"))
        return { ok: false, error: "refused: set=shape want={id,percent,osd?}" };
    return { ok: true, id: r.id, percent: clampPercent(r.percent), osd: r.osd === true };
}

// --- Idle dim -------------------------------------------------------------------

// What dimming DISPLAYS to PERCENT does: `sets`, [{ id, percent }], puts
// every ready display brighter than PERCENT at it, and `kept`, [{ id,
// percent }], holds each of those displays' level before, which input
// brings back. A display at PERCENT or darker keeps its level and is not
// kept.
function dimPlan(displays, percent) {
    var level = clampPercent(percent);
    if (level === null) throw new Error("displays: dimPercent " + JSON.stringify(percent) + " is not a number");
    var brighter = displays.filter(function (d) { return d.state === "ready" && d.percent > level; });
    return {
        sets: brighter.map(function (d) { return { id: d.id, percent: level }; }),
        kept: brighter.map(function (d) { return { id: d.id, percent: d.percent }; })
    };
}

// KEPT without the displays IDS name: a level set while the displays are
// dimmed is the one that stays.
function releaseKept(kept, ids) {
    return kept.filter(function (k) { return ids.indexOf(k.id) === -1; });
}

// What input brings back: [{ id, percent }], each kept display DISPLAYS
// still lists ready, at its kept level. A display gone or no longer ready
// is skipped.
function restoreChanges(displays, kept) {
    return kept.filter(function (k) {
        var display = displayById(displays, k.id);
        return display !== null && display.state === "ready";
    }).map(function (k) { return { id: k.id, percent: k.percent }; });
}

// --- Status ---------------------------------------------------------------------

// The `displays` value: every display as the surfaces draw it, its percent
// the one waiting in RUNS while a change is in flight.
function displaysValue(resolved, runs) {
    return resolved.displays.map(function (d) {
        var pending = pendingPercent(runs, d.id);
        return {
            id: d.id, device: d.device, label: d.label, backend: d.backend, state: d.state,
            percent: d.state === "ready" ? (pending !== null ? pending : d.percent) : null,
            outputs: d.outputs.slice(), assigned: d.assigned
        };
    });
}

// A system step's reading as the `state` value of its access entry, an
// optional step: TEXTS names the sentence for `denied`, which differs
// per step. With no such display connected (`absent`) the step does not
// apply, so it is hidden. A state the user cannot act on here offers
// nothing, its hint saying why and what changes that (PluginLogic.statusDeclarationFits); the core probes the steps
// again after each plugin scan, which each Settings open asks for.
// null, which clears the entry, while the step has no reading: Settings
// reads an entry with no value as not checked yet.
function stepState(step, texts) {
    if (step === null || step === undefined) return null;
    var state = step.state;
    switch (state) {
    case "ready": return { tone: "ok", text: "Allowed", action: false };
    case "needed": return { tone: "warning", text: "Needs your permission", action: true };
    case "nixos": return { tone: "warning", text: "Needs a change in your NixOS configuration", action: true };
    case "absent": return { hidden: true };
    case "denied": return { tone: "warning", text: texts.denied, action: false, available: false, hint: "An administrator of this computer can allow it" };
    case "unknown": return { tone: "warning", text: "Access could not be checked", action: false, available: false, hint: "VGS checks again each time you open Settings" };
    }
    throw new Error("displays: step state " + JSON.stringify(state) + " is not one of " + STEP_STATES.join(", "));
}

// The optional command each tool entry stands for, by status key.
var TOOL_COMMANDS = { ddcTool: "ddcutil", backlightTool: "brightnessctl" };

// The command tool entry KEY stands for, "" for another entry. The pane
// offers its install while the entry reads it missing.
function toolCommand(key) {
    return hasOwn(TOOL_COMMANDS, key) ? TOOL_COMMANDS[key] : "";
}

// An optional command's entry: a step to take while MISSING, the
// requirement capability's list, names COMMAND and NEEDED holds, that is
// while a display could use it. The entry declares no action: the
// tool's own row on Settings installs it.
function toolState(missing, command, needed) {
    if (missing.indexOf(command) === -1) return { tone: "ok", text: "Installed" };
    if (!needed) return { tone: "info", text: "Not needed" };
    return { tone: "warning", text: "Not installed" };
}

// The status keys of the pane's Access rows: its two access steps and its
// two optional tools.
var ACCESS_KEYS = ["appleAccess", "ddcAccess", "ddcTool", "backlightTool"];

// Whether an access entry's published VALUE is a step the pane shows: one
// the user has yet to take or cannot take, `warning` or `danger`. A step
// that is ready, `ok`, and one nothing connected uses, `info`, show
// nothing.
function accessNeeded(value) {
    return value.tone === "warning" || value.tone === "danger";
}

function formWarningTone(tone) {
    return tone === "danger" ? "danger" : tone === "warning" ? "warning" : "muted";
}

// Every status value the service publishes. RESOLVED is the helper's last
// list with the assignments applied, null before the first list or while
// the outputs are unread; BACKENDS its backend states; RUNS the helper's
// runs; STEPS the system steps' states, null before the service has its
// shell and without a step before that step's first probe;
// MISSING the plugin's commands the last scan did not find;
// ASSIGNMENTSERROR the assignments file's keyed refusal or null; and
// LISTSTATE `pending`, `ready` or `failed`, the last list's outcome.
// `displays` is { state, items }; `assignments` is { entries, error }.
function statusValues(resolved, backends, runs, steps, missing, assignmentsError, listState) {
    return {
        displays: { state: listState, items: resolved === null ? [] : displaysValue(resolved, runs) },
        assignments: { entries: resolved === null ? [] : resolved.assignments, error: assignmentsError },
        appleAccess: stepState(steps === null ? null : steps["apple-displays"], {
            denied: "VGS is not allowed to change the brightness of Apple displays on this computer"
        }),
        ddcAccess: stepState(steps === null ? null : steps["i2c-dev"], {
            denied: "VGS is not allowed to change the brightness of external displays on this computer"
        }),
        ddcTool: toolState(missing, TOOL_COMMANDS.ddcTool, true),
        backlightTool: toolState(missing, TOOL_COMMANDS.backlightTool, backends !== null && backends.backlight.state === "missing")
    };
}

// The status writes that bring REPORTED, the values last written, to
// VALUES: [{ key, value }] for each key whose value changed.
function statusWrites(reported, values) {
    var out = [];
    Object.keys(values).forEach(function (key) {
        if (!hasOwn(reported, key) || JSON.stringify(reported[key]) !== JSON.stringify(values[key])) out.push({ key: key, value: values[key] });
    });
    return out;
}

// The sentence a surface shows for a display that is not ready.
function stateText(state) {
    switch (state) {
    case "ready": return "";
    case "no-access": return "Needs your permission";
    case "no-answer": return "The display did not respond. Check its connection, then open Plugins to check again.";
    case "error": return "VGS could not read the brightness. Open Plugins to check again.";
    case "unsupported": return "Brightness control isn't supported";
    }
    throw new Error("displays: display state " + JSON.stringify(state) + " is not one of " + DISPLAY_STATES.join(", "));
}

// The status entry whose action makes DISPLAY ready: the access entry of
// its backend for a display the user may not open, else null. The manifest
// declares no access entry for a backlight. Whether the entry offers its
// action, and its label, are the core's status rows' (`status.rows`).
function accessKey(display) {
    if (display.state !== "no-access") return null;
    switch (display.backend) {
    case "hidraw": return "appleAccess";
    case "ddc": return "ddcAccess";
    case "backlight": return null;
    }
    throw new Error("displays: backend " + JSON.stringify(display.backend) + " is not one of " + BACKENDS.join(", "));
}

// The line the flyout and the pane show for the `displays` status: STATE
// its list state and COUNT its items, "" for none. A failed list keeps the
// last good items, so the line says they may be out of date.
function listText(state, count) {
    switch (state) {
    case "pending": return count === 0 ? "Checking your displays…" : "";
    case "ready": return count === 0 ? "No display with brightness control" : "";
    case "failed": return count === 0 ? "VGS could not check display brightness. Open Plugins to check again."
        : "VGS could not check display brightness again. These levels may be out of date. Open Plugins to check again.";
    }
    throw new Error("displays: list state " + JSON.stringify(state) + " is not one of pending, ready, failed");
}

// The Saved choices sentence for ERROR, the `assignments` status's keyed
// refusal or null. A write failure leaves the choice in force until VGS
// restarts; any other refusal is a file the service did not read.
function savedChoicesText(error) {
    if (error === null) return "You matched these displays to their connections yourself. Not all of them have to be connected now.";
    if (error.indexOf("refused: assignments=unwritten ") === 0) return "VGS could not save your choice in assignments.json. It will be lost when VGS restarts. Check that VGS can write to the file, then choose again.";
    return "VGS could not read the saved choices in assignments.json. Check the file before choosing again. Your next choice replaces them.";
}

function outputReadProblem(outputsFailed) {
    return outputsFailed ? "VGS could not check displays. It checks again automatically."
        : "VGS could not check display support. Close System Settings and reopen Displays to check again.";
}

// The line a surface shows for REPLY, an answer from the service or the
// core: "" for `ok`, else a plain sentence; the reply itself goes to the
// log.
function replyText(reply) {
    switch (reply) {
    case "ok": return "";
    case "refused: monitors=unread": return outputReadProblem(true);
    case "refused: monitors-trial=active": return "A display change is in progress. Choose Keep or Revert first.";
    case "refused: monitors-trial=settling": return "The previous display change is still settling. Wait a moment and try again.";
    case "refused: monitors-lease=active": return "Another change to the displays is in progress. Wait for it to finish and try again.";
    case "refused: monitors-lease=recovery-unconfirmed": return "VGS could not confirm that the earlier layout was restored. Check your displays before trying again.";
    case "refused: monitors-token=claimed": return "VGS could not keep the changes. Check the current layout before trying again.";
    case "refused: monitors-token=unknown": return "This display trial has ended. Check the current layout before trying again.";
    case "refused: monitors.layout=all-off": return "At least one display must stay on. Turn one on before saving.";
    case "refused: monitors.layout=gap": return "There is a gap between displays. Move them so their edges touch.";
    case "refused: monitor-eval=session=classic": return "Hyprland needs a Lua configuration to apply these changes. Check your Hyprland configuration.";
    }
    if (/^refused: dispatch-queue=full /.test(reply)) return "Hyprland is busy. Wait a moment and try again.";
    if (reply.indexOf("refused: assign=") === 0) {
        if (/ reason=unlisted$/.test(reply)) return "VGS has no current display list. Open Plugins to check again.";
        if (/ reason=no-choice$/.test(reply)) return "This choice has already been removed.";
        if (/ reason=taken$/.test(reply)) return "VGS already matched this connection to a display. Choose another connection.";
        if (/ output=.+ reason=absent$/.test(reply)) return "This connection is no longer listed. Choose another connection.";
        if (/ reason=absent$/.test(reply)) return "VGS could not find this display. Check its connection and open Plugins to check again.";
    }
    if (/^refused: identify=.* reason=absent$/.test(reply)) return "VGS could not find this display. Check its connection and open Plugins to check again.";
    if (/^refused: set=.* reason=not-ready$/.test(reply)) return "Brightness control is unavailable. Open Plugins to check again.";
    if (/^refused: monitors\.layout=overlap /.test(reply)) return "The displays overlap. Move them so their edges touch without overlapping.";
    if (/^refused: monitors\./.test(reply)) {
        if (/ output=absent$/.test(reply)) return "A display is missing. Check the connection and choose a connected display.";
        if (/ output=tiled$/.test(reply)) return "Several outputs share this display name. Choose a single output.";
        if (/\.mirror=target-absent /.test(reply)) return "The display to mirror is missing. Choose another display.";
        if (/\.mirror=target-off /.test(reply)) return "The display to mirror is off. Turn it on or choose another display.";
        if (/\.mirror=chain /.test(reply)) return "That display already mirrors another one. Choose a display that shows its own picture.";
        if (/\.mirror=(?:target-tiled |self$)/.test(reply)) return "That display cannot be mirrored here. Choose another display.";
        if (/\.mode unavailable$/.test(reply)) return "This mode is unavailable. Choose another resolution or refresh rate.";
        if (/\.scale fractional-logical-pixels$/.test(reply)) return "This scale does not fit the resolution. Choose another scale.";
        if (/ support=unread$/.test(reply)) return "VGS is checking display support. Wait a moment and try again.";
        if (/ support=absent$/.test(reply)) return outputReadProblem(false);
        if (/\.cm=unsupported /.test(reply)) return "This display does not support that colour mode. Choose another mode.";
    }
    if (/^refused: notices=full limit=\d+$/.test(reply)) return "Close an open setup notice and try again.";
    return "VGS could not make this change. It could not tell why. Try again.";
}

// The fixed helper's success protocol, not a transport-success guess.
function layoutCopied(code, text) {
    return code === 0 && (text === "layout=copied\n" || text === "layout=unchanged\n");
}

function greeterLayoutState(ready, copying, copied) {
    if (!ready) return { tone: "info", text: "Login screen is not set up" };
    if (copying) return { tone: "info", text: "Saving" };
    if (copied === null) return { tone: "info", text: "Waiting to save" };
    return copied ? { tone: "ok", text: "Saved" } : { tone: "danger", text: "VGS could not save the login screen layout. Open Plugins. Turn Displays off and back on to try again." };
}
