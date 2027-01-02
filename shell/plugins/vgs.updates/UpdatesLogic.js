.pragma library
.import qs.Commons 1.0 as Commons

// Pure decisions for vgs.updates: probe normalization, snapshot judging,
// status derivation, publish diffs, check cadence, failure retry, the last
// run's outcome and TUI run end detection for the service, the packages that need a reboot for the
// pipeline, the reboot notice's status
// for the service, and what the bar widget and
// the window draw from the published status. QML owns I/O and timers; bin/check owns
// processes and disk.

// Every source a status row can name, with the label the service publishes
// and the Lucide icon the window draws it with. `packages` is the one row a
// failed `vgshell pkg check` leaves. A source outside the table is labelled by
// its own name and drawn with the `package` icon.
var SOURCES = {
    pacman: { label: "System", icon: "package" },
    apt: { label: "System", icon: "package" },
    dnf: { label: "System", icon: "package" },
    nix: { label: "System", icon: "package" },
    aur: { label: "AUR", icon: "package-open" },
    "verified-file": { label: "Verified packages", icon: "package-check" },
    "deb-file": { label: "Release packages", icon: "package-check" },
    "rpm-file": { label: "Release packages", icon: "package-check" },
    flatpak: { label: "Flatpak", icon: "boxes" },
    mise: { label: "mise", icon: "wrench" },
    vgs: { label: "VGS", icon: "monitor" },
    plugins: { label: "Plugins", icon: "puzzle" },
    themes: { label: "Themes", icon: "palette" },
    packages: { label: "Packages", icon: "package" }
};
var UNLISTED_SOURCE_ICON = "package";
var RETRY_AFTER_FAILURE_MS = 5 * 60 * 1000;
var STATUS_MAX_BYTES = 65536;
var PUBLISHED_PACKAGES_PER_SOURCE_MAX = 12;
var PUBLISHED_PACKAGE_TEXT_MAX = 80;

function hasOwn(object, key) {
    return object !== null && typeof object === "object" && Object.prototype.hasOwnProperty.call(object, key);
}

function isPlainObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function clone(value) {
    return value === undefined ? undefined : JSON.parse(JSON.stringify(value));
}

function sameJson(a, b) {
    return JSON.stringify(a) === JSON.stringify(b);
}

function toMs(value) {
    if (typeof value === "number" && isFinite(value) && Math.floor(value) === value && value >= 0) return value;
    if (typeof value === "string" && value !== "") {
        var parsed = Date.parse(value);
        if (isFinite(parsed)) return parsed;
    }
    return null;
}

function sourceLabel(source) {
    return hasOwn(SOURCES, source) ? SOURCES[source].label : source;
}

function sourceIcon(source) {
    return hasOwn(SOURCES, source) ? SOURCES[source].icon : UNLISTED_SOURCE_ICON;
}

function packageRows(rows) {
    if (!Array.isArray(rows)) return [];
    var out = [];
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (!isPlainObject(row) || typeof row.name !== "string") continue;
        var made = { name: row.name, old: row.old === undefined ? null : row.old, new: row.new === undefined ? null : row.new };
        if (row.part === true) made.part = true;
        if (typeof row.behind === "number" && isFinite(row.behind) && row.behind > 0) made.behind = row.behind;
        out.push(made);
    }

    return out;
}

function truncatedText(value) {
    if (value === null || value === undefined) return null;
    var text = String(value);
    return text.length > PUBLISHED_PACKAGE_TEXT_MAX ? text.slice(0, PUBLISHED_PACKAGE_TEXT_MAX) : text;
}

function publishedPackage(row) {
    var made = { name: truncatedText(row.name), old: truncatedText(row.old), new: truncatedText(row.new) };
    if (row.part === true) made.part = true;
    if (typeof row.behind === "number" && isFinite(row.behind) && row.behind > 0) made.behind = row.behind;
    return made;
}

// `note` is null, or for the VGS row what stands in place of a plain count:
// normalizeSelf states its kinds.
function sourceRow(source, count, packages, checkedAt, error, note, unchecked) {
    var row = { source: source, label: sourceLabel(source), count: count, packages: packageRows(packages), checkedAt: checkedAt, error: error === undefined ? null : error, note: note === undefined ? null : note };
    if (unchecked !== undefined) row.unchecked = unchecked;
    return row;
}

function commandError(name, probe) {
    var reason = probe.status === null ? "spawn=failed" : "exit=" + probe.status;
    var stderr = String(probe.stderr || "").split("\n").filter(function (line) { return line !== ""; })[0] || "";
    return reason + (stderr !== "" ? " " + stderr.replace(/^vgshell: refused: /, "") : "");
}

function parseProbeJson(name, probe) {
    if (!probe || probe.status !== 0) return { ok: false, error: commandError(name, probe || { status: null, stderr: "" }) };
    try {
        return { ok: true, value: JSON.parse(String(probe.stdout || "")) };
    } catch (e) {
        return { ok: false, error: "unparseable " + name };
    }
}

function normalizePackageRow(row) {
    return snapshotRow(row).row || null;
}

// `vgshell pkg check --json` rows, primary first. With no manager detected it
// prints `[]`, so the snapshot holds only the VGS rows; a probe that failed
// as a whole is one `packages` row carrying the failure.
function normalizePkg(probe) {
    var parsed = parseProbeJson("pkg", probe);
    if (!parsed.ok) return [sourceRow("packages", null, [], null, parsed.error)];
    if (!Array.isArray(parsed.value)) return [sourceRow("packages", null, [], null, "unparseable pkg")];
    return parsed.value.map(normalizePackageRow).filter(function (row) { return row !== null; });
}

// The steps `vgshell self status` names an update by, each with the reasons
// it may carry: `self`, `rebuild`, `install-helper` and `aur-upgrade` run,
// and `none` runs nothing, with the reason when VGS is behind.
var SELF_STEPS = { self: [null], rebuild: [null], "install-helper": [null], "aur-upgrade": [null], none: [null, "no-aur-helper", "package-manager", "nix"] };

// The VGS row from `vgshell self status --json`, and its exclusion from the
// AUR rows when that judge says current. VGS counts one update only
// when its step runs and no other row counts it: `aur-upgrade`'s
// vgshell-git is in the AUR row's list, so that row counts it. Its `note`
// is one of:
//   { kind: "installHelper" }   install paru before rebuilding VGS
//   { kind: "aurUpgrade" }      the AUR row lists the update, and the VGS
//                                row's Update installs it
//   { kind: "reason", reason }   behind, and the step is `none` for REASON
function validParts(row) {
    return Array.isArray(row.parts) && row.parts.every(function (name, index) {
        return typeof name === "string" && /^[A-Za-z0-9@_+.][A-Za-z0-9@_+.-]{0,255}$/.test(name)
            && name !== row.package && row.parts.indexOf(name) === index;
    });
}

function normalizeSelf(probe, checkedAt, packageSources, keepPartsInAur) {
    var parsed = parseProbeJson("self", probe);
    if (!parsed.ok) return sourceRow("vgs", null, [], checkedAt, parsed.error);
    var row = parsed.value;
    if (!isPlainObject(row)) return sourceRow("vgs", null, [], checkedAt, "unparseable self");
    if (row.error !== null && row.error !== undefined) return sourceRow("vgs", null, [], checkedAt, row.error);
    if (!hasOwn(SELF_STEPS, row.step) || SELF_STEPS[row.step].indexOf(row.reason) < 0) return sourceRow("vgs", null, [], checkedAt, "unparseable self step");
    var behind = row.behind === true;
    var counted = behind && row.step !== "none" && row.step !== "aur-upgrade";
    var packages = behind ? [{ name: row.package || "vgs", old: row.current === undefined ? null : row.current, new: row.latest === undefined ? null : row.latest }] : [];
    var parts = !keepPartsInAur && validParts(row) ? row.parts : [];
    var moved = 0;
    (packageSources || []).forEach(function (source) {
        if (source.source !== "aur" || source.error !== null || source.count === null) return;
        var before = source.packages.length;
        source.packages = source.packages.filter(function (pkg) {
            // A docs-only commit can appear in paru's list.
            if (row.package === "vgshell-git" && row.behind === false && pkg.name === row.package) return false;
            if (parts.indexOf(pkg.name) < 0) return true;
            packages.push(Object.assign({}, pkg, { part: true }));
            moved++;
            return false;
        });
        source.count -= before - source.packages.length;
    });
    var note = null;
    if (behind && row.step === "install-helper") note = { kind: "installHelper" };
    else if (behind && row.step === "aur-upgrade") note = { kind: "aurUpgrade" };
    else if (behind && row.reason !== null) note = { kind: "reason", reason: row.reason };
    return sourceRow("vgs", (counted ? 1 : 0) + moved, packages, checkedAt, null, note);
}

// An AUR retry refreshes only dependency packages on the VGS row. Keep the
// earlier VGS comparison and leave the AUR answer intact when it failed.
function retryAur(probe, aur, cached) {
    var keepPartsInAur = !cached || cached.count === null || cached.error !== null;
    var next = Object.assign({}, aur);
    var fresh = normalizeSelf(probe, aur.checkedAt, [next], keepPartsInAur);
    if (fresh.count === null) return { aur: aur };
    if (keepPartsInAur) return { aur: next };
    var parts = fresh.packages.filter(function (pkg) { return pkg.part; });
    var own = cached.packages.filter(function (pkg) { return !pkg.part; });
    var oldCount = cached.packages.length - own.length;
    if (!oldCount && !parts.length) return { aur: next };
    var vgs = Object.assign({}, cached, { count: cached.count - oldCount + parts.length, packages: own.concat(parts) });
    return { aur: next, vgs: vgs };
}

// An installed directory VGS does not manage (a copied, linked or
// hand-made plugin) is refused by `vgshell plugin update`
// the same way: it is not an update source, so its row is left out rather
// than failing the whole source.
var UNTRACKED_REFUSAL = /^(not-a-checkout|symlink)=/;

