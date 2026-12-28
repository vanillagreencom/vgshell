.pragma library
.import "JarvisProtocol.js" as Protocol

// The core status writer alone judges the aggregate quota. The rows of
// Owner Tasks are optional: retaining them must never prevent the
// conversation or device state from growing within its own existing
// bounds. They yield, and one refused for size yields itself; the service
// holds the tasks and publishes the rows again after the next read.
var OPTIONAL = ["ownerAsks"];

function write(status, key, value) {
    var refused = "refused: status=" + key + " reason=size";
    var reply = status.set(key, value);
    for (var i = 0; i < OPTIONAL.length && reply === refused; i++) {
        if (OPTIONAL[i] === key) return status.set(key, null);
        var held = (status.values || {})[OPTIONAL[i]];
        if (held === undefined || held === null) continue;
        var released = status.set(OPTIONAL[i], null);
        if (released !== "ok") return released;
        reply = status.set(key, value);
    }
    return reply;
}

// Owner Tasks as the service holds them, in memory alone. `views` holds
// the package's rows by view (JarvisProtocol.ownerTasks), all of one
// `revision`, null for one not read at it, and `pages` those of a walk
// still running. `snoozed` is the package's own count, which every read
// gives. `trouble` is what stops or limits the list, null for a whole one.
// `settling` runs from the package's answer to an action until the read
// after it ends: the action ended the revision the rows on offer carry.
function tasksEmpty() {
    return { views: { active: null, snoozed: null, answered: null }, revision: "", pages: {}, snoozed: 0, older: false,
        unsupported: false, reading: false, settling: false, trouble: null };
}

function tasksPage(held, page) {
    var pages = Object.assign({}, held.pages);
    pages[page.view] = page.first ? page.rows : (pages[page.view] || []).concat(page.rows);
    return Object.assign({}, held, { pages: pages });
}

// The computers UNREAD names, each once: a summary reads
// "ssh:USER@HOST · step · cause" for another computer and starts with any
// other route for this one; one that is a count alone names none.
function unreadPlaces(unread) {
    var places = [];
    unread.forEach(function (source) {
        var parts = source.split(" · ");
        if (parts.length < 2) return;
        var place = parts[0].indexOf("ssh:") === 0 ? parts[0].slice(4).split("@").pop().split(/[:/]/)[0] : "this computer";
        if (place !== "" && places.indexOf(place) === -1) places.push(place);
    });
    return places;
}

// HELD after SNAPSHOT, a daemon's owner-asks message or the service's own
// `unavailable` for a stopped daemon.
function tasksHeard(held, snapshot) {
    // A stopped daemon or a missing home is no failed read, and neither holds
    // once a read ran.
    var failed = held.trouble === null || ["home", "stopped"].indexOf(held.trouble.kind) !== -1 ? null : held.trouble;
    var trouble = function (kind, places) {
        // A list that failed again after the owner pressed Retry says so.
        return { kind: kind, places: places, at: snapshot.at, again: failed !== null && (snapshot.asked || failed.again) };
    };
    switch (snapshot.kind) {
    case "cleared": return tasksEmpty();
    case "unsupported": return Object.assign(tasksEmpty(), { unsupported: true });
    case "reading": return Object.assign({}, held, { reading: true });
    // A list held already stays as it is; one never read says it was not.
    case "kept": return Object.assign({}, held, { reading: false, settling: false,
        trouble: snapshot.views.some(function (view) { return held.views[view] === null; }) ? trouble("failed", []) : failed });
    case "unavailable": return Object.assign({}, held, { reading: false, settling: false, trouble: trouble(snapshot.reason, []) });
    case "ready":
        // A view of an older revision goes: joined to this one it would hide
        // a task, or put an old answer on it, so it is read again on opening.
        var views = {};
        for (var name in held.views) views[name] = snapshot.views.indexOf(name) !== -1 ? held.pages[name]
            : held.revision === snapshot.revision ? held.views[name] : null;
        return { views: views, revision: snapshot.revision, pages: {}, snoozed: snapshot.snoozedCount,
            older: snapshot.views.indexOf("answered") === -1 ? held.older : snapshot.older, unsupported: false, reading: false, settling: false,
            trouble: snapshot.unread === undefined ? null : trouble("unread", snapshot.unreadPlaces ?? unreadPlaces(snapshot.unread)) };
    }
    throw new Error("jarvis tasks: snapshot=" + JSON.stringify(snapshot.kind) + " unexpected");
}

// HELD after the package accepted REQUEST at AT: a reply or Done waits on
// the task's asker, and a snoozed task leaves the active view. The next
// read confirms it.
function tasksActed(held, request, at) {
    var views = held.views;
    var from = ["active", "snoozed"].find(function (view) {
        return views[view] !== null && views[view].some(function (row) { return row.id === request.id; });
    });
    if (from === undefined) return held;
    var row = views[from].find(function (row) { return row.id === request.id; });
    var to = request.action === "later" ? "snoozed" : "active";
    var next = Object.assign({}, views);
    next[from] = next[from].filter(function (row) { return row.id !== request.id; });
    if (next[to] !== null) next[to] = next[to].concat([Object.assign({}, row, to === "snoozed" ? { state: "snoozed", until: request.until }
        : { state: "checking", waitsOn: row.waitsOn === undefined ? undefined : "asker", until: null, answer: { text: request.text, at: at, channel: "console" } })]);
    return Object.assign({}, held, { views: next, snoozed: held.snoozed + (to === "snoozed" ? 1 : 0) - (from === "snoozed" ? 1 : 0) });
}

