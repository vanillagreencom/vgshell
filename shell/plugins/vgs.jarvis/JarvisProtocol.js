.pragma library
.import "Session.js" as Session

// Shell produces hello, intent, indicator, shown, requirements-scan, tui-state and reply. Voice confirmation
// is daemon-internal. Daemon produces status/state/devices/echo-cancel/homes/voices/instructions/home-drift/replies/level/audio-fault,
// request, tasks, task-answer, model-fallback, call-notice, voice-renewal, allow, display and transcript. A line excludes its LF.
// A transcript is one speaker's caption segment: partial text grows under
// a rising rev; final closes the segment.
var MAX_LINE_BYTES = 256 * 1024;
var TASK_TERMINALS = ["auto", "tmux", "floating"];
// The manifest's cloudVision options; Policy.recipients judges the same set.
var CLOUD_VISION = ["ask", "allow", "never"];
var MEMORY_NOTES = ["ask", "save"];
// Why a screen reading failed, as backend/Audit.js publishes it: a fixed
// word, or a program and how it ended, never text the program wrote.
// scripts/test-jarvis-history.js holds each word Audit records to these.
var VISION_REASONS = ["outside-turn", "ocr-unavailable", "screenshot-limit", "hyprland-read", "monitor-shape", "monitor-absent",
    "window-absent", "window-shape", "window-hidden", "private-window", "window-off-screen", "region-off-screen", "image-empty",
    "image-size", "mask-failed", "image-bytes", "area-cancelled", "area-shape", "screen-changed", "cancelled", "cleanup",
    "executor-failed", "session-locked", "policy-profile", "turn-taint", "policy-changed", "stale-turn"];
var VISION_ENDS = /^(?:grim|magick|slurp|tesseract)-(?:exit|signal|cancelled|timeout|output-limit|spawn|input)$/;
var TRANSCRIPT_CHARS = Session.TRANSCRIPT_CHARS;
var FORWARD_CHARS = 32768;
// The Voice setting's offers, and the lines of the home's instructions as a
// Settings state carries them: PluginLogic's STATUS_LIST_MAX, STATUS_LABEL_MAX
// and STATUS_TEXT_MAX bound each.
var VOICES_MAX = 64;
// The readings of a home's package drift (backend/Drift.js KINDS): only
// "behind" offers the update.
var HOME_DRIFT = ["none", "checking", "current", "behind", "drift", "pending", "unknown", "kendex-missing", "malformed", "timeout", "failed"];
// The home's two reply choices, communication's Technical and Style, as
// the Jarvis package's `jarvis-env.sh config` prints them: the package
// gives an unset or unlisted value its default, so a reading names one of
// these (.agents/skills/jarvis/scripts/lib/jarvis-env.sh jarvis_load).
var REPLY_TECHNICAL = ["off", "on"];
var REPLY_STYLES = ["concise", "friendly", "fun"];
// What the status judge refuses in a line: SettingValues.CONTROL_OR_SEPARATOR,
// which PluginLogic.isPrintableLine reads. A plugin's published snapshot
// cannot import a core file, so this is a copy, and
// scripts/test-jarvis-protocol.js holds it equal to the judge's.
var STATUS_UNPRINTABLE = /[\u0000-\u001f\u007f-\u009f\u2028\u2029]/;
// What a status row id refuses: TuiArguments' CONTROL_CHARACTER, which
// PluginLogic.statusRowFits reads; a copy for the same reason, held equal
// to its owner's by the same test.
var ROW_ID_UNPRINTABLE = /[\u0000-\u001f\u007f-\u009f]/;

// Requests the daemon sends and the service answers, one reply each. `args`
// lists each argument's type, or "argv" for a command; `data` names the
// reply's data shape. `acts` marks a request that changes the desktop,
// which the service refuses while the session is locked.
// Shell.compositor owns each dispatcher's argument rules.
var REQUESTS = {
    "screen.rules": { args: "capture-rules", data: "none", acts: true },
    "screen.ready": { args: ["text"], data: "none", acts: true },
    "screen.blank": { args: ["text"], data: "none", acts: true },
    "screen.restore": { args: ["text"], data: "none", acts: true },
    "compositor.focusWorkspace": { args: ["text"], data: "none", acts: true },
    "compositor.focusWindow": { args: ["text"], data: "none", acts: true },
    "compositor.moveWindowToWorkspace": { args: ["text", "text"], data: "none", acts: true },
    "compositor.toggleSpecialWorkspace": { args: ["text"], data: "none", acts: true },
    "compositor.closeWindow": { args: ["text"], data: "none", acts: true },
    "compositor.fullscreenWindow": { args: ["text", "text"], data: "none", acts: true },
    "compositor.floatWindow": { args: ["text", "text"], data: "none", acts: true },
    "compositor.moveWindow": { args: ["text", "integer", "integer"], data: "none", acts: true },
    "compositor.resizeWindow": { args: ["text", "integer", "integer"], data: "none", acts: true },
    "compositor.focusMonitor": { args: ["text"], data: "none", acts: true },
    "compositor.moveCursor": { args: ["integer", "integer"], data: "none", acts: true },
    "compositor.hideFromCapture": { args: ["text", "text"], data: "none", acts: true },
    "input.observe": { args: "input-point", data: "input", acts: false },
    "input.keys": { args: "argv", data: "keys", acts: false },
    "compositor.reveal": { args: ["text"], data: "none", acts: true },
    "run.detached": { args: "argv", data: "none", acts: true },
    "desktop.launch": { args: ["text"], data: "entry", acts: true },
    "desktop.list": { args: [], data: "entries", acts: false },
    "tui.run": { args: "task-spec", data: "none", acts: true },
    // The core's dictation recording the local voice takes its final words
    // from (D064). Session admitted the capture that asks for each, so the
    // lock rule for desktop changes does not apply.
    "dictation.start": { args: [], data: "none", acts: false },
    "dictation.state": { args: ["text"], data: "none", acts: false },
    "dictation.stop": { args: [], data: "text", acts: false },
    "dictation.cancel": { args: [], data: "none", acts: false }
};
// Requests awaiting a reply, the plan's bound. The daemon refuses the next.
var MAX_PENDING_REQUESTS = 16;
var TEXT_MAX = 4096;
var ARGV_MAX = 64;
var ANSWER_MAX = 300;
var FIELD_MAX = 128;
var ENTRIES_MAX = 512;
var MEMORY_INBOX_MAX = 64;
var MEMORY_INBOX_BYTES = 128 * 1024;
var MEMORY_TEXT_MAX = 16 * 1024;
var MEMORY_LABELS = ["speech", "desktop", "home", "clipboard", "file", "screen", "web", "command", "agent"];
// Desktop entries stop here, so a list reply stays far below MAX_LINE_BYTES.
var ENTRIES_BYTES = 192 * 1024;
// The Jarvis package's bounds on one page of owner asks (its
// references/owner-asks.md). The daemon walks every page of a view.
var OWNER_ASK_ROWS = 32;
var OWNER_ASK_BYTES = 16 * 1024;
var OWNER_ASK_PLACES = 9;
var OWNER_ASK_VIEWS = ["active", "snoozed", "answered"];
// The console's sections of Owner Tasks.
var OWNER_TASK_SECTIONS = ["open", "answered", "snoozed"];

function instant(value) {
    // Qt's ISO parser reads the fraction as an integer. Keep only the
    // milliseconds Date.parse needs so a longer fraction cannot overflow it.
    return typeof value === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/.test(value)
        && Number.isFinite(Date.parse(value.replace(/(\.\d{3})\d+/, "$1")));
}

