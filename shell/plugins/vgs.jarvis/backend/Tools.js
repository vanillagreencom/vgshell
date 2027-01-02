// Reserved call contracts for the router and executor owners. This is not
// a tool offer list: no executor is registered or started here.
"use strict";
const path = require("node:path");

/** @typedef {"read"|"reversible"|"input"|"persistent"|"exec"|"external"|"destructive"} Effect */
/** @typedef {{id: string, args: Record<string, unknown>}} Call */

// JSON Schema descriptors remain serializable: the tool bridge offers them as is.
// The URI validator additionally excludes userinfo; credentials cannot enter
// a URL argument. Object envelopes are closed and require every declared key.
const text = { type: "string", minLength: 1, pattern: "^[^\\u0000]*$" };
const absolute = { type: "string", minLength: 1, pattern: "^/[^\\u0000-\\u001f\\u007f]*$(?![\\s\\S])" };
const integer = { type: "integer" };
const positive = { type: "integer", minimum: 1 };
const bool = { type: "boolean" };
const oneOf = values => ({ type: "string", enum: values });
const strings = { type: "array", minItems: 1, items: text };
const url = { type: "string", format: "uri", pattern: "^https?://" };
const desktop = { type: "string", pattern: "^[A-Za-z0-9][A-Za-z0-9_.-]*$(?![\\s\\S])" };
const windowId = { type: "string", pattern: "^0[xX][0-9a-fA-F]+$(?![\\s\\S])" };
// A window a change acts on: an address, the focused window, or the window
// of a class the user focused last. The compositor executor resolves the
// name from the state it reads before the change (DesktopSession.js).
const windowTarget = { type: "string", pattern: "^(?:0[xX][0-9a-fA-F]+|active|class:[A-Za-z0-9][A-Za-z0-9_.-]*)$(?![\\s\\S])" };
// A regular workspace by id, the form a read-back can match exactly.
const workspaceId = { type: "integer", minimum: 1, maximum: 2147483647 };
const specialName = { type: "string", pattern: "^[A-Za-z0-9_-]+$(?![\\s\\S])" };
const reference = { type: "string", pattern: "^@e[1-9][0-9]*$(?![\\s\\S])" };
const objectValue = { type: "object" };
const absolutes = { type: "array", minItems: 0, items: absolute };
const anyText = { type: "string", minLength: 0, pattern: "^[^\\u0000]*$" };
const date = { type: "string", pattern: "^\\d{4}-\\d{2}-\\d{2}$" };
// The help files VGS ships, and a skill of the user's home folder as
// "<set>/<name>", a folder skill's reference as "<set>/<name>/<reference>",
// or its workflow as "<set>/<name>/workflows/<workflow>", so a reference and
// a workflow of one file name stay two topics (Home.js lists them). The
// router offers a brain the topics present; this rule only bounds what a
// call may name.
const HELP_TOPICS = Object.freeze(["windows", "apps", "input", "clipboard", "media", "notify", "files", "shell", "vision", "browser", "vgs-diagnose"]);
const HOME_TOPIC = "(base|own)/([A-Za-z0-9][A-Za-z0-9_-]{0,47})(/(workflows/)?([A-Za-z0-9][A-Za-z0-9_-]{0,47}))?";
const helpTopic = { type: "string", pattern: "^(?:" + HELP_TOPICS.join("|") + "|" + HOME_TOPIC.replace(/\(/g, "(?:") + ")$(?![\\s\\S])" };
// A memory note as the home's memory/MEMORY.md routes to it: a path below
// memory/ of at most 255 characters, each name starting with no dot, ending
// in ".md". It names no note under inbox/, which holds what the user has not
// confirmed (Home.js reads the note).
const MEMORY_NOTE = "(?!inbox/)(?=[^\\u0000-\\u001f\\u007f]{1,255}$)(?:[^./][^/]*/)*[^./][^/]*\\.md";
const notePath = { type: "string", pattern: "^" + MEMORY_NOTE + "$(?![\\s\\S])" };
const MEMORY_BATCH = 5;
const MEMORY_TEXT_BYTES = 16 * 1024;
const memoryText = { ...text, minLength: 0, maxLength: MEMORY_TEXT_BYTES };
// The approval card takes no answer until it is drawn whole (Bubble.qml
// approvalWhole), so the words must fit a small display: one paragraph.
const screenTask = { type: "string", minLength: 1, maxLength: 300, pattern: "^[^\\u0000-\\u001f\\u007f-\\u009f\\u2028\\u2029]*$(?![\\s\\S])", description: "The user's request in one or two short sentences, as the user said it, with the names, text and values they gave, on one line of at most 300 characters."
    + " No steps, checks or rules: Skydive, OpenAI's model that clicks and types on the display, sees it and finds the way itself."
    + " Say nothing and write no step before this call: its permission card tells the user."
    + " Take the first way that fits. First, your other tools, or Jarvis through a fleet request or forward: mail, calendar and accounts, and files, windows, settings, commands and notes, are done in the background."
    + " Second, this tool, only when the user means what is on the screen, such as reply to this one or fill in this form, names an open window to work in, or says on my screen: then it does the work there, files too."
    + " A person's or a message's name alone, such as reply to Dana, means the background, and so does an unclear request."
    + " When no background way is offered or it fails, say so and ask whether to use the screen; never take it unasked." };
// Two to six words with no control or separator character, at most 60 characters.
const screenTaskName = { type: "string", minLength: 1, maxLength: 60, pattern: "^[^\\s\\u0000-\\u001f\\u007f-\\u009f]+(?: [^\\s\\u0000-\\u001f\\u007f-\\u009f]+){1,5}$(?![\\s\\S])",
    description: "The task as a request in two to six words, for example \"Fill in the expense form\". The permission card asks it as a question and the running task shows it as written." };
const sha256 = { type: "string", pattern: "^[0-9a-f]{64}$(?![\\s\\S])" };

// Each row owns its argument shape, effect, executor, requirement and output
// source. Executors may add a row only with a test and a real consumer.
// heard lists the short commands match() maps to the row with no model
// call: [phrases, args] pairs. No phrase is one word alone, which can
// answer a question Jarvis asked rather than ask for an action. A phrase is whole normalized words, where
// {n} is a number and {name} one word; an args value "{n}" becomes that
// number and "{name}" in a value becomes that word. A third field, "spoken",
// limits a phrase to a speech final. {app} needs a complete desktop listing.
const TABLE = {
    "help": { sentence: "Read help for {topic}", effect: "read", executor: "guidance", command: null, schema: { topic: helpTopic } },
    "web.search": { sentence: "Search the web for {query}", effect: "read", executor: "web", command: null, schema: { query: text },     source: "web", failureSource: "desktop", origin: true, outbound: "query", structured: true },
    "memory.search": { sentence: "Search memory notes for {query}", effect: "read", executor: "memory", command: null, schema: { query: text, title: text, alias: text, since: date, until: date }, optional: ["title", "alias", "since", "until"], source: "home", labelled: true },
    "memory.read": { sentence: "Read memory notes {ids}", effect: "read", executor: "memory", command: null, schema: { ids: { type: "array", minItems: 1, maxItems: MEMORY_BATCH, items: notePath } }, source: "home", labelled: true },
    "memory.propose": { sentence: "Add memory note {id}", effect: "reversible", executor: "memory-write", command: null, schema: { id: notePath, text: memoryText }, origin: true },
    "memory.replace": { sentence: "Replace the note {id}", effect: "persistent", executor: "memory-write", command: null, schema: { id: notePath, text: memoryText, hash: sha256 }, origin: true },
    // The Jarvis session runs the user's agent fleet and reads the home's
    // mailbox, where the home's kendex mail tool appends the request. once:
    // the router admits one a turn. A request starts work elsewhere, as a
    // task does.
    "fleet.request": { sentence: "Send this to Jarvis in the terminal:\n{text}", effect: "exec", executor: "guidance", command: null, once: "outcome", schema: { text: text } },
    // On a satellite, a machine whose Main Jarvis host names the main, the
    // package's forward route hands the request to the main Jarvis
    // (Satellite.js). forward: the router reads the package's consent mode
    // before admission. In on mode, a session scope requests a named sending
    // grant that only Session's confirmation can establish (D134).
    // purpose: a remember, whose note main's memory writer alone writes;
    // the forwarded record omits it.
    "fleet.forward": { sentence: "Send this to Jarvis on your main computer?\n{text}", effect: "external", executor: "satellite", command: null, once: "outcome", forward: true, schema: { text: text, scope: oneOf(["session"]), purpose: oneOf(["remember"]) }, optional: ["scope", "purpose"] },
    // cleanup: the start goes through Audit.cleanup with this kind, so an
    // unwritable audit store cannot block revoking a sending grant.
    "fleet.forward.stop": { sentence: "Stop forwarding from this conversation", effect: "reversible", executor: "satellite-stop", command: null, cleanup: "stop", schema: {}, heard: [[["stop forwarding", "stop forwarding this session"], {}]] },
    "windows.list": { sentence: "List windows", effect: "read", executor: "windows", command: "hyprctl", schema: {} },
    "windows.focus": { sentence: "Focus window {window}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget }, heard: [[["focus {name}", "focus on {name}"], { window: "class:{name}" }]] },
    "windows.reveal": { sentence: "Reveal window {window}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget } },
    "windows.move": { sentence: "Move window {window} to {x}, {y}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget, x: integer, y: integer } },
    "windows.resize": { sentence: "Resize window {window} to {width} by {height}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget, width: positive, height: positive } },
    "windows.close": { sentence: "Close window {window}", effect: "persistent", executor: "compositor", command: "hyprctl", schema: { window: windowTarget }, heard: [[["close this window", "close the window", "close window"], { window: "active" }]] },
    "windows.fullscreen": { sentence: "{action} {mode} for window {window}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget, mode: oneOf(["fullscreen", "maximized"]), action: oneOf(["set", "unset", "toggle"]) }, heard: [[["make this window full screen", "make the window full screen", "make it full screen", "full screen"], { window: "active", mode: "fullscreen", action: "set" }]] },
    "windows.float": { sentence: "{action} floating for window {window}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget, action: oneOf(["set", "unset", "toggle"]) } },
    "windows.workspace": { sentence: "Move window {window} to workspace {workspace}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { window: windowTarget, workspace: workspaceId } },
    "workspaces.list": { sentence: "List workspaces", effect: "read", executor: "windows", command: "hyprctl", schema: {} },
    "workspaces.focus": { sentence: "Show workspace {workspace}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { workspace: workspaceId }, heard: [[["go to workspace {n}", "switch to workspace {n}", "show workspace {n}", "workspace {n}"], { workspace: "{n}" }]] },
    "workspaces.special": { sentence: "Toggle special workspace {name}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { name: specialName } },
    "windows.monitor": { sentence: "Focus monitor {monitor}", effect: "reversible", executor: "compositor", command: "hyprctl", schema: { monitor: text } },
    "apps.list": { sentence: "List applications, optionally matching {query}", effect: "read", executor: "apps", command: null, schema: { query: text }, optional: ["query"] },
    "apps.launch": { sentence: "Launch application {desktop}", effect: "reversible", executor: "apps", command: "hyprctl", schema: { desktop: desktop },
        heard: [[["open {app}"], {}, "spoken"]] },
    // The user's default terminal, which xdg-terminal-exec picks, as the
    // shared launch rule starts a terminal entry (DesktopLaunch.js).
    "apps.terminal": { sentence: "Open a terminal", effect: "reversible", executor: "apps", command: "hyprctl", schema: {}, heard: [[["open the terminal", "open a terminal", "open terminal", "open a new terminal"], {}]] },
    "apps.open": { sentence: "Open {path}", effect: "reversible", executor: "apps", command: "gio", schema: { path: absolute }, paths: [["path", "read"]] },
    "apps.url": { sentence: "Open {url}", effect: "reversible", executor: "apps", command: "gio", schema: { url: url } },
    "input.text": { sentence: "Type this?\n{text}", effect: "input", executor: "typing", command: "wtype", schema: { text: text }, input: "text" },
    "input.key": { sentence: "Press {chord}", effect: "input", executor: "input", command: "wtype", schema: { chord: text }, input: "key",
        heard: [[["next tab"], { chord: "CTRL+Tab" }, "spoken"],
            [["previous tab"], { chord: "CTRL+SHIFT+Tab" }, "spoken"],
            [["go back"], { chord: "ALT+Left" }, "spoken"]] },
    "input.click": { sentence: "Click {button} at {x}, {y}", effect: "input", executor: "input", command: "wlrctl", alternatives: ["ydotool"], schema: { x: integer, y: integer, button: oneOf(["left", "right", "middle"]) }, input: "pointer" },
    "input.scroll": { sentence: "Scroll {direction} by {steps} at the pointer, or at x and y together", effect: "input", executor: "input", command: "wlrctl", alternatives: ["ydotool"], schema: { x: integer, y: integer, direction: oneOf(["up", "down", "left", "right"]), steps: { ...positive, maximum: 100 } }, optional: ["x", "y"], input: "pointer",
        heard: [[["scroll down"], { direction: "down", steps: 1 }, "spoken"],
            [["scroll up"], { direction: "up", steps: 1 }, "spoken"]] },
    "clipboard.read": { sentence: "Read the clipboard", effect: "read", executor: "clipboard", command: "wl-paste", schema: {}, source: "clipboard" },
    "clipboard.write": { sentence: "Write clipboard text {text}", effect: "reversible", executor: "clipboard", command: "wl-copy", schema: { text: text } },
    "media.play": { sentence: "Play media", effect: "reversible", executor: "media", command: "playerctl", schema: {}, heard: [[["play the music", "play music", "resume the music"], {}]] },
    "media.pause": { sentence: "Pause media", effect: "reversible", executor: "media", command: "playerctl", schema: {}, heard: [[["pause the music", "pause music"], {}]] },
    "media.next": { sentence: "Play the next media item", effect: "reversible", executor: "media", command: "playerctl", schema: {}, heard: [[["play the next track", "next track", "play the next song", "next song", "skip this song"], {}]] },
    "media.volumeStep": { sentence: "Turn the volume {direction}", effect: "reversible", executor: "media", command: "wpctl", schema: { direction: oneOf(["up", "down"]) }, heard: [[["turn the volume up", "turn up the volume", "volume up"], { direction: "up" }], [["turn the volume down", "turn down the volume", "volume down"], { direction: "down" }]] },
    "media.volume": { sentence: "Set volume to {value}", effect: "reversible", executor: "media", command: "wpctl", schema: { value: { type: "number", minimum: 0, maximum: 1 } } },
    "media.mute": { sentence: "Set media mute to {muted}", effect: "reversible", executor: "media", command: "wpctl", schema: { muted: bool }, heard: [[["mute the sound", "mute the audio"], { muted: true }], [["unmute the sound", "unmute the audio"], { muted: false }]] },
    // 1% is the floor: 0% darkens some panels completely.
    "media.brightness": { sentence: "Set brightness to {value}", effect: "reversible", executor: "media", command: "brightnessctl", schema: { value: { type: "integer", minimum: 1, maximum: 100 } } },
    "notify.notification": { sentence: "Show notification {title}: {body}", effect: "reversible", executor: "notify", command: "notify-send", schema: { title: text, body: text } },
    "files.list": { sentence: "List files in {path}", effect: "read", executor: "files", command: null, schema: { path: absolute }, paths: [["path", "read"]], source: "file" },
    "files.read": { sentence: "Read {path}", effect: "read", executor: "files", command: null, schema: { path: absolute }, paths: [["path", "read"]], source: "file" },
    "files.search": { sentence: "Search {path} for {query}", effect: "read", executor: "files", command: null, schema: { path: absolute, query: text }, paths: [["path", "tree-read"]], source: "file" },
    "files.write": { sentence: "Write {path} with text {text}", effect: "persistent", executor: "files", command: null, schema: { path: absolute, text: { ...text, minLength: 0 } }, paths: [["path", "write"]] },
    "files.mkdir": { sentence: "Create one folder at {path}. Its parent must exist.", effect: "persistent", executor: "files", command: null, once: "admission", schema: { path: absolute }, paths: [["path", "write"]] },
    "files.move": { sentence: "Move {from} to {to}", effect: "persistent", executor: "files", command: null, schema: { from: absolute, to: absolute }, paths: [["from", "move"], ["to", "write"]] },
    "files.delete": { sentence: "Delete {path}", effect: "destructive", executor: "files", command: null, schema: { path: absolute }, paths: [["path", "remove"]] },
    "shell.argv": { sentence: "Run {argv} in {cwd}, network {network}", effect: "exec", executor: "sandbox", command: "bwrap", schema: { argv: strings, cwd: absolute, network: bool }, optional: ["cwd"], paths: [["cwd", "workspace"]], source: "command" },
    "shell.line": { sentence: "Run shell text {line} in {cwd}, network {network}", effect: "exec", executor: "sandbox", command: "bwrap", schema: { line: text, cwd: absolute, network: bool }, optional: ["cwd"], paths: [["cwd", "workspace"]], source: "command" },
    "vision.screen": { sentence: "Read the screen", effect: "read", executor: "vision", command: "grim", schema: {}, source: "screen" },
    "vision.monitor": { sentence: "Read monitor {monitor}", effect: "read", executor: "vision", command: "grim", schema: { monitor: text }, source: "screen" },
    "vision.window": { sentence: "Read window {window}", effect: "read", executor: "vision", command: "grim", schema: { window: windowId }, source: "screen" },
    "vision.region": { sentence: "Read screen region {x}, {y}, {width} by {height}", effect: "read", executor: "vision", command: "grim", schema: { x: integer, y: integer, width: positive, height: positive }, source: "screen" },
    // Only when the user asks about "this area": slurp lets them draw it.
    "vision.area": { sentence: "Read a screen area the user selects now", effect: "read", executor: "vision", command: "slurp", schema: {}, source: "screen" },
    // OpenAI's Skydive model does the task on the focused display through
    // the freefall client (ScreenTask.js). Its answer is labelled screen only
    // where it carries Skydive's own words. The applications in daily use
    // publish no password field as they start (VGS-3001), so the card says so.
    "screen.task": { sentence: "{name}?\nSkydive, an AI of OpenAI, sees this display and clicks and types on it until it is done or you stop it.\nJarvis can’t tell if Skydive types in a password field.", effect: "external", executor: "screen-task", command: null, schema: { task: screenTask, name: screenTaskName }, source: "desktop", labelled: true },
    "screen.show": { sentence: "Show {name}?\nOpenAI sees this screen. Nothing is clicked or typed.\n{task}", effect: "external", executor: "screen-task", command: null, source: "desktop", labelled: true, once: "admission",
        schema: {
            task: { ...screenTask, description: "Use this alone when the user asks where something is on the screen or asks you to point it out. Give their question in their words on one line. Say nothing before the card. Jarvis speaks the answer." },
            name: { ...screenTaskName, maxLength: 55, pattern: screenTaskName.pattern.replace("{1,5}", "{1,4}"),
                description: "The words after Show in the permission question. Use two to five words, such as the export format. Omit punctuation at the end." }
        } },
    "task.start": { sentence: "Start task {goal} in {cwd}, agent {agent}, account {account}", effect: "exec", executor: "task", command: null, schema: { goal: text, cwd: absolute, agent: text, account: text }, optional: ["agent", "account"], paths: [["cwd", "workspace"]], source: "agent" },
    "browser": { sentence: "Browser {command} with {args}", executor: "browser", command: "agent-browser", schema: { command: text, args: objectValue } },
    // Proposed by a harness brain's own program through its approval
    // requests, never offered as a tool. The program performs the action
    // after the gate admits it, so a command it runs is outside Sandbox.js.
    "harness.files": { sentence: "Let the AI app change files. Write {write}, move {move}, delete {remove}:\n{diff}", effect: "persistent", executor: "harness", command: null, proposer: "harness", schema: { write: absolutes, move: absolutes, remove: absolutes, diff: anyText }, paths: [["write", "write"], ["move", "move"], ["remove", "remove"]] },
    "harness.command": { sentence: "Let the AI app run this command without protection?\n{command}\nin {cwd}\nIt can change or delete any of your files.", effect: "exec", executor: "harness", command: null, proposer: "harness", unconfined: true, schema: { command: text, cwd: absolute }, paths: [["cwd", "workspace"]] }
};

// No raw vendor flags or arbitrary arguments cross this boundary. The browser
// executor still sets its private session, action policy and output bounds.
const BROWSER = {
    open: { effect: "read", schema: { url: url }, source: "web" },
    read: { effect: "read", schema: {}, source: "web" },
    click: { effect: "input", schema: { ref: reference }, input: "browser", source: "web" },
    fill: { effect: "input", schema: { ref: reference, text: { ...text, pattern: "^(?!-)[^\\u0000]*$" } }, input: "browser", source: "web" },
    submit: { effect: "external", schema: { ref: reference }, input: "browser", source: "web" }
};
const ELEVATION = new Set(["sudo", "pkexec", "doas", "run0", "su", "sudoedit"]);
// Exact argv only. A wrapper, an extra option or a shell line stays exec.
// Kernel confinement remains mandatory even for these read-only commands.
const READ_ONLY_ARGV = [["pwd"], ["uname", "-s"], ["uname", "-m"]];

function object(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value)
        && [Object.prototype, null].includes(Object.getPrototypeOf(value));
}

function schema(properties, optional = []) {
    return { type: "object", properties, required: Object.keys(properties).filter(key => !optional.includes(key)), additionalProperties: false };
}

// Interpret only the descriptor types the table declares. This is not a
// general JSON Schema package. Unsupported descriptor types are code errors.
function valid(value, rule) {
    switch (rule.type) {
    case "string":
        if (typeof value !== "string") return false;
        if (rule.minLength !== undefined && value.length < rule.minLength) return false;
        if (rule.maxLength !== undefined && [...value].length > rule.maxLength) return false;
        if (rule.pattern !== undefined && !new RegExp(rule.pattern).test(value)) return false;
        if (rule.enum !== undefined && !rule.enum.includes(value)) return false;
        if (rule.format === "uri") {
            let parsed;
            try { parsed = new URL(value); } catch { return false; }
            if (parsed.username !== "" || parsed.password !== "") return false;
        }
        return true;
    case "integer":
    case "number":
        if (typeof value !== "number" || !Number.isFinite(value)) return false;
        if (rule.type === "integer" && !Number.isSafeInteger(value)) return false;
        if (rule.minimum !== undefined && value < rule.minimum) return false;
        if (rule.maximum !== undefined && value > rule.maximum) return false;
        return true;
    case "boolean": return typeof value === "boolean";
    case "array":
        return Array.isArray(value) && value.length >= rule.minItems
            && (rule.maxItems === undefined || value.length <= rule.maxItems)
            && value.every(item => valid(item, rule.items));
    case "object":
        if (!object(value)) return false;
        if (rule.properties === undefined) return true;
        if (!rule.required.every(key => Object.hasOwn(value, key))) return false;
        if (rule.additionalProperties === false && Object.keys(value).some(key => !Object.hasOwn(rule.properties, key))) return false;
        return Object.keys(value).every(key => valid(value[key], rule.properties[key]));
    default: throw new Error("jarvis: schema=unknown-type");
    }
}

/**
 * Narrow a model-produced call. The router consumes this tagged result, not
 * model-supplied effect, authority or target metadata. Path refinement belongs
 * to Denied and Policy, which have the executor's trusted filesystem context.
 * @param {unknown} call
 */
function refine(call) {
    if (!valid(call, schema({ id: text, args: objectValue }))) return { kind: "refuse", reason: "call-shape" };
    const row = Object.hasOwn(TABLE, call.id) ? TABLE[call.id] : null;
    if (row === null) return { kind: "refuse", reason: "unknown-tool" };
    if (!valid(call.args, row.schema)) return { kind: "refuse", reason: "argument-shape" };
    if (call.id === "input.scroll" && (call.args.x === undefined) !== (call.args.y === undefined))
        return { kind: "refuse", reason: "argument-shape" };
    let refined = row;
    let effect = row.effect;
    if (call.id === "browser") {
        const sub = Object.hasOwn(BROWSER, call.args.command) ? BROWSER[call.args.command] : null;
        if (sub === null) return { kind: "refuse", reason: "browser-command" };
        // Browser args are named, never a vendor argv array.
        if (!valid(call.args.args, sub.schema)) return { kind: "refuse", reason: "browser-arguments" };
        refined = { ...row, ...sub };
        effect = sub.effect;
    }
    if (call.id === "shell.argv" || call.id === "shell.line") {
        if (call.id === "shell.argv") {
            if (ELEVATION.has(path.basename(call.args.argv[0]))) return { kind: "refuse", reason: "privilege-elevation" };
            if (READ_ONLY_ARGV.some(argv => JSON.stringify(argv) === JSON.stringify(call.args.argv))) effect = "read";
        }
        if (call.args.network) effect = "external";
    }
    // Home text keeps its own label, whichever tool hands it to a brain.
    if (call.id === "help" && homeTopic(call.args.topic) !== null) refined = { ...row, source: "home" };
    return { kind: "call", call: freeze(structuredClone(call)), effect, executor: row.executor,
        command: row.command, alternatives: row.alternatives || [], paths: row.paths || [], input: refined.input || null, source: refined.source || null,
        labelled: refined.labelled === true, unconfined: row.unconfined === true };
}

// Words around a command that do not change it, and number words a
// transcript spells out.
const FILLER_BEFORE = /^(?:(?:please|jarvis|hey|ok|okay|now|(?:can|could|would|will) you)\s+)+/;
const FILLER_AFTER = /(?:\s+(?:please|now|for me|thanks|thank you))+$/;
const NUMBERS = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
const SLOTS = { n: "([0-9]{1,4})", name: "([a-z0-9][a-z0-9_.-]*)", app: "(.+)" };

function normalize(transcript, app = false) {
    const words = app ? transcript.toLowerCase().trim().replace(/[.!?]+$/, "").replace(/\s+/g, " ")
        : transcript.toLowerCase().replace(/fullscreen/g, "full screen").replace(/[^a-z0-9_.' -]+/g, " ")
        .replace(/[.']+(?=\s|$)/g, " ").split(/\s+/).filter(word => word !== "")
        .map(word => NUMBERS.includes(word) ? String(NUMBERS.indexOf(word)) : word).join(" ");
    return words.replace(FILLER_BEFORE, "").replace(FILLER_AFTER, "");
}

// Each heard phrase as one whole-transcript pattern, with its row and args.
const HEARD = Object.entries(TABLE).flatMap(([id, row]) => (row.heard || []).flatMap(([phrases, args, sourceKind]) => phrases.map(phrase => {
    const names = [];
    const source = phrase.split(" ").map(word => {
        const slot = /^\{(n|name|app)\}$/.exec(word);
        if (slot === null) return word.replace(/[.]/g, "\\.");
        names.push(slot[1]);
        return SLOTS[slot[1]];
    }).join(" ");
    return { id, args, names, spoken: sourceKind === "spoken", pattern: new RegExp("^" + source + "$") };
})));

// D070: only the table's exact fixed input calls qualify, including the
// absence of coordinates. Model arguments never supply the speech marker.
function navigation(call) {
    return HEARD.some(heard => heard.spoken && heard.id === call.id && heard.names.length === 0
        && Object.keys(heard.args).length === Object.keys(call.args).length
        && Object.entries(heard.args).every(([key, value]) => call.args[key] === value));
}

function application(name, list) {
    if (list?.complete !== true) return null;
    const fits = list.entries.filter(entry => entry.name.toLowerCase() === name || entry.id.toLowerCase() === name);
    if (fits.length !== 1) return null;
    const call = { id: "apps.launch", args: { desktop: fits[0].id } };
    return refine(call).kind === "refuse" ? null : call;
}

function fill(args, values) {
    return Object.fromEntries(Object.entries(args).map(([key, value]) => [key, typeof value !== "string" ? value
        : value === "{n}" ? Number(values.n) : value.replace("{name}", () => values.name)]));
}

/**
 * The one call a final transcript names with no model call, as {id, args},
 * or null. Check the ordinary phrases first. Only a speech final can then
 * ask for the spoken phrases. A transcript that matches no phrase, or two
 * calls, is null: the brain answers it. The router still refines, judges
 * and audits the call.
 * An app name needs a desktop listing before it can name a call.
 * @param {string} transcript
 */
function match(transcript, spokenOnly = false) {
    if (typeof transcript !== "string") return null;
    const text = normalize(transcript);
    const calls = new Map();
    let app = null;
    for (const heard of HEARD) {
        if (heard.spoken !== spokenOnly) continue;
        if (heard.names.includes("app")) {
            // Keep the name's punctuation, number words and non-ASCII letters.
            app = heard.pattern.exec(normalize(transcript, true))?.[1] ?? null;
            continue;
        }
        const found = heard.pattern.exec(text);
        if (found === null) continue;
        const call = { id: heard.id, args: fill(heard.args, Object.fromEntries(heard.names.map((name, i) => [name, found[i + 1]]))) };
        calls.set(JSON.stringify(call), call);
    }
    // An installed name is considered only after the ordinary phrases,
    // including the literal terminal commands, failed to match.
    if (calls.size === 0 && app !== null) return { kind: "lookup", name: app };
    if (calls.size !== 1) return null;
    const [call] = calls.values();
    return refine(call).kind === "call" ? call : null;
}

/**
 * The {set, name, folder, file} a home skill topic names, or null for any
 * other value. folder is "references" or "workflows" and file names one
 * <file>.md in that folder of a folder skill; both are null for the skill
 * itself.
 */
function homeTopic(value) {
    const match = typeof value === "string" ? new RegExp("^" + HOME_TOPIC + "$(?![\\s\\S])").exec(value) : null;
    if (match === null) return null;
    if (match[3] === undefined) return { set: match[1], name: match[2], folder: null, file: null };
    return { set: match[1], name: match[2], folder: match[4] === undefined ? "references" : "workflows", file: match[5] };
}

/** Whether VALUE is a memory note path the memory.read row admits. */
function memoryNote(value) {
    return typeof value === "string" && new RegExp(notePath.pattern).test(value);
}

// The one model-facing spelling of a tool id, shared by the wire brains and
// the MCP bridge: dots become underscores, and providers accept only letters,
// digits, underscores and dashes, at most 64 of them.
const WIRE_NAME = /^[A-Za-z0-9_-]{1,64}$/;

/**
 * Map each tool id to its model-facing name, in the order given. Returns
 * null when a name is invalid or two ids share one, so a caller refuses the
 * whole offer rather than drop a tool.
 * @param {string[]} ids
 * @returns {Map<string, string>|null} name to id
 */
function wireNames(ids) {
    const names = new Map();
    for (const id of ids) {
        const name = id.replaceAll(".", "_");
        if (!WIRE_NAME.test(name) || names.has(name)) return null;
        names.set(name, id);
    }
    return names;
}

function freeze(value) {
    Object.values(value).forEach(child => { if (child !== null && typeof child === "object") freeze(child); });
    return Object.freeze(value);
}

// Descriptors are immutable contracts. They grant no command capability.
for (const row of Object.values(BROWSER)) row.schema = schema(row.schema);
for (const row of Object.values(TABLE)) {
    row.schema = schema(row.schema, row.optional);
    delete row.optional;
}
freeze(TABLE);
freeze(BROWSER);
module.exports = { TABLE, BROWSER, HELP_TOPICS, refine, match, application, navigation, wireNames, homeTopic, memoryNote };