// Plugins or themes from `vgshell plugin|theme outdated --json`: one update per
// checkout that is behind, its commit count kept as `behind`. A checkout
// whose own probe failed names itself in the source's error; the others
// still count, so one unreachable remote does not hide the rest.
function normalizeOutdated(source, probe, checkedAt) {
    var parsed = parseProbeJson(source, probe);
    if (!parsed.ok) return sourceRow(source, null, [], checkedAt, parsed.error);
    if (!Array.isArray(parsed.value)) return sourceRow(source, null, [], checkedAt, "unparseable " + source);
    var count = 0;
    var packages = [];
    var errors = [];
    for (var i = 0; i < parsed.value.length; i++) {
        var row = parsed.value[i];
        if (!isPlainObject(row) || typeof row.id !== "string") continue;
        if (row.error) {
            if (!UNTRACKED_REFUSAL.test(String(row.error))) errors.push(row.id + ": " + row.error);
            continue;
        }
        var behind = Number(row.behind || 0);
        if (behind > 0) {
            count += 1;
            packages.push({ name: row.id, old: row.head === undefined ? null : row.head, new: row.upstream === undefined ? null : row.upstream, behind: behind });
        }
    }
    return sourceRow(source, count, packages, checkedAt, errors.length > 0 ? errors.join("; ") : null);
}

function parseSnapshotText(text) {
    var parsed;
    try {
        parsed = JSON.parse(String(text || ""));
    } catch (e) {
        return { ok: false, error: "not-json" };
    }
    return snapshotFromObject(withoutRebuildFailed(parsed));
}

// D107: a status.json the previous release cached can carry the VGS row's
// `rebuildFailed` note, which outcome.json replaced; without it the row
// reads as its count until the next check rewrites the cache. The next
// release removes this step.
function withoutRebuildFailed(value) {
    if (!isPlainObject(value) || !Array.isArray(value.sources)) return value;
    return Object.assign({}, value, { sources: value.sources.map(function (row) {
        return isPlainObject(row) && isPlainObject(row.note) && row.note.kind === "rebuildFailed" ? Object.assign({}, row, { note: null }) : row;
    }) });
}

function snapshotFromObject(value) {
    if (!isPlainObject(value)) return { ok: false, error: "not-object" };
    var checkedAt = toMs(value.checkedAt);
    if (checkedAt === null) return { ok: false, error: "checkedAt" };
    if (!Array.isArray(value.sources)) return { ok: false, error: "sources" };
    var sources = [];
    for (var i = 0; i < value.sources.length; i++) {
        var reading = snapshotRow(value.sources[i]);
        if (reading.row === undefined) return { ok: false, error: "sources." + i + reading.error };
        sources.push(reading.row);
    }
    return { ok: true, snapshot: { checkedAt: checkedAt, sources: sources, error: value.error === undefined ? null : value.error } };
}

function snapshotRow(row) {
    if (!isPlainObject(row) || typeof row.source !== "string") return { error: "" };
    var count = row.count === null ? null : Number(row.count);
    if (count !== null && (!isFinite(count) || Math.floor(count) !== count || count < 0)) return { error: ".count" };
    if (row.unchecked !== undefined && (row.source !== "aur" || count === null || row.error !== null
        || !Number.isSafeInteger(row.unchecked) || row.unchecked < 1)) return { error: ".unchecked" };
    return { row: sourceRow(row.source, count, row.packages, toMs(row.checkedAt), row.error, row.note, row.unchecked) };
}

// bin/check names its pending sources, completes each once, then returns
// the snapshot it committed. Keep the previous result until its source
// answers. A null row means the check found that source absent.
function checkFrame(reading, text, previous, target) {
    function refused(reason) { return Object.assign({}, reading, { error: "unparseable check " + reason }); }
    if (reading !== null && reading.error !== undefined) return reading;
    var frame;
    try { frame = JSON.parse(text); }
    catch (error) { return refused("frame"); }
    if (!isPlainObject(frame)) return refused("frame");
    if (reading === null) {
        if (frame.kind !== "start" || !Array.isArray(frame.sources) || frame.sources.length === 0
            || frame.sources.some(function (id, index) { return typeof id !== "string" || id === "" || frame.sources.indexOf(id) !== index; })
            || (target !== "" && (frame.sources.length !== 1 || frame.sources[0] !== target))) return refused("start");
        var rows = target === "" ? frame.sources.map(function (id) {
            return previous.find(function (row) { return row.source === id; }) || sourceRow(id, null, [], null);
        }) : previous;
        return { pending: frame.sources, rows: rows, completed: [], snapshot: null };
    }
    if (reading.snapshot !== null) return refused("after-snapshot");
    if (frame.kind === "snapshot") {
        var judged = snapshotFromObject(frame.snapshot);
        if (!judged.ok || reading.pending.length !== 0) return refused("snapshot");
        var expected = reading.rows;
        var actual = judged.snapshot.sources;
        if (target !== "") {
            var selected = function (row) { return row.source === target || (reading.paired && row.source === "vgs"); };
            expected = expected.filter(selected);
            actual = actual.filter(selected);
        }
        if (!sameJson(actual, expected)) return refused("snapshot-results");
        return Object.assign({}, reading, { snapshot: judged.snapshot });
    }
    if (frame.kind !== "source" || reading.pending.indexOf(frame.source) < 0) return refused("source");
    var result = frame.row === null ? null : snapshotRow(frame.row).row;
    if (frame.row !== null && (result === undefined || result.source !== frame.source)) return refused("row");
    var aur = frame.aur === undefined ? null : snapshotRow(frame.aur).row;
    if (frame.aur !== undefined && (frame.source !== "vgs" || aur === undefined || aur.source !== "aur" || reading.completed.indexOf("aur") < 0))
        return refused("aur");
    var next = replaceSource(reading.rows, frame.source, result);
    if (aur !== null) next = replaceSource(next, "aur", aur);
    var paired = frame.vgs !== undefined;
    if (paired) {
        var vgs = snapshotRow(frame.vgs).row;
        if (target !== "aur" || frame.source !== "aur" || !vgs || vgs.source !== "vgs") return refused("vgs");
        next = replaceSource(next, "vgs", vgs);
    }
    return { pending: reading.pending.filter(function (id) { return id !== frame.source; }),
        rows: next, completed: reading.completed.concat([frame.source]), snapshot: null, paired: paired };
}

function replaceSource(rows, id, replacement) {
    return rows.map(function (row) { return row.source === id ? replacement : row; })
        .filter(function (row) { return row !== null; });
}

function completedReadings(reading) {
    return { rows: reading.rows.filter(function (row) {
        return reading.pending.indexOf(row.source) < 0 || row.checkedAt !== null || row.count !== null || row.error !== null;
    }), pending: null, completed: reading.completed };
}

// A source retry advances only that reading. Another client may have
// refreshed the shared cache since this window read it.
function checkSnapshot(previous, reading, target) {
    if (target === "" || previous === null) return Object.assign({}, reading.snapshot, { cached: false });
    var row = reading.rows.find(function (candidate) { return candidate.source === target; }) || null;
    var sources = replaceSource(previous.sources, target, row);
    if (reading.paired) sources = replaceSource(sources, "vgs", reading.rows.find(function (candidate) { return candidate.source === "vgs"; }));
    return Object.assign({}, previous, { sources: sources });
}

function pendingCount(snapshot) {
    if (snapshot === null) return 0;
    var total = 0;
    for (var i = 0; i < snapshot.sources.length; i++)
        if (typeof snapshot.sources[i].count === "number") total += snapshot.sources[i].count;
    return total;
}

// Whether a source row of SOURCES says a new version is out that no step
// here installs: the VGS row's `reason` note. That row counts none, so an
// otherwise empty check reads `New VGS version` in place of up to date.
function newVersionNoted(sources) {
    return sources.some(function (row) { return isPlainObject(row) && isPlainObject(row.note) && row.note.kind === "reason"; });
}

function firstSourceError(snapshot) {
    if (snapshot === null) return null;
    for (var i = 0; i < snapshot.sources.length; i++) {
        var row = snapshot.sources[i];
        if (row.error !== null && row.error !== "") return row;
    }
    return null;
}

// How a failed or old check's recovery reads, by where it shows: `hint`
// ends the Settings page's sentence, where the user must open the Updates
// window to reach Refresh, and `window` is the Updates window banner's
// text, where Refresh is in view.
var RETRY_ENDINGS = {
    again: { hint: "Open Updates and press Refresh.", window: "Press Refresh." },
    checkAgain: { hint: "Open Updates and press Refresh.", window: "Press Refresh." },
    later: { hint: "Open Updates and press Refresh later.", window: "Press Refresh later." },
    wait: { hint: "Wait an hour. Open Updates and press Refresh.", window: "Wait an hour, then press Refresh." },
    connection: { hint: "Check your connection. Open Updates and press Refresh.", window: "Check your connection, then press Refresh." },
    reinstall: { hint: "Reinstall VGS to get the newest version.", window: "Reinstall VGS to get the newest version." },
    install: { hint: "[Install it](page:vgs.updates/Settings/Attention).", window: "[Install it](page:vgs.updates/Settings/Attention)." }
};

// vgshell and bin/check keep these diagnostics in the snapshot. The status
// line and source rows use words; the log keeps the source's full result.
// Each row is [pattern, cause, ending, tooltip title, reach], with ending from RETRY_ENDINGS,
// including remedies other than Refresh. `reach` marks a source that got no
// answer at all, which unreachedCheck counts. `KEY=http status=N` is GitHub's answer to `vgshell self
// status`'s compare or release read (bin/lib/self.js): a server that
// answered, so it never reads as a connection to check.
var CHECK_ERRORS = [
    [/spawn=failed|start=failed|start-failed/, "The update check could not start.", "again", "Update check could not start"],
    [/unparseable|not-json|output-unreadable|=malformed|cache=|^sources|^checkedAt$/, "The update result could not be read.", "again", "Could not read update result"],
    [/timeout/, "The update check took too long.", "again", "Update check timed out", true],
    [/\bcompare=http status=404\b/, "GitHub no longer has the VGS version installed here, so VGS cannot tell what changed since.", "reinstall", "GitHub lacks this VGS version"],
    [/=http status=(?:403|429)\b/, "GitHub limits how often VGS may check.", "wait", "GitHub limited update checks"],
    [/=http status=/, "GitHub could not answer the update check.", "later", "GitHub could not check updates"],
    [/fetch|remote|unreachable|could not resolve host|error sending request for url/i, "The update source could not be reached.", "connection", "Could not reach update source", true],
    [/helper-missing=checkupdates/, "To check system updates, VGS needs checkupdates.", "install", "System updates need checkupdates"],
    [/missing|reason=absent/, "A tool needed for this check is missing.", "install", "Update check tool missing"]
];
var CHECK_FAILED = ["The update check failed.", "again", "Update check failed"];
var CHECK_OLD = ["The last check is old.", "checkAgain", "Last check is old"];

