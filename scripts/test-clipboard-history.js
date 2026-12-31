#!/usr/bin/env node
// Table-driven checks for vgs.clipboard's pure decisions,
// ClipboardHistory.js: what a helper line reports, which copies stay out, how
// a copy joins the history, the limit, what a pin, a removal and a clear leave, the stored
// form, the image files no entry names, the overlay's rows for a filter
// and the chord of each action per target. Expected values are written
// here by hand. The last part reads which copies Service.qml records as the
// clipboard changes hands around a dictation.
// Controls edit one rule at a time in a copy of the logic and require this
// suite to fail on each copy.
// loads: shell/plugins/vgs.clipboard/Service.qml shell/plugins/vgs.clipboard/helper/clipboard.py -- the sequences read the service and run the helper
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const vm = require("node:vm");
const { spawnSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const { load } = require("../bin/lib/qml-library.js");

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.clipboard", "ClipboardHistory.js");
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message);

// An id is 64 hex digits; these repeat four digits so each is distinct.
const id = n => n.toString(16).padStart(4, "0").repeat(16);
const text = (n, value, pinned) => ({ id: id(n), type: "text", pinned: pinned === true, time: 1000 + n, text: value });
const image = (n, mime, pinned) => ({ id: id(n), type: "image", pinned: pinned === true, time: 1000 + n, mime: mime });
const ids = entries => entries.map(entry => entry.id);

