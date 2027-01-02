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
        "help": "Reading help", "memory.search": "Searching your notes", "memory.read": "Reading your notes",
        "memory.propose": "Adding a note", "memory.replace": "Replacing a note",
        "fleet.request": "Asking your other agents", "fleet.forward": "Asking Jarvis on your main computer",
        "fleet.forward.stop": "Ending the questions to your main computer",
        "windows.list": "Listing windows", "windows.focus": "Going to a window",
        "windows.reveal": "Showing a window", "windows.move": "Moving a window", "windows.resize": "Resizing a window",
        "windows.close": "Closing a window", "windows.fullscreen": "Changing full screen",
        "windows.float": "Letting a window float", "windows.workspace": "Moving a window to a workspace",
        "workspaces.list": "Listing workspaces", "workspaces.focus": "Showing a workspace",
        "workspaces.special": "Showing or hiding a scratchpad", "windows.monitor": "Going to a display",
        "apps.list": "Looking at your apps", "apps.launch": "Opening an app", "apps.terminal": "Opening a terminal",
        "apps.open": "Opening a file or folder", "apps.url": "Opening a web address",
        "input.text": "Typing text", "input.key": "Pressing a key", "input.click": "Clicking", "input.scroll": "Scrolling",
        "clipboard.read": "Reading what you copied", "clipboard.write": "Copying text",
        "media.play": "Playing media", "media.pause": "Pausing media", "media.next": "Playing the next one",
        "media.volumeStep": "Changing the volume", "media.volume": "Setting the volume", "media.mute": "Muting or unmuting",
        "media.brightness": "Changing brightness", "notify.notification": "Showing a notification",
        "files.list": "Listing files", "files.read": "Reading a file", "files.search": "Searching files",
        "files.write": "Writing a file", "files.mkdir": "Creating a folder",
        "files.move": "Moving a file", "files.delete": "Deleting a file",
        "vision.screen": "Looking at the screen", "vision.monitor": "Looking at a display", "vision.window": "Looking at a window",
        "vision.region": "Looking at a part of the screen", "vision.area": "Looking at the part you chose",
        "task.start": "Starting a coding task", "screen.task": "Running a Skydive task",
        "screen.show": "Showing where something is on the screen",
        "harness.files": "Changing files",
        "harness.command": "Running a command", "release": "Sending content"
    };
    if (row.tool === "browser") return row.effect === "read" ? "Reading a web page"
        : row.effect === "input" ? "Using a web page" : row.effect === "external" ? "Sending a web form" : "Using the browser";
    if (row.tool === "shell.argv") return row.effect === "read" ? "Reading the result of a command"
        : row.effect === "external" ? "Running a command that uses the internet" : "Running a command";
    if (row.tool === "shell.line") return row.effect === "external" ? "Running commands that use the internet" : "Running commands";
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
        body: row.action === "restarted" ? named + "VGS started a new conversation." : named + "Jarvis stopped the conversation.",
        action: settings ? "Jarvis settings" : "Ask Jarvis again", settings: settings };
}

// Causes with nothing for the owner to do: he chose them himself, a newer
// request took their place, or the same request is refused every time.
var SETTLED = ["cancel", "stop", "replaced", "privilege-elevation", "protected-path", "outside-home",
    "jarvis-chord", "protected-target", "password-target", "terminal-input", "area-cancelled"];
// Causes that Jarvis's Settings page can lift.
var SETTINGS_CAUSES = ["terminal-text", "unconfined-command", "allowed-grants", "policy-profile", "executor-unavailable",
    "ocr-unavailable", "private-window"];
// A program of a screen reading and how it ended (JarvisProtocol
// VISION_ENDS). A stop is the request's own; any other end is the program's.
var VISION_END = /^(grim|magick|slurp|tesseract)-(.+)$/;

// A problem carries its audit record's time, which History groups and
// sorts it by (entries), as a fold of one (problems).
function problem(row) {
    var shown = explain(row);
    shown.at = shown.since = Date.parse(row.time);
    shown.count = 1;
    return shown;
}