// The Settings hint for CAUSE and ENDING, the cause and ending fields of a
// CHECK_ERRORS row.
function checkText(cause, ending) {
    return cause + " " + RETRY_ENDINGS[ending].hint;
}

// The sentence for a check's diagnostic REASON: for the Settings hint,
// or just its known cause for a source row. A row already
// shows Failed, so an unknown cause adds no detail or retry instruction.
function errorText(reason, causeOnly) {
    for (var i = 0; i < CHECK_ERRORS.length; i++)
        if (CHECK_ERRORS[i][0].test(String(reason))) return causeOnly === true ? CHECK_ERRORS[i][1] : checkText(CHECK_ERRORS[i][1], CHECK_ERRORS[i][2]);
    return causeOnly === true ? "" : checkText(CHECK_FAILED[0], CHECK_FAILED[1]);
}

// Whether a whole check's SOURCES reached none of the servers they asked:
// a source made a network request, and every source that made one failed
// with a cause CHECK_ERRORS marks `reach`. Such a check found nothing out,
// so bin/check refuses it as UNREACHED_CHECK before it replaces the
// committed status file, and the service keeps the previous results and
// retries soon, as for any failed check process: under a NetworkManager
// LIMITED reading the check runs (connectivityState in
// bin/lib/connectivity.js), and a real outage must not replace the last
// counts with failures. OUTDATED holds the `plugins` and `themes` probes
// of `vgshell plugin|theme outdated --json`, which say whether their row
// made a request (requestFree).
function unreachedCheck(sources, outdated) {
    var requesting = sources.filter(function (row) { return !requestFree(row, outdated[row.source]); });
    return requesting.length > 0 && requesting.every(function (row) {
        if (row.error === null || row.error === "") return false;
        var match = CHECK_ERRORS.find(function (entry) { return entry[0].test(String(row.error)); });
        return match !== undefined && match[4] === true;
    });
}
// The refusal of an unreached check; the connection row of CHECK_ERRORS
// reads it, and the service keeps no partial readings from it.
var UNREACHED_CHECK = "check=unreachable";

// Whether ROW answered without asking a server, so its answer says nothing
// about reach. A failed row is judged by its error, except a package
// source with no read-only query (`skipped=no-check`, bin/vgshell-pkg
// check), which asks nothing. An answered plugins row asked a server when
// its outdated PROBE lists a checkout it fetched, one not refused as
// untracked: `plugin outdated` fetches every other installed plugin. An
// answered themes row proves no request: a catalog install answers from
// the shipped catalog (theme_probe in bin/vgshell), and its list does not
// say which rows are catalog installs. Every other answered source counts
// as asking its server, apt included, though `apt list --upgradable` reads
// the lists of its last `apt update`.
function requestFree(row, probe) {
    if (row.error === "skipped=no-check") return true;
    if (row.error !== null) return false;
    if (row.source === "themes") return true;
    if (row.source !== "plugins") return false;
    var parsed = parseProbeJson("plugins", probe);
    if (!parsed.ok || !Array.isArray(parsed.value)) throw new Error("requestFree: an answered plugins row without its probe's list");
    return !parsed.value.some(function (entry) {
        return isPlainObject(entry) && typeof entry.id === "string" && !UNTRACKED_REFUSAL.test(String(entry.error));
    });
}

function retryFailureText(reason) {
    switch (reason) {
    case "offline": return "The retry could not start without an internet connection.";
    case "unavailable": return "VGS could not check internet access for the retry.";
    case "start=failed": return "The retry could not start.";
    default: return errorText(reason, true) || "The retry failed.";
    }
}

// The status schema carries the Settings hint. Recover its cause and
// ending in the table that wrote the hint.
function checkHintRow(hint) {
    var rows = CHECK_ERRORS.map(function (row) { return row.slice(1); }).concat([CHECK_FAILED, CHECK_OLD]);
    for (var i = 0; i < rows.length; i++)
        if (checkText(rows[i][0], rows[i][1]) === hint) return rows[i];
    throw new Error("updates: unknown check hint " + JSON.stringify(hint));
}

// The check's `state` status value: `text` is the short state its badge
// reads, and a state that asks the user to act carries the sentence that
// says what to do as `hint`, which the Settings page wraps under the badge
// and summaryText reads. A source's label comes from the snapshot, so the
// text is bounded to the core's state text limit.
function checkState(snapshot, checking, now, intervalMs, checkFailure, admission) {
    if (checking) return { tone: "info", text: "Checking" };
    if (admission === "offline") return { tone: "warning", text: "No internet connection" };
    if (admission === "unavailable") return { tone: "warning", text: "Internet access unavailable" };
    if (checkFailure !== null && checkFailure !== undefined && checkFailure !== "") return { tone: "danger", text: "Failed", hint: errorText(checkFailure) };
    if (snapshot === null) return { tone: "info", text: "Not checked" };
    if (snapshot.error !== null && snapshot.error !== "") return { tone: "danger", text: "Failed", hint: errorText(snapshot.error) };
    var source = firstSourceError(snapshot);
    if (source !== null) return { tone: "warning", text: ((source.label || source.source) + " failed").slice(0, 200), hint: errorText(source.error) };
    if (snapshot.sources.some(function (row) { return row.unchecked > 0; })) return { tone: "warning", text: "AUR is only partly checked" };
    if (typeof now === "number" && intervalMs > 0 && now - snapshot.checkedAt >= 2 * intervalMs) return { tone: "warning", text: "Last check is old", hint: checkText(CHECK_OLD[0], CHECK_OLD[1]) };
    if (pendingCount(snapshot) > 0) return { tone: "ok", text: "Updates available" };
    return { tone: "ok", text: newVersionNoted(snapshot.sources) ? "New VGS version" : "Up to date" };
}

// `checking` is whether a check process runs: the widget's spinner reads
// it, since the `info` tone of `checkState` also means "not checked".
// AUR_COMMAND is the plugin's `aurCommand` setting as it stands now.
function publishValues(snapshot, checking, now, intervalMs, checkFailure, aurCommand, admission, reading, retry) {
    var current = reading && reading.rows !== undefined ? reading : null;
    var rows = current !== null ? current.rows : snapshot === null ? [] : snapshot.sources;
    var sources = publishedSources(rows, aurCommand);
    var target = checking === true && retry !== undefined ? retry.source : "";
    var state = checkState(snapshot, checking === true && target === "", now, intervalMs, checkFailure, admission);
    var historical = target !== "" && lastKnown({ admission: admission, checkState: state });
    sources.forEach(function (row) {
        if (current !== null) {
            if (checking === true && current.pending !== null) row.checking = current.pending.indexOf(row.source) >= 0;
            if (current.completed.indexOf(row.source) >= 0) row.checked = true;
        }
        // Retry uses the committed cache; a failure in an incomplete
        // stream cannot authorize a targeted check from that cache.
        if (packageRetryDetail(row) !== "") {
            if (current !== null && (snapshot === null || !retryableSource(snapshot.sources, row.source))) row.retryBlocked = true;
            if (retry !== undefined && hasOwn(retry.failures, row.source)) row.retryFailure = retry.failures[row.source];
        }
        if (target !== "") {
            if (row.source === target) row.checking = true;
            else if (!historical || (admission === "online" && row.checked === true)) row.checking = false;
        }
    });
    return { pending: pendingCount({ sources: rows }), lastCheck: snapshot === null ? null : snapshot.checkedAt,
        checkState: state, checking: checking === true, admission: admission, sources: sources };
}

// Whether the check may run, from the shared reader's one-shot JSON:
// bin/lib/connectivity.js decides online, offline or unavailable for every
// consumer (connectivityState). A reader that failed or answered no state
// establishes nothing.
function connectivityAdmission(done, text) {
    if (done === null || done.code !== 0) return "unavailable";
    var reading;
    try { reading = JSON.parse(text); } catch (e) { return "unavailable"; }
    if (!isPlainObject(reading)) return "unavailable";
    return ["online", "offline", "unavailable"].indexOf(reading.state) !== -1 ? reading.state : "unavailable";
}

// ROW's note as the service publishes it. The release `vgshell` package
// with no AUR helper still updates when the `aurCommand` setting holds a
// word: Update all then runs those words for the AUR
// (tui/pipeline.sh), so its reason reads `package-manager`. `vgshell-git`
// keeps its helper installation action. The VGS row's one package carries the status's
// package name (normalizeSelf). The setting is read here, not in the
// snapshot, so a change to it shows without a new check.
function publishedNote(row, aurCommand) {
    var note = clone(row.note);
    if (row.source === "vgs" && isPlainObject(note) && note.kind === "reason" && note.reason === "no-aur-helper"
        && row.packages.length > 0 && row.packages[0].name === "vgshell" && /\S/.test(String(aurCommand || "")))
        note.reason = "package-manager";
    return note;
}

function publishedSources(sources, aurCommand) {
    var out = [];
    for (var i = 0; i < sources.length; i++) {
        var row = sources[i];
        var packages = [];
        var limit = Math.min(row.packages.length, PUBLISHED_PACKAGES_PER_SOURCE_MAX);
        for (var p = 0; p < limit; p++) packages.push(publishedPackage(row.packages[p]));
        var made = sourceRow(row.source, row.count, packages, row.checkedAt, row.error, publishedNote(row, aurCommand), row.unchecked);
        made.more = Math.max(0, row.packages.length - packages.length);
        out.push(made);
    }
    return out;
}

function statusRecordBytes(values) {
    return JSON.stringify(values).length;
}