// Each task once, by the first of these that holds: a snoozed one is
// Snoozed; one waiting for its asker goes first in Answered; other active
// tasks stay Open; a task only the answered view holds is Answered.
function taskSections(held) {
    var snoozed = held.views.snoozed || [], answered = held.views.answered || [];
    var given = Object.create(null), listed = Object.create(null);
    answered.forEach(function (row) { given[row.id] = row.answer; });
    // The package leaves the answer out of an active row with no room for it.
    var active = (held.views.active || []).map(function (row) {
        return row.answer === null && given[row.id] !== undefined ? Object.assign({}, row, { answer: given[row.id] }) : row;
    });
    active.concat(snoozed).forEach(function (row) { listed[row.id] = true; });
    // Without waitsOn, only a checking row with no instruction waits on
    // the asker (owner-asks.md, Reply and Done).
    var waits = function (row) {
        return row.waitsOn === undefined ? row.state === "checking" && row.statusText === "" : row.waitsOn === "asker";
    };
    var answeredAt = function (row) { return row.answer === null ? 0 : Date.parse(row.answer.at); };
    return {
        open: active.filter(function (row) { return !waits(row); }),
        answered: active.filter(waits).sort(function (a, b) { return answeredAt(b) - answeredAt(a); })
            .concat(answered.filter(function (row) { return listed[row.id] !== true; })),
        snoozed: snoozed
    };
}

// TEXT without its Markdown marks and line breaks, to compare words alone.
function words(text) { return text.replace(/[*_`\\]/g, "").replace(/\s+/g, " ").trim(); }

// The whole text of ROW. The package's title is the text's own first
// sentence, or what the task asks for, so it stands over the text only
// where the text does not open with it. A summary beside no title is one
// more paragraph.
function taskText(row) {
    if (row.title === "") return row.summary === "" ? row.what : row.what + "\n\n" + row.summary;
    var title = words(row.title).replace(/…$/, "");
    return words(row.what).indexOf(title) === 0 ? row.what : row.title + "\n\n" + row.what;
}

var LINE_CHARS = 300;
// ROW's one line in the list, { text, more }: its title or its text's
// first line, cut at a space, and whether the whole text says more.
function taskLine(row) {
    var whole = taskText(row);
    var line = row.title !== "" ? row.title : whole.trim().split(/[\r\n\u2028\u2029]/, 1)[0];
    var characters = Array.from(line);
    if (characters.length > LINE_CHARS) {
        var head = characters.slice(0, LINE_CHARS).join("");
        line = (head.lastIndexOf(" ") > 0 ? head.slice(0, head.lastIndexOf(" ")) : head) + "…";
    }
    return { text: line, more: words(line) !== words(whole) };
}

function taskShort(row) {
    var line = taskLine(row);
    var actions = null;
    if (row.actions !== null) {
        // Why an action is not offered, "" for one that is.
        actions = {};
        for (var name in row.actions) actions[name] = row.actions[name].reason;
    }
    return { id: row.id, revision: row.revision, kind: row.kind, askType: row.askType, asker: row.asker, askedAt: row.askedAt,
        state: row.state, until: row.until, status: row.statusText, text: line.text, more: line.more,
        places: row.links.map(function (link) { return link.kind; }), answer: row.answer, actions: actions };
}

// The room the short rows take of the plugin's status, over all sections:
// about 50 tasks (jarvis.md, the owner's tasks).
var TASK_BYTES = 32 * 1024;

// What the console and the bar read of HELD: the counts, a small value of
// their own, and the list. Open has the room first, then the section on
// show, ON; `hidden` counts what each section leaves out.
function taskStatus(held, on) {
    var sections = taskSections(held);
    var counts = { open: sections.open.length, snoozed: held.snoozed };
    if (held.unsupported) return { counts: counts, list: { kind: "unsupported" } };
    var room = TASK_BYTES;
    var shown = {};
    ["open", on, "answered", "snoozed"].forEach(function (name) {
        if (shown[name] !== undefined) return;
        var rows = [];
        for (var row of sections[name]) {
            var brief = taskShort(row);
            var size = Protocol.bytes(JSON.stringify(brief)) + 1;
            if (size > room) { room = 0; break; }
            room -= size;
            rows.push(brief);
        }
        var view = name === "open" ? "active" : name;
        shown[name] = { read: held.views[view] !== null, rows: rows, hidden: sections[name].length - rows.length };
    });
    return { counts: counts, list: { kind: held.views.active !== null ? "ready" : held.trouble !== null ? "unavailable" : "reading",
        reading: held.reading, settling: held.settling, trouble: held.trouble, older: held.older, sections: shown } };
}

// The task ID at REVISION, or null: another revision is another reading.
function taskAt(held, id, revision) {
    var sections = taskSections(held);
    return sections.open.concat(sections.answered, sections.snoozed)
        .find(function (row) { return row.id === id && row.revision === revision; }) || null;
}
