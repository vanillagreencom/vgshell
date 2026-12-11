.pragma library
.import "WidgetView.js" as View

function matches(query, values) {
    var wanted = String(query).trim().toLocaleLowerCase();
    return wanted === "" || values.some(function (value) { return String(value).toLocaleLowerCase().indexOf(wanted) !== -1; });
}

// A matching turn keeps its whole conversation available to open.
function search(sessions, query) {
    return sessions.filter(function (session) {
        return matches(query, [session.title]) || session.turns.some(function (row) {
            return matches(query, [row.text, row.role === "user" ? "You" : "Jarvis"]);
        });
    });
}

function tasks(rows, query) {
    return rows.filter(function (row) { return matches(query, [row.goal, row.agent, row.state]); });
}

// Audit publishes operation/effect categories, never their argument values.
// These labels preserve what failed without inventing a target or filename.
function operation(row) {
    var labels = {
        "web.search": "Searching the web",
        "help": "Reading help", "memory.search": "Searching memory notes", "memory.read": "Reading memory notes",
        "memory.propose": "Adding a memory note", "memory.replace": "Replacing a memory note",
        "fleet.request": "Sending a fleet request", "fleet.forward": "Forwarding a request to your main Jarvis",
        "fleet.forward.stop": "Stopping forwarding",
        "windows.list": "Listing windows", "windows.focus": "Focusing a window",
        "windows.reveal": "Revealing a window", "windows.move": "Moving a window", "windows.resize": "Resizing a window",
        "windows.close": "Closing a window", "windows.fullscreen": "Changing a window's full-screen state",
        "windows.float": "Changing a window's floating state", "windows.workspace": "Moving a window to a workspace",
        "workspaces.list": "Listing workspaces", "workspaces.focus": "Showing a workspace",
        "workspaces.special": "Toggling a special workspace", "windows.monitor": "Focusing a monitor",
        "apps.list": "Listing applications", "apps.launch": "Launching an application", "apps.terminal": "Opening a terminal",
        "apps.open": "Opening a file or folder", "apps.url": "Opening a web address",
        "input.text": "Typing text", "input.key": "Pressing a key", "input.click": "Clicking", "input.scroll": "Scrolling",
        "clipboard.read": "Reading the clipboard", "clipboard.write": "Writing to the clipboard",
        "media.play": "Playing media", "media.pause": "Pausing media", "media.next": "Playing the next media item",
        "media.volumeStep": "Changing the volume", "media.volume": "Setting the volume", "media.mute": "Changing mute",
        "media.brightness": "Changing brightness", "notify.notification": "Showing a notification",
        "files.list": "Listing files", "files.read": "Reading a file", "files.search": "Searching files",
        "files.write": "Writing a file", "files.move": "Moving a file", "files.delete": "Deleting a file",
        "vision.screen": "Reading the screen", "vision.monitor": "Reading a monitor", "vision.window": "Reading a window",
        "vision.region": "Reading a screen region", "vision.area": "Reading a selected screen area",
        "task.start": "Starting a coding task", "harness.files": "Changing files through the brain's program",
        "harness.command": "Running a command through the brain's program", "release": "Sending content"
    };
    if (row.tool === "browser") return row.effect === "read" ? "Reading a web page"
        : row.effect === "input" ? "Interacting with a web page" : row.effect === "external" ? "Submitting a web form" : "Using the browser";
    if (row.tool === "shell.argv") return row.effect === "read" ? "Reading command output"
        : row.effect === "external" ? "Running a command with network access" : "Running a command";
    if (row.tool === "shell.line") return row.effect === "external" ? "Running shell text with network access" : "Running shell text";
    return labels[row.tool] === undefined ? "The action" : labels[row.tool];
}