function statusWrites(previous, next) {
    var before = previous || {};
    var out = [];
    var keys = ["restartReading", "lastRun", "lastAuto", "systemSchedule", "aurOptions", "snapshotOptions", "autoSupport", "autoAccess", "accessState", "pending", "lastCheck", "checkState", "sources", "admission", "rebootNotice", "rebootNotices", "rebootNoticeOwner"];
    // Readers see each write. Mask before entry and unmask only after all
    // fields belong to the complete accepted result or qualified history.
    if (next.checking === true) keys.unshift("checking");
    else keys.push("checking");
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        if (next[key] === undefined) continue;
        // A null is no reading yet, except the two outcomes: no result to show,
        // which withdraws one an expiry or an absent file no longer keeps.
        if (next[key] === null && (["lastRun", "lastAuto"].indexOf(key) === -1 || !hasOwn(before, key) || before[key] === null)) continue;
        if (!hasOwn(before, key) || !sameJson(before[key], next[key])) out.push({ key: key, value: clone(next[key]) });
    }
    return out;
}

function intervalMs(settings) {
    var hours = settings !== null && settings !== undefined && typeof settings.intervalHours === "number" ? settings.intervalHours : 6;
    if (hours < 1) hours = 1;
    if (hours > 48) hours = 48;
    return hours * 60 * 60 * 1000;
}

function parseBootTime(text) {
    var lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var m = /^btime ([0123456789]+)$/.exec(lines[i]);
        if (m !== null) return Number(m[1]) * 1000;
    }
    return null;
}

function bootIdentifier(text) {
    var id = text.trim();
    return /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(id) ? id : "";
}

// Only a snapshot read from the cache at start can come from an earlier
// boot: one the service took from its own check run was taken in this boot,
// even when the wall clock has since stepped back past BOOTEDAT. BOOTEDAT
// and a cached snapshot's checkedAt are both wall-clock values from before
// any later step, so they compare.
function snapshotBeforeBoot(snapshot, bootedAt) {
    return snapshot !== null && snapshot.cached === true && typeof bootedAt === "number" && snapshot.checkedAt < bootedAt;
}

function nextCheckDelay(snapshot, checking, now, interval, failedAt, bootedAt) {
    if (checking) return interval;
    if (failedAt !== null && failedAt !== undefined) return Math.max(0, failedAt + RETRY_AFTER_FAILURE_MS - now);
    if (snapshot === null) return 0;
    if (snapshotBeforeBoot(snapshot, bootedAt)) return 0;
    var due = snapshot.checkedAt + interval;
    return Math.max(0, due - now);
}

// The delay until the snapshot turns stale, or null once it is: the publish
// at accept or at the cadence firing already drew it stale, and a delay of 0
// would wake the timer at its floor until the next check or retry.
function staleDelay(snapshot, now, interval) {
    if (snapshot === null || interval <= 0) return null;
    var delay = snapshot.checkedAt + 2 * interval - now;
    return delay > 0 ? delay : null;
}

// The cadence timer's delay, or null for no timer while the cache read
// has not answered: a null snapshot then means "not read yet", not "never
// checked".
function nextTimerDelay(snapshot, checking, now, interval, failedAt, cacheRead, bootRead, bootedAt) {
    if (cacheRead !== true) return null;
    if (bootRead !== true) return null;
    var checkDelay = nextCheckDelay(snapshot, checking, now, interval, failedAt, bootedAt);
    var stale = staleDelay(snapshot, now, interval);
    if (stale === null) return checkDelay;
    return Math.min(checkDelay, stale);
}

function shouldRunCheck(snapshot, checking, now, interval, failedAt, bootedAt) {
    return !checking && nextCheckDelay(snapshot, false, now, interval, failedAt, bootedAt) === 0;
}

// The first future occurrence of the saved local HH:MM. A switch press or
// reload during the chosen minute arms tomorrow. A spring clock change can
// normalize a missing hour to a different one, which is a missed slot.
function nextAutoSlot(time, now) {
    if (time === "") return 0;
    var today = new Date(now);
    var hour = Number(time.slice(0, 2));
    var minute = Number(time.slice(3));
    var slot = new Date(today.getFullYear(), today.getMonth(), today.getDate(), hour, minute);
    if (slot.getTime() <= now || slot.getHours() !== hour || slot.getMinutes() !== minute)
        slot = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1, hour, minute);
    return slot.getTime();
}

function autoAccessNeeded(outcome) {
    return outcome && outcome.status === "failed" && outcome.cause === "System updates need permission. Set up access in Updates.";
}

// The two places of system update access, of which one shows at a time:
// `step`, the required step that stands in Needs attention while the user
// has something to do, and `reading`, the state under the Auto update
// switch while there is nothing to do.
function scheduleAccess(available, enabled, rightDue, grant, operation) {
    var access = autoAccess(rightDue, grant, operation);
    var support = { hidden: true };
    if (available === false) {
        access.step = { tone: "ok", text: "Nothing to set up" };
        access.reading = { hidden: true };
        support = { tone: "info", text: "Unavailable", available: false, hint: "Auto update can install system packages only on Arch. On this computer, it updates only developer tools." };
    } else if (available !== true) {
        support = { tone: "info", text: "VGS could not check your package manager.", hint: "Turn off Auto update to take back the permission for system updates" };
        if (operation && !operation.pending && grant !== "checking" && grant !== "inactive") {
            access.step = { tone: "warning", text: grant === "active" ? "Allowed" : "Not known",
                hint: "VGS could not check your package manager. You can still take back this permission.", action: "remove" };
            access.reading = { hidden: true };
        }
    }
    return { systemSchedule: available === true && enabled ? "present" : "absent", aurOptions: available === true ? "present" : "absent",
        autoSupport: support, autoAccess: access.step, accessState: access.reading };
}

function autoAccess(enabled, grant, operation) {
    var settled = { tone: "ok", text: "Nothing to set up" };
    function quiet(reading) { return { step: settled, reading: reading }; }
    if (!operation || grant === "unread") return quiet({ hidden: true });
    if (operation.pending || grant === "checking")
        return quiet({ tone: "info", text: "Checking", pending: true });
    var failed = ["failed", "stale", "unconfirmed"].indexOf(operation.result) !== -1;
    var known = grant === "active" || grant === "inactive";
    var matches = known && enabled === (grant === "active");
    if (matches && !failed && !enabled) return quiet({ hidden: true });
    var row = {
        tone: matches ? "ok" : "info",
        text: !known ? "Not known" : grant === "active" ? "Allowed" : enabled ? "Needs your permission" : "Not allowed"
    };
    if (failed) {
        var problem = operation.result === "stale" ? "The settings changed while VGS was changing permission."
            : operation.result === "unconfirmed" ? "VGS could not confirm the permission change."
            : "The permission change failed. VGS could not tell why.";
        row.hint = problem + (matches ? " Reopen Updates settings to check again."
            : enabled ? " If you want to grant access, choose Allow." : " Choose Take back to remove access.");
    }
    else if (!known) row.hint = enabled ? "VGS could not check this permission. If you want to grant access, choose Allow."
        : "VGS could not check this permission. Reopen Updates settings to check again.";
    else if (!matches && !enabled) row.hint = "System packages do not update each day any more, but any program you run can still start a system update without your password";
    else if (!matches) row.hint = "System packages wait for your permission. Developer tools can still update.";
    // A normal account may need a password even to list its rules. Only
    // a confirmed grant or an unfinished change warrants a removal offer.
    if (matches || !(enabled || grant === "active" || failed)) return quiet(row);
    // The danger tone tags the step Failed, so only a change that did not
    // finish has it. Access not given yet is work to do.
    row.tone = failed ? "danger" : "warning";
    row.action = enabled ? "retry" : "remove";
    return { step: row, reading: { hidden: true } };
}

// Whether a run of one of the plugin's TUIs ended between PREVIOUS and
// CURRENT, two reads of `shell.tui.state`. PREVIOUS null is no read yet:
// the first read carries the runs that ended before it, which it does not
// count. A run's end is its key's later `endedAt`, the record's ISO 8601
// UTC time, which orders as text. `running` decides nothing: a short run
// can end before any read shows it running, and an earlier run's running
// record can be listed after a later run's end.

// TEXT, the last update run's outcome.json (tui/pipeline.sh), as the
// service publishes it. The producer keeps the failure's title separate
// from its next step. Restart remedies expire after the restart. Update all
// remains due until a later run verifies the engine.
var RUN_ENDINGS = ["finished", "failed", "stopped"];
function migrateOutcome(value, modifiedAt) {
    if (!isPlainObject(value) || value.version !== undefined) return value;
    if (RUN_ENDINGS.indexOf(value.ended) < 0 || typeof value.text !== "string"
            || (value.ended !== "finished" && value.text === "")
            || typeof modifiedAt !== "number" || !isFinite(modifiedAt) || modifiedAt < 0) return null;
    // D107: the old writer supplied one sentence. Preserve unknown text
    // whole; only its exact restart-only result has a known remedy.
    var restart = value.ended === "failed" && value.text === "VGS could not restart. Restart the computer when you are ready.";
    return { version: 1, ended: value.ended,
        title: restart ? "VGS could not restart" : value.ended === "failed" ? "Update failed" : value.ended === "stopped" ? "Update stopped" : "",
        text: restart ? "Restart the computer when you are ready." : value.text,
        remedy: restart ? "computer-restart" : "", endedAt: Math.floor(modifiedAt) };
}

function runOutcome(text) {
    var value;
    try {
        value = JSON.parse(String(text));
    } catch (e) {
        return null;
    }
    if (!isPlainObject(value) || value.version !== 1 || RUN_ENDINGS.indexOf(value.ended) < 0 || typeof value.text !== "string"
            || typeof value.title !== "string" || (value.ended !== "finished" && (value.title === "" || value.text === ""))
            || ["", "shell-restart", "computer-restart", "update-all"].indexOf(value.remedy) < 0
            || typeof value.endedAt !== "number" || !isFinite(value.endedAt) || value.endedAt < 0 || Math.floor(value.endedAt) !== value.endedAt) return null;
    return { version: 1, ended: value.ended, title: value.title, text: value.text, remedy: value.remedy, endedAt: value.endedAt };
}

function pendingOutcome(outcome, startedAt, bootedAt) {
    if (outcome === null || (outcome.remedy !== "shell-restart" && outcome.remedy !== "computer-restart")) return outcome;
    if (typeof bootedAt === "number" && bootedAt > outcome.endedAt) return null;
    if (typeof startedAt === "number" && startedAt > outcome.endedAt) return null;
    return outcome;
}