function verify(logic) {
    assert.equal(logic.LIMIT, 500, "the history keeps 500 entries");
    assert.equal(logic.ROWS, 50, "the overlay draws 50 rows");
    assert.equal(logic.SHOWN, 8192, "the overlay shows 8192 characters of an entry");

    // ---- a helper line
    const lines = [
        ["text", JSON.stringify({ type: "text", id: id(1), time: 7.9, text: "a\nb" }), { id: id(1), type: "text", pinned: false, time: 7, text: "a\nb" }],
        ["image", JSON.stringify({ type: "image", id: id(2), time: 9, mime: "image/png" }), { id: id(2), type: "image", pinned: false, time: 9, mime: "image/png" }],
        ["not JSON", "{", null],
        ["a list", "[]", null],
        ["white space alone", JSON.stringify({ type: "text", id: id(1), time: 7, text: " \n\t" }), null],
        ["an id that is no digest", JSON.stringify({ type: "text", id: "abc", time: 7, text: "a" }), null],
        ["an upper-case id", JSON.stringify({ type: "text", id: id(171).toUpperCase(), time: 7, text: "a" }), null],
        ["no time", JSON.stringify({ type: "text", id: id(1), text: "a" }), null],
        ["an unknown type", JSON.stringify({ type: "file", id: id(1), time: 7, text: "a" }), null],
        ["an image without its type", JSON.stringify({ type: "image", id: id(2), time: 9 }), null],
        ["a type that is no image", JSON.stringify({ type: "image", id: id(2), time: 9, mime: "text/plain" }), null]
    ];
    for (const [label, line, want] of lines) {
        same(logic.captured(line), want, "captured: " + label);
        same(logic.reported(line), want === null ? null : { kind: "copy", entry: want }, "reported: " + label);
    }
    for (const kind of ["marked", "empty"]) {
        same(logic.reported(JSON.stringify({ type: kind })), { kind: kind, entry: null }, "reported: " + kind);
        assert.equal(logic.captured(JSON.stringify({ type: kind })), null, "captured: " + kind + " is no entry");
    }

    // ---- which copies stay out: [state before, report, known, state after,
    // taken] at the time 5000. A state is `holds`, or `return` with the end
    // of its window.
    const now = 5000, open = now, over = now - 1, anew = now + 10000;
    const state = (holds, until) => ({ holds: holds, until: until || 0 });
    for (const [before, kind, known, after, taken] of [
        [state("unread"), "marked", false, state("return", anew), false],
        [state("unread"), "empty", false, state("open"), false],
        [state("unread"), "copy", false, state("held"), false],
        [state("unread"), "copy", true, state("held"), true],
        [state("open"), "marked", false, state("marked"), false],
        [state("open"), "empty", false, state("open"), false],
        [state("open"), "copy", false, state("open"), true],
        [state("open"), "copy", true, state("open"), true],
        [state("held"), "marked", false, state("return", anew), false],
        [state("held"), "empty", false, state("open"), false],
        [state("held"), "copy", false, state("open"), true],
        [state("held"), "copy", true, state("open"), true],
        [state("marked"), "marked", false, state("return", anew), false],
        [state("marked"), "empty", false, state("open"), false],
        [state("marked"), "copy", false, state("open"), true],
        [state("marked"), "copy", true, state("open"), true],
        [state("return", open), "marked", false, state("return", anew), false],
        [state("return", open), "empty", false, state("return", open), false],
        [state("return", open), "copy", false, state("held"), false],
        [state("return", open), "copy", true, state("held"), true],
        [state("return", over), "marked", false, state("return", anew), false],
        [state("return", over), "empty", false, state("open"), false],
        [state("return", over), "copy", false, state("open"), true],
        [state("return", over), "copy", true, state("open"), true]
    ]) same(logic.followed(before, kind, known, now), { clipboard: after, taken: taken },
        `followed: ${kind}${known ? " known" : ""} after ${before.holds}${before.until === 0 ? "" : before.until < now ? " ended" : " running"}`);
    for (const [before, after] of [
        [state("unread"), state("unread")],
        [state("open"), state("held")],
        [state("held"), state("held")],
        [state("marked"), state("return", anew)],
        [state("return", open), state("return", open)],
        [state("return", over), state("return", over)]
    ]) same(logic.deleted(before, now), after, `deleted: after ${before.holds} ${before.until}`);
    same(logic.clipboard("unread"), state("unread"), "clipboard: nothing is known before the first report");

    // ---- a copy joins the history
    const three = [text(3, "three"), text(2, "two", true), text(1, "one")];
    same(ids(logic.record(three, text(4, "four"))), [id(4), id(3), id(2), id(1)], "record: a new copy is first");
    const again = logic.record(three, Object.assign(text(1, "one"), { time: 5000 }));
    same(ids(again), [id(1), id(3), id(2)], "record: an exact repeat moves to the front and adds no entry");
    assert.equal(again[0].time, 5000, "record: a repeat takes the new copy's time");
    const pinnedAgain = logic.record(three, text(2, "two"));
    same(ids(pinnedAgain), [id(2), id(3), id(1)], "record: a repeat of a pinned entry moves it to the front");
    assert.equal(pinnedAgain[0].pinned, true, "record: a repeat keeps its pin");
    same(ids(three), [id(3), id(2), id(1)], "record: the history handed in is left as it was");

    // ---- the limit
    const many = [];
    for (let n = 0; n < 500; n++) many.push(text(1000 + n, "entry " + n, n === 499));
    const full = logic.record(many, text(1, "new"));
    assert.equal(full.length, 500, "limit: the history holds 500 entries");
    assert.equal(full[0].id, id(1), "limit: the new copy is kept");
    assert.equal(full[499].id, many[499].id, "limit: the oldest entry stays while it is pinned");
    assert.equal(logic.find(full, many[498].id), null, "limit: the oldest entry that is not pinned goes");
    const pins = many.map(entry => Object.assign({}, entry, { pinned: true }));
    same(ids(logic.record(pins, text(1, "new"))), ids(pins), "limit: a history of 500 pins records no new copy");

    // ---- pin, remove, clear
    same(logic.repinned(three, id(3)).map(entry => entry.pinned), [true, true, false], "repinned: pins an entry");
    same(logic.repinned(three, id(2)).map(entry => entry.pinned), [false, false, false], "repinned: lets a pin go");
    same(three.map(entry => entry.pinned), [false, true, false], "repinned: the history handed in is left as it was");
    same(ids(logic.removed(three, id(3))), [id(2), id(1)], "removed: one entry goes");
    same(ids(logic.removed(three, id(9))), [id(3), id(2), id(1)], "removed: an unknown id removes nothing");
    same(ids(logic.cleared(three)), [id(2)], "cleared: the pinned entries stay");
    assert.equal(logic.find(three, id(2)).text, "two", "find: by id");
    assert.equal(logic.find(three, id(9)), null, "find: an unknown id");

    // ---- the stored form
    const mixed = [image(5, "image/png"), text(4, "four", true)];
    same(logic.parse(logic.serialize(mixed)), mixed, "parse: reads what serialize wrote");
    const stored = [
        ["not JSON", "{", []],
        ["empty", "", []],
        ["no entries list", JSON.stringify({ version: 1 }), []],
        ["a list alone", JSON.stringify([text(1, "a")]), []],
        ["a malformed entry is left out", JSON.stringify({ entries: [text(1, "a"), { id: "x" }, null, text(2, "b")] }), [id(1), id(2)]],
        ["the second entry of one id is left out", JSON.stringify({ entries: [text(1, "a"), text(1, "b")] }), [id(1)]]
    ];
    for (const [label, raw, want] of stored) same(ids(logic.parse(raw)), want, "parse: " + label);
    assert.equal(logic.parse(JSON.stringify({ entries: many.concat([text(1, "one more")]) })).length, 500, "parse: a longer stored history is held to the limit");

    // ---- image files
    const pictures = [image(5, "image/png"), text(4, "four"), image(3, "image/jpeg")];
    same(logic.files(pictures), [id(5), id(3)], "files: the image entries' ids");
    same(logic.unused([id(5), id(3), id(3), id(7)], [pictures[0]]), [id(3), id(7)], "unused: the names no entry holds, each once");

    // ---- rows
    const history = [text(6, "Alpha  beta\n\tGAMMA"), image(5, "image/png"), text(4, "delta", true), image(3, "image/svg+xml"), text(2, "beta again")];
    const all = logic.rows(history, "");
    same(ids(all), [id(4), id(6), id(5), id(3), id(2)], "rows: pinned first, then newest first");
    same(all[1], { id: id(6), type: "text", pinned: false, time: 1006, label: "Alpha beta GAMMA", text: "Alpha  beta\n\tGAMMA", mime: "" }, "rows: a text row");
    same(all[2], { id: id(5), type: "image", pinned: false, time: 1005, label: "PNG image", text: "", mime: "image/png" }, "rows: an image row");
    assert.equal(all[3].label, "SVG image", "rows: an image label leaves the type's suffix out");
    const filters = [
        ["a substring", "bet", [id(6), id(2)]],
        ["without case", "GAMMA", [id(6)]],
        ["without case, lower", "alpha", [id(6)]],
        ["white space around the query", "  delta ", [id(4)]],
        ["images by the word", "image", [id(5), id(3)]],
        ["an image by its type", "PNG", [id(5)]],
        ["no match", "omega", []]
    ];
    for (const [label, query, want] of filters) same(ids(logic.rows(history, query)), want, "rows: " + label);
    const crowd = [];
    for (let n = 0; n < 60; n++) crowd.push(text(100 + n, "row " + n));
    assert.equal(logic.rows(crowd, "").length, 50, "rows: at most 50");
    assert.equal(logic.rows(crowd, "row 5").length, 11, "rows: a filter counts its own matches");
    const long = [text(1, "a".repeat(8192) + "TAIL")];
    assert.equal(logic.rows(long, "")[0].text.length, 8192, "rows: 8192 characters of an entry are shown");
    assert.equal(logic.rows(long, "tail").length, 0, "rows: text past the shown characters is not searched");

    // ---- the current clipboard's offered types, independent of history.
    for (const [types, kind] of [
        ["text/plain;charset=utf-8\nUTF8_STRING\n", "text"],
        ["image/png\n", "image"],
        ["text/html\r\nimage/jpeg\r\n", "image"],
        ["text/plain\nimage/png\n", "image"],
        ["application/octet-stream\n", "text"],
        ["", "text"]
    ]) assert.equal(logic.clipboardKind(types), kind, `clipboard kind: ${types}`);

    // ---- the chord of an action: [target, action, chord]. A
    // target is named here by its kind, and `tui` is the core's name for a
    // VGS floating TUI's window.
    const targets = { tui: { kind: "vgs", id: "org.vgs.tui", terminal: true }, vgs: { kind: "vgs", id: "keyboard" }, shellWindow: { kind: "vgs", id: "org.vgs.shell" } };
    const chords = [
        ["tui", "copy", ["CTRL_SHIFT", "c"]],
        ["tui", "paste", ["CTRL_SHIFT", "v"]],
        ["tui", "cut", null],
        ["tui", "pasteEntry", null],
        ["shellWindow", "copy", ["CTRL", "c"]],
        ["terminal", "copy", ["CTRL_SHIFT", "c"]],
        ["terminal", "paste", ["CTRL_SHIFT", "v"]],
        ["terminal", "cut", null],
        ["terminal", "pasteEntry", ["CTRL_SHIFT", "v"]],
        ["application", "copy", ["CTRL", "c"]],
        ["application", "paste", ["CTRL", "v"]],
        ["application", "cut", ["CTRL", "x"]],
        ["application", "pasteEntry", ["CTRL", "v"]],
        ["vgs", "copy", ["CTRL", "c"]],
        ["vgs", "paste", ["CTRL", "v"]],
        ["vgs", "cut", ["CTRL", "x"]],
        ["vgs", "pasteEntry", null],
        ["", "paste", null],
        ["application", "toggle", null],
        ["terminal", "toggle", null]
    ];
    for (const [kind, action, want] of chords)
        same(logic.chord(targets[kind] || { kind: kind, id: "smoke" }, action), want, `chord: ${action} for ${kind || "no target"}`);
    for (const [target, action, clipboard, want] of [
        [{ kind: "terminal" }, "paste", "image", ["CTRL", "v"]],
        [{ kind: "terminal" }, "paste", "text", ["CTRL_SHIFT", "v"]],
        [{ kind: "terminal" }, "pasteEntry", "image", ["CTRL", "v"]],
        [targets.tui, "paste", "image", ["CTRL", "v"]],
        [targets.tui, "pasteEntry", "image", null],
        [{ kind: "application" }, "paste", "image", ["CTRL", "v"]],
        [targets.vgs, "paste", "image", ["CTRL", "v"]],
        [{ kind: "terminal" }, "copy", "image", ["CTRL_SHIFT", "c"]],
        [{ kind: "terminal" }, "cut", "image", null]
    ]) same(logic.chord(target, action, clipboard), want, `chord: ${action} ${clipboard} for ${target.kind}`);

    // ---- why a key was not sent: the refusals of Compositor.qml's
    // observeInput and enqueue and of Dispatch.js's inputTarget.
    const causes = [
        ["refused: input=unknown-application", "unknown"],
        ["refused: input=target", "unknown"],
        ["refused: input=busy", "busy"],
        ["refused: input=timeout", "failed"],
        ["refused: input=read-failed exit=1", "failed"],
        ["refused: input=overlap", "failed"],
        ["refused: dispatch-queue=full limit=64 request=[]", "failed"]
    ];
    for (const [reason, want] of causes) assert.equal(logic.unsentCause(reason), want, "unsentCause: " + reason);
}

