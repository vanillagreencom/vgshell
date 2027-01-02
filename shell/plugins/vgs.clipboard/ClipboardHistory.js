.pragma library

// Pure decisions for vgs.clipboard: what a line of the capture helper
// reports, which copies stay out, how a copy joins the history, what a pin,
// a removal and a clear leave, which image files the history still names,
// the rows the overlay draws for a filter and the key chord each action
// sends. QML owns the processes and the store;
// scripts/test-clipboard-history.js runs this file under node.
//
// An entry is { id, type, pinned, time } with `id` the SHA-256 of the
// copied bytes as 64 hex digits and `time` the copy's Unix time in seconds.
// A text entry adds `text`; an image entry adds `mime`, and its file in the
// store's image directory is named by its id. The history is a list of
// entries, newest first.

// The entries the history keeps.
var LIMIT = 500;
// The rows the overlay draws for one filter.
var ROWS = 50;
// The characters of one text entry the overlay searches and draws. A paste
// puts the whole entry on the clipboard.
var SHOWN = 8192;
// The type a text entry goes back on the clipboard as.
var TEXT_MIME = "text/plain;charset=utf-8";

// How long an ordinary copy stays out after a marked copy took the place of
// one that stays out, in milliseconds. voxtype 2.0.0 puts the earlier copy
// back `restore_clipboard_delay_ms` after its paste, 300 in the shipped
// settings (src/output/clipboard_restore.rs, schedule_restore).
var RETURN_MS = 10000;

var ID = /^[0-9a-f]{64}$/;
var MIME = /^image\/[a-z0-9][a-z0-9.+-]*$/;

function hasOwn(object, key) {
    return object !== null && typeof object === "object" && Object.prototype.hasOwnProperty.call(object, key);
}

// The entry `value` states, with `pinned` read as false unless true, or
// null when it is no entry: a text entry holds text that is not only white
// space, and an image entry names an image type.
function entryOf(value) {
    if (value === null || typeof value !== "object" || Array.isArray(value)) return null;
    if (typeof value.id !== "string" || !ID.test(value.id)) return null;
    if (typeof value.time !== "number" || !isFinite(value.time) || value.time < 0) return null;
    var base = { id: value.id, type: value.type, pinned: value.pinned === true, time: Math.floor(value.time) };
    if (value.type === "text") {
        if (typeof value.text !== "string" || value.text.trim() === "") return null;
        base.text = value.text;
        return base;
    }
    if (value.type === "image") {
        if (typeof value.mime !== "string" || !MIME.test(value.mime)) return null;
        base.mime = value.mime;
        return base;
    }
    return null;
}

// The entry one line of the capture helper records, or null for a line
// that states no entry.
function captured(line) {
    var value;
    try { value = JSON.parse(String(line)); } catch (e) { return null; }
    return entryOf(value);
}

// What one line of the watcher's helper reports: { kind, entry }, or null
// for a line that states none of them. `kind` is `marked` for a copy its
// source marks as secret, `empty` for a clipboard that holds nothing, both
// with no entry, and `copy` for a copy with its entry.
function reported(line) {
    var value;
    try { value = JSON.parse(String(line)); } catch (e) { return null; }
    if (hasOwn(value, "type") && (value.type === "marked" || value.type === "empty")) return { kind: value.type, entry: null };
    var entry = entryOf(value);
    return entry === null ? null : { kind: "copy", entry: entry };
}

// What the clipboard holds, as the watcher's reports leave it: { holds,
// until }. `holds` is
//   unread   nothing is known: the watcher has reported nothing yet
//   open     nothing, or a copy its source gave no mark
//   held     an ordinary copy that stays out once it is put back: it can be
//            a marked copy put back, which the history can have an entry of
//            all the same, or the user deleted its entry
//   marked   a marked copy in the place of an open one
//   return   a marked copy in the place of one that stays out, which an
//            application can put back with no mark up to the time `until`
// `until` is 0 in every other state.
function clipboard(holds, until) { return { holds: holds, until: until || 0 }; }