function explain(row) {
    if (row.kind === "fault") return faultProblem(row);
    var voice = {
        "key-refused": "The voice service refused the saved key.",
        "voice-stopped": "The voice service stopped before finishing."
    };
    if (row.cause !== null && row.tool === "release") return { title: "Voice stopped.", body: voice[row.cause], action: "Voice settings", settings: true };
    var outcome = row.decision === "refuse" ? " was refused." : row.decision === "withhold" ? " was withheld."
        : row.outcome === "failed" ? " failed." : " has an unknown result.";
    var causes = {
        expired: "The approval expired before the action ran.",
        "no-hold": "There was no request waiting for approval.",
        identity: "The request changed before approval.",
        source: "The answer came from a place that cannot approve this action.",
        early: "The request was answered before it was shown.",
        "input-request-busy": "The computer was too busy, so Jarvis did not click or type.",
        "input-request-refused": "Jarvis could not see where it would click or type, so it did neither.",
        "input-request-timeout": "Jarvis could not see where it would click or type, so it did neither.",
        "input-desktop-busy": "Jarvis could not see where it would click or type, so it did neither.",
        "input-desktop-timeout": "Jarvis could not see where it would click or type, so it did neither.",
        "input-observation": "Jarvis could not see where it would click or type, so it did neither.",
        "input-point": "Jarvis could not see where it would click or type, so it did neither.",
        "input-layers": "Jarvis could not see where it would click or type, so it did neither.",
        "input-layer-output": "Jarvis could not see where it would click or type, so it did neither.",
        "input-layer-shape": "Jarvis could not see where it would click or type, so it did neither.",
        "input-window-shape": "Jarvis could not see where it would click or type, so it did neither.",
        "input-overlap": "Windows overlap at that point. Jarvis could not tell which would receive the input.",
        "input-target": "Jarvis could not see where it would click or type, so it did neither.",
        "input-unknown-application": "Jarvis could not see where it would click or type, so it did neither.",
        "input-identity": "Jarvis could not tell which window or website this was for, so it did not click or type.",
        "input-target-changed": "The window or website changed, so Jarvis did not click or type.",
        "input-cursor-unverified": "Jarvis could not see where it would click or type, so it did neither.",
        "input-shortcuts-changed": "Your shortcuts for Jarvis changed meanwhile, so it did not press the keys.",
        "input-keymap-busy": "Jarvis could not check your keyboard layout, so it did not press the keys.",
        "input-keymap-inactive": "Jarvis could not check your keyboard layout, so it did not press the keys.",
        "input-keymap-unavailable": "Jarvis could not check your keyboard layout, so it did not press the keys.",
        "input-keymap-changed": "Your keyboard layout changed meanwhile, so Jarvis did not press the keys.",
        "input-size": "The text was too long to type in one action.",
        "input-daemon-unavailable": "The service that sends pointer input was unavailable. Check that ydotoold is running for ydotool, then ask Jarvis again.",
        "jarvis-chord": "This key combination could trigger one of Jarvis’s shortcuts.",
        "key-context": "Jarvis could not check what these keys do, so it did not press them.",
        "text-context": "Jarvis could not be sure that typing starts no shortcut, so it did not type. Check that your hyprland.lua loads the VGS settings.",
        "browser-target": "Jarvis could not tell which website this is.",
        "browser-reference": "Jarvis could not find this on the page.",
        "desktop-target": "This input needs a desktop window.",
        "protected-target": "Jarvis cannot send input to this protected window.",
        "password-target": "Jarvis cannot enter input in a password field.",
        "session-locked": "The desktop was locked.",
        "terminal-input": "Jarvis cannot send keys or pointer input to a terminal.",
        "terminal-text": "Typing into a terminal needs Trusted under Permissions in Jarvis settings.",
        "unconfined-command": "Running this command needs Trusted under Permissions in Jarvis settings.",
        "voice-physical": "This approval needs your keyboard or pointer.",
        "voice-timing": "Your spoken answer came too early or while Jarvis was speaking, so it did not count.",
        cancel: "You said no to this request.",
        stop: "You stopped Jarvis before you answered this request.",
        replaced: "A newer request took this one's place.",
        close: "The conversation closed before you answered this request.",
        gate: "The desktop locked, or Jarvis was not set up, before you answered this request.",
        interrupt: "Jarvis was interrupted before you answered this request.",
        lease: "Jarvis stopped before you answered this request.",
        "new-conversation": "A new conversation started before you answered this request.",
        settings: "Your Jarvis settings or audio devices changed before you answered this request.",
        timeout: "You did not answer this request in time.",
        busy: "Jarvis was busy with another action.",
        "stale-turn": "Your request ended before this action could start.",
        "stale-action": "The request ended while this action was getting ready.",
        "router-closed": "Jarvis was stopping when this request came.",
        "audit-write": "Jarvis could not write its record of actions, so it did not act.",
        "allowed-grants": "Jarvis could not read the actions you always allow.",
        "policy-profile": "Jarvis could not read your Permissions.",
        "policy-changed": "The permission for this action changed before it started.",
        "input-grants": "Jarvis could not read where it may click and type.",
        "grant-limit": "This conversation reached its limit of apps and sites you allow input in. Start a new conversation first.",
        "executor-unavailable": "A program or connection this action needs was not ready. Jarvis settings show what is missing.",
        "unknown-tool": "Jarvis tried an action that does not exist.",
        "call-shape": "Jarvis did not say clearly which action it wanted.",
        "argument-shape": "Jarvis left out details of this action or gave wrong ones.",
        "browser-command": "Jarvis tried a browser action that does not exist.",
        "browser-arguments": "Jarvis left out details of this browser action or gave wrong ones.",
        "approval-size": "The request was too long to show you for approval.",
        "privilege-elevation": "Jarvis cannot run commands as an administrator.",
        "protected-path": "Jarvis cannot use this protected file or folder.",
        "outside-home": "Jarvis cannot use files outside your home folder.",
        "path-context": "Jarvis could not check which files are protected.",
        "path-resolution": "Jarvis could not find or check the file or folder.",
        "path-role": "Jarvis could not tell what would happen to the file.",
        "release-withheld": "The content was not approved for sending.",
        "release-failed": "Jarvis could not check whether it may send the content.",
        "turn-limit": "Jarvis can do this only once for each request.",
        "turn-taint": "The request used content from a file, the screen, a web page or a coding agent. Start a new conversation and ask in your own words.",
        "forward-session-unavailable": "Permission for a whole conversation needs an open Jarvis Voice conversation.",
        "forward-session-changed": "The conversation you gave permission for ended before the request was sent.",
        "outside-turn": "Your request ended before Jarvis read the screen.",
        "ocr-unavailable": "To read text in pictures, install Tesseract in Jarvis settings.",
        "screenshot-limit": "Jarvis took as many pictures of the screen as it can for one request.",
        "hyprland-read": "Jarvis could not check which windows were open.",
        "monitor-shape": "Jarvis could not check the size of a display.",
        "monitor-absent": "Jarvis could not find that display.",
        "window-absent": "The window was not open.",
        "window-shape": "Jarvis could not check where a window was.",
        "window-hidden": "The window was not showing on a display.",
        "private-window": "This window is on your list of private windows.",
        "window-off-screen": "The window was outside the screen.",
        "region-off-screen": "Part of the area was outside the screen.",
        "image-empty": "The area was too small to read.",
        "image-size": "The picture of the screen had the wrong size.",
        "image-bytes": "The picture of the screen was too large to send.",
        "mask-failed": "Jarvis could not black out your private windows, so it sent no picture.",
        "area-cancelled": "You cancelled the area selection.",
        "area-shape": "Jarvis could not use the area you selected.",
        "screen-changed": "The windows moved while Jarvis read the screen.",
        cancelled: "The request stopped before Jarvis finished.",
        cleanup: "Jarvis could not delete its picture of the screen.",
        "executor-failed": "Something went wrong in Jarvis while it read the screen.",
        grim: "The program that takes a picture of the screen did not finish.",
        magick: "Jarvis could not black out your private windows, so it sent no picture.",
        slurp: "The program that selects an area of the screen did not finish.",
        tesseract: "The program that reads text in a picture did not finish.",
        "action-refused": "Jarvis refused this action and gave no reason."
    };
    // Audit records action-refused for a cause outside its fixed codes; a
    // code this table does not hold reads the same. scripts/test-jarvis-history.js
    // reads Audit's codes, so a new one without a sentence fails there.
    var ended = VISION_END.exec(row.cause);
    var code = row.refusal ?? (ended === null ? row.cause : ended[2] === "cancelled" ? "cancelled" : ended[1]);
    var body = code !== null ? (causes[code] ?? causes["action-refused"])
        : row.decision === "refuse" ? "Jarvis did not run this action and gave no reason."
        : row.decision === "withhold" ? "Jarvis did not send the content and gave no reason."
        : row.outcome === "failed" ? "The action started but did not finish. History has no more details."
        : "Jarvis lost the result, so the action may have run. Check the result before you ask again.";
    var settings = SETTINGS_CAUSES.indexOf(code) !== -1;
    return { title: operation(row) + outcome, body: body, settings: settings,
        action: settings ? "Jarvis settings" : SETTLED.indexOf(code) !== -1 ? "" : "Ask Jarvis again" };
}

