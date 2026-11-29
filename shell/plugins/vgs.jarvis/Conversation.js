.pragma library
.import "JarvisProtocol.js" as Protocol

var MAX_ENTRIES = 64;
var MAX_BYTES = 24 * 1024;

function start() { return []; }

function entry(segment) {
    var row = { gen: segment.gen, role: segment.role, text: segment.text, stage: segment.stage,
        at: segment.at, session: segment.session };
    if (segment.origin != null) row.origin = segment.origin;
    if (segment.started !== undefined) row.started = segment.started;
    if (segment.source !== undefined) row.source = segment.source;
    return row;
}

function open(entry) { return entry.stage === "partial"; }

function sameInput(a, b) { return a.gen === b.gen && a.role === b.role && a.origin === b.origin; }

function sameSegment(a, b) {
    return a.session === b.session && sameInput(a, b);
}

function sessionId(row) { return row.session + ":" + row.gen; }

function shortTitle(text) {
    var words = text.trim().replace(/\s+/g, " ");
    var chars = Array.from(words);
    return chars.length > 64 ? chars.slice(0, 63).join("").trim() + "…" : words;
}

function preview(row) {
    // The fixed wording excludes older unmarked assistant samples. A
    // caption marked as a real turn can contain these words.
    return row.source === "preview" || (row.source === undefined && row.role === "assistant"
        && row.text === "This is how I sound when I answer you.");
}

function sessions(rows) {
    var result = [];
    var byId = Object.create(null);
    for (var row of rows) {
        if (preview(row)) continue;
        var id = sessionId(row);
        var session = byId[id];
        if (session === undefined) {
            session = { id: id, started: row.started === undefined ? row.at : row.started,
                title: row.priorTitle || "", expired: row.expired === true, turns: [] };
            byId[id] = session;
            result.push(session);
        }
        if (session.title === "" && row.role === "user") session.title = shortTitle(row.text);
        session.turns.push(row);
    }
    for (var session of result) {
        if (session.title === "") session.title = "Conversation";
    }
    return result.reverse().sort(function (a, b) { return b.started - a.started; });
}

// The first retained row carries the expired prefix. An input can itself
// lose captions to the ceiling, and keeps its own short title for a reset.
function dropOldest(rows) {
    var old = rows.shift();
    if (preview(old)) return;
    if (old.origin !== undefined) {
        var continuation = rows.find(function (row) { return sameInput(row, old); });
        if (continuation !== undefined) continuation.inputTitle = old.inputTitle || shortTitle(old.text);
    }
    var next = rows.find(function (row) { return !preview(row) && sessionId(row) === sessionId(old); });
    if (next !== undefined) {
        next.expired = true;
        next.priorTitle = old.priorTitle || (old.role === "user" ? shortTitle(old.text) : "");
    }
}

function trim(rows) {
    while (rows.length > MAX_ENTRIES) dropOldest(rows);
    while (rows.length > 0 && Protocol.bytes(JSON.stringify(rows)) > MAX_BYTES) dropOldest(rows);
    return rows;
}

function update(log, segment) {
    if (segment.source === "preview") return log;
    var rows = Array.isArray(log) ? log.map(function (row) { return Object.assign({}, row); }) : [];
    var next = entry(segment);
    var index = rows.length - 1;
    if (next.origin !== undefined) {
        var input = rows.filter(function (row) { return sameInput(row, next); });
        if (input.length > 0 && next.source === "context-reset") {
            // The reset can arrive after a native input wrote several
            // captions. Move those captions together under the new epoch.
            var first = input[0];
            if (first.expired === true) {
                var left = rows.find(function (row) { return sessionId(row) === sessionId(first) && !sameInput(row, first); });
                if (left !== undefined) {
                    left.expired = true;
                    left.priorTitle = first.priorTitle;
                }
            }
            for (var row of input) {
                row.session = next.session;
                row.started = next.started;
                delete row.expired;
                delete row.priorTitle;
            }
            if (first.inputTitle !== undefined) {
                first.expired = true;
                first.priorTitle = first.inputTitle;
            }
            return trim(rows);
        }
        if (input.length > 0) {
            next.session = input[0].session;
            if (input[0].started !== undefined) next.started = input[0].started;
        }
        index = rows.findIndex(function (row) { return sameSegment(row, next) && open(row); });
    }
    var last = index < 0 ? null : rows[index];
    if (last !== null && open(last) && sameSegment(last, next)) {
        // A caption keeps the time at which its first words arrived.
        next.at = last.at;
        if (next.text === "") {
            rows.splice(index, 1);
            var retained = rows.slice(index).find(function (row) { return !preview(row) && sessionId(row) === sessionId(last); });
            if (retained !== undefined && last.expired === true) {
                retained.expired = true;
                retained.priorTitle = last.priorTitle;
            }
        } else rows[index] = Object.assign(last, next);
    } else if (next.text !== "") rows.push(next);
    return trim(rows);
}