// The clipboard after a report of KIND at NOW, and whether the history
// takes that copy: { clipboard, taken }. A marked copy opens the return
// window anew each time, on a clipboard not read yet too. An empty clipboard
// ends no window: an application empties it before it puts the earlier copy
// back. An ordinary copy is in doubt when it is the first report or comes in
// a window: it can be a marked copy put back. Such a copy is held and closes
// the window, and the history takes it only when KNOWN says it has the entry
// already. After any other report, and once a window has ended, the copy is
// a new one its source gave no mark.
function followed(before, kind, known, now) {
    var returning = before.holds === "return" && now <= before.until;
    if (kind === "marked") return { clipboard: before.holds === "open" ? clipboard("marked") : clipboard("return", now + RETURN_MS), taken: false };
    if (kind === "empty") return { clipboard: returning ? before : clipboard("open"), taken: false };
    var doubtful = before.holds === "unread" || returning;
    return { clipboard: clipboard(doubtful ? "held" : "open"), taken: known || !doubtful };
}

// The clipboard once the user deleted, at NOW, the entry of the last copy the
// history took. That copy stays out from then on. While it is on the
// clipboard it is held. Where a marked copy took its place it can still be
// put back, so the return window opens. A copy that is held already, a
// window and a clipboard not read yet stay as they are.
function deleted(before, now) {
    if (before.holds === "open") return clipboard("held");
    return before.holds === "marked" ? clipboard("return", now + RETURN_MS) : before;
}

// The history a stored file holds: every entry it states, the first of
// each id, held to the limit. Text that is no history gives none.
function parse(text) {
    var doc;
    try { doc = JSON.parse(String(text)); } catch (e) { return []; }
    if (!hasOwn(doc, "entries") || !Array.isArray(doc.entries)) return [];
    var seen = {}, out = [];
    for (var i = 0; i < doc.entries.length; i++) {
        var entry = entryOf(doc.entries[i]);
        if (entry === null || seen[entry.id] === true) continue;
        seen[entry.id] = true;
        out.push(entry);
    }
    return trimmed(out);
}

function serialize(entries) {
    return JSON.stringify({ version: 1, entries: entries }) + "\n";
}

// `entries` held to the limit: the oldest entry that is not pinned goes
// first, so a pin outlives the limit, and a history of pins alone loses its
// oldest.
function trimmed(entries) {
    var out = entries.slice();
    while (out.length > LIMIT) {
        var drop = out.length - 1;
        for (var i = out.length - 1; i >= 0; i--) {
            if (!out[i].pinned) { drop = i; break; }
        }
        out.splice(drop, 1);
    }
    return out;
}

// The history after a copy of `entry`: the copy is first, and an entry of
// the same bytes is that one entry moved there with its pin kept.
function record(entries, entry) {
    var first = { id: entry.id, type: entry.type, pinned: false, time: entry.time };
    if (entry.type === "text") first.text = entry.text;
    else first.mime = entry.mime;
    var rest = [];
    for (var i = 0; i < entries.length; i++) {
        if (entries[i].id === entry.id) first.pinned = entries[i].pinned;
        else rest.push(entries[i]);
    }
    return trimmed([first].concat(rest));
}

function find(entries, id) {
    for (var i = 0; i < entries.length; i++) if (entries[i].id === id) return entries[i];
    return null;
}

function removed(entries, id) {
    return entries.filter(function (entry) { return entry.id !== id; });
}

// The history after Clear history: the pinned entries.
function cleared(entries) {
    return entries.filter(function (entry) { return entry.pinned; });
}

// The history with the pin of entry `id` turned over.
function repinned(entries, id) {
    return entries.map(function (entry) {
        if (entry.id !== id) return entry;
        var next = {};
        for (var key in entry) next[key] = entry[key];
        next.pinned = !entry.pinned;
        return next;
    });
}

// The image files `entries` name, each by its entry's id.
function files(entries) {
    var out = [];
    for (var i = 0; i < entries.length; i++) if (entries[i].type === "image") out.push(entries[i].id);
    return out;
}

// The members of `names` no entry of `entries` names: files the store may
// delete.
function unused(names, entries) {
    var kept = {};
    files(entries).forEach(function (name) { kept[name] = true; });
    return names.filter(function (name, at) { return kept[name] !== true && names.indexOf(name) === at; });
}