// What a problem says: what was asked, the cause and the action.
function said(shown) { return [shown.title, shown.body, shown.action].join("\n"); }

// The problems QUERY matches. Those that say the same are one entry, with
// their `count`, `at` the newest one's time and `since` the oldest's.
function problems(rows, query) {
    var folds = new Map();
    for (var row of rows) {
        var shown = problem(row);
        if (!matches(query, [shown.title, shown.body])) continue;
        var held = folds.get(said(shown));
        if (held === undefined) { folds.set(said(shown), shown); continue; }
        held.count++;
        held.at = Math.max(held.at, shown.at);
        held.since = Math.min(held.since, shown.since);
    }
    return Array.from(folds.values());
}

// A problem's time, or its count and time range, each time worded by WORDED.
// A range inside one day names the day once.
function problemTime(row, worded) {
    var to = worded(row.at), from = worded(row.since);
    if (row.count === 1) return to;
    var day = from.lastIndexOf(", ") === -1 ? "" : from.slice(0, from.lastIndexOf(", ") + 2);
    return row.count + " times, " + (from === to ? to : from + " to " + (day !== "" && to.indexOf(day) === 0 ? to.slice(day.length) : to));
}

var KINDS = ["all", "conversation", "task", "problem"];

// One History list, newest first. Each entry's key stays the same across
// republishes of its source, so a keyed model keeps the row's delegate: a
// problem's is what it says, which another repeat leaves as it is. The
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
    add("problem", problems(sources.problems, query), said, function (row) { return row.at; });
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