function tuiRunEnded(previous, current) {
    if (previous === null) return false;
    var before = previous || {};
    var after = current || {};
    var keys = Object.keys(after);
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        var next = after[key] || {};
        var prior = before[key] || {};
        if (next.endedAt !== null && next.endedAt !== undefined) {
            if (prior.endedAt === null || prior.endedAt === undefined) return true;
            if (next.endedAt > prior.endedAt) return true;
        }
    }
    return false;
}

// libalpm log.c supplies the %FT%T%z prefix. trans.c logs the completed
// transaction and add.c/remove.c log each package change, including changes
// committed before a later package fails. hook.c treats any replacement
// of an installed package as Upgrade, even for a reinstall or downgrade.
var PACKAGE_LOG_KINDS = {
    "transaction completed": "completed",
    "installed": "install",
    "upgraded": "upgrade",
    "downgraded": "upgrade",
    "reinstalled": "upgrade",
    "removed": "remove"
};

function packageLogFacts(text, bootedAt) {
    var mark = { at: -1, line: "" };
    var changes = new Set();
    var lines = new RegExp("^\\[([^\\]\\n]+)\\] \\[ALPM\\] (" + Object.keys(PACKAGE_LOG_KINDS).join("|")
        + ")(?: (\\S+) \\([^\\n]*\\))?\\n", "gm");
    var match;
    while ((match = lines.exec(text)) !== null) {
        var kind = PACKAGE_LOG_KINDS[match[2]];
        if (kind === "completed" && match[3] === undefined) {
            // The line and its offset distinguish two commits in the same second.
            mark = { at: match.index, line: match[0].slice(0, -1) };
        } else if (bootedAt !== null && match[3] !== undefined && kind !== "completed") {
            var at = Date.parse(match[1].replace(/([+-]\d\d)(\d\d)$/, "$1:$2"));
            if (at >= bootedAt) changes.add(kind + " " + match[3]);
        }
    }
    return { mark: mark, changes: bootedAt === null ? null : Array.from(changes) };
}

// Whether MARK names a transaction completed after PREVIOUS, the mark an
// earlier read took; the first read is history and judges nothing.
function packageLogCompleted(previous, mark) {
    if (previous === null || mark.at < 0) return false;
    return mark.at > previous.at || mark.line !== previous.line;
}

// Whether NAME matches PATTERN as fnmatch(3) with no flags matches it, the
// way alpm matches a hook's `Target`: `*`, `?`, a bracket expression with
// `!` or `^` to negate it, and `\` quoting the next character.
function globMatch(pattern, name) {
    var out = "";
    for (var i = 0; i < pattern.length; i++) {
        var c = pattern.charAt(i);
        if (c === "*") { out += "[\\s\\S]*"; continue; }
        if (c === "?") { out += "[\\s\\S]"; continue; }
        if (c === "\\" && i + 1 < pattern.length) { i++; out += pattern.charAt(i).replace(/[\\^$.*+?()[\]{}|\/-]/g, "\\$&"); continue; }
        if (c === "[") {
            var j = i + 1;
            if (pattern.charAt(j) === "!" || pattern.charAt(j) === "^") j++;
            if (pattern.charAt(j) === "]") j++;
            while (j < pattern.length && pattern.charAt(j) !== "]") j++;
            if (j < pattern.length) {
                var body = pattern.slice(i + 1, j);
                var negated = body.charAt(0) === "!" || body.charAt(0) === "^";
                if (negated) body = body.slice(1);
                out += "[" + (negated ? "^" : "") + body.replace(/[\\\]\[^]/g, "\\$&") + "]";
                i = j;
                continue;
            }
        }
        out += c.replace(/[\\^$.*+?()[\]{}|\/-]/g, "\\$&");
    }
    return new RegExp("^" + out + "$").test(name);
}

// The `[Trigger]` sections of alpm hook TEXT (alpm-hooks(5)), each
// { operations, type, targets }, the values of its `Operation`, `Type`
// and `Target` lines; a `#` line is a comment.
function hookTriggers(text) {
    var triggers = [];
    var current = null;
    var lines = String(text).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (line === "" || line.charAt(0) === "#") continue;
        var section = /^\[(.*)\]$/.exec(line);
        if (section !== null) {
            current = section[1] === "Trigger" ? { operations: [], type: "", targets: [] } : null;
            if (current !== null) triggers.push(current);
            continue;
        }
        var pair = /^(\w+)\s*=\s*(.*)$/.exec(line);
        if (current === null || pair === null) continue;
        if (pair[1] === "Operation") current.operations.push(pair[2]);
        else if (pair[1] === "Type") current.type = pair[2];
        else if (pair[1] === "Target") current.targets.push(pair[2]);
    }
    return triggers;
}

// Whether TARGETS, a trigger's patterns, match NAME as alpm judges them:
// the last pattern that matches decides, and a `!` before it inverts it.
function targetsMatch(targets, name) {
    for (var i = targets.length - 1; i >= 0; i--) {
        var inverted = targets[i].charAt(0) === "!";
        if (globMatch(inverted ? targets[i].slice(1) : targets[i], name)) return !inverted;
    }
    return false;
}

// The running kernel's package name in /proc/version TEXT, the part the
// CachyOS hook script reads with `\(\K.*(?=@.*\))`: from the first `(` to
// the last `@` a `)` follows; "" when there is none.
function kernelPackage(text) {
    var m = /\((.*)(?=@.*\))/.exec(String(text));
    return m === null ? "" : m[1];
}

// The file system each tool of the CachyOS hook script serves: an upgrade
// of one needs a reboot only while such a file system is mounted.
var FILESYSTEM_TOOLS = { "btrfs-progs": "btrfs", "xfsprogs": "xfs", "e2fsprogs": "ext4" };

// The packages a run changed that the distribution's reboot hook names, by
// the conditions its script applies, in their order. HOOK is the hook's
// text, null without one, which names no package. CHANGES is each
// { operation, name } of the run, `Upgrade` for a new version and
// `Install` for a new package, matched against a `Package` trigger that
// lists the operation. KERNEL is the running kernel's package name
// (kernelPackage) and MOUNTED the mounted file system types. As
// /usr/share/libalpm/scripts/cachyos-reboot-required decides: the running
// kernel needs a reboot, as every name it matches does but these:
// `nvidia` only on `linux`, `nvidia-lts` only on `linux-lts` and
// `linux-cachyos-nvidia*` only on `linux-cachyos*`; a file system tool
// only while its file system is mounted.
function rebootPackages(hook, changes, kernel, mounted) {
    var triggers = hook === null ? [] : hookTriggers(hook).filter(function (trigger) { return trigger.type === "Package"; });
    return changes.filter(function (change) {
        return triggers.some(function (trigger) {
            return trigger.operations.indexOf(change.operation) !== -1 && targetsMatch(trigger.targets, change.name);
        });
    }).map(function (change) { return change.name; }).filter(function (name) {
        if (name === "nvidia") return kernel === "linux";
        if (name === "nvidia-lts") return kernel === "linux-lts";
        if (globMatch("linux-cachyos-nvidia*", name)) return globMatch("linux-cachyos*", kernel);
        if (hasOwn(FILESYSTEM_TOOLS, name)) return mounted.indexOf(FILESYSTEM_TOOLS[name]) !== -1;
        return true;
    });
}

// The `rebootNotice` status value for the reboot-notice system step STEP,
// { state, reason } as capability `system` lends it, or null: hidden
// while the CachyOS hook is absent or before the first probe, else the
// persistent CachyOS notice choice for package updates and
// the action that changes it, `vgsOnly` or `both`.
function rebootNoticeValue(step) {
    var state = step ? step.state : "unknown";
    if (!step || state === "absent") return { hidden: true };
    switch (state) {
    case "needed": return { tone: "info", text: "CachyOS and VGS", action: "vgsOnly" };
    case "ready": return { tone: "ok", text: "VGS only", action: "both" };
    case "denied": return { hidden: true };
    }
    return { tone: "warning", text: "Could not be checked" };
}

// Details explains a foreign hook; the actionable notice stays with Settings.
function rebootNoticeOwnerValue(step) {
    if (!step || step.state !== "denied") return { hidden: true };
    return { tone: "warning", text: "Not set by VGS",
        hint: "A file that VGS did not write controls the restart messages of CachyOS. VGS does not change it." };
}

// The `rebootNotices` choices of the Reboot notice setting for VALUE, the
// rebootNotice status value: the notice in place first, which the
// setting's unset value stands for, then the one VALUE's action turns to,
// each named by that action; none while VALUE offers no change.
var REBOOT_NOTICE_LABELS = { both: "CachyOS and VGS", vgsOnly: "VGS only (recommended)" };
function rebootNoticeChoices(value) {
    if (value === null || value === undefined || typeof value.action !== "string") return [];
    var held = value.action === "vgsOnly" ? "both" : "vgsOnly";
    return [held, value.action].map(function (name) { return { label: REBOOT_NOTICE_LABELS[name], value: name }; });
}

// Whether REQUEST, the Reboot notice setting, asks for the change VALUE,
// the published rebootNotice status value, offers: "" is the notice in
// place, so it asks for none.
function rebootNoticeRequested(request, value) {
    return value !== null && value !== undefined && typeof value.action === "string" && request === value.action;
}

// A needed hook with no saved answer offers the choice before Update all,
// and on the first Settings page visit.
function offerRebootNotice(step, answered) {
    return !!step && step.state === "needed" && answered !== true;
}

// ---- What the bar widget and the window draw --------------------------------
// Both read the published status values alone; nothing here runs a check.

// The widget's look in each state of the published status: the icon, its
// tone (`calm` the bar's own colour, `accent` or `warning`), whether a
// spinner stands in for the icon, and the tone of the count badge.
//   current    the last check succeeded and nothing waits
//   pending    the last check succeeded and updates wait
//   newVersion the last check succeeded, nothing waits, and the VGS row
//              names a new version no step here installs
//   attention  the check failed, a source failed, or the snapshot is older
//              than twice the interval: checkState `warning` or `danger`
//   checking   a check process runs
//   unchecked  no check has published a state yet
// Only `current` may hide, and only under the `hideWhenCurrent` setting, so
// a failed, stale or missing check and a new VGS version always show.
var WIDGET_STATES = {
    current: { icon: "refresh-cw", tone: "calm", spinning: false, badgeTone: "neutral" },
    pending: { icon: "refresh-cw", tone: "accent", spinning: false, badgeTone: "accent" },
    newVersion: { icon: "refresh-cw", tone: "accent", spinning: false, badgeTone: "accent" },
    attention: { icon: "triangle-alert", tone: "warning", spinning: false, badgeTone: "warning" },
    checking: { icon: "refresh-cw", tone: "calm", spinning: true, badgeTone: "accent" },
    unchecked: { icon: "circle-dashed", tone: "calm", spinning: false, badgeTone: "neutral" }
};