// An image entry's line, such as "PNG image".
function imageLabel(mime) {
    return mime.slice("image/".length).split("+")[0].toUpperCase() + " image";
}

// The rows the overlay draws for `query`: the entries that hold the query,
// compared without case, pinned entries first, then newest first, at most
// ROWS. A text row carries the first SHOWN characters as `text`, which the
// query is looked for in, and those on one line as `label`; an image row
// is found by its label and its type. Each row is
// { id, type, pinned, time, label, text, mime }.
function rows(entries, query) {
    var needle = String(query).trim().toLowerCase();
    var out = [];
    for (var pass = 0; pass < 2 && out.length < ROWS; pass++) {
        for (var i = 0; i < entries.length && out.length < ROWS; i++) {
            var entry = entries[i];
            if (entry.pinned !== (pass === 0)) continue;
            var image = entry.type === "image";
            var shown = image ? "" : entry.text.slice(0, SHOWN);
            var label = image ? imageLabel(entry.mime) : shown.replace(/\s+/g, " ").trim();
            var searched = image ? label + " " + entry.mime : shown;
            if (needle !== "" && searched.toLowerCase().indexOf(needle) === -1) continue;
            out.push({
                id: entry.id, type: entry.type, pinned: entry.pinned, time: entry.time, label: label, text: shown,
                mime: image ? entry.mime : ""
            });
        }
    }
    return out;
}

// Whether TARGET, the core's name for what holds the keyboard, is a
// terminal: a terminal application, or the window of a VGS floating TUI,
// which the core names a VGS surface that carries `terminal`.
function terminal(target) {
    return target.kind === "terminal" || (target.kind === "vgs" && target.terminal === true);
}

// A clipboard offering an image uses the CLI's native image reader, even
// when it also offers text. Read the offered types at paste time: history
// omits sensitive, empty and oversized copies and cannot name this copy.
function clipboardKind(types) {
    return String(types).split(/\r?\n/).some(function (mime) { return MIME.test(mime); }) ? "image" : "text";
}

// The chord ACTION sends to TARGET, as the [modifiers, key] the
// compositor's sendShortcut takes, or null when it sends none. TARGET's
// kind is `terminal`, `application` or `vgs`, a VGS surface. `copy`,
// `paste` and `cut` are the plugin's shortcuts. A terminal reads Ctrl+C,
// Ctrl+V and Ctrl+X as control characters, so it takes Ctrl+Shift+C to
// copy and Ctrl+Shift+V to paste, the keys kitty, Ghostty, foot and
// Alacritty bind to the clipboard at their default settings, and no key to
// cut. An image paste uses Ctrl+V, the clipboard-image key documented by
// Claude Code, Pi and Copilot CLI and handled by Codex's ChatWidget:
// https://code.claude.com/docs/en/interactive-mode#general-controls
// https://github.com/badlogic/pi-mono/blob/main/packages/coding-agent/src/core/keybindings.ts
// https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference
// https://github.com/openai/codex/blob/main/codex-rs/tui/src/chatwidget/interaction.rs
// `pasteEntry` pastes the history entry the plugin put on the clipboard;
// a VGS surface takes none. This local key choice needs no separate ADR.
function chord(target, action, clipboardKind) {
    var kind = target.kind;
    if (terminal(target)) {
        if (action === "copy") return ["CTRL_SHIFT", "c"];
        if (action === "paste") return [clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT", "v"];
        return action === "pasteEntry" && kind === "terminal" ? [clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT", "v"] : null;
    }
    if (kind === "application" && action === "pasteEntry") return ["CTRL", "v"];
    if (kind !== "application" && kind !== "vgs") return null;
    if (action === "copy") return ["CTRL", "c"];
    if (action === "paste") return ["CTRL", "v"];
    return action === "cut" ? ["CTRL", "x"] : null;
}

// Why a key was not sent, from REASON, the core's keyed refusal: `unknown`
// when the core cannot name what has the keyboard, `busy` while an earlier
// press still waits for that answer, and `failed` for every other refusal,
// where the core knows the target or never came to read it.
function unsentCause(reason) {
    if (reason === "refused: input=unknown-application" || reason === "refused: input=target") return "unknown";
    return reason === "refused: input=busy" ? "busy" : "failed";
}