// A failed turn's record names its cause's category and what Session did
// (Audit.js fault rows); the row shows the category's plain words and
// never the keyed cause, except the name of a Codex feature or catalog key
// VGS has not checked, which says what to check. A conversation stopped by an account, model or
// setup cause fails the same way when asked again (ChainedEngine.js CAUSES),
// so its row opens Jarvis Settings, where that cause is fixed.
var SETTINGS_FAULTS = ["account", "model", "setup"];
var CODEX_NAMED = /^brain=codex-(?:feature|catalog) name=([A-Za-z0-9_-]{1,64})$/;
function faultProblem(row) {
    if (row.action !== "restarted" && row.action !== "stopped")
        throw new Error("jarvis history: action=" + JSON.stringify(row.action) + " unexpected");
    var settings = row.action === "stopped" && SETTINGS_FAULTS.indexOf(row.category) !== -1;
    var setting = CODEX_NAMED.exec(row.cause);
    var named = setting === null ? "" : "Codex turned on a setting that VGS has not checked: " + setting[1] + ". ";
    return { title: View.faultWords(row.category) + ".",
        body: row.action === "restarted" ? named + "VGS restarted Jarvis in a new conversation." : named + "Jarvis stopped the conversation.",
        action: settings ? "Jarvis settings" : "Ask Jarvis again", settings: settings };
}

// A problem carries its audit record's time, which History groups and
// sorts it by (entries).
function problem(row) {
    var shown = explain(row);
    shown.at = Date.parse(row.time);
    return shown;
}

function explain(row) {
    if (row.kind === "fault") return faultProblem(row);
    var voice = {
        "key-refused": "The voice service refused the saved key.",
        "voice-stopped": "The voice service stopped before finishing."
    };
    if (row.cause !== null) return { title: "Voice stopped.", body: voice[row.cause], action: "Voice settings", settings: true };
    var outcome = row.decision === "refuse" ? " was refused." : row.decision === "withhold" ? " was withheld."
        : row.outcome === "failed" ? " failed." : " has an unknown result.";
    var causes = {
        expired: "The approval expired before the action ran.",
        "no-hold": "There was no request waiting for approval.",
        identity: "The request changed before approval.",
        source: "This source could not authorize the action.",
        early: "The request was answered before it was shown.",
        "input-request-busy": "The desktop had too many requests to check where the input would go.",
        "input-request-refused": "The desktop refused the request to check where the input would go.",
        "input-request-timeout": "The desktop did not answer in time to check where the input would go.",
        "input-desktop-busy": "The desktop was already checking where input would go.",
        "input-desktop-timeout": "The desktop took too long to check where the input would go.",
        "input-observation": "Jarvis could not check where the input would go.",
        "input-point": "Jarvis did not have a valid point on the screen.",
        "input-layers": "Jarvis could not check which desktop surfaces were visible.",
        "input-layer-output": "Jarvis could not identify the screen that would receive the input.",
        "input-layer-shape": "Jarvis could not check where a desktop surface was on the screen.",
        "input-window-shape": "Jarvis could not check where a window was on the screen.",
        "input-overlap": "Windows overlap at that point. Jarvis could not tell which would receive the input.",
        "input-target": "Jarvis could not find a target for the input.",
        "input-unknown-application": "Jarvis could not identify the application that would receive the input.",
        "input-identity": "Jarvis could not identify the destination for this approval.",
        "input-target-changed": "The window or site changed before Jarvis sent the input.",
        "input-cursor-unverified": "Jarvis could not verify the pointer’s position.",
        "input-shortcuts-changed": "The desktop shortcuts changed while Jarvis checked the input.",
        "input-keymap-busy": "The desktop was busy checking the keyboard layout.",
        "input-keymap-inactive": "The keyboard layout was no longer available.",
        "input-keymap-unavailable": "Jarvis could not read the keyboard layout.",
        "input-keymap-changed": "The keyboard layout changed while Jarvis checked the input.",
        "input-size": "The text was too long to type in one action.",
        "input-daemon-unavailable": "The service that sends pointer input was unavailable.",
        "own-shortcut": "This text could trigger one of Jarvis’s shortcuts.",
        "jarvis-chord": "This key combination could trigger one of Jarvis’s shortcuts.",
        "key-context": "Jarvis could not verify the key combination against the desktop shortcuts.",
        "text-context": "Jarvis could not check which desktop shortcuts the text might trigger.",
        "browser-target": "Jarvis could not identify the site for this browser action.",
        "browser-reference": "Jarvis could not find the page element for this action.",
        "desktop-target": "This input needs a desktop window.",
        "protected-target": "Jarvis cannot send input to this protected window.",
        "password-target": "Jarvis cannot enter input in a password field.",
        "session-locked": "The desktop was locked.",
        "terminal-input": "Jarvis cannot send keys or pointer input to a terminal.",
        "terminal-text": "Typing into a terminal needs the Trusted safety level in Jarvis settings.",
        "unconfined-command": "Running this command needs the Trusted safety level in Jarvis settings.",
        "voice-physical": "This approval needs your keyboard or pointer.",
        "voice-timing": "The spoken answer arrived outside the approval time."
    };
    // Audit stores fixed cause codes. Unmapped codes still get safe display text.
    var body = row.refusal !== null ? (causes[row.refusal] ?? "Jarvis refused this action.")
        : row.decision === "refuse" ? "Jarvis did not run this action and recorded no reason."
        : row.decision === "withhold" ? "Jarvis did not send the content and recorded no reason."
        : row.outcome === "failed" ? "The action started but did not finish. Jarvis recorded no cause."
        : "Jarvis lost the result, so the action may have run. Check the result before you ask again.";
    return { title: operation(row) + outcome, body: body, action: "Ask Jarvis again", settings: false };
}