// Text another program wrote, with LF as its only control character.
function lines(value) {
    return typeof value === "string" && !/[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/.test(value);
}

// A task and its answer can come from any app. Keep LF in the long texts.
function taskText(value, multiline) {
    if (typeof value !== "string") return value;
    return value.replace(multiline ? /[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/g : /[\u0000-\u001f\u007f-\u009f]/g, " ");
}

// One package row as VGS holds it: every optional field with its default,
// and the metadata VGS does not read left out. An older package names one
// `link` and no `links`; its kind is then unknown.
function ownerTask(row, view) {
    if (!object(row)) fail("shape-owner-ask-row");
    keys(row.askedBy, ["id", "name"], "owner-ask-sender");
    var links = row.links;
    if (links === undefined) {
        links = [];
        if (row.link !== null) {
            keys(row.link, ["label", "url"], "owner-ask-link");
            links = [{ kind: "other", label: row.link.label, url: row.link.url }];
        }
    }
    if (Array.isArray(links)) links = links.map(function (link) {
        keys(link, ["kind", "label", "url"], "owner-ask-link");
        return { kind: link.kind, label: taskText(link.label), url: link.url };
    });
    var answer = null;
    if (row.answer !== undefined) {
        if (!object(row.answer) || typeof row.answer.text !== "string") fail("owner-ask-reply");
        answer = { text: taskText(row.answer.text, true), at: row.answer.at, channel: row.answer.channel === undefined ? "" : row.answer.channel };
    }
    var task = {
        id: row.id, revision: row.revision, kind: row.kind, askType: row.askType === undefined ? "decision" : row.askType,
        title: row.title === undefined ? "" : taskText(row.title), what: taskText(row.what, true),
        summary: row.summary === undefined ? "" : taskText(row.summary, true),
        asker: taskText(row.askedBy.name), askedAt: row.askedAt, state: row.state,
        until: view === "answered" ? null : row.snoozedUntil, statusText: row.statusText === undefined ? "" : taskText(row.statusText),
        links: links, answer: answer, actions: view === "answered" ? null : row.actions
    };
    if (row.waitsOn !== undefined) task.waitsOn = row.waitsOn;
    return task;
}

// The rows of one page of VIEW, as ownerTask writes them. The daemon judges
// what it read and the service what it was sent.
function ownerTasks(rows, view, fromPackage) {
    if (!Array.isArray(rows) || rows.length > OWNER_ASK_ROWS) fail("owner-ask-rows");
    var ids = Object.create(null);
    return rows.map(function (row, index) {
        try {
            if (fromPackage) row = ownerTask(row, view);
            var fields = ["id", "revision", "kind", "askType", "title", "what", "summary", "asker", "askedAt", "state", "until",
                "statusText", "links", "answer", "actions"];
            if (row.waitsOn !== undefined) fields.push("waitsOn");
            keys(row, fields, "owner-ask-row");
            if (!printable(row.id, 1, 128) || ids[row.id] === true || !printable(row.revision, 1, 128)
                    || row.waitsOn !== undefined && row.waitsOn !== "owner" && row.waitsOn !== "asker"
                    || ["jarvis-ask", "tracker-item", "fleet-approval"].indexOf(row.kind) === -1
                    || ["task", "decision"].indexOf(row.askType) === -1
                    || !printable(row.title, 0, 300) || !lines(row.what) || row.what === "" || !lines(row.summary)
                    || !instant(row.askedAt)
                    || (view === "answered" ? ["answered"] : view === "snoozed" ? ["snoozed"] : ["open", "checking"]).indexOf(row.state) === -1
                    || (view === "snoozed" ? !instant(row.until) : row.until !== null)
                    || !printable(row.statusText, 0, 400)) fail("owner-ask-row");
            ids[row.id] = true;
            if (!printable(row.asker, 1, 100)) fail("owner-ask-sender");
            if (!Array.isArray(row.links) || row.links.length > 8) fail("owner-ask-link");
            for (var link of row.links) {
                keys(link, ["kind", "label", "url"], "owner-ask-link");
                if (["slack", "linear", "other"].indexOf(link.kind) === -1 || !printable(link.label, 1, 100)
                        || !printable(link.url, 1, 2048) || !/^https?:\/\/[^\s]+$/.test(link.url)) fail("owner-ask-link");
            }
            if (row.answer === null ? view === "answered" : !lines(row.answer.text) || !instant(row.answer.at)
                    || !printable(row.answer.channel, view === "answered" ? 1 : 0, 40)) fail("owner-ask-reply");
            if (view === "answered") {
                if (row.actions !== null) fail("owner-ask-actions");
                return row;
            }
            keys(row.actions, ["reply", "done", "later"], "owner-ask-actions");
            for (var action of ["reply", "done", "later"]) {
                var offer = row.actions[action];
                keys(offer, ["allowed", "reason"], "owner-ask-offer");
                if (typeof offer.allowed !== "boolean" || !printable(offer.reason, offer.allowed ? 0 : 1, 200)
                        || offer.allowed && offer.reason !== "") fail("owner-ask-offer");
            }
            return row;
        } catch (error) {
            error.row = index + 1;
            throw error;
        }
    });
}

// KEN-6325 sends up to eight source summaries and one overflow summary.
// kendex#8353 names places only alongside those summaries, on a page and
// on the finished read that carries them to the service.
function ownerAsksUnread(value, fields, name) {
    if (object(value) && value.unread !== undefined) {
        fields.push("unread");
        if (value.unreadPlaces !== undefined) fields.push("unreadPlaces");
    }
    keys(value, fields, name);
    if (value.unread === undefined) return;
    var places = value.unreadPlaces;
    for (var list of places === undefined ? [value.unread] : [value.unread, places]) {
        if (!Array.isArray(list) || list.length === 0 || list.length > OWNER_ASK_PLACES) fail("owner-asks-unread");
        if (list === places && new Set(list).size !== list.length) fail("owner-asks-unread");
        for (var source of list) {
            if (typeof source !== "string" || source.length === 0 || Array.from(source).length > (list === places ? 64 : 160)
                    || STATUS_UNPRINTABLE.test(source)) fail("owner-asks-unread");
        }
    }
}

// One page the package answered for VIEW at CURSOR, its rows as ownerTask
// writes them.
function ownerAsksPage(page, view, cursor) {
    var fields = ["v", "homeId", "revision", "observedAt", "activeCount", "snoozedCount", "rows", "nextCursor", "complete"];
    ownerAsksUnread(page, fields, "owner-asks-page");
    if (page.v !== 1 || !printable(page.homeId, 1, 128) || !printable(page.revision, 1, 128)
            || !instant(page.observedAt) || !Number.isSafeInteger(page.activeCount) || page.activeCount < 0
            || !Number.isSafeInteger(page.snoozedCount) || page.snoozedCount < 0
            || !(page.nextCursor === null || printable(page.nextCursor, 1, 200))
            || typeof page.complete !== "boolean" || page.complete !== (page.nextCursor === null)
            || page.nextCursor !== null && page.nextCursor === cursor
            || !Array.isArray(page.rows) || !page.complete && page.rows.length === 0
            || bytes(JSON.stringify(page)) > OWNER_ASK_BYTES) fail("owner-asks-page");
    return Object.assign({}, page, { rows: ownerTasks(page.rows, view, true) });
}

function ownerAskAction(value) {
    keys(value, ["action", "id", "requestId", "expectedRevision", "text", "until"], "owner-ask-action");
    if (["reply", "done", "later"].indexOf(value.action) === -1 || !printable(value.id, 1, 128)
            || !printable(value.requestId, 1, 128) || !printable(value.expectedRevision, 1, 128)
            || typeof value.text !== "string" || value.text.length > 4096
            || /[\x00-\x09\x0b-\x1f\x7f]/.test(value.text)
            || value.action === "reply" && value.text.trim() === ""
            || (value.action === "later" ? !instant(value.until) || value.text !== "" : value.until !== null)) fail("owner-ask-action");
    return value;
}

function ownerAskAnswer(value, action, internal) {
    keys(value, ["v", "requestId", "kind", "state", "cause"], "owner-ask-answer");
    if (value.v !== 1 || !printable(value.requestId, 1, 128) || (internal ? ["accepted", "refused", "unknown", "not-sent"] : ["accepted", "refused"]).indexOf(value.kind) === -1
            || [null, "open", "checking", "snoozed", "closed"].indexOf(value.state) === -1
            || !printable(value.cause, value.kind === "accepted" ? 0 : 1, 200)
            || ["unknown", "not-sent"].indexOf(value.kind) !== -1 && value.state !== null
            || value.kind === "accepted" && (value.cause !== "" || value.state === null
                || action === "done" && value.state !== "checking" || action === "later" && value.state !== "snoozed"
                || action === "reply" && value.state === "closed")) fail("owner-ask-answer");
    return value;
}

// What one read of the owner asks came to. The rows go ahead of it, in
// owner-asks-page messages, and `ready` puts the pages of its `views` in
// place, all of one `revision`. `asked` is a read the owner asked for, `at`
// when it ended, and `older` a package that has no answered view. `kept` is
// a list that changed under each walk of `views`: every list stays as it
// was. `cleared` ends the lists of the home before.
function ownerAsksSnapshot(value) {
    if (!object(value)) fail("owner-asks-snapshot");
    var walked = function (views) {
        return Array.isArray(views) && views[0] === "active"
            && views.every(function (view, index) { return OWNER_ASK_VIEWS.indexOf(view) !== -1 && views.indexOf(view) === index; });
    };
    if (["cleared", "reading", "unsupported"].indexOf(value.kind) !== -1) keys(value, ["kind"], "owner-asks-" + value.kind);
    else if (value.kind === "unavailable") {
        keys(value, ["kind", "reason", "at", "asked"], "owner-asks-unavailable");
        if (["home", "failed"].indexOf(value.reason) === -1 || !instant(value.at) || typeof value.asked !== "boolean") fail("owner-asks-unavailable");
    } else if (value.kind === "kept") {
        keys(value, ["kind", "at", "asked", "views"], "owner-asks-kept");
        if (!instant(value.at) || typeof value.asked !== "boolean" || !walked(value.views)) fail("owner-asks-kept");
    } else if (value.kind === "ready") {
        var fields = ["kind", "at", "asked", "revision", "snoozedCount", "views", "older"];
        ownerAsksUnread(value, fields, "owner-asks-ready");
        if (!instant(value.at) || typeof value.asked !== "boolean" || typeof value.older !== "boolean"
                || !printable(value.revision, 1, 128)
                || !Number.isSafeInteger(value.snoozedCount) || value.snoozedCount < 0 || !walked(value.views))
            fail("owner-asks-ready");
    } else fail("owner-asks-kind");
    return value;
}

function fail(reason) {
    throw new Error("jarvis: protocol=" + reason);
}

// A hello refused for the value of plugin setting KEY.
function settingFail(key) {
    fail("setting-" + key);
}

// The plugin setting whose value a hello refusal's MESSAGE names
// (settingFail), "" for any other refusal.
function refusedSetting(message) {
    var found = /^jarvis: protocol=setting-([A-Za-z][A-Za-z0-9]*)$/.exec(message);
    return found === null ? "" : found[1];
}

function object(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function keys(value, wanted, name) {
    if (!object(value) || Object.keys(value).sort().join(",") !== wanted.slice().sort().join(","))
        fail("shape-" + name);
}

// Count UTF-8 bytes in QML too, where Buffer and TextEncoder are absent.
function bytes(text) {
    var count = 0;
    for (var i = 0; i < text.length; i++) {
        var code = text.charCodeAt(i);
        if (code < 0x80) count++;
        else if (code < 0x800) count += 2;
        else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length
                 && text.charCodeAt(i + 1) >= 0xdc00 && text.charCodeAt(i + 1) <= 0xdfff) {
            count += 4;
            i++;
        } else count += 3;
    }
    return count;
}

function bounded(line) {
    if (bytes(line) > MAX_LINE_BYTES) fail("line-too-long");
}

// Both streaming endpoints call this before retaining an unfinished line.
function feed(tail, chunk) {
    var parts = (tail + chunk).split("\n");
    for (var i = 0; i < parts.length; i++) bounded(parts[i]);
    return { lines: parts.slice(0, -1), tail: parts[parts.length - 1] };
}

function directory(value) {
    return typeof value === "string" && value.length > 1 && value[0] === "/" && !/[\x00-\x1f\x7f]/.test(value);
}

// A selected home as the daemon names it on the wire, homes.current and
// home-drift.home alike, which the service compares: "" for none, or a ~/
// path within the bound Home.resolve admits.
function homeIdentity(value) {
    return typeof value === "string" && (value === "" || /^~\/[^\x00-\x1f\x7f]{1,4096}$/.test(value));
}

function text(value) {
    return typeof value === "string" && value.length >= 1 && value.length <= TEXT_MAX && value.indexOf("\u0000") === -1;
}

function printable(value, min, max) {
    return typeof value === "string" && value.length >= min && value.length <= max && !/[\x00-\x1f\x7f]/.test(value);
}

// One saved Always allow item: a standing grant key (Policy.decide,
// Policy.releaseGrants), a status row id of 1 to 256 characters, and its
// line, of at most Session.GRANT_LINE_MAX: what PluginLogic.statusRowFits
// takes of grantRow's row, so publishing a saved row never fails. MAX is
// that bound, or Infinity for a line that Settings alone shows (savedGrants).
// A forward's key, in the form the Jarvis package checks (forward.py
// STANDING_KEY), also holds the confirmation that saved it, which the
// package compares with each standing record (forward.py saved_standing);
// no other key holds one (D148).
var ALLOW_MAX = 64;
var FORWARD_GRANT = /^fleet\.forward:[0-9a-f]{64}$/;
function grantItem(value, max) {
    var forward = object(value) && typeof value.grant === "string" && FORWARD_GRANT.test(value.grant);
    return object(value) && Object.keys(value).sort().join(",") === (forward ? "confirmation,grant,label" : "grant,label")
        && typeof value.grant === "string" && value.grant.length >= 1 && Array.from(value.grant).length <= 256
        && !ROW_ID_UNPRINTABLE.test(value.grant) && statusLine(value.label, max)
        && (!forward || grantConfirmation(value.confirmation));
}

// ITEM, a saved Always allow item, as its Settings row, its id the key: the
// line's act over the rest, "Run any command" over "In /home/...", with no
// word lost. The row draws its name on one line, which a narrow window or a
// large text cuts at the end, where the receiver stands, and wraps the line
// under it. The act ends at the first "in", "on", "at" or "to", a colon or a
// path, whichever comes first, as Policy.js `standing` and ChainedEngine.js
// `releaseLabel` write it. A line with none of them is the name alone, or
// past PluginLogic.js STATUS_LABEL_MAX, as a hand-edited one, parts between
// two words, or within a word too long. The row's Remove says both parts
// (`namedBySecondary`), since two rows can share an act. A line past
// Session.GRANT_LINE_MAX (savedGrants) loses its middle, so its start and
// its end stay, and its row says that Jarvis asks before a new request: the
// Jarvis package still sends a forward it queued under that row.
var ROW_NAME_MAX = 60;
var GRANT_PARTS = /^([^\/]{1,60}?)(?:: | (?=(?:in|on|at|to(?! files: )) |\/))(.+)$/;
function grantRow(item) {
    var line = item.label;
    var row = { id: item.grant };
    if (line.length > Session.GRANT_LINE_MAX) {
        var half = Session.GRANT_LINE_MAX / 2;
        line = line.slice(0, half - 1).replace(/[\ud800-\udbff]$/, "") + "\u2026" + line.slice(-half).replace(/^[\udc00-\udfff]/, "");
        row.state = { tone: "warning", text: "Jarvis asks before each new request" };
    }
    var parts = GRANT_PARTS.exec(line);
    var act, rest;
    if (parts === null && line.length <= ROW_NAME_MAX) {
        act = line;
    } else if (parts !== null) {
        act = parts[1];
        rest = parts[2].replace(/^(?:in|on|at|to) /, function (word) { return word.charAt(0).toUpperCase() + word.slice(1); });
    } else {
        // A space that ends the line leaves the second part no text.
        var space = line.lastIndexOf(" ", Math.min(ROW_NAME_MAX, line.length - 2));
        var end = space > 0 ? space : /[\ud800-\udbff]/.test(line[ROW_NAME_MAX - 1]) ? ROW_NAME_MAX - 1 : ROW_NAME_MAX;
        act = line.slice(0, end);
        rest = line.slice(space > 0 ? end + 1 : end);
    }
    row.label = act;
    if (rest !== undefined) {
        row.secondary = rest;
        row.namedBySecondary = true;
    }
    row.actions = ["remove"];
    return row;
}

// The Yes a forward's Always allow saved: the start row's own reference and
// time, as the forward record cites them (forward.py REFERENCE, INSTANT),
// and how the user confirmed (forward.py METHODS).
function grantConfirmation(value) {
    return object(value) && Object.keys(value).sort().join(",") === "at,method,ref"
        && typeof value.ref === "string" && /^vgs-audit:[A-Za-z0-9._:@#+\/=-]{1,200}$/.test(value.ref)
        && typeof value.at === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$/.test(value.at)
        && (value.method === "voice" || value.method === "physical");
}

// The well-formed items of the saved alwaysAllow setting, first ALLOW_MAX,
// without a repeated key: the hello carries these, so a hand-edited row
// the judge would refuse never stops the daemon.
function grantList(value) { return grantItems(value, Session.GRANT_LINE_MAX); }

// The same items, then those whose line is past the bound, as a hand-edited
// file holds: the daemon hears none of these, so Jarvis asks. Settings lists
// them, each with its Remove, and a write keeps them as the file has them, all
// within ALLOW_MAX: where the keys in force leave no room, the rest goes.
function savedGrants(value) { return grantItems(grantList(value).concat(Array.isArray(value) ? value : []), Infinity); }

function grantItems(value, max) {
    if (!Array.isArray(value)) return [];
    var seen = {};
    return value.filter(function (item) {
        if (!grantItem(item, max) || Object.prototype.hasOwnProperty.call(seen, item.grant)) return false;
        seen[item.grant] = true;
        return true;
    }).slice(0, ALLOW_MAX).map(function (item) {
        var row = { grant: item.grant, label: item.label };
        if (item.confirmation !== undefined)
            row.confirmation = { ref: item.confirmation.ref, at: item.confirmation.at, method: item.confirmation.method };
        return row;
    });
}

function argv(value) {
    return Array.isArray(value) && value.length >= 1 && value.length <= ARGV_MAX && value.every(text);
}

function requestArgs(kind, args) {
    var rule = REQUESTS[kind].args;
    if (rule === "capture-rules") return Array.isArray(args) && (args[0] === "unset" && args.length === 1
        || args[0] === "set" && typeof args[1] === "string" && /^[0-9a-f]{32}$/.test(args[1])
            && args.slice(2).every(p => printable(p, 1, 1024) && !p.includes(",")) && args.slice(2).join(",").length <= 1024);
    if (rule === "input-point") return Array.isArray(args) && (args.length === 0
        || args.length === 1 && args[0] === "cursor"
        || args.length === 2 && (args.every(Number.isSafeInteger) || args[0] === "text" && text(args[1])));
    if (rule === "task-spec")
        return Array.isArray(args) && args.length === 1 && directory(args[0]);
    if (rule === "argv") return argv(args);
    if (!Array.isArray(args) || args.length !== rule.length) return false;
    if (kind === "dictation.state") return args[0] === "idle" || args[0] === "recording";
    for (var i = 0; i < rule.length; i++)
        if (rule[i] === "text" ? !text(args[i]) : !Number.isSafeInteger(args[i])) return false;
    return true;
}

// The wire form of one desktop entry the service read, or null when an
// entry cannot cross: hidden or unnamed by a printable id. A launch reply
// adds `terminal`, since a terminal entry's window carries the terminal's
// class; a list reply omits it.
function desktopEntry(entry, withTerminal) {
    if (entry === null || typeof entry !== "object" || entry.noDisplay === true) return null;
    if (!printable(entry.id, 1, FIELD_MAX)) return null;
    var value = { id: entry.id, name: String(entry.name || "").replace(/[\x00-\x1f\x7f]/g, " ").slice(0, FIELD_MAX),
        startupClass: String(entry.startupClass || "").replace(/[\x00-\x1f\x7f]/g, " ").slice(0, FIELD_MAX) };
    if (withTerminal) value.terminal = entry.terminal === true;
    return value;
}

// The list reply's data from every entry the service read: sorted by id,
// bounded by ENTRIES_MAX and ENTRIES_BYTES; `complete` says none was cut.
function desktopEntries(entries) {
    var values = entries.map(function (entry) { return desktopEntry(entry, false); })
        .filter(function (entry) { return entry !== null; })
        .sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
    var kept = [];
    var size = 0;
    for (var i = 0; i < values.length && kept.length < ENTRIES_MAX; i++) {
        size += bytes(JSON.stringify(values[i])) + 1;
        if (size > ENTRIES_BYTES) break;
        kept.push(values[i]);
    }
    return { entries: kept, complete: kept.length === values.length };
}

// The service's answer to KIND before any capability runs: a keyed refusal
// for a request that changes the desktop while the session is locked, else
// "". Policy judged the lock when the action started; a lock observed since
// stops the requests that remain. A lock also ends the screen task that hid
// a window from captures, so a locked session still takes that back.
function lockedRefusal(kind, locked, args = []) {
    if (kind === "screen.rules" && args[0] === "unset") return "";
    if (kind === "compositor.hideFromCapture" && args[1] === "unset") return "";
    return locked !== false && REQUESTS[kind].acts ? "refused: locked" : "";
}

// A shell call's answer as the reply carries it: one printable line.
function answer(value) {
    var line = String(value).replace(/[\x00-\x1f\x7f]/g, " ").slice(0, ANSWER_MAX);
    return line === "" ? "refused: answer=empty" : line;
}

function entryShape(value, withTerminal) {
    keys(value, withTerminal ? ["id", "name", "startupClass", "terminal"] : ["id", "name", "startupClass"], "entry");
    if (!printable(value.id, 1, FIELD_MAX) || !printable(value.name, 0, FIELD_MAX)
            || !printable(value.startupClass, 0, FIELD_MAX)) fail("entry");
    if (withTerminal && typeof value.terminal !== "boolean") fail("entry");
}

function replyData(message) {
    var shape = REQUESTS[message.kind].data;
    if (shape === "none" || message.answer !== "ok") {
        if (message.data !== null) fail("reply-data");
        return;
    }
    if (shape === "entry") {
        entryShape(message.data, true);
        return;
    }
    // The words voxtype wrote, "" for a recording it heard nothing in.
    if (shape === "text") {
        keys(message.data, ["text"], "dictation-text");
        if (typeof message.data.text !== "string" || message.data.text.length > TEXT_MAX
                || message.data.text.indexOf("\u0000") !== -1) fail("dictation-text");
        return;
    }
    if (shape === "input" || shape === "keys") {
        if (!object(message.data) || message.data.ok !== true) fail("input-reply");
        if (shape === "input") {
            keys(message.data, ["ok", "target", "cursor"], "input");
            var target = message.data.target;
            if (!object(target) || ["application", "terminal", "vgs", "lock", "polkit"].indexOf(target.kind) === -1
                    || !printable(target.id, 1, TEXT_MAX) || !object(message.data.cursor)
                    || !Number.isFinite(message.data.cursor.x) || !Number.isFinite(message.data.cursor.y)) fail("input-reply");
        } else {
            keys(message.data, ["ok", "keys", "translation", "effective"], "resolved-keys");
            if (!Array.isArray(message.data.keys) || message.data.keys.length < 1 || message.data.keys.length > ARGV_MAX
                    || !Array.isArray(message.data.effective) || !Array.isArray(message.data.translation)
                    || message.data.translation.length !== message.data.keys.length) fail("input-reply");
            for (var key of message.data.keys.concat(message.data.translation)) {
                keys(key, ["modifiers", "keycode", "keysym", "codepoint"], "resolved-key");
                if (!Array.isArray(key.modifiers) || !key.modifiers.every(text) || !Number.isSafeInteger(key.keycode)
                        || key.keycode < 8 || !text(key.keysym) || !Number.isSafeInteger(key.codepoint)
                        || key.codepoint < 0 || key.codepoint > 0x10ffff
                        || key.codepoint >= 0xd800 && key.codepoint <= 0xdfff) fail("input-reply");
            }
            if (!message.data.effective.every(text)) fail("input-reply");
        }
        return;
    }
    keys(message.data, ["entries", "complete"], "entries");
    if (!Array.isArray(message.data.entries) || message.data.entries.length > ENTRIES_MAX
            || typeof message.data.complete !== "boolean") fail("reply-data");
    var seen = {};
    for (var entry of message.data.entries) {
        entryShape(entry, false);
        if (Object.prototype.hasOwnProperty.call(seen, entry.id)) fail("entry-duplicate");
        Object.defineProperty(seen, entry.id, { value: true });
    }
}

// Tasks.js's task id rule, judged again on the wire before any record read.
function taskId(value) {
    return typeof value === "string" && /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$/.test(value);
}

function approvalId(value) {
    return typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(value);
}

function hash(value) {
    return typeof value === "string" && /^[0-9a-f]{64}$/.test(value);
}

function memoryInboxId(value) {
    return typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(value);
}

function memoryTarget(value) {
    return typeof value === "string" && /^(?!inbox\/)(?=[^\u0000-\u001f\u007f]{1,255}$)(?:[^./][^/]*\/)*[^./][^/]*\.md$/.test(value);
}

function memoryText(value) {
    return typeof value === "string" && bytes(value) <= MEMORY_TEXT_MAX && value.indexOf("\u0000") === -1;
}

function memoryLabels(value) {
    return Array.isArray(value) && value.length >= 1 && value.length <= MEMORY_LABELS.length
        && value.every(function (label) { return MEMORY_LABELS.indexOf(label) !== -1; })
        && value.filter(function (label, index) { return value.indexOf(label) === index; }).length === value.length;
}

function memoryEntry(value) {
    keys(value, ["id", "target", "kind", "title", "labels", "text", "hash", "problem"], "memory-entry");
    if (!memoryInboxId(value.id) || !memoryTarget(value.target) || ["propose", "replace"].indexOf(value.kind) === -1
            || !printable(value.title, 1, FIELD_MAX) || !memoryLabels(value.labels) || !memoryText(value.text)
            || !hash(value.hash) || !/^(|exists|conflict|link|secret|hash|bootstrap|write)$/.test(value.problem)) fail("memory-entry");
}

function memoryEntryAccepted(value) {
    try {
        memoryEntry(value);
        return true;
    } catch (error) { return false; }
}

function memoryInboxEntries(values) {
    if (!Array.isArray(values)) return [];
    var kept = [];
    var size = 0;
    for (var entry of values) {
        if (!memoryEntryAccepted(entry)) continue;
        var next = bytes(JSON.stringify(entry)) + 1;
        if (kept.length === MEMORY_INBOX_MAX || size + next > MEMORY_INBOX_BYTES) break;
        kept.push(entry);
        size += next;
    }
    return kept;
}

// The engine's failing setup steps (ChainedEngine select): at most one keyed
// cause per step, the home folder, then speech, then brain; none while the
// engine is ready. The home step's cause is the folder's own, `home=`, or
// its text's, `guidance=`.
var SETUP_STEPS = ["home", "speech", "brain"];
var SETUP_CAUSE_STEPS = { home: "home", guidance: "home", speech: "speech", brain: "brain" };
function setupCauses(value) {
    if (!Array.isArray(value)) return false;
    var last = -1;
    for (var i = 0; i < value.length; i++) {
        var match = typeof value[i] === "string" ? /^([a-z]+)=[a-z0-9-]{1,60}$/.exec(value[i]) : null;
        var step = match === null || !Object.prototype.hasOwnProperty.call(SETUP_CAUSE_STEPS, match[1]) ? -1
            : SETUP_STEPS.indexOf(SETUP_CAUSE_STEPS[match[1]]);
        if (step <= last) return false;
        last = step;
    }
    return true;
}
// The home texts over their size budget, and the voice rules file a home
// names but Jarvis does not load (Guidance.compose's overBudget): cautions,
// which hold no step, in this order, each at most once.
var SETUP_CAUTIONS = ["guidance=persona-over-budget", "guidance=agents-over-budget", "guidance=voice-rules-over-budget",
    "guidance=voice-rules-twice", "guidance=voice-rules-name", "guidance=voice-rules-missing", "guidance=voice-rules-link",
    "guidance=skills-over-budget", "guidance=memory-over-budget", "guidance=start-over-budget"];
function setupCautions(cautions) {
    if (!Array.isArray(cautions)) return false;
    var last = -1;
    for (var i = 0; i < cautions.length; i++) {
        var at = SETUP_CAUTIONS.indexOf(cautions[i]);
        if (at <= last) return false;
        last = at;
    }
    return true;
}

// Whether VALUE is a line a status value may carry, of 1 to MAX characters.
function statusLine(value, max) {
    return typeof value === "string" && value.length >= 1 && value.length <= max && !STATUS_UNPRINTABLE.test(value);
}

// The main's host as the Jarvis package names it, "" where no host is
// read; the wire holds it to one line of at most 512 characters.
function reachHost(value) {
    return typeof value === "string" && /^[^\x00-\x1f\x7f]{0,512}$/.test(value);
}

// What keeps the role unread (Satellite.js): a block of the home's session
// command (SessionCommand.place), a package older than the satellite
// contract, which lacks its verbs, or one that did not answer as expected.
var MAIN_REACH_UNAVAILABLE = ["no-home", "package", "not-set-up", "home-link", "home-kind", "home-unreadable", "package-old", "package-unread"];

// The `main-reach` message's reading of this computer's role and the main
// Jarvis (Satellite.js), from the Jarvis package's own setting: this
// computer is the main; a satellite whose package names the main's host,
// whether the package last reached it (null before its first check), when
// it last checked, as the package's ISO 8601 UTC time or null, and the
// cause Chat's forwarding line names, which for "package-old" and
// "forward-confirm-invalid" is the package's forward confirmation mode
// (Satellite.js confirmCause); or the role unread and why.
function mainReach(value) {
    if (!object(value)) return false;
    if (value.kind === "main") return Object.keys(value).length === 1;
    if (!reachHost(value.host)) return false;
    if (value.kind === "unavailable")
        return Object.keys(value).sort().join(",") === "cause,host,kind" && MAIN_REACH_UNAVAILABLE.indexOf(value.cause) !== -1;
    return value.kind === "satellite" && Object.keys(value).sort().join(",") === "cause,checkedAt,host,kind,reachable"
        && [true, false, null].indexOf(value.reachable) !== -1
        && ["", "main-unreachable", "setting-invalid", "package-old", "forward-confirm-invalid"].indexOf(value.cause) !== -1
        && (value.checkedAt === null || typeof value.checkedAt === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(value.checkedAt));
}

function replyChoice(key, value) {
    return key === "technical" ? REPLY_TECHNICAL.indexOf(value) !== -1 : key === "style" && REPLY_STYLES.indexOf(value) !== -1;
}

// The `replies` message's reading of the selected home's reply choices
// (backend/Replies.js): none while no home is read, reading while the
// package's answer is awaited, the two choices it read, or unread when
// the package did not answer with them.
function replies(value) {
    if (!object(value)) return false;
    if (value.kind === "read")
        return Object.keys(value).sort().join(",") === "kind,style,technical"
            && REPLY_TECHNICAL.indexOf(value.technical) !== -1 && REPLY_STYLES.indexOf(value.style) !== -1;
    return Object.keys(value).length === 1 && ["none", "reading", "unread"].indexOf(value.kind) !== -1;
}

function replyWrite(value) {
    if (!object(value) || ["technical", "style"].indexOf(value.key) === -1) return false;
    var fields = Object.keys(value).sort().join(",");
    if (value.kind === "saving") return fields === "key,kind";
    if (value.kind === "saved") return fields === "key,kind,layer,value,written"
        && replyChoice(value.key, value.written) && replyChoice(value.key, value.value)
        && ["private-file", "nested-settings", "root-settings", "template-default"].indexOf(value.layer) !== -1;
    return value.kind === "refused" && fields === "cause,key,kind"
        && ["not-declared", "not-allowed", "credential", "contested", "unread", "write", "unread-after-write",
            "unknown", "unavailable", "locked", "main-only", "unsupported", "timeout", "output-limit", "interrupted"]
            .indexOf(value.cause) !== -1;
}

// ScreenTask publishes a name alone until it has a display. Only screen.show
// binds that display to a turn and gives the overlay an ending report.
function screenTask(task) {
    if (task === null) return;
    if (!object(task) || !printable(task.name, 1, 60) || task.sharedWith !== "OpenAI"
            || ["starting", "working", "ending"].indexOf(task.phase) === -1) fail("screen-task");
    var fields = ["name", "phase", "sharedWith"];
    if (task.op !== undefined) {
        fields.push("op", "monitor");
        if (!Number.isSafeInteger(task.op) || task.op < 1 || !printable(task.monitor, 1, FIELD_MAX)) fail("screen-task");
    }
    if (task.marks !== undefined) {
        fields.push("marks", "size", "inset");
        if (task.op === undefined || task.phase !== "ending" || !Array.isArray(task.marks)
                || task.marks.length < 1 || task.marks.length > 2
                || ![task.size, task.inset].every(pair => Array.isArray(pair) && pair.length === 2
                    && pair.every(n => Number.isSafeInteger(n) && n >= 0))) fail("screen-marks");
        for (var box of task.marks) {
            keys(box, ["x", "y", "w", "h"], "screen-mark");
            if (![box.x, box.y, box.w, box.h].every(Number.isSafeInteger)
                    || box.x < 0 || box.y < 0 || box.w < 1 || box.h < 1
                    || box.x + box.w > task.size[0] || box.y + box.h > task.size[1]) fail("screen-marks");
        }
    }
    keys(task, fields, "screen-task");
}

function forwardKey(value) {
    return typeof value === "string" && /^forward-[a-f0-9]{64}$/.test(value);
}

// Return the judged message, or throw a keyed protocol error.
function accept(line, direction) {
    if (typeof line !== "string") fail("line-not-string");
    bounded(line);
    var message;
    try { message = JSON.parse(line); } catch (error) { fail("json"); }
    if (!object(message)) fail("object");
    if (message.v !== 1) fail("version");
    if (typeof message.gen !== "number" || !Number.isSafeInteger(message.gen) || message.gen < 0)
        fail("generation");
    if (direction !== "shell" && direction !== "daemon") fail("direction");
    switch (message.type) {
    case "hello":
        if (direction !== "shell") fail("direction-hello");
        keys(message, ["v", "type", "gen", "settings", "directories", "revision", "locked", "keys"], "hello");
        keys(message.settings, ["holdToTalk", "sounds", "microphone", "speaker", "brain", "model", "effort", "fallbacks", "taskTerminal", "safetyLevel", "cloudVision", "memoryNotes", "privateWindows", "voiceProvider", "voiceAccount", "voice", "clonedVoice", "home", "dictation", "weeklyOpenaiCap", "alwaysAllow",
            "skydive", "skydiveDisplays"], "settings");
        // A settings value the hello refuses names its plugin setting
        // (settingFail), so the service can name the setting to fix;
        // `sounds` and `dictation` are the service's own readings.
        if (!Array.isArray(message.settings.alwaysAllow) || message.settings.alwaysAllow.length > ALLOW_MAX
                || JSON.stringify(grantList(message.settings.alwaysAllow)) !== JSON.stringify(message.settings.alwaysAllow)) settingFail("alwaysAllow");
        if (typeof message.settings.weeklyOpenaiCap !== "number" || !Number.isFinite(message.settings.weeklyOpenaiCap)
                || message.settings.weeklyOpenaiCap < 0 || message.settings.weeklyOpenaiCap > 10000) settingFail("weeklyOpenaiCap");
        if (!["local", "realtime", "gemini", "elevenlabs"].includes(message.settings.voiceProvider)) settingFail("voiceProvider");
        if (typeof message.settings.voiceAccount !== "string" || !/^[^\x00-\x1f\x7f]{0,200}$/.test(message.settings.voiceAccount)) settingFail("voiceAccount");
        if (!printable(message.settings.voice, 0, 200)) settingFail("voice");
        if (typeof message.settings.sounds !== "boolean") fail("sounds");
        if (typeof message.settings.clonedVoice !== "boolean") settingFail("clonedVoice");
        // The service's cause while the core's dictation recording cannot
        // start (SetupGate.dictationCause), "" while it can.
        if (typeof message.settings.dictation !== "string"
                || !/^(|speech=dictation-[a-z-]{1,40})$/.test(message.settings.dictation)) fail("dictation-setting");
        if (typeof message.settings.brain !== "string") settingFail("brain");
        // The service's choice for the selected sign-in, each "" for its
        // program's own. A harness brain judges both before its argv.
        if (typeof message.settings.model !== "string") settingFail("model");
        if (typeof message.settings.effort !== "string") settingFail("effort");
        if (!Array.isArray(message.settings.fallbacks)) settingFail("fallbacks");
        // An item of the manifest's `fallbacks` list: its `items` fields and
        // the `name` the core's list type gives every item
        // (Pads.listValueError). scripts/test-jarvis-protocol.js derives
        // these fields from the manifest.
        for (var fallback of message.settings.fallbacks) {
            if (!object(fallback) || Object.keys(fallback).sort().join(",") !== "brain,model,name"
                    || typeof fallback.name !== "string" || typeof fallback.brain !== "string" || typeof fallback.model !== "string")
                settingFail("fallbacks");
        }
        if (typeof message.settings.holdToTalk !== "boolean") settingFail("holdToTalk");
        if (TASK_TERMINALS.indexOf(message.settings.taskTerminal) === -1) settingFail("taskTerminal");
        if (["cautious", "standard", "trusted"].indexOf(message.settings.safetyLevel) === -1) settingFail("safetyLevel");
        if (CLOUD_VISION.indexOf(message.settings.cloudVision) === -1) settingFail("cloudVision");
        if (typeof message.settings.skydive !== "boolean") settingFail("skydive");
        if (["focused", "all"].indexOf(message.settings.skydiveDisplays) === -1) settingFail("skydiveDisplays");
        if (MEMORY_NOTES.indexOf(message.settings.memoryNotes) === -1) settingFail("memoryNotes");
        if (typeof message.settings.privateWindows !== "string"
                || !/^[^\x00-\x1f\x7f]{0,1024}$/.test(message.settings.privateWindows)) settingFail("privateWindows");
        // Home.js judges the folder the text names; the wire bounds the text.
        if (typeof message.settings.home !== "string"
                || !/^[^\x00-\x1f\x7f]{0,4096}$/.test(message.settings.home)) settingFail("home");
        for (var setting of ["microphone", "speaker"])
            if (typeof message.settings[setting] !== "string"
                    || !/^[^\x00-\x1f\x7f]{0,200}$/.test(message.settings[setting])) settingFail(setting);
        keys(message.keys, ["talk", "voice-mute", "stop", "confirm", "confirm-always", "deny", "console"], "keys");
        for (var shortcut of Object.keys(message.keys)) {
            var key = message.keys[shortcut];
            // The core shortcut provider owns normalization and conflicts.
            if (key !== null && (typeof key !== "string" || key.length === 0))
                fail("key-" + shortcut);
        }
        keys(message.directories, ["state", "data", "runtime"], "directories");
        for (var name of Object.keys(message.directories))
            if (!directory(message.directories[name])) fail("directory-" + name);
        if (typeof message.locked !== "boolean") fail("lock");
        break;
    case "screen-reloaded":
        if (direction !== "shell") fail("direction-screen-reloaded");
        keys(message, ["v", "type", "gen", "revision"], "screen-reloaded");
        break;
    case "requirements-scan":
        if (direction !== "shell") fail("direction-requirements-scan");
        keys(message, ["v", "type", "gen", "revision", "scan"], "requirements-scan");
        if (!Number.isSafeInteger(message.scan) || message.scan < 0) fail("requirements-scan");
        break;
    case "intent":
        if (direction !== "shell") fail("direction-intent");
        var fields = ["v", "type", "gen", "revision", "intent"];
        // A No from the displayed question carries the digest and source.
        // Losing the card sends a plain cancel and withdraws it.
        var no = message.intent === "cancel" && message.source !== undefined;
        if (message.intent === "confirm" || message.intent === "always" || no) {
            keys(message, fields.concat(["id", "digest", message.intent === "always" ? "always" : "source"]), message.intent);
            if (!approvalId(message.id)) fail("approval-id");
            if (!hash(message.digest)) fail("approval-digest");
            if (message.intent === "always") { if (typeof message.always !== "boolean") fail("always"); }
            else if (message.source !== "button" && message.source !== "key") fail("approval-source");
        } else if (message.intent === "cancel") {
            keys(message, fields.concat(["id"]), "cancel");
            if (!approvalId(message.id)) fail("approval-id");
        } else if (message.intent === "memory-confirm" || message.intent === "memory-discard") {
            keys(message, fields.concat(["id", "hash"]), "memory-intent");
            if (!memoryInboxId(message.id) || !hash(message.hash)) fail("memory-intent");
        } else if (message.intent === "reply-set") {
            keys(message, fields.concat(["home", "key", "value"]), "reply-set");
            if (!homeIdentity(message.home) || message.home === "" || !replyChoice(message.key, message.value)) fail("reply-set");
        } else if (message.intent === "task-respond") {
            keys(message, fields.concat(["task", "prompt", "answer"]), "task-respond");
            if (!taskId(message.task) || !approvalId(message.prompt)) fail("task-prompt-id");
            var response = message.answer;
            if (!object(response) || response.v !== 1) fail("task-response");
            if (response.kind === "reply") {
                keys(response, ["v", "kind", "text"], "task-response");
                if (typeof response.text !== "string" || response.text.trim() === "" || response.text.length > 4096
                        || /[\x00-\x09\x0b-\x1f\x7f]/.test(response.text)) fail("task-response");
            } else {
                keys(response, ["v", "kind"], "task-response");
                if (["allow", "deny"].indexOf(response.kind) === -1) fail("task-response");
            }
        } else if (message.intent === "task-stop" || message.intent === "task-open") {
            keys(message, fields.concat(["task"]), message.intent);
            if (!taskId(message.task)) fail("task-id");
        } else if (message.intent === "owner-ask-action") {
            keys(message, fields.concat(["request"]), "owner-ask-intent");
            ownerAskAction(message.request);
        } else if (message.intent === "owner-asks-section") {
            keys(message, fields.concat(["section"]), "owner-asks-section");
            if (OWNER_TASK_SECTIONS.indexOf(message.section) === -1) fail("owner-asks-section");
        } else if (message.intent === "say") {
            keys(message, fields.concat(["text"]), "say");
            // Typed messages can contain line feeds. Keep every other wire
            // field's single-line contract; this replacement preserves length.
            if (typeof message.text !== "string" || !printable(message.text.replace(/\n/g, " "), 1, TRANSCRIPT_CHARS) || message.text.trim() === "") fail("say-text");
        } else if (message.intent === "preview") {
            // A preview of one offer of the Voice list, beside its speaker
            // button; the engine plays it only if its voice offers it.
            keys(message, fields.concat(["voice"]), "preview");
            if (!printable(message.voice, 1, 128)) fail("preview-voice");
        } else if (message.intent === "talk-cancel") {
            keys(message, fields, "talk-cancel");
        } else {
            keys(message, fields, "intent");
            if (["talk-down", "talk-up", "voice-mute", "hide", "show", "send", "stop", "close", "new-conversation", "voice-check", "owner-asks-refresh", "home-drift", "main-host-read", "console-shown", "console-hidden"].indexOf(message.intent) === -1) fail("intent");
        }
        break;
    case "shown":
        if (direction !== "shell") fail("direction-shown");
        keys(message, ["v", "type", "gen", "revision", "id"], "shown");
        if (!approvalId(message.id)) fail("approval-id");
        break;
    case "request":
        if (direction !== "daemon") fail("direction-request");
        keys(message, ["v", "type", "gen", "revision", "id", "kind", "args"], "request");
        if (!Number.isSafeInteger(message.id) || message.id < 1) fail("request-id");
        if (typeof message.kind !== "string" || !Object.prototype.hasOwnProperty.call(REQUESTS, message.kind))
            fail("request-kind");
        if (!requestArgs(message.kind, message.args)) fail("request-args");
        break;
    case "reply":
        if (direction !== "shell") fail("direction-reply");
        keys(message, ["v", "type", "gen", "revision", "id", "kind", "answer", "data"], "reply");
        if (!Number.isSafeInteger(message.id) || message.id < 1) fail("request-id");
        if (typeof message.kind !== "string" || !Object.prototype.hasOwnProperty.call(REQUESTS, message.kind))
            fail("request-kind");
        if (!printable(message.answer, 1, ANSWER_MAX)) fail("reply-answer");
        replyData(message);
        break;
    // From the shell, a local voice setup run starts (`running` true) or
    // ended; from the daemon, with no field, the answer to a start once the
    // local speech sidecar has exited, so its shared hold on the setup lock
    // is gone (ChainedEngine localSetup).
    case "local-setup":
        if (direction === "shell") {
            keys(message, ["v", "type", "gen", "revision", "running"], "local-setup");
            if (typeof message.running !== "boolean") fail("local-setup-running");
        } else keys(message, ["v", "type", "gen", "revision"], "local-setup");
        break;
    case "tui-state":
        if (direction !== "shell") fail("direction-tui-state");
        keys(message, ["v", "type", "gen", "revision", "name", "running"], "tui-state");
        if (message.name !== "task") fail("tui-name");
        if (typeof message.running !== "boolean") fail("tui-running");
        break;
    case "tasks":
        if (direction !== "daemon") fail("direction-tasks");
        keys(message, ["v", "type", "gen", "revision", "count"], "tasks");
        if (!Number.isSafeInteger(message.count) || message.count < 0) fail("task-count");
        break;
    case "owner-asks":
        if (direction !== "daemon") fail("direction-owner-asks");
        keys(message, ["v", "type", "gen", "revision", "snapshot"], "owner-asks");
        ownerAsksSnapshot(message.snapshot);
        break;
    // One page of a walk of VIEW, `first` when the walk starts there.
    case "owner-asks-page":
        if (direction !== "daemon") fail("direction-owner-asks-page");
        keys(message, ["v", "type", "gen", "revision", "view", "first", "rows"], "owner-asks-page");
        if (OWNER_ASK_VIEWS.indexOf(message.view) === -1 || typeof message.first !== "boolean") fail("owner-asks-page");
        ownerTasks(message.rows, message.view);
        break;
    case "owner-ask-answer":
        if (direction !== "daemon") fail("direction-owner-ask-answer");
        keys(message, ["v", "type", "gen", "revision", "result"], "owner-ask-answer");
        ownerAskAnswer(message.result, null, true);
        break;
    case "main-reach":
        if (direction !== "daemon") fail("direction-main-reach");
        keys(message, ["v", "type", "gen", "revision", "home", "reach"], "main-reach");
        if (!printable(message.home, 0, 4096)) fail("main-reach-home");
        if (!mainReach(message.reach)) fail("main-reach");
        break;
    case "task-list":
        if (direction !== "daemon") fail("direction-task-list");
        keys(message, ["v", "type", "gen", "revision", "rows"], "task-list");
        if (!Array.isArray(message.rows) || message.rows.length > 16) fail("task-list");
        for (var row of message.rows) {
            keys(row, ["id", "goal", "agent", "state", "failure", "createdAt", "endedAt"], "task-row");
            if (!taskId(row.id) || !printable(row.goal, 1, 200) || !printable(row.agent, 1, FIELD_MAX)
                    || ["noisy", "stopped", "lost", "failed", "reported-failed", "reported-ok", "exited", "starting", "waiting", "working"].indexOf(row.state) === -1
                    || !(row.failure === null || printable(row.failure, 1, FIELD_MAX) || Number.isSafeInteger(row.failure) && row.failure !== 0)
                    || !Number.isSafeInteger(row.createdAt) || row.createdAt < 0
                    || !(row.endedAt === null || Number.isSafeInteger(row.endedAt) && row.endedAt >= 0)) fail("task-row");
        }
        break;
    case "audit-failures":
        if (direction !== "daemon") fail("direction-audit-failures");
        keys(message, ["v", "type", "gen", "revision", "rows"], "audit-failures");
        if (!Array.isArray(message.rows) || message.rows.length > 20) fail("audit-failures");
        for (var row of message.rows) {
            // A conversation fault's row: Audit's head word, or a refused
            // Codex feature or catalog key with its name, status and words.
            if (object(row) && row.kind === "fault") {
                keys(row, ["time", "kind", "cause", "status", "category", "action"], "audit-fault");
                if (typeof row.time !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(row.time)
                        || typeof row.cause !== "string" || !/^[a-z-]+=[a-z0-9-]{1,60}$/.test(row.cause)
                            && !/^brain=codex-(?:feature|catalog) name=[A-Za-z0-9_-]{1,64}$/.test(row.cause)
                        || !(row.status === null || Number.isSafeInteger(row.status) && row.status >= 100 && row.status <= 599)
                        || ["connection", "reply-cut", "service", "app-stopped", "account", "model", "setup", "other", "voice", "audio", "slow", "dictation"].indexOf(row.category) === -1
                        || ["restarted", "stopped"].indexOf(row.action) === -1) fail("audit-fault");
                continue;
            }
            keys(row, ["time", "tool", "effect", "decision", "outcome", "refusal", "cause"], "audit-row");
            if (typeof row.time !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(row.time)
                    || !printable(row.tool, 1, FIELD_MAX)
                    || !(row.effect === null || ["read", "reversible", "input", "persistent", "exec", "external", "destructive"].indexOf(row.effect) !== -1)
                    || ["allow", "confirm", "refuse", "send", "ask", "withhold"].indexOf(row.decision) === -1
                    || ["pending", "completed", "failed", "unknown", "cancelled"].indexOf(row.outcome) === -1
                    || (["refuse", "withhold"].indexOf(row.decision) === -1 && ["failed", "unknown"].indexOf(row.outcome) === -1)
                    || !(row.refusal === null || row.tool === "release"
                        && ["expired", "no-hold", "identity", "source", "early", "voice-physical", "voice-timing"].includes(row.refusal)
                        || row.tool !== "release" && row.decision === "refuse" && typeof row.refusal === "string"
                            && /^[a-z][a-z0-9-]{0,59}$/.test(row.refusal))
                    || !(row.cause === null || ["key-refused", "voice-stopped"].indexOf(row.cause) !== -1
                        || row.tool.indexOf("vision.") === 0 && row.outcome === "failed"
                            && (VISION_REASONS.indexOf(row.cause) !== -1 || VISION_ENDS.test(row.cause)))) fail("audit-row");
        }
        break;
    case "input-ready":
        if (direction !== "daemon") fail("direction-input-ready");
        keys(message, ["v", "type", "gen", "revision", "commands"], "input-ready");
        if (!Array.isArray(message.commands) || !message.commands.every(command => ["wtype", "wlrctl", "ydotool"].indexOf(command) !== -1)) fail("input-commands");
        break;
    case "shell-status":
        if (direction !== "daemon") fail("direction-shell-status");
        keys(message, ["v", "type", "gen", "revision", "availability"], "shell-status");
        var availability = message.availability;
        if (!object(availability) || ["checking", "available", "unavailable"].indexOf(availability.kind) === -1)
            fail("shell-availability");
        keys(availability, availability.kind === "unavailable" ? ["kind", "reason"] : ["kind"], "shell-availability");
        if (availability.kind === "unavailable" && !printable(availability.reason, 1, FIELD_MAX))
            fail("shell-reason");
        break;
    case "memory":
        if (direction !== "daemon") fail("direction-memory");
        keys(message, ["v", "type", "gen", "revision", "cause"], "memory");
        if (message.cause !== "memory=sqlite") fail("memory-cause");
        break;
    case "memory-inbox":
        if (direction !== "daemon") fail("direction-memory-inbox");
        keys(message, ["v", "type", "gen", "revision", "entries"], "memory-inbox");
        if (!Array.isArray(message.entries) || message.entries.length > MEMORY_INBOX_MAX
                || bytes(JSON.stringify(message.entries)) > MEMORY_INBOX_BYTES) fail("memory-inbox");
        for (var entry of message.entries) memoryEntry(entry);
        break;
    // The running screen task, null for none (ScreenTask.js).
    case "screen-task":
        if (direction !== "daemon") fail("direction-screen-task");
        keys(message, ["v", "type", "gen", "revision", "screenTask"], "screen-task");
        screenTask(message.screenTask);
        break;
    case "task-prompts":
        if (direction !== "daemon") fail("direction-task-prompts");
        keys(message, ["v", "type", "gen", "revision", "prompts"], "task-prompts");
        if (!Array.isArray(message.prompts) || message.prompts.length > 32) fail("task-prompts");
        for (var prompt of message.prompts) {
            keys(prompt, ["v", "id", "task", "kind", "tool", "text", "at", "deadline"], "task-prompt");
            if (prompt.v !== 1 || !taskId(prompt.task) || !approvalId(prompt.id)
                    || ["permission", "question"].indexOf(prompt.kind) === -1
                    || (prompt.kind === "permission" ? typeof prompt.tool !== "string"
                        || !/^[A-Za-z0-9_.:-]{1,128}$/.test(prompt.tool) : prompt.tool !== null)
                    || typeof prompt.text !== "string" || prompt.text.length > 4096
                    || /[\x00-\x09\x0b-\x1f\x7f]/.test(prompt.text)
                    || !Number.isSafeInteger(prompt.at) || !Number.isSafeInteger(prompt.deadline)
                    || prompt.deadline <= prompt.at) fail("task-prompt");
        }
        break;
    case "task-response":
        if (direction !== "daemon") fail("direction-task-response");
        keys(message, ["v", "type", "gen", "revision", "task", "prompt", "answer"], "task-response");
        if (!taskId(message.task) || !approvalId(message.prompt)) fail("task-prompt-id");
        if (typeof message.answer !== "string" || !/^[a-z][a-z-]{0,39}$/.test(message.answer)) fail("task-response");
        break;
    case "task-answer":
        if (direction !== "daemon") fail("direction-task-answer");
        keys(message, ["v", "type", "gen", "revision", "task", "answer"], "task-answer");
        if (!taskId(message.task)) fail("answer-task-id");
        if (typeof message.answer !== "string" || !/^[a-z][a-z-]{0,39}$/.test(message.answer)) fail("task-answer");
        break;
    case "task-open":
        if (direction !== "daemon") fail("direction-task-open");
        keys(message, ["v", "type", "gen", "revision", "task", "answer"], "task-open");
        if (!taskId(message.task)) fail("open-task-id");
        if (typeof message.answer !== "string" || !/^[a-z][a-z-]{0,39}$/.test(message.answer)) fail("task-open");
        break;
    case "indicator":
        if (direction !== "shell") fail("direction-indicator");
        keys(message, ["v", "type", "gen", "revision", "shown", "bar"], "indicator");
        if (typeof message.shown !== "boolean") fail("indicator");
        if (["gone", "present", "listening"].indexOf(message.bar) === -1) fail("bar-indicator");
        break;
    case "model-fallback":
        if (direction !== "daemon") fail("direction-model-fallback");
        keys(message, ["v", "type", "gen", "revision", "saved", "used"], "model-fallback");
        if (typeof message.saved !== "string" || message.saved === "" || typeof message.used !== "string") fail("model-fallback");
        break;
    case "call-notice":
        if (direction !== "daemon") fail("direction-call-notice");
        keys(message, ["v", "type", "gen", "revision", "reason"], "call-notice");
        if (message.reason !== "unbroken" && message.reason !== "continued") fail("call-notice");
        break;
    case "status":
        if (direction !== "daemon") fail("direction-status");
        keys(message, ["v", "type", "gen", "revision", "daemon", "causes", "cautions"], "status");
        if (message.daemon !== "ready" && message.daemon !== "locked") fail("daemon");
        if (!setupCauses(message.causes)) fail("causes");
        if (!setupCautions(message.cautions)) fail("cautions");
        break;
    case "state":
        if (direction !== "daemon") fail("direction-state");
        keys(message, ["v", "type", "gen", "revision", "seq", "state", "phase", "brain"], "state");
        if (!Number.isSafeInteger(message.seq) || message.seq < 1) fail("sequence");
        if (!Session.validate(message.state)) fail("state");
        if (message.state.gen !== message.gen) fail("state-generation");
        if (message.phase !== Session.phaseOf(message.state)) fail("phase");
        if (typeof message.brain !== "string" || /[\x00-\x1f\x7f]/.test(message.brain) || message.brain.length > 180) fail("brain");
        break;
    case "devices":
        if (direction !== "daemon") fail("direction-devices");
        keys(message, ["v", "type", "gen", "revision", "microphones", "speakers"], "devices");
        for (var group of ["microphones", "speakers"]) {
            var values = message[group];
            if (!Array.isArray(values) || values.length > 32) fail("choices");
            var seen = {};
            for (var choice of values) {
                keys(choice, ["label", "value"], "choice");
                if (typeof choice.label !== "string" || !/^[^\x00-\x1f\x7f]{1,60}$/.test(choice.label)
                        || typeof choice.value !== "string" || !/^[^\x00-\x1f\x7f]{1,200}$/.test(choice.value))
                    fail("choice");
                if (Object.prototype.hasOwnProperty.call(seen, choice.value)) fail("choice-duplicate");
                Object.defineProperty(seen, choice.value, { value: true });
            }
        }
        break;
    case "echo-cancel":
        if (direction !== "daemon") fail("direction-echo-cancel");
        keys(message, ["v", "type", "gen", "revision", "state", "reason"], "echo-cancel");
        if (!((message.state === "idle" || message.state === "active") && message.reason === ""
                || message.state === "pending" && message.reason === "connecting"
                || message.state === "unavailable" && ["targets-missing", "targets-changed", "route-failed"].indexOf(message.reason) !== -1))
            fail("echo-cancel");
        break;
    case "homes":
        if (direction !== "daemon") fail("direction-homes");
        keys(message, ["v", "type", "gen", "revision", "homes", "current"], "homes");
        if (!homeIdentity(message.current)) fail("home-current");
        var values = message.homes;
        if (!Array.isArray(values) || values.length > 10) fail("home-choices");
        var seen = {};
        for (var choice of values) {
            keys(choice, ["id", "label", "value"], "home-choice");
            // Home.js uses a stable path hash, a subset of MENU_ID_PATTERN.
            if (typeof choice.id !== "string" || !/^h[0-9a-f]{12}$/.test(choice.id)) fail("home-id");
            // Mirrors PluginLogic status choice caps: STATUS_LABEL_MAX and STATUS_TEXT_MAX.
            if (typeof choice.label !== "string" || !/^[^\x00-\x1f\x7f]{1,60}$/.test(choice.label)
                    || typeof choice.value !== "string" || !/^~\/[^\x00-\x1f\x7f]{1,200}$/.test(choice.value))
                fail("home-choice");
            if (Object.prototype.hasOwnProperty.call(seen, choice.value)) fail("home-duplicate");
            Object.defineProperty(seen, choice.value, { value: true });
            if (Object.prototype.hasOwnProperty.call(seen, choice.id)) fail("home-id-duplicate");
            Object.defineProperty(seen, choice.id, { value: true });
        }
        break;
    case "voices":
        if (direction !== "daemon") fail("direction-voices");
        keys(message, ["v", "type", "gen", "revision", "voices"], "voices");
        if (!Array.isArray(message.voices) || message.voices.length > VOICES_MAX) fail("voices");
        var voiced = {};
        for (var voice of message.voices) {
            keys(voice, ["label", "value"], "voice");
            if (!statusLine(voice.label, 60) || !statusLine(voice.value, 200)) fail("voice");
            if (Object.prototype.hasOwnProperty.call(voiced, voice.value)) fail("voice-duplicate");
            Object.defineProperty(voiced, voice.value, { value: true });
        }
        break;
    case "instructions":
        if (direction !== "daemon") fail("direction-instructions");
        keys(message, ["v", "type", "gen", "revision", "instructions"], "instructions");
        var shown = message.instructions;
        if (!object(shown)) fail("instructions");
        if (shown.kind === "set" || shown.kind === "empty") {
            keys(shown, ["kind", "bytes", "limit", "voiceRules"], "instructions");
            if (!Number.isSafeInteger(shown.bytes) || shown.bytes < 0 ||
                    !Number.isSafeInteger(shown.limit) || shown.limit <= 0) fail("instructions-budget");
            if (typeof shown.voiceRules !== "string" || (shown.voiceRules !== "" &&
                    !/^skills\/[A-Za-z0-9][A-Za-z0-9_-]{0,47}\/references\/[A-Za-z0-9][A-Za-z0-9_-]{0,47}\.md$/.test(shown.voiceRules))) fail("instructions-rules");
        } else {
            keys(shown, ["kind"], "instructions");
            if (["none", "missing", "unreadable"].indexOf(shown.kind) === -1) fail("instructions-kind");
        }
        break;
    case "home-drift":
        // The package drift reading of HOME, the selected home as ~/path,
        // or "" for none, which the service binds to its own home setting.
        if (direction !== "daemon") fail("direction-home-drift");
        keys(message, ["v", "type", "gen", "revision", "home", "drift"], "home-drift");
        if (!homeIdentity(message.home)) fail("home-drift-home");
        keys(message.drift, ["kind"], "home-drift");
        if (HOME_DRIFT.indexOf(message.drift.kind) === -1) fail("home-drift-kind");
        break;
    case "replies":
        // The reply choices of HOME, the selected home as ~/path, or ""
        // for none, which the service binds to its own home as home-drift.
        if (direction !== "daemon") fail("direction-replies");
        var replyFields = ["v", "type", "gen", "revision", "home", "replies"];
        keys(message, message.write === undefined ? replyFields : replyFields.concat(["write"]), "replies");
        if (!homeIdentity(message.home)) fail("replies-home");
        if (!replies(message.replies)) fail("replies");
        if (message.write !== undefined && (!replyWrite(message.write) || message.home === "" || message.replies.kind !== "read"
                || (message.write.kind === "saved" && message.write.value !== message.replies[message.write.key]))) fail("reply-write");
        break;
    case "level":
        if (direction !== "daemon") fail("direction-level");
        keys(message, ["v", "type", "gen", "revision", "level"], "level");
        keys(message.level, ["capture", "playback"], "levels");
        for (var channel of ["capture", "playback"])
            if (!Number.isFinite(message.level[channel]) || message.level[channel] < 0 || message.level[channel] > 1) fail("level");
        break;
    case "audio-fault":
        if (direction !== "daemon") fail("direction-audio-fault");
        keys(message, ["v", "type", "gen", "revision", "reason"], "audio-fault");
        if (typeof message.reason !== "string" || !/^[^\x00-\x1f\x7f]{1,180}$/.test(message.reason))
            fail("audio-fault");
        break;
    case "voice-renewal":
        if (direction !== "daemon") fail("direction-voice-renewal");
        keys(message, ["v", "type", "gen", "revision"], "voice-renewal");
        break;
    case "allow":
        if (direction !== "daemon") fail("direction-allow");
        keys(message, ["v", "type", "gen", "revision", "grant", "label"]
            .concat(object(message) && message.confirmation !== undefined ? ["confirmation"] : []), "allow");
        var allowed = { grant: message.grant, label: message.label };
        if (message.confirmation !== undefined) allowed.confirmation = message.confirmation;
        if (!grantItem(allowed, Session.GRANT_LINE_MAX)) fail("allow");
        break;
    case "forward-notice":
        if (direction !== "shell") fail("direction-forward-notice");
        keys(message, ["v", "type", "gen", "revision", "key", "delivery"], "forward-notice");
        if (!forwardKey(message.key) || !["delivered", "failed", "shown"].includes(message.delivery))
            fail("forward-notice");
        break;
    case "forward-answer":
        if (direction !== "daemon") fail("direction-forward-answer");
        var answerKeys = ["v", "type", "gen", "revision", "key", "text", "more"];
        if (message.screen_only !== undefined) answerKeys.push("screen_only");
        keys(message, answerKeys, "forward-answer");
        if (!forwardKey(message.key)
                || (message.screen_only !== undefined && message.screen_only !== true)
                || typeof message.more !== "boolean" || typeof message.text !== "string"
                || message.text.length === 0 || message.text.length > FORWARD_CHARS || /[\x00-\x09\x0b-\x1f\x7f]/.test(message.text))
            fail("forward-answer");
        break;
    case "display":
        if (direction !== "daemon") fail("direction-display");
        keys(message, ["v", "type", "gen", "revision", "op", "first", "text"], "display");
        if (!Number.isSafeInteger(message.first) || message.first < 0) fail("display-first");
        if (!Number.isSafeInteger(message.op) || message.op < 1) fail("display-op");
        if (typeof message.text !== "string" || TRANSCRIPT_CHARS < message.text.length
                || /[\x00-\x1f\x7f]/.test(message.text))
            fail("display-text");
        break;
    case "transcript":
        if (direction !== "daemon") fail("direction-transcript");
        keys(message, ["v", "type", "gen", "revision", "role", "text", "stage", "rev", "source", "origin"], "transcript");
        if (["conversation", "preview", "context-reset"].indexOf(message.source) === -1
                || message.source === "context-reset" && (message.role !== "user" || message.origin === null || message.stage !== "final"))
            fail("transcript-source");
        if (message.origin !== null && !Session.turnOrigin(message.origin)) fail("transcript-origin");
        if (message.role !== "user" && message.role !== "assistant") fail("transcript-role");
        if (message.stage !== "partial" && message.stage !== "final") fail("transcript-stage");
        const retract = message.origin !== null && message.source === "conversation" && message.stage === "final";
        if (typeof message.text !== "string" || (!retract && message.text.length === 0) || message.text.length > TRANSCRIPT_CHARS
                || /[\x00-\x1f\x7f]/.test(message.text)) fail("transcript-text");
        if (!Number.isSafeInteger(message.rev) || message.rev < 1) fail("transcript-rev");
        break;
    default:
        fail("type");
    }
    if (typeof message.revision !== "string" || !/^[0-9a-f]{64}$/.test(message.revision)) fail("revision");
    return message;
}