verify(load(file));

const CONTROLS = [
    ["a repeat adds no second entry", "        if (entries[i].id === entry.id) first.pinned = entries[i].pinned;\n        else rest.push(entries[i]);", "        rest.push(entries[i]);"],
    ["a repeat keeps its pin", "if (entries[i].id === entry.id) first.pinned = entries[i].pinned;", "if (entries[i].id === entry.id) first.pinned = false;"],
    ["the history is held to the limit", "    return trimmed([first].concat(rest));", "    return [first].concat(rest);"],
    ["a pin outlives the limit", "            if (!out[i].pinned) { drop = i; break; }", "            if (false) { drop = i; break; }"],
    ["a clear keeps the pins", "return entries.filter(function (entry) { return entry.pinned; });", "return [];"],
    ["a pin sorts first", "if (entry.pinned !== (pass === 0)) continue;", "if (pass !== 0) continue;"],
    ["the filter matches a substring", "if (needle !== \"\" && searched.toLowerCase().indexOf(needle) === -1) continue;", "if (needle !== \"\" && searched.toLowerCase() !== needle) continue;"],
    ["the filter ignores case", "if (needle !== \"\" && searched.toLowerCase().indexOf(needle) === -1) continue;", "if (needle !== \"\" && searched.indexOf(needle) === -1) continue;"],
    ["the rows end at 50", "var ROWS = 50;", "var ROWS = 60;"],
    ["the shown text ends at 8192 characters", "var shown = image ? \"\" : entry.text.slice(0, SHOWN);", "var shown = image ? \"\" : entry.text;"],
    ["an image entry names an image type", "if (typeof value.mime !== \"string\" || !MIME.test(value.mime)) return null;", "if (typeof value.mime !== \"string\") return null;"],
    ["an image file is named by its entry's id", "if (entries[i].type === \"image\") out.push(entries[i].id);", "if (entries[i].type === \"image\") out.push(entries[i].mime);"],
    ["a stored id counts once", "if (entry === null || seen[entry.id] === true) continue;", "if (entry === null) continue;"],
    ["a marked copy in the place of one that stays out opens the window", 'before.holds === "open" ? clipboard("marked") : clipboard("return", now + RETURN_MS)', 'clipboard("marked")'],
    ["a marked copy on a clipboard not read yet opens the window", 'before.holds === "open" ? clipboard("marked")', 'before.holds === "open" || before.holds === "unread" ? clipboard("marked")'],
    ["a marked copy alone opens no window", 'before.holds === "open" ? clipboard("marked") : clipboard("return"', 'false ? clipboard("marked") : clipboard("return"'],
    ["the window lasts ten seconds", "var RETURN_MS = 10000;", "var RETURN_MS = 1000;"],
    ["a later marked copy opens the window anew", 'clipboard("return", now + RETURN_MS), taken', 'returning ? before : clipboard("return", now + RETURN_MS), taken'],
    ["the window ends", 'before.holds === "return" && now <= before.until', 'before.holds === "return"'],
    ["an empty clipboard ends no window", 'returning ? before : clipboard("open")', 'clipboard("open")'],
    ["an empty clipboard ends a held copy", 'returning ? before : clipboard("open")', 'before'],
    ["the first copy a watcher finds stays out", 'before.holds === "unread" || returning', "returning"],
    ["a copy in the window stays out", 'before.holds === "unread" || returning', 'before.holds === "unread"'],
    ["a copy the history holds is taken", "taken: known || !doubtful", "taken: !doubtful"],
    ["the window takes one copy", 'clipboard(doubtful ? "held" : "open")', 'doubtful ? before : clipboard("open")'],
    ["a copy in doubt is held on the clipboard", 'clipboard(doubtful ? "held" : "open")', 'clipboard("open")'],
    ["a copy in doubt is held also when the history has it", 'clipboard(doubtful ? "held" : "open")', 'clipboard(doubtful && !known ? "held" : "open")'],
    ["a file an entry names is in use", "return kept[name] !== true && names.indexOf(name) === at;", "return names.indexOf(name) === at;"],
    // The paste-only rule the plugin had: a terminal takes Ctrl+Shift+V,
    // any other target Ctrl+V, whatever the action.
    ["each action has its own chord", "    var kind = target.kind;\n", "    var kind = target.kind;\n    if (kind !== \"\") return kind === \"terminal\" ? [\"CTRL_SHIFT\", \"v\"] : [\"CTRL\", \"v\"];\n"],
    ["a VGS TUI's window is a terminal", "(target.kind === \"vgs\" && target.terminal === true)", "false"],
    ["a VGS surface is a terminal only when the core says so", "(target.kind === \"vgs\" && target.terminal === true)", "target.kind === \"vgs\""],
    ["a terminal copies with Ctrl+Shift+C", "if (action === \"copy\") return [\"CTRL_SHIFT\", \"c\"];", "if (action === \"copy\") return [\"CTRL\", \"Insert\"];"],
    ["a terminal image uses the CLI key, not the former text-only rule", 'if (action === "paste") return [clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT", "v"];', 'if (action === "paste") return ["CTRL_SHIFT", "v"];'],
    ["terminal text keeps the terminal's paste key", 'if (action === "paste") return [clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT", "v"];', 'if (action === "paste") return ["CTRL", "v"];'],
    ["an offered image is classified without the history", 'return MIME.test(mime);', 'return false;'],
    ["an image history entry uses the CLI key", 'return action === "pasteEntry" && kind === "terminal" ? [clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT", "v"] : null;', 'return action === "pasteEntry" && kind === "terminal" ? ["CTRL_SHIFT", "v"] : null;'],
    ["a terminal takes no cut", 'return action === "pasteEntry" && kind === "terminal" ? [clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT", "v"] : null;', 'return action === "cut" ? ["CTRL", "x"] : ["CTRL_SHIFT", "v"];'],
    ["a history entry is not pasted into a VGS TUI", "return action === \"pasteEntry\" && kind === \"terminal\" ? ", "return action === \"pasteEntry\" ? "],
    ["a history entry is not pasted into a VGS surface", "if (kind === \"application\" && action === \"pasteEntry\") return [\"CTRL\", \"v\"];", "if (action === \"pasteEntry\") return [\"CTRL\", \"v\"];"],
    ["a VGS surface takes the application's chords", "if (kind !== \"application\" && kind !== \"vgs\") return null;", "if (kind !== \"application\") return null;"],
    ["only an unnamed target is an unknown application", "if (reason === \"refused: input=unknown-application\" || reason === \"refused: input=target\") return \"unknown\";", "if (reason.indexOf(\"refused: input=\") === 0) return \"unknown\";"],
    ["a target the core read no application for is unknown", " || reason === \"refused: input=target\") return \"unknown\";", ") return \"unknown\";"],
    ["a press during an earlier read is busy", "return reason === \"refused: input=busy\" ? \"busy\" : \"failed\";", "return \"failed\";"]
];