function problems(rows, query) {
    return rows.map(function (row) {
        var shown = problem(row);
        return { title: shown.title, body: shown.body, action: shown.action, settings: shown.settings, at: shown.at };
    }).filter(function (row) { return matches(query, [row.title, row.body]); });
}

// The service's answered-question record (Service.qml recordOwnerAskReply)
// belongs to the home it was written under; another home shows none.
function answered(record, home) {
    return record === undefined || record === null || record.home !== home ? [] : record.rows;
}

var KINDS = ["all", "conversation", "task", "problem", "answered"];

// One History list, newest first. Each entry's key stays the same across
// republishes of its source, so a keyed model keeps the row's delegate; the
// kind prefix keeps an id of one kind from matching another's. Equal times
// order by key, so the order never depends on the engine's sort.
function entries(sources, query, kind) {
    if (KINDS.indexOf(kind) === -1) throw new Error("jarvis history: kind=" + JSON.stringify(kind) + " unexpected");
    var rows = [];
    var add = function (name, list, key, at) {
        if (kind !== "all" && kind !== name) return;
        for (var row of list) rows.push({ key: name + ":" + key(row), kind: name, at: at(row), row: row });
    };
    add("conversation", search(sources.sessions, query), function (row) { return row.id; }, function (row) { return row.started; });
    add("task", tasks(sources.tasks, query), function (row) { return row.id; }, function (row) { return row.createdAt; });
    add("problem", problems(sources.problems, query), function (row) { return row.at + ":" + row.title; }, function (row) { return row.at; });
    add("answered", sources.answered.filter(function (row) { return matches(query, [row.what, row.askedBy, row.text]); }),
        function (row) { return row.requestId; }, function (row) { return row.repliedAt; });
    return rows.sort(function (a, b) { return b.at - a.at || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0); });
}

// Today runs from local midnight, and This week holds the six calendar days
// before it. Date's calendar arithmetic keeps both bounds on local midnight
// across a daylight-saving change, when a day is 23 or 25 hours long.
function groups(rows, now) {
    var day = new Date(now);
    day.setHours(0, 0, 0, 0);
    var today = day.getTime();
    day.setDate(day.getDate() - 6);
    var week = day.getTime();
    var named = [{ name: "Today", rows: [] }, { name: "This week", rows: [] }, { name: "Earlier", rows: [] }];
    for (var row of rows) named[row.at >= today ? 0 : row.at >= week ? 1 : 2].rows.push(row);
    return named.filter(function (group) { return group.rows.length > 0; });
}