// A count badge shows at most this number, then `99+`.
var BADGE_COUNT_MAX = 99;

function valuesOf(values) {
    return isPlainObject(values) ? values : {};
}

function pendingOf(values) {
    var pending = valuesOf(values).pending;
    return typeof pending === "number" && isFinite(pending) && pending > 0 ? pending : 0;
}

function sourcesOf(values) {
    var sources = valuesOf(values).sources;
    return Array.isArray(sources) ? sources : [];
}

function badgeText(count) {
    return count > BADGE_COUNT_MAX ? BADGE_COUNT_MAX + "+" : String(count);
}

function countText(count, noun) {
    return count + " " + noun + (count === 1 ? "" : "s");
}

// One key of WIDGET_STATES for the published values. The core admits only
// the four tones of a `state` value, so another tone is a broken contract.
function widgetState(values) {
    var v = valuesOf(values);
    if (v.checking === true) return "checking";
    if (v.admission === "offline" || v.admission === "unavailable") return "attention";
    if (!isPlainObject(v.checkState)) return "unchecked";
    switch (v.checkState.tone) {
    case "ok":
        if (pendingOf(v) > 0) return "pending";
        return newVersionNoted(sourcesOf(v)) ? "newVersion" : "current";
    case "warning":
    case "danger": return "attention";
    case "info": return "unchecked";
    default: throw new Error("updates: checkState tone " + JSON.stringify(v.checkState.tone) + " is not one of ok, info, warning, danger");
    }
}

// The corner count's level for a widget TONE: a warning icon counts at
// the warning level, every other tone at the normal one.
function countLevel(tone) {
    return tone === "warning" ? "warning" : "normal";
}

// What the widget draws: { state, icon, tone, spinning, badge, badgeTone,
// countLevel, hidden }. `badge` is the pending count, "" when nothing
// waits, whole: BarItem's corner badge caps what it draws, at
// `countLevel`.
function widgetView(values, hideWhenCurrent) {
    var state = widgetState(values);
    var look = WIDGET_STATES[state];
    var pending = pendingOf(values);
    return { state: state, icon: look.icon, tone: look.tone, spinning: look.spinning, badge: state !== "checking" && pending > 0 ? String(pending) : "", badgeTone: look.badgeTone,
        countLevel: countLevel(look.tone), hidden: hideWhenCurrent === true && state === "current" };
}

// The summary of the check in one short line: the tooltip's title, and
// the window banner's title for a check that did not finish. A state
// whose hint gives recovery steps reads its short cause.
function summaryText(values) {
    var state = widgetState(values);
    var v = valuesOf(values);
    if (state !== "checking") {
        if (v.admission === "offline") return "No internet connection";
        if (v.admission === "unavailable") return "Could not check internet access";
    }
    switch (state) {
    case "current": return "Up to date";
    case "pending": return countText(pendingOf(values), "update");
    case "newVersion": return "New VGS version";
    case "attention":
        var check = v.checkState;
        return check.hint !== undefined ? checkHintRow(check.hint)[2] : String(check.text);
    case "checking": return "Checking for updates";
    case "unchecked": return "Not checked yet";
    default: throw new Error("updates: widget state " + JSON.stringify(state) + " has no summary");
    }
}

// The heading totals the source chips before their display cap. A failed
// or offline check keeps the last known total in the heading and says what
// went wrong in windowNotice's banner, not here.
function windowSummaryText(values, now, timeText) {
    var v = valuesOf(values);
    if (v.checking === true) {
        var pending = sourcesOf(v).filter(function (row) { return row.checking === true; })
            .map(function (row) { return checkingName(row.source); });
        if (pending.length > 0) return "Checking " + pending.join(", ");
    }
    var total = sourcesOf(v).reduce(function (sum, row) { return sum + (sourceChipCount(row) ?? 0); }, 0);
    var summary = widgetState(values) !== "attention" ? summaryText(Object.assign({}, v, { pending: total }))
        : typeof v.lastCheck === "number" ? countText(total, "update") : "Not checked yet";
    return summary + (v.checking !== true && typeof v.lastCheck === "number" && typeof timeText === "function"
        ? " · " + timeText(v.lastCheck, now) : "");
}

// The window's notice banner for a check that did not finish, or null:
// { tone, title, text } for Callout. The title is the tooltip's short
// cause; the text is the window's recovery step, which may hold a page
// link. A source that failed names its cause on its own row, so the
// banner counts the failed sources rather than repeat a row. checkState
// gives a warning with a failed source only for that source, before an
// old check.
function windowNotice(values) {
    var v = valuesOf(values);
    if (widgetState(values) !== "attention") return null;
    var title = summaryText(values);
    if (v.admission === "offline") return { tone: "warning", title: title, text: "Connect, then press Refresh." };
    if (v.admission === "unavailable") return { tone: "warning", title: title, text: RETRY_ENDINGS.again.window };
    var check = v.checkState;
    var tone = check.tone === "danger" ? "danger" : "warning";
    var failing = sourcesOf(values).filter(function (row) { return isPlainObject(row) && row.error !== null && row.error !== undefined && row.error !== ""; });
    var step = check.hint === undefined ? "" : RETRY_ENDINGS[checkHintRow(check.hint)[1]].window;
    if (check.tone === "warning" && failing.length > 0) {
        if (failing[0].retryBlocked !== true && packageRetryDetail(failing[0]) !== "") step = "Choose Retry beside the failed source.";
        return { tone: tone, title: countText(failing.length, "check") + " failed", text: step };
    }
    return { tone: tone, title: title, text: step };
}

// The last run's outcome with the state that PREPARED, the reading of
// `vgshell pkg prepared`, gives each package it holds; any other keeps the
// outcome's cause. PREPARED is null before a reading, and UNREAD holds
// after one that failed.
function autoNamed(outcome, prepared, unread) {
    if (!isPlainObject(outcome)) return outcome;
    var rows = [];
    var held = Object.create(null);
    function add(entries, cause) {
        entries.forEach(function (entry) {
            entry.names.forEach(function (name) {
                held[name] = true;
                rows.push({ name: name, cause: cause || entry.reason });
            });
        });
    }
    if (prepared !== null) {
        prepared.ready.forEach(function (entry) {
            add([entry], entry.reviewed ? "Ready to install." : "Ready to install, but not reviewed.");
        });
        add(prepared.flagged, "The AI review found a concern.");
        add(prepared.waiting);
    }
    rows = rows.concat((outcome.packages || []).filter(function (pkg) { return !held[pkg.name]; }));
    return Object.assign({}, outcome, { packages: autoPackageLines(rows), unread: unread, decide: preparedOwed(prepared) });
}

// TEXT as JSON, or null for what does not parse.
function parsedJson(text) {
    try {
        return JSON.parse(text);
    } catch (e) {
        return null;
    }
}

// VALUE as a reading of `vgshell pkg prepared`, or null when it lacks a
// list the views read.
function preparedReading(value) {
    return isPlainObject(value) && [value.ready, value.flagged, value.waiting].every(function (rows) {
        return Array.isArray(rows) && rows.every(function (row) { return isPlainObject(row) && Array.isArray(row.names); });
    }) ? value : null;
}

function preparedOwed(prepared) {
    return prepared !== null && prepared.ready.length + prepared.flagged.length > 0;
}

// Keep the notice short enough to leave room for the sources. The log
// holds every package and its full cause.
function autoPackageLines(packages) {
    var rows = [];
    for (var i = 0; i < Math.min(5, packages.length); i++) {
        var pkg = packages[i];
        var cause = typeof pkg.cause === "string" ? pkg.cause.replace(/\s+/g, " ").trim() : "";
        if (!cause) cause = pkg.result === "unattempted" ? "The update stopped before installation."
            : "This package was not changed.";
        rows.push(pkg.name + ": " + cause.slice(0, 200));
    }
    return { rows: rows, more: packages.length - rows.length };
}

// The mise step reports its own exit. A successful upgrade need not have
// changed a tool. A failed step leaves the package inventory intact.
function autoMiseNotice(step) {
    if (step === undefined) return null;
    if (!isPlainObject(step) || typeof step.cause !== "string")
        return { tone: "warning", text: "The result is not known." };
    if (step.status === "finished" && step.exit === 0)
        return { tone: "info", text: "The update finished." };
    if (step.status === "skipped" && step.exit === null) return null;
    if (step.status === "unavailable" && step.exit === null)
        return { tone: "warning", text: "mise is not installed." };
    if (step.status === "failed" && (step.exit === null || (Number.isSafeInteger(step.exit) && step.exit > 0))) {
        var cause = step.cause.replace(/\s+/g, " ").trim().slice(0, 200);
        return { tone: "danger", text: "The update failed." + (cause ? " " + cause : "") };
    }
    return { tone: "warning", text: "The result is not known." };
}