const source = fs.readFileSync(file, "utf8");
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "clipboard-history-control-"));
try {
    for (const [label, needle, replacement] of CONTROLS) {
        assert.equal(source.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        const mutant = path.join(temp, "ClipboardHistory.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        let failed = false;
        try {
            verify(load(mutant));
        } catch (e) {
            failed = true;
        }
        assert.ok(failed, `control "${label}": the suite passed on the mutated logic`);
    }
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}
// ---- which copies the history records as the clipboard changes hands:
// Service.qml's own functions over the real helper, its store included, for
// each state wl-paste hands it. A dictation offers its words with the secret
// mark, drops that offer, which leaves the clipboard empty, and puts the
// copy it found there back with no mark.
const PLUGIN = path.join(__dirname, "..", "shell", "plugins", "vgs.clipboard");
const SERVICE = fs.readFileSync(path.join(PLUGIN, "Service.qml"), "utf8");
const SECRET_TYPE = "x-kde-passwordManagerHint";
const marked = name => ({ state: "sensitive", types: ["text/plain", SECRET_TYPE], data: "text " + name });
const copy = name => ({ state: "data", types: ["text/plain"], data: "text " + name });
const picture = name => ({ state: "data", types: ["image/png"], data: "image " + name });
const empty = { state: "nil", types: [], data: "" };
// A copy the helper reports nothing of: text that is not UTF-8.
const unreported = { state: "data", types: ["text/plain"], data: Buffer.from([0xff, 0xfe]) };
// A copy another one replaced before its data was read: the offer still
// names its types, and no data comes. The helper reports nothing of it.
const overtaken = { state: "data", types: ["text/plain"], data: "" };
const wait = ms => ({ wait: ms });
// The words of a finished dictation, as its hook hands them over.
const dictated = name => ({ dictated: name });
const restart = { restart: true };
// The user deletes or pins the entry of a copy, or clears the history.
const idOf = name => createHash("sha256").update("text " + name).digest("hex");
const remove = name => ({ remove: idOf(name) });
const pin = name => ({ pin: idOf(name) });
const clear = { clear: true };

// One run of the real helper over ROOT's store. The stand-in answers the
// offered types alone, and the copy's data arrives on stdin.
function helper(root, args, step) {
    const run = spawnSync("python3", [path.join(PLUGIN, "helper", "clipboard.py"), path.join(root, "store")].concat(args), {
        env: Object.assign({ PATH: path.join(root, "bin") + ":" + process.env.PATH, HOME: root, VGS_TEST_RUN: "1" }, step === null ? {} : { CLIPBOARD_STATE: step.state }),
        input: step === null ? "" : step.data, encoding: "utf8"
    });
    assert.equal(run.status, 0, "the helper ends well: " + args[0]);
    return run.stdout;
}

const SECRET_FORMS = ["text secret", "image secret"].flatMap(data => [data, createHash("sha256").update(data).digest("hex")]);
function held(world) {
    const seen = JSON.stringify(Object.keys(world).filter(key => key !== "root" && typeof world[key] !== "function" && key !== "History").map(key => [key, world[key]]));
    return SECRET_FORMS.some(form => seen.includes(form));
}

// The lines the helper prints for a clipboard event. Those of a step that
// writes no file depend on the step alone, so each is read once.
const printed = {};
function reports(root, step) {
    const key = step.state + "\n" + step.types.join("\n") + "\n" + step.data.toString("latin1");
    if (printed[key] !== undefined) return printed[key];
    fs.writeFileSync(path.join(root, "types"), step.types.join("\n"));
    const lines = helper(root, ["capture"], step).split("\n").filter(line => line !== "");
    if (!step.types.includes("image/png")) printed[key] = lines;
    return lines;
}

// What SERVICE leaves after STEPS: the names of the copies in the history,
// newest first, how many image files the store holds, whether a property
// still holds the text or the id of the copy named `secret`, and whether the
// service refused a delete or a clear, which no sequence wants. A copy is
// named, never quoted. The service's own queue starts the helper; a save
// alone is not run, since no sequence reads the history file.
function left(root, service, logic, steps) {
    fs.rmSync(path.join(root, "store"), { recursive: true, force: true });
    fs.mkdirSync(path.join(root, "store", "images"), { recursive: true });
    let clock = 1000000, turn = 0, refused = false;
    const world = {
        History: logic, entries: [], store: "ready", unusedFiles: [], jobs: [], clipboard: logic.clipboard("unread"),
        lastClipboardCopy: "", expectedRestore: null, newestDictationTurn: 0, running: false, watching: true,
        retry: { interval: 5000, restart: () => {} },
        Date: { now: () => clock }, console: { warn: line => { if (!/watcher ended/.test(line)) throw new Error("the service logs a line about a copy"); } },
        unknownEntry: () => "refused: entry=unknown", job: null, helperPath: "helper", storeDir: "store", helperErrors: { text: "" },
        helper: { stdinEnabled: false, command: [], set running(value) {
            if (world.job.name === "drop") helper(root, this.command.slice(3), null);
            world.job.code = 0;
            world.helperEnded.call(this);
        } }
    };
    world.root = vm.createContext(world);
    for (const name of ["keep", "release", "change", "captured", "dictated", "run", "next"]) {
        const found = [...service.matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
        assert.equal(found.length, 1, "Service.qml holds one " + name);
        vm.runInContext(found[0][0], world.root);
    }
    for (const id of ["watcher", "helper"]) {
        const ended = [...service.matchAll(new RegExp("^        id: " + id + "\\n[\\s\\S]*?^        onRunningChanged: (\\{\\n[\\s\\S]*?^        \\})", "gm"))];
        assert.equal(ended.length, 1, "Service.qml holds one " + id);
        // A handler's bare names are its own process's properties first.
        vm.runInContext("function " + id + "Ended() { with (this) " + ended[0][1] + " }", world.root);
    }
    for (const step of steps) {
        if (step.wait !== undefined) clock += step.wait;
        else if (step.restart) world.watcherEnded.call({ running: false });
        else if (step.remove !== undefined) refused = world.change(step.remove, logic.removed(world.entries, step.remove)) !== "ok" || refused;
        else if (step.pin !== undefined) refused = world.change(step.pin, logic.repinned(world.entries, step.pin)) !== "ok" || refused;
        else if (step.clear) refused = world.keep(logic.cleared(world.entries)) !== "ok" || refused;
        else if (step.dictated !== undefined) {
            const words = "text " + step.dictated;
            world.dictated(JSON.stringify({ type: "text", id: createHash("sha256").update(words).digest("hex"), time: 7, text: words, dictationTurn: ++turn, restoreMs: 30000 }));
        } else for (const line of reports(root, step)) world.captured(line);
    }
    return [Array.from(world.entries, entry => entry.type === "image" ? "image" : entry.text.replace(/^text /, "")),
        fs.readdirSync(path.join(root, "store", "images")).length, held(world), refused];
}

// [rule, steps, the names left in the history, the image files left]. Each
// starts on an empty clipboard the watcher has reported. A property may hold
// the copy named `secret` only where the history does.
const SEQUENCES = [
    ["an ordinary copy is recorded", [copy("a")], ["a"]],
    ["a marked copy is left out", [marked("secret"), copy("a")], ["a"]],
    ["a marked copy put back after a dictation is left out", [marked("secret"), marked("words"), empty, copy("secret")], []],
    ["also with no empty clipboard between", [marked("secret"), marked("words"), copy("secret")], []],
    ["also after a second dictation", [marked("secret"), marked("words"), empty, copy("secret"), marked("more"), empty, copy("secret")], []],
    ["also when the second dictation comes before the first restore", [marked("secret"), marked("words"), empty, marked("more"), empty, copy("secret")], []],
    ["also nine seconds after the later of two dictations", [marked("secret"), marked("words"), wait(9000), marked("more"), wait(9000), copy("secret")], []],
    ["a dictation whose paste fails leaves nothing", [marked("secret"), marked("words"), empty, marked("words")], []],
    ["also when both dictations reach the history", [marked("secret"), dictated("words"), marked("words"), empty, copy("secret"), dictated("more"), marked("more"), empty, copy("secret")], ["more", "words"]],
    ["the next ordinary copy is recorded", [marked("secret"), marked("words"), empty, copy("secret"), copy("a")], ["a"]],
    ["the same words copied later are recorded", [marked("secret"), marked("words"), empty, copy("secret"), copy("secret")], ["secret"]],
    ["an ordinary copy put back after a dictation is recorded once", [copy("a"), marked("words"), empty, copy("a")], ["a"]],
    ["the dictation stays first when the earlier copy is put back", [copy("a"), dictated("words"), marked("words"), empty, copy("a")], ["words", "a"]],
    ["a repeat goes first once a marked copy was put back", [copy("a"), marked("secret"), dictated("words"), marked("words"), empty, copy("secret"), copy("a")], ["a", "words"]],
    ["ten seconds after two marked copies an ordinary copy is recorded", [marked("secret"), marked("other"), wait(10001), copy("a")], ["a"]],
    ["a cleared clipboard before the dictation leaves nothing to put back", [marked("secret"), empty, marked("words"), empty, copy("a")], ["a"]],
    ["a picture put back after a dictation leaves no file", [marked("secret"), marked("words"), empty, picture("secret")], [], 0],
    ["an ordinary picture is recorded with its file", [picture("a")], ["image"], 1],
    ["the copy a new watcher finds is left out", [marked("secret"), marked("words"), empty, copy("secret"), restart, copy("secret"), copy("a")], ["a"]],
    ["a recorded copy a new watcher finds stays", [copy("a"), restart, copy("a")], ["a"]],
    ["a watcher that starts between a paste and its restore leaves the copy out", [marked("secret"), restart, marked("words"), empty, copy("secret")], []],
    ["a watcher that finds an empty clipboard takes the next copy", [restart, empty, copy("a")], ["a"]],
    ["a deleted entry a new watcher found stays deleted after a dictation", [copy("secret"), restart, copy("secret"), remove("secret"), marked("words"), empty, copy("secret")], []],
    ["a cleared entry a new watcher found stays cleared after a dictation", [copy("secret"), restart, copy("secret"), clear, marked("words"), empty, copy("secret")], []],
    ["a deleted entry a new watcher found stays deleted after two dictations", [copy("secret"), restart, copy("secret"), remove("secret"), marked("words"), empty, copy("secret"), marked("more"), empty, copy("secret")], []],
    ["a deleted entry of a marked copy stays deleted after a dictation", [copy("secret"), marked("secret"), marked("words"), empty, copy("secret"), remove("secret"), marked("more"), empty, copy("secret")], []],
    ["an entry deleted in the moment before its restore stays deleted, found by a new watcher", [copy("secret"), restart, copy("secret"), marked("words"), empty, remove("secret"), copy("secret")], []],
    ["an entry deleted in the moment before its restore stays deleted, put back once before", [copy("secret"), marked("secret"), marked("words"), empty, copy("secret"), marked("more"), empty, remove("secret"), copy("secret")], []],
    ["an entry copied over a marked copy and deleted stays deleted", [copy("secret"), marked("other"), copy("secret"), remove("secret"), marked("words"), empty, copy("secret")], []],
    ["an entry copied over an ordinary copy and deleted stays deleted", [copy("secret"), copy("b"), copy("secret"), remove("secret"), marked("words"), empty, copy("secret")], ["b"]],
    ["an entry copied after a new watcher found it and deleted stays deleted", [copy("secret"), restart, copy("secret"), copy("secret"), remove("secret"), marked("words"), empty, copy("secret")], []],
    ["an entry copied after the window and deleted stays deleted", [copy("secret"), marked("other"), marked("more"), wait(10001), copy("secret"), remove("secret"), marked("words"), empty, copy("secret")], []],
    ["an entry deleted between the words and the restore stays deleted", [copy("secret"), marked("words"), remove("secret"), empty, copy("secret")], []],
    ["an entry cleared between the words and the restore stays cleared", [copy("secret"), marked("words"), clear, empty, copy("secret")], []],
    ["a delete closes no window that runs", [copy("secret"), marked("secret"), marked("words"), remove("secret"), empty, copy("secret")], []],
    ["a delete before a new watcher's first report leaves the copy it finds out", [copy("secret"), restart, remove("secret"), copy("secret")], []],
    ["nothing is kept of a copy whose entry is deleted", [copy("secret"), dictated("words"), remove("secret")], ["words"]],
    ["the next copy after a delete is recorded", [copy("a"), remove("a"), copy("b")], ["b"]],
    ["the same words copied after a delete are recorded", [copy("secret"), remove("secret"), copy("secret")], ["secret"]],
    ["the next copy after a delete of a held copy is recorded", [copy("a"), restart, copy("a"), remove("a"), copy("b")], ["b"]],
    ["a delete of another entry changes nothing", [copy("b"), copy("a"), remove("b"), marked("words"), copy("c")], ["c", "a"]],
    ["a clear that keeps the entry changes nothing", [copy("a"), pin("a"), clear, marked("words"), copy("b")], ["b", "a"]],
    ["a new copy after a recorded one a new watcher finds is recorded", [copy("a"), restart, copy("a"), copy("b")], ["b", "a"]],
    ["a copy put back and overtaken leaves its window open for the next copies", [copy("known"), marked("secret"), marked("words"), empty, overtaken, copy("known"), marked("other"), copy("a")], ["known"]],
    ["the same copy put back and read closes its window", [copy("known"), marked("secret"), marked("words"), empty, copy("secret"), copy("known"), marked("other"), copy("a")], ["a", "known"]],
    ["a copy with no report leaves the clipboard not read", [restart, unreported, copy("a"), copy("b")], ["b"]]
];
const wrong = (root, service, logic) => SEQUENCES.filter(([, steps, names, files]) =>
    JSON.stringify(left(root, service, logic, [empty].concat(steps))) !== JSON.stringify([names, files || 0, names.includes("secret"), false])).map(([label]) => label);

// Each rule of the service, without which a sequence must go wrong.
const SERVICE_CONTROLS = [
    ["a copy that stays out is not kept", "if (!step.taken) release(History.files([entry]));\n        else if (!restored)", "if (!restored)"],
    ["its image file goes at once", "if (!step.taken) release(History.files([entry]));", "if (!step.taken) return;"],
    ["the state follows each report", "        clipboard = step.clipboard;\n", ""],
    ["a new watcher starts with nothing known", 'if (!running) root.clipboard = History.clipboard("unread");', ""],
    ["the id of a copy that stays out is not kept", 'lastClipboardCopy = step.taken ? entry.id : "";', "lastClipboardCopy = entry.id;"],
    ["the helper's last command names no file it deleted", "            command = [];\n", ""],
    ["a deleted entry makes its copy stay out", "            clipboard = History.deleted(clipboard, Date.now());\n", ""],
    ["only a lost entry makes its copy stay out", " && History.find(next, lastClipboardCopy) === null) {", ") {"],
    ["the id of a deleted copy is not kept", '            lastClipboardCopy = "";\n', ""],
    ["the allowance for a deleted copy ends", "            if (expectedRestore !== null && expectedRestore.id === lastClipboardCopy) expectedRestore = null;\n", ""],
    ["the allowance for a restore ends with any copy", "        expectedRestore = null;\n        lastClipboardCopy", "        lastClipboardCopy"]
];

// Each part of the rule for a copy the history has: the text, its
// replacement and the sequences that must go wrong without it.
const HELD = 'clipboard(doubtful ? "held" : "open")';
const LOGIC_CONTROLS = [
    ["the first copy a watcher finds is held also when the history has it", HELD, 'clipboard(returning || doubtful && !known ? "held" : "open")', /found by a new watcher$/, 1],
    ["a copy in the window is held also when the history has it", HELD, 'clipboard(doubtful && (!returning || !known) ? "held" : "open")', /put back once before$/, 1],
    ["a delete holds the copy on the clipboard", 'if (before.holds === "open") return clipboard("held");', "", /^an entry copied .* deleted stays deleted$/, 4],
    ["a delete under a marked copy opens the window", 'return before.holds === "marked" ? clipboard("return", now + RETURN_MS) : before;', "return before;", /between the words and the restore/, 2],
    ["a delete under a marked copy does not hold alone", 'return before.holds === "marked" ? clipboard("return", now + RETURN_MS) : before;', 'return clipboard("held");', /between the words and the restore|closes no window/, 3],
    ["a delete of a held copy opens no window", 'return before.holds === "marked" ? ', 'return before.holds === "marked" || before.holds === "held" ? ', /^the next copy after a delete of a held copy/, 1]
];

const world = fs.mkdtempSync(path.join(os.tmpdir(), "clipboard-history-sequence-"));
try {
    fs.mkdirSync(path.join(world, "bin"));
    fs.writeFileSync(path.join(world, "bin", "wl-paste"), "#!/bin/sh\nexec cat -- '" + path.join(world, "types") + "'\n", { mode: 0o755 });
    same(wrong(world, SERVICE, load(file)), [], "the sequences whose history is not the stated one");
    for (const [label, needle, replacement] of SERVICE_CONTROLS) {
        assert.equal(SERVICE.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        assert.notDeepEqual(wrong(world, SERVICE.replace(needle, () => replacement), load(file)), [], `control "${label}": every sequence passed without the rule`);
    }
    const mutant = path.join(world, "ClipboardHistory.js");
    const logic = fs.readFileSync(file, "utf8");
    for (const [label, needle, replacement, sequences, count] of LOGIC_CONTROLS) {
        assert.equal(logic.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        fs.writeFileSync(mutant, logic.replace(needle, () => replacement));
        assert.equal(wrong(world, SERVICE, load(mutant)).filter(name => sequences.test(name)).length, count, `control "${label}": its sequences must go wrong without the rule`);
    }
} finally {
    fs.rmSync(world, { recursive: true, force: true });
}
console.log(`test-clipboard-history: ok controls=${CONTROLS.length + SERVICE_CONTROLS.length + LOGIC_CONTROLS.length}`);
