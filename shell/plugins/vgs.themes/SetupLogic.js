.pragma library
.import qs.Commons 1.0 as Commons

// Keep setup-report decisions pure so scripts/test-themes-setup.js
// can run them under Node (docs/architecture/themes.md § Targets).

var TARGET = "chromium";
var STATES = ["not-detected", "absent", "done"];
var STATUS_LIST_MAX = 32;
var LABEL_MAX = 60;
var HINT_MAX = 200;

// The text of the `browserTheming` value for a report that failed or does
// not parse, which the service reads to log the report's stderr.
var UNKNOWN_TEXT = "VGS could not check the themes for your browser.";
// A browser theming state the user cannot act on offers no action, its
// hint saying why and what changes that
// (PluginLogic.statusDeclarationFits). Each Settings open asks for a scan,
// which checks the setup again.
var RECHECK_HINT = "Open Settings again to retry the check";

// The `browserTheming` status value, a `state`, for TEXT, the setup
// report's stdout, and CODE, its exit code, null for a report that did not
// start: Installed once the writer is on
// PATH; Not installed with the manifest's Turn on action
// offered while a Chromium-family browser is and the writer is not, in the
// info tone of an optional step; No
// browser found while none is; not shipped for a tree whose targets hold
// no chromium setup, as the smoke's sandbox tree ships none. A report that
// failed or does not parse reads as unknown, in the info tone, and
// offers nothing.
function browserTheming(text, code) {
    var unknown = function (why) {
        console.warn("themes: setup=" + why);
        return { tone: "info", text: UNKNOWN_TEXT, available: false, hint: RECHECK_HINT };
    };
    if (code === null) return unknown("did not start");
    if (code !== 0) return unknown("exited " + code);
    var report;
    try {
        report = JSON.parse(text);
    } catch (e) {
        return unknown("printed no report");
    }
    var rows = report !== null && typeof report === "object" && Array.isArray(report.setups) ? report.setups : null;
    if (rows === null) return unknown("printed no report");
    var row = null;
    for (var i = 0; i < rows.length; i++)
        if (rows[i] !== null && typeof rows[i] === "object" && rows[i].name === TARGET) row = rows[i];
    if (row === null) return { tone: "info", text: "This version of VGS cannot put themes in your browser", available: false, hint: "Check for an update that supports browser themes" };
    switch (row.state) {
    case "done": return { tone: "ok", text: "Installed" };
    case "absent": return { tone: "info", text: "Off", action: true };
    case "not-detected": return { tone: "info", text: "No browser found that can use themes", available: false, hint: "Install Chromium, Chrome, Edge or Brave, then open Settings again" };
    }
    return unknown("named the state " + JSON.stringify(row.state) + ", not one of " + STATES.join(", "));
}

function truncated(text, max) {
    var chars = Array.from(String(text));
    return chars.length <= max ? chars.join("") : chars.slice(0, max - 1).join("") + "…";
}

function displayFile(file, home) {
    return typeof home === "string" && home !== "" && file.indexOf(home + "/") === 0 ? "~" + file.slice(home.length) : file;
}

function wiring(text, code) {
    var unknown = function (why) {
        console.warn("themes: wiring=" + why);
        return null;
    };
    if (code === null) return unknown("did not start");
    if (code !== 0) return unknown("exited " + String(code));
    var report;
    try {
        report = JSON.parse(text);
    } catch (e) {
        return unknown("printed no report");
    }
    var rows = report !== null && typeof report === "object" && Array.isArray(report.wiring) ? report.wiring : null;
    if (rows === null) return unknown("printed no report");
    var home = report.home;
    var items = [];
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row === null || typeof row !== "object" || typeof row.app !== "string" || typeof row.file !== "string") return unknown("printed a malformed row");
        if (row.state !== "wired" && row.state !== "unreadable" && row.state !== "not-wired") return unknown("named the state " + JSON.stringify(row.state));
        if (row.line !== null && typeof row.line !== "string") return unknown("printed a malformed line");
        if (row.state === "not-wired" && (typeof row.reason !== "string" || row.reason.trim() === "")) return unknown("printed a malformed reason");
        var file = displayFile(row.file, home);
        var detail = row.state === "not-wired" ? "VGS did not change this file: " + row.reason + ". Check the file and apply the theme again."
            : row.state === "unreadable" ? "VGS could not read the file. Check its permissions and apply the theme again." : row.line;
        var hint = detail === null ? file : file + ": " + detail;
        // Clip the visible words before adding the encoded target, so a
        // long path cannot cut the reference in half.
        items.push({ label: truncated(row.app, LABEL_MAX), value: row.state === "wired" ? "present" : row.state === "not-wired" ? "absent" : "unavailable", hint: Commons.PageReference.fileReference(truncated(hint, HINT_MAX), row.file), sort: row.app + "\n" + row.file });
    }
    items.sort(function (a, b) { return a.sort < b.sort ? -1 : a.sort > b.sort ? 1 : 0; });
    if (items.length > STATUS_LIST_MAX) {
        var hidden = items.length - (STATUS_LIST_MAX - 1);
        items = items.slice(0, STATUS_LIST_MAX - 1);
        items.push({ label: "More files", value: "present", hint: hidden + " more files are not listed" });
    }
    return items.map(function (item) { return { label: item.label, value: item.value, hint: item.hint }; });
}