// bin/vgshell-pkg publishes the run and its immutable log together. A
// reaped presenter can leave the previous result in place. Never show it
// as the answer of a different run, or infer a count from partial evidence.
function autoOutcome(value, endedRun, endedAt, logRun) {
    if (value === null && !endedRun) return null;
    var partial = { status: "incomplete", endedAt: endedAt, logRun: logRun, cause: "", unchanged: null };
    if (!isPlainObject(value) || typeof value.run !== "string" || !/^[a-z0-9][a-z0-9-]*$/.test(value.run)
            || (endedRun && endedRun !== value.run) || value.log !== value.run + "/update.log"
            || !Number.isSafeInteger(value.endedAt) || value.endedAt < 0
            || ["finished", "failed", "skipped", "incomplete"].indexOf(value.status) < 0
            || typeof value.cause !== "string" || typeof value.incomplete !== "boolean" || !Array.isArray(value.packages))
        return partial;
    var result = { status: value.status, endedAt: value.endedAt, logRun: logRun, cause: value.cause.slice(0, 200),
        unchanged: null, updated: 0, mise: autoMiseNotice(value.mise) };
    if (value.status === "skipped") return result;
    var incomplete = value.incomplete || value.status === "incomplete" || (Array.isArray(value.inventory) && value.inventory.length > 0);
    var names = Object.create(null);
    var unchanged = [];
    for (var i = 0; i < value.packages.length; i++) {
        var pkg = value.packages[i];
        if (!isPlainObject(pkg) || typeof pkg.name !== "string" || !/^[!-~]{1,256}$/.test(pkg.name) || hasOwn(names, pkg.name)
                || typeof pkg.pending !== "boolean" || ["updated", "unchanged", "unattempted", "unknown"].indexOf(pkg.result) < 0)
            return partial;
        if (pkg.result === "unchanged" && (pkg.source === "aur" || pkg.source === "vgs")
                && (["aur", "vgs", "qt-mismatch"].indexOf(pkg.reason) < 0 || typeof pkg.cause !== "string" || !pkg.cause.trim()))
            return partial;
        names[pkg.name] = true;
        if (!pkg.pending) continue;
        if (pkg.result === "unknown") incomplete = true;
        else if (pkg.result === "updated") result.updated++;
        else unchanged.push(pkg);
    }
    // An incomplete inventory can still establish individual results.
    // Show those without claiming a total for the whole run.
    result.packages = unchanged;
    // The daily run never rebuilds Quickshell. A mismatch or an unreadable
    // compatibility check holds restart until Update all can check it.
    if (value.engine && ["mismatch", "unread"].indexOf(value.engine.state) >= 0) {
        result.status = "failed";
        result.restartHeld = true;
        return result;
    }
    if (incomplete) {
        if (value.status !== "failed") result.status = "incomplete";
        return result;
    }
    if (value.status === "failed") return result;
    if (unchanged.length !== value.unchanged) return partial;
    result.unchanged = unchanged.length;
    return result;
}

// The facts reader's engine-qt verb owns the compatibility check. Only a
// clean match or absence can release advice held by a past daily run.
function compatibleEngine(done, output, errors) {
    return !!done && done.code === 0 && done.status === 0 && errors === ""
        && (output === "state match\n" || output === "state absent\n");
}

// The notice's own links beside See log.
var ACCESS_LINK = "Allow system updates in Updates";
var PREPARED_LINK = "Show packages that wait";

function autoNotice(outcome, now, timeText, restartReading) {
    if (!isPlainObject(outcome)) return null;
    var time = Number.isSafeInteger(outcome.endedAt) ? timeText(outcome.endedAt, now) : "";
    var notice = { tone: "info", title: "Last Auto update", text: "", logRun: outcome.logRun,
        links: autoAccessNeeded(outcome) ? [ACCESS_LINK] : [] };
    var lines = [];
    if (outcome.status === "skipped") {
        notice.title = "Auto update skipped";
        if (outcome.cause) lines.push(outcome.cause);
    } else if (outcome.status === "failed") {
        notice.tone = "danger";
        notice.title = "Auto update failed";
        lines.push(autoAccessNeeded(outcome) ? "System updates need your permission." : outcome.cause || "Refresh to check which updates are available.");
        if (outcome.restartHeld && (!restartReading || restartReading.held !== false))
            lines.push("Choose Update all before you restart VGS.");
    } else if (outcome.status === "incomplete") {
        notice.tone = "warning";
        notice.title = "Auto update finished only in part";
        if (outcome.updated === undefined) lines.push("VGS could not read the full result of Auto update.");
        else lines.push("Some updates could not be checked." + (outcome.updated > 0
            ? " Updated " + countText(outcome.updated, "package") + "." : ""));
        lines.push("Refresh to see what is still available.");
    } else if (outcome.unchanged > 0) {
        notice.tone = "warning";
        notice.title = "Last Auto update left " + countText(outcome.unchanged, "package") + " unchanged";
    } else {
        lines.push(outcome.updated > 0 ? "Updated " + countText(outcome.updated, "package") + "." : "The packages were already up to date.");
    }
    if (outcome.packages) {
        lines = lines.concat(outcome.packages.rows);
        if (outcome.packages.more > 0)
            lines.push(countText(outcome.packages.more, "more package") + (notice.logRun ? " in the log." : " unchanged."));
    }
    if (outcome.decide) notice.links.push(PREPARED_LINK);
    if (outcome.unread) {
        lines.push("VGS could not read the packages it prepared. Use Update all to install them.");
        if (notice.tone === "info") notice.tone = "warning";
    }
    if (outcome.mise) {
        lines.push("mise tools: " + outcome.mise.text);
        if (outcome.mise.tone === "danger" || notice.tone === "info") notice.tone = outcome.mise.tone;
    }
    if (time !== "") lines.push(time);
    notice.text = lines.join("\n");
    return notice;
}

// One plain Callout keeps the result and the next step together. Engine
// repair must finish first; a restart remedy already gives the step. A
// stop with no remedy leaves the user nothing to do, and the rows already
// say what is still out of date, so it reads as no run.
function runNotice(outcome, restartReading) {
    var run = isPlainObject(outcome) && !(outcome.ended === "stopped" && outcome.remedy === "") ? outcome : null;
    var reading = isPlainObject(restartReading) ? restartReading : {};
    var owed = reading.owed === true && reading.held !== true;
    var unread = reading.unread === true;
    var restartText = "Restart the computer to finish installing updates.";
    var unreadText = "VGS could not check whether the computer needs a restart. Check your system’s update history before deciding.";
    if (run !== null && run.ended !== "finished") {
        if (reading.held === true && (run.remedy === "computer-restart" || run.remedy === "shell-restart")) return null;
        var text = run.text;
        if (run.remedy !== "update-all" && run.remedy !== "computer-restart") {
            if (owed) text += "\n" + restartText;
            else if (unread) text += "\n" + unreadText;
        }
        return { tone: run.ended === "stopped" ? "warning" : "danger", title: run.title, text: text };
    }
    if (owed) {
        var finished = run !== null;
        var step = finished ? "Restart the computer to finish installing them." : restartText;
        return { tone: "warning", title: finished ? "Updates installed" : "Restart needed",
            text: unread ? step + "\n" + unreadText : step };
    }
    return unread ? { tone: "warning", title: "", text: unreadText } : null;
}

// `Checked <time>` for `lastCheck` at NOW, or `Never checked`. `timeText`
// is qs.Commons Timestamp.text, the shell's one wording of a past moment,
// handed in by the caller because bin/check and bin/facts load this file
// under node with no module bindings.
function checkedText(lastCheck, now, timeText, historical) {
    if (typeof lastCheck !== "number") return "Never checked";
    if (historical === true) return "Last checked " + timeText(lastCheck, now);
    return "Checked " + timeText(lastCheck, now);
}

// The widget's tooltip: the summary title, one count row per source in the
// service's order, `check failed` for a source with no count, and the
// checked line.
function widgetTooltip(values, now, timeText) {
    var details = [];
    var sources = sourcesOf(values);
    var checking = valuesOf(values).checking === true;
    var historical = lastKnown(values);
    for (var i = 0; i < sources.length; i++) {
        var row = sources[i];
        var value = row.count !== null && !(row.count === 0 && row.unchecked > 0) ? row.count
            : checking && row.checking === true && !row.error ? "Checking" : "check failed";
        details.push({ label: row.label, value: value });
    }
    details.push({ secondary: checkedText(valuesOf(values).lastCheck, now, timeText, checking || historical) });
    return { title: summaryText(values), details: details };
}

// One package of a source as the window lists it: `name old → new`, or
// `name: N commits behind` for a plugin or theme checkout, whose old and
// new are commit ids.
function packageLine(pkg) {
    if (typeof pkg.behind === "number") return pkg.name + ": " + countText(pkg.behind, "commit") + " behind";
    var next = pkg.new !== null && /-git$/.test(pkg.name) ? "newest version" : pkg.new;
    if (pkg.old !== null && next !== null) return pkg.name + " " + pkg.old + " → " + next;
    if (next !== null) return pkg.name + " → " + next;
    return pkg.name;
}

// What the VGS row's detail says when it is behind and VGS runs no step for
// it, by the status's reason. None offers Update, so each names what
// installs the new version or what VGS needs to install it. A release
// package reads behind from GitHub's latest release, which its package
// manager may not offer yet, so the `package-manager` text promises no time.
var SELF_REASON_TEXT = {
    "package-manager": "Your package manager may not have it yet. Update all installs it as soon as it does.",
    "nix": "On NixOS, update the VGS input of your flake to get it.",
    "no-aur-helper": "To update VGS, install paru or yay, which install packages from the AUR."
};

// A VGS note names a new build even when it does not add to the pending total.
function sourceChipCount(row) {
    return row.count !== null && row.note && row.note.kind !== "installHelper" ? row.count + 1 : row.count;
}

var SYSTEM_FIRST_TEXT = "System packages come first, so that everything fits together.";

// The pipeline asks once with candidate sources to admit the system step,
// then again with the accepted sources and the snapshot probe's result.
// The window knows only the setting and plans the single row's Update.
function updatePlan(input) {
    var sources = input.sources;
    var files = sources.filter(function (id) { return hasOwn(SOURCES, id) && /-file$/.test(id); });
    var aur = sources.indexOf("aur") !== -1;
    var vgs = sources.indexOf("vgs") !== -1;
    var step = vgs ? input.step : "";
    var reason = input.reason || "";
    var systemFirst = aur || files.length > 0 || ["rebuild", "install-helper", "aur-upgrade", "parts"].indexOf(step) !== -1;
    if (input.addSystem && input.primary && systemFirst && sources.indexOf(input.primary) === -1)
        sources = [input.primary].concat(sources);

    // The tracked build runs inside AUR when AUR was admitted. A press on
    // the VGS row alone rebuilds it separately with the available helper.
    if (step === "aur-upgrade" && !aur) step = "rebuild";
    if (step === "rebuild" && input.helperPresent === false) step = "install-helper";
    if (step === "install-helper" && input.helperPresent === true) step = "rebuild";
    if (step === "none" && reason === "no-aur-helper" && input.packageName === "vgshell" && input.aurAvailable)
        reason = "package-manager";

    var rebuild = step === "rebuild" || step === "install-helper";
    var upgrades = aur || files.length > 0 || (!!input.primary && sources.indexOf(input.primary) !== -1);
    var replaces = !input.systemBlocked && (upgrades || rebuild || step === "parts");
    var snapshot = replaces && input.snapshotSetting === "auto" && !!input.snapshotTool && !!input.elevator;
    var snapshotLine = "";
    if (replaces) {
        if (input.snapshotSetting === "off") snapshotLine = "Snapshot: turned off in the settings";
        else if (!input.snapshotTool) snapshotLine = "Snapshot: none, because neither Snapper nor Timeshift is installed";
        else if (!input.elevator) snapshotLine = "Snapshot: none, because VGS has no administrator rights";
        else snapshotLine = "Snapshot: made first, with " + input.snapshotTool;
    }

    var after = aur ? "after AUR updates" : "after the system upgrade";
    var label;
    switch (step) {
    case "self": label = "update VGS"; break;
    case "parts": label = "update the packages VGS needs after the system upgrade"; break;
    case "rebuild": label = "rebuild the VGS package " + after; break;
    case "install-helper": label = "install paru, then rebuild the VGS package " + after; break;
    case "aur-upgrade":
        label = "the AUR updates install the new VGS package";
        label += input.buildVersion ? " (" + input.buildVersion + ")." : ". The build version could not be checked.";
        label += " paru may show an older number.";
        break;
    case "none":
        switch (reason) {
        case "no-aur-helper": label = "a new version is out, but this computer has no paru or yay to install it"; break;
        case "package-manager": label = "your package manager updates it"; break;
        case "nix": label = "your flake updates it"; break;
        default: label = "current";
        }
        break;
    default: label = "could not check for an update";
    }
    if (input.systemBlocked && (rebuild || step === "aur-upgrade" || step === "parts"))
        label = "skip the package update because the system upgrade is unavailable";
    var snapshotDetail = vgs && (rebuild || step === "parts") && input.snapshotSetting === "auto"
        ? "Makes a snapshot first if Snapper or Timeshift is set up." : "";
    return {
        sources: sources, fileSources: files, step: step, upgrades: upgrades, rebuild: rebuild, replaces: replaces,
        systemText: systemFirst ? SYSTEM_FIRST_TEXT : "", snapshot: snapshot, snapshotLine: snapshotLine,
        snapshotDetail: snapshotDetail, vgsLine: vgs ? "VGS: " + label : ""
    };
}

function checkingName(source) {
    var label = sourceLabel(source);
    if (label === "System") return "system packages";
    if (["Plugins", "Themes", "Verified packages", "Release packages"].indexOf(label) >= 0) return label.toLowerCase();
    return label;
}

// PackageManagers.js reports failed AUR lookups alongside known updates,
// or timeout=SECONDS when the entire package query expired.
function packageRetryDetail(row) {
    if (row.source === "aur" && row.unchecked > 0) return countText(row.unchecked, "package source") + " could not be checked.";
    if (row.source === "packages" || row.source === "plugins" || row.source === "themes" || row.source === "vgs") return "";
    var timed = /^timeout=([1-9][0-9]*)$/.exec(String(row.error));
    if (timed === null) return "";
    var seconds = Number(timed[1]);
    var label = sourceLabel(row.source);
    var duration = seconds % 60 === 0 ? countText(seconds / 60, "minute") : countText(seconds, "second");
    return (label === "System" ? "System packages" : label) + " did not answer within " + duration + ".";
}

function retryableSource(sources, id) {
    return id !== "" && sources.some(function (row) { return row.source === id && packageRetryDetail(row) !== ""; });
}

// A row's badge, Update and detail: an error first, then the VGS
// row's note, then the count. The window wraps unique detail under the row.
function rowReading(row, snapshotSetting) {
    var failed = row.count === null;
    var error = row.error === null || row.error === undefined ? "" : String(row.error);
    var count = sourceChipCount(row);
    var retryDetail = packageRetryDetail(row);
    if (retryDetail !== "") {
        if (typeof row.retryFailure === "string" && row.retryFailure !== "") retryDetail += " " + row.retryFailure;
        return { badge: count > 0 ? badgeText(count) : "Failed", badgeTone: "warning", updatable: count > 0, retryable: true, detail: retryDetail };
    }
    if (error !== "") return { badge: failed ? "Failed" : badgeText(count), badgeTone: "warning", updatable: !failed && row.count > 0, detail: errorText(error, true) };
    if (failed) return { badge: "Failed", badgeTone: "neutral", updatable: false, detail: "" };
    var note = row.note === undefined ? null : row.note;
    var badge = { badge: badgeText(count), badgeTone: count > 0 ? "accent" : "neutral" };
    var isGitPackage = row.source === "vgs" && (row.packages || []).some(function (pkg) { return pkg.name === "vgshell-git"; });
    var step = note && note.kind === "installHelper" ? "install-helper"
        : note && note.kind === "aurUpgrade" ? "aur-upgrade"
        : isGitPackage && row.count > 0 ? "rebuild"
        : row.source === "vgs" && (row.packages || []).some(function (pkg) { return pkg.part === true; }) ? "parts" : "";
    var plan = updatePlan({ sources: [row.source], step: step, snapshotSetting: snapshotSetting });
    var updatable = row.count > 0;
    var detail = plan.snapshotDetail;
    if (note !== null) {
        switch (note.kind) {
        case "installHelper": return Object.assign(badge, { updatable: updatable, actionText: "Install paru and update",
            detail: ["To update, VGS needs paru or yay.", detail, "The update window asks for your password if needed."].filter(Boolean).join(" ") });
        case "reason":
            if (!hasOwn(SELF_REASON_TEXT, note.reason)) throw new Error("updates: self reason " + JSON.stringify(note.reason) + " has no text");
            return Object.assign(badge, { updatable: updatable, detail: SELF_REASON_TEXT[note.reason] });
        case "aurUpgrade": return Object.assign(badge, { updatable: true, detail: detail });
        default: throw new Error("updates: row note " + JSON.stringify(note.kind) + " is not one of installHelper, aurUpgrade, reason");
        }
    }
    return Object.assign(badge, { updatable: updatable, detail: updatable ? detail : "" });
}

// The window's rows, one per published source in the service's order:
// { key, source, label, icon, badge, badgeTone, updatable, actionText,
// detail, lines, more }. `detail` is rowReading's, `lines` the packages
// the shared status lists, `more` the `+N more` it omitted, "" for none. A
// source with an error keeps its row and names the error; only a source
// with a count above zero offers its own Update, and the VGS row offers it
// for a step that runs, also `aur-upgrade`, whose update the AUR row counts.
function windowRows(values, snapshotSetting) {
    var v = valuesOf(values);
    var sources = sourcesOf(v);
    var historical = lastKnown(v);
    var rows = [];
    for (var i = 0; i < sources.length; i++) {
        var row = sources[i];
        var reading = rowReading(row, snapshotSetting);
        var packages = Array.isArray(row.packages) ? row.packages : [];
        var spinning = v.checking === true && row.checking === true;
        var actionable = v.checking === true ? row.checking === false
            : !historical || (v.admission === "online" && row.checked === true);
        rows.push({
            key: row.source,
            source: row.source,
            label: row.label,
            icon: sourceIcon(row.source),
            badge: spinning && row.count === null && !row.error ? "" : reading.badge,
            spinning: spinning,
            badgeTone: reading.badgeTone,
            updatable: actionable && reading.updatable,
            retryable: row.retryBlocked === true ? false : reading.retryable,
            actionText: reading.actionText,
            detail: reading.detail,
            lines: packages.map(packageLine),
            more: typeof row.more === "number" && row.more > 0 ? "+" + row.more + " more" : ""
        });
    }
    return rows;
}

function lastKnown(values) {
    var v = valuesOf(values);
    return v.checking !== true && (v.admission === "offline" || v.admission === "unavailable"
        || (isPlainObject(v.checkState) && v.checkState.tone === "danger"));
}

function updateDisabledReason(values) {
    var v = valuesOf(values);
    if (v.checking === true) return "An update check is running. Wait for it to finish.";
    if (v.admission === "offline") return "There is no internet connection. Connect, then press Refresh.";
    if (v.admission === "unavailable") return "Could not check internet access. Press Refresh.";
    if (lastKnown(v)) return "The update check failed. Press Refresh.";
    return "";
}

// The argv `shell.tui.run` takes for a window action: `update` for every
// source, `update-source` with the row's source for one, `log` for the
// last run's log, `prepared` for what the last Auto update left ready, or
// for the one flagged recipe SOURCE names as [base, tree].
function tuiRequest(action, source) {
    switch (action) {
    case "all": return { name: "update", args: [] };
    case "source":
        if (typeof source !== "string" || source === "") throw new Error("updates: action source needs a source");
        return { name: "update-source", args: [source] };
    case "log": return { name: "log", args: [] };
    case "install": return { name: "prepared", args: [] };
    case "anyway": return { name: "prepared", args: ["--anyway"].concat(source) };
    case "auto-log":
        if (typeof source !== "string" || !/^[a-z0-9][a-z0-9-]*$/.test(source)) throw new Error("updates: invalid Auto update run");
        return { name: "log", args: ["auto", source] };
    default: throw new Error("updates: action " + JSON.stringify(action) + " is not one of all, source, log, install, anyway, auto-log");
    }
}

// The line a refused request leaves in the window, "" for `ok` and for the
// answers `check` gives, `started` and `queued`.
function replyLine(reply) {
    if (reply === "ok" || reply === "started" || reply === "queued" || reply === "busy" || /^refused: tui=\S+ reason=busy$/.test(reply)) return "";
    var auto = /^refused: auto-update=running(?: since=(\d\d?:\d\d(?: [AP]M)?))?$/.exec(reply);
    if (auto) return (auto[1] ? "Auto update has been running since " + auto[1] : "Auto update is running")
        + ". See the result in Updates when it finishes.";
    if (/reason=launcher-missing/.test(reply)) return "The setup window could not open. VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it.";
    return "VGS could not open the update action. Try again.";
}
