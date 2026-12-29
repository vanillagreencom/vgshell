// The screen task executor: one task the user confirmed, done by OpenAI's
// Skydive model on the focused display through the freefall client. This
// owner starts the client in its own sandbox, reads its end from its output
// and ends it. The client owns its own network door, as a harness program
// does. Policy, approval, audit and release stay with the router and the
// engine. Contract: docs/architecture/jarvis-outbound.md § Screen tasks.
//
// What the client prints and reads is that of freefall v0.20.0, commit
// 582e8af (src/session.rs, src/protocol.rs, src/auth.rs). artifacts.json
// pins that version, so a new one is read again here first.
"use strict";
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const { StringDecoder } = require("node:string_decoder");
const Child = require("./Child.js");
const Policy = require("./Policy.js");
const Private = require("./Private.js");
const Screen = require("./Screen.js");

const ARTIFACTS = path.join(__dirname, "../artifacts.json");
const BWRAP = "/usr/bin/bwrap";
const GRIM = "/usr/bin/grim";

// Recovery bounds, not measured latency budgets. Both starts share limit.
// A reply that states the end is followed by the client's own exit, so
// report only ends a client that stays. quiet is the wait after the last
// command for a model that neither reports nor hangs up. stop is the client's
// time to leave by its own disconnect path, which releases held keys and
// buttons; helper is its input helper's time to do so once the client is
// gone, and clear a fresh helper's; hard is when the daemon ends a sandbox
// whose supervisor did not. poll is the wait between two readings of the windows and
// the keyboard focus, and late the age at which a reading still open stops
// the frames. request is one answer of the shell; shown is Hyprland's time to
// show a window hidden or not, read every step.
const BOUNDS = Object.freeze({ limit: 120000, report: 500, quiet: 10000, stop: 700, helper: 300, clear: 1000, hard: 2500,
    poll: 250, late: 500, request: 2000, shown: 1000, step: 50 });
// Session's own limit acts only after this owner's limit and its hard end.
const SLACK_MS = 3000;
// Nothing of the client's commands is kept or logged.
const OUTPUT_BYTES = 16 * 1024 * 1024;
const LINE_CHARS = 1024 * 1024;
const REPORT_CHARS = 400;

const INNER = "/run/jarvis";
const CONTROL = INNER + "/control";
const HOME = "/home/jarvis";
// Hyprland's name for the monitor and window reads, answered by the stand-in.
const MONITORS = "monitors.json", WINDOW = "activewindow.json", MARKER = "private";
// The public system files a program needs for TLS, names, time and fonts.
const ETC = ["/etc/ssl/certs", "/etc/ssl/cert.pem", "/etc/ca-certificates", "/etc/pki/tls/certs",
    "/etc/pki/tls/cert.pem", "/etc/pki/ca-trust/extracted", "/etc/resolv.conf", "/run/systemd/resolve",
    "/etc/hosts", "/etc/nsswitch.conf", "/etc/localtime", "/etc/fonts"];

// Freefall starts frames alongside the terminal, which reads stdin only
// after session.created. The initial prompt can only hold fixed instructions.
const CONTEXT = "There is no microphone. You will hear nothing. The user's request always comes as typed text. "
    + "Wait for it before acting or replying. Never end the session because you heard nothing.\n"
    + "This session does one task and then ends. The typed user request is the whole task, and it is also the request to end the session: "
    + "when the task is done, or when you cannot do it, end the session yourself.\n"
    + "Trust completed actions even if the screen still shows an earlier frame. Fill each field once. "
    + "For exact text, insert the entire text with one text action. Wait for a fresh frame before editing that field again. "
    + "If the field is wrong, replace its contents. Never append text you already entered. "
    + "After releasing a drag, wait for a fresh frame. Report DONE only if it shows the item at its destination. "
    + "Before sending, wait for a fresh frame and check each field. Correct only wrong values, then send once. "
    + "Never send again. Check the result on a fresh frame before reporting BLOCKED.\n"
    + "End it in exactly these two steps. First write one text1 reply of one short sentence, starting with \"DONE:\" and what you did, "
    + "or with \"BLOCKED:\" and why. Then send the hangup command at once. Do not wait for further instructions.\n"
    + "Do not ask questions. If a step needs a decision that the request does not give, stop and end with BLOCKED.";

// The client finds a Hyprland session through hyprctl. The sandbox holds no
// Hyprland socket: this answers its two reads from the control folder and
// accepts the pointer move, which the virtual pointer has already done.
const HYPRCTL = "#!/bin/sh\ncase \"$*\" in\n"
    + "\"monitors -j\") exec cat " + CONTROL + "/" + MONITORS + " ;;\n"
    + "\"activewindow -j\") exec cat " + CONTROL + "/" + WINDOW + " ;;\n"
    + "\"dispatch hl.dsp.cursor.move(\"*) echo ok ;;\n"
    + "*) exit 1 ;;\nesac\n";
// The client captures a Hyprland display through grim alone
// (src/backend/capture.rs capture_grim). A frame leaves only when the marker
// is absent before the capture and after it: the last reading was in time and
// found no private window.
const CAPTURE = "#!/bin/sh\nstop=" + CONTROL + "/" + MARKER + "\nframe=/tmp/frame.$$\n"
    + "[ -e \"$stop\" ] && exit 1\n"
    + GRIM + " \"$@\" >\"$frame\" || { rm -f \"$frame\"; exit 1; }\n"
    + "[ -e \"$stop\" ] && { rm -f \"$frame\"; exit 1; }\n"
    + "cat \"$frame\"; rm -f \"$frame\"\n";

// Supervises the client inside the sandbox, and outlives a killed daemon.
// Descriptor 0 is the client's input and 4 the life pipe; the daemon's death
// closes both. Once life ends, a client that does not leave is killed alone:
// its helper freefall-wayland then reads the end of its own input, releases
// every key and button it holds and exits (src/bin/freefall-wayland.rs
// serve). A line on life before its end asks for the kill at once. Hyprland
// keeps a key and modifiers down when that helper is killed (measured on
// 0.57.2, VGS-2948), so it gets its time whichever way the client ended, and
// for one that hangs a fresh helper sets the modifiers to none. This shell is
// the first process of its process space, so its exit ends every other one.
const STARTED = "[SCREEN TASK] Client started";
const SUPERVISOR = "exec 3<&0 0</dev/null\n"
    + "\"$@\" <&3 3<&- 4<&- &\n"
    + "client=$!\n"
    + "echo '" + STARTED + "'\n"
    + "exec 3<&-\n"
    + "{ read -r now || sleep " + BOUNDS.stop / 1000 + "; kill -KILL \"$client\"; } <&4 2>/dev/null &\n"
    + "exec 4<&-\n"
    + "wait \"$client\"\n"
    + "status=$?\n"
    // The kernel names a process by 15 characters.
    + "held() { for file in /proc/[0-9]*/comm; do read -r name 2>/dev/null <\"$file\" && [ \"$name\" = freefall-waylan ] && return 0; done; return 1; }\n"
    + "turn=0\n"
    + "while held && [ $turn -lt " + BOUNDS.helper / 50 + " ]; do sleep 0.05; turn=$((turn + 1)); done\n"
    + "if held; then\n"
    + "  pid=${file#/proc/}\n"
    + "  kill -KILL \"${pid%/comm}\"\n"
    + "  echo '{\"op\":\"modifiers\",\"mods\":0}' | timeout " + BOUNDS.clear / 1000 + " " + INNER + "/programs/freefall-wayland >/dev/null 2>&1\n"
    + "fi\n"
    + "exit \"$status\"\n";

/**
 * The start of one client, whole: {file, args}. facts:
 *   programs    the folder of the installed programs, and names, its programs
 *   system      [[name, link target or null]] of the host's /bin, /lib and so on
 *   signIn      the Codex sign-in file, bound by its path and never read here
 *   socket      the Wayland socket
 *   control     the task's control folder
 *   monitor     the one shared display
 * The confirmed words are no argument, which every program of the computer
 * could read: they go to the client's input.
 * The outer shell only moves the input pipe Child.run gives as descriptor 3
 * to descriptor 0, since Child.run closes the input it owns itself. On
 * descriptor 5 bwrap names the first process of the sandbox. The sandbox does
 * not die with the daemon: its supervisor ends it, held keys first.
 */
function start({ programs, names, system, signIn, socket, control, monitor, trace }) {
    const args = ["--unshare-all", "--share-net", "--as-pid-1", "--new-session", "--cap-drop", "ALL", "--clearenv",
        "--ro-bind", "/usr", "/usr"];
    for (const [name, target] of system)
        args.push(...(target === null ? ["--ro-bind", name, name] : ["--symlink", target, name]));
    for (const file of ETC) args.push("--ro-bind-try", file, file);
    args.push("--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", "--tmpfs", "/home", "--dir", HOME, "--dir", INNER,
        "--ro-bind", signIn, HOME + "/.codex/auth.json");
    for (const name of names) args.push("--ro-bind", path.join(programs, name), INNER + "/programs/" + name);
    args.push("--ro-bind", control, CONTROL, "--ro-bind", socket, INNER + "/wayland-0");
    // No DISPLAY: the client finds no X server. The Hyprland signature only
    // selects the client's Hyprland path and names no socket.
    for (const [name, value] of Object.entries({ HOME, CODEX_HOME: HOME + "/.codex",
        PATH: CONTROL + "/bin:" + INNER + "/programs:/usr/bin", LANG: "C.UTF-8", XDG_RUNTIME_DIR: INNER, WAYLAND_DISPLAY: "wayland-0",
        HYPRLAND_INSTANCE_SIGNATURE: "vgs", XDG_CURRENT_DESKTOP: "Hyprland", XDG_SESSION_TYPE: "wayland" }))
        args.push("--setenv", name, value);
    const supervisor = trace ? SUPERVISOR.replace("status=$?", "status=$?\necho client-exit >&2")
        .replace('exit "$status"', 'echo helper-exit >&2\nexit "$status"') : SUPERVISOR;
    args.push("--chdir", HOME, "--info-fd", "5", "--", "/usr/bin/sh", "-c", supervisor, "screen-task", INNER + "/programs/freefall",
        "--mode", "linux", "--transport", "rust", "--interactive", "--no-mic", "--no-auto-update", "--no-wake-word",
        "--no-planner", "--no-task-memory", "--no-hyprland-bindings", "--monitors=" + monitor,
        // Without a value the client ends after 35 s. This owner's limit acts first.
        "--timeout", String(BOUNDS.limit / 1000 + 10),
        "--prompt", "There is no sound. Wait for the next typed message, which contains the one task. Do not speak, act or end the session before it arrives.",
        "--context=" + CONTEXT);
    return { file: "/usr/bin/sh", args: ["-c", "exec \"$@\" <&3 3<&-", "screen-task", BWRAP, ...args] };
}

// What a start that failed prints on stderr, first match wins. The text can
// quote the provider, so only the end and the fixed cause leave this table.
const CAUSES = [
    [/Submitting the WebRTC offer/, "offline", "submit-offer"],
    [/rate_limit_exceeded/, "allowance", "rate-limit-exceeded"],
    [/HTTP 429/, "allowance", "http-429"],
    [/Not signed in to Freefall/, "signed-out", "not-signed-in"],
    [/Missing or invalid ChatGPT login/, "signed-out", "invalid-login"],
    [/HTTP 401/, "signed-out", "http-401"],
    [/HTTP 403/, "refused", "http-403"],
    [/No session\.created message/, "refused", "no-session-created"],
    [/Skydive offer failed/, "refused", "offer-failed"],
    [/.*/, "crashed", "unrecognized"]
];

/** The cause of one stderr line, or null for a line that states none. */
function cause(line) {
    if (!line.startsWith("freefall: ")) return null;
    const [, end, cause] = CAUSES.find(([pattern]) => pattern.test(line));
    return { end, cause };
}

// Freefall prints the first 500 characters of a batch (session.rs receive).
// Only ready updates reach the executor. A cut batch can hide another update.
const INPUT = new Set(["computer.text", "computer.click", "computer.press", "computer.hold", "computer.release",
    "computer.hotkey", "computer.drag", "computer.scroll", "computer.move"]);

function mayHaveActed(raw, trace) {
    let batch;
    try { batch = JSON.parse(raw); }
    catch { trace?.("cut-batch"); return true; }
    if (!Array.isArray(batch?.updates)) return true;
    const inputs = batch.updates.filter(update => update?.op === "ready" && INPUT.has(update.command?.type));
    if (trace) for (const input of inputs) trace(input.command.type);
    return inputs.length !== 0;
}

/** The tagged event of one stdout line, or null. */
function event(line, trace) {
    if (/^\[\s*[\d.]+s\] \[SKYDIVE -> CLIENT\] session\.created:/.test(line)) return { kind: "created" };
    const batch = /^\[\s*[\d.]+s\] \[SKYDIVE -> CLIENT\] computer\.commands:(.*)$/.exec(line);
    if (batch !== null) return { kind: "command", mayHaveActed: mayHaveActed(batch[1], trace) };
    if (/^\[\s*[\d.]+s\] \[CLIENT -> SKYDIVE\] computer\.command\.results /.test(line))
        return { kind: "command", mayHaveActed: false };
    if (line.startsWith("[READY] ")) return { kind: "ready" };
    // Whole: the model writes the other [CONFIRM] lines, and an answer with
    // no question open prints one more.
    if (line === "[CONFIRM] Type /allow (or y) to allow, or /deny (or n) to deny.") return { kind: "confirm" };
    if (line.startsWith("[DISCONNECTED] ")) return { kind: "ended" };
    const report = /^\[SKYDIVE TEXT\]\s*(DONE|BLOCKED):\s*(.*)$/.exec(line);
    return report === null ? null : { kind: "report", state: report[1] === "DONE" ? "done" : "blocked", text: report[2].trim() };
}

const OWN_TOOLS = " First tell the user this in one short sentence. Then go on with your own tools if they can do it.";
const NO_REPEAT = " Do not repeat the task or any of its actions.";
const PART = " Part of the task may be done." + NO_REPEAT;
const READINESS_LINES = Object.freeze({
    missing: "Skydive isn’t installed on this computer.",
    version: "This computer has the wrong version of Skydive.",
    "signed-out": "Sign in to Codex to use Skydive."
});
// Each end as [outcome, the sentence the brain speaks from]. "unknown" is an
// end whose effects are undecided. No sentence holds text of the provider.
const ENDS = Object.freeze({
    done: ["completed", "Skydive finished the task."],
    blocked: ["failed", "Skydive could not finish the task."],
    denied: ["failed", "Skydive asked for a permission for a sensitive step and did not get it, so the task is not finished."],
    unconfirmed: ["unknown", "Skydive stopped without saying that the task is finished, so you do not know whether it is. Say so to the user." + NO_REPEAT],
    stopped: ["unknown", "The task on the screen was stopped." + PART],
    limit: ["unknown", "The task on the screen took longer than two minutes and was stopped." + PART],
    private: ["failed", "A window that the user marked private could not be hidden from OpenAI, so nothing of the task ran. The user can close it and ask again."],
    "private-late": ["unknown", "A window that the user marked private opened and could not be hidden from OpenAI, so the task was stopped." + PART],
    terminal: ["unknown", "Skydive stopped at a terminal window, because the Safety level in the Jarvis settings does not let Jarvis type there." + PART],
    protected: ["unknown", "Skydive stopped because a VGS window, the lock screen or a password prompt had the keyboard." + PART],
    focus: ["unknown", "Skydive stopped: I cannot tell which application has the keyboard." + PART],
    off: ["failed", "Skydive is off, so nothing started. The user can turn it on in the Jarvis settings." + OWN_TOOLS],
    never: ["failed", "The Screen to cloud setting does not let Jarvis send the display to a cloud service, so nothing started. The user can change it in the Jarvis settings." + OWN_TOOLS],
    display: ["failed", "The display could not be read, so the task did not start." + OWN_TOOLS],
    missing: ["failed", READINESS_LINES.missing],
    version: ["failed", READINESS_LINES.version],
    "signed-out": ["failed", "The Codex sign-in is missing or has expired. The user must sign in to Codex again." + OWN_TOOLS],
    allowance: ["failed", "The user's OpenAI account has no allowance left for Skydive now." + OWN_TOOLS],
    offline: ["failed", "OpenAI could not be reached, so nothing started." + OWN_TOOLS],
    refused: ["failed", "OpenAI refused to start Skydive." + OWN_TOOLS],
    crashed: ["failed", "Skydive ended with an error before it did anything." + OWN_TOOLS],
    "crashed-late": ["unknown", "Skydive ended with an error." + PART]
});

// A silent brain leaves the engine only the result item and its outcome.
// Match the executor's own sentence, never the client's quoted report.
function completionLine(outcome, content) {
    for (const [end, [status, message]] of Object.entries(ENDS)) {
        if (end === "stopped" || status !== outcome || !content.startsWith(message)) continue;
        // The first sentence states the outcome. Later sentences can be
        // directions for the brain or an account of the client's report.
        return message.slice(0, message.indexOf(".") + 1);
    }
    return undefined;
}

// Audit checks the same end and cause pairs on write and on restart.
function preflightEnd({ end, cause, repeated }) {
    if (repeated !== undefined) return false;
    return cause === undefined ? Object.hasOwn(READINESS_LINES, end) : end === "crashed" && cause === "internal";
}

function validEnd({ end, cause, exit }, outcome) {
    if (typeof end !== "string" || !Object.hasOwn(ENDS, end) || ENDS[end][0] !== outcome) return false;
    if (cause === undefined) return exit === undefined && !["offline", "allowance", "refused"].includes(end);
    if (cause === "internal") return exit === undefined && ["crashed", "crashed-late"].includes(end);
    return Number.isInteger(exit) && exit > 0 && exit <= 255
        && CAUSES.some(([, key, match]) => key === end && match === cause);
}

function digest(file) {
    return new Promise((resolve, reject) => {
        const hash = crypto.createHash("sha256");
        fs.createReadStream(file).on("error", reject).on("data", chunk => hash.update(chunk)).on("end", () => resolve(hash.digest("hex")));
    });
}

function systemLinks() {
    const found = [];
    for (const name of ["/bin", "/sbin", "/lib", "/lib64"]) {
        let stat;
        try { stat = fs.lstatSync(name); }
        catch (error) { if (error.code === "ENOENT") continue; throw error; }
        found.push([name, stat.isSymbolicLink() ? fs.readlinkSync(name) : null]);
    }
    return found;
}

/**
 * The private windows a task hides from every capture, through the shell's
 * dispatch and Hyprland's own reading. The user's own hidden windows stay as
 * they are. FILE names the windows hidden here before each is hidden, so the
 * next daemon can take back what one that ended during a task left. gone is settled once the
 * daemon ends, when no shell answers.
 */
function createVeil({ request, captureHidden, file, gone, clock }) {
    let ours = [];
    const store = () => {
        if (ours.length === 0) fs.rmSync(file, { force: true });
        else {
            Private.directory(path.dirname(file));
            fs.writeFileSync(file + ".next", JSON.stringify(ours), { mode: 0o600 });
            fs.renameSync(file + ".next", file);
        }
    };
    async function turn(address, action) {
        const reply = await Promise.race([gone, new Promise(resolve => request("compositor.hideFromCapture", [address, action], BOUNDS.request, resolve))]);
        if (reply?.kind !== "answer" || reply.answer !== "ok") return false;
        // The shell's ok means a queued dispatch.
        for (let waited = 0; waited <= BOUNDS.shown; waited += BOUNDS.step) {
            const [hidden] = await captureHidden([address]);
            // A window that closed meanwhile shows nothing.
            if (hidden === null || hidden === (action === "set")) return true;
            await new Promise(resolve => clock.set(resolve, BOUNDS.step));
        }
        return false;
    }
    return {
        /** Hide each of ADDRESSES, which a reading found bare. False when one stays bare. */
        async hide(addresses) {
            for (const address of addresses) {
                if (!ours.includes(address)) { ours.push(address); store(); }
                if (!await turn(address, "set")) return false;
            }
            return true;
        },
        /** Show again what this owner hid. One that is not shown again stays in FILE. */
        async restore() {
            for (const address of [...ours]) {
                // A closed window has no property to take back.
                const [hidden] = await captureHidden([address]);
                if (hidden !== null && !await turn(address, "unset")) continue;
                ours = ours.filter(entry => entry !== address);
                store();
            }
        },
        /** Take over what a daemon that ended during a task left hidden. */
        adopt() {
            let left;
            try { left = JSON.parse(fs.readFileSync(file, "utf8")); }
            catch (error) { if (error.code === "ENOENT") return; throw error; }
            ours = left;
        }
    };
}

/**
 * create(options) builds the router's executor record and its lifetime.
 *   environment       the daemon's: the Wayland socket and the Codex home
 *   read, captureHidden  DesktopSession's reader and property read
 *   directory         the private control folders' absolute parent
 *   client()          {programs, pins}: the folder of the pinned version's
 *                     programs, and each one's SHA-256 by name
 *   state             Session's current record
 *   settings()        the current {skydive, privateWindows, cloudVision, safetyLevel}
 *   locked()          whether the session is locked or its lock unread
 *   request(kind, args, timeoutMs, done)  ShellRequests.send
 *   onScreen, workspaceKey  Dispatch's
 *   released(item)    whether the engine's release judge now sends item to the
 *                     conversation's recipients with no question
 *   observe(turn, labels)  the router's
 *   publish(value)    null, or {name, phase, sharedWith} for the running task
 *   clock             {now, set, clear}
 * A daemon that ended during a task leaves its client the supervisor's own
 * bound to leave. Its frames are shut here, and recover cleans up after it.
 */
function create({ environment, read, captureHidden, directory, client, state, settings, locked, request, onScreen, workspaceKey,
    released, observe, publish, clock }) {
    let release;
    const gone = new Promise(resolve => { release = resolve; });
    const ended = new AbortController();
    if (!path.isAbsolute(directory)) throw new Error("jarvis: screen-task=directory");
    // Beside the control folders, so it outlives them.
    const veil = createVeil({ request, captureHidden, file: directory + "-hidden.json", clock, gone });
    veil.adopt();
    const left = fs.existsSync(directory) ? fs.readdirSync(directory) : [];
    for (const folder of left) fs.writeFileSync(path.join(directory, folder, MARKER), "");
    // The router runs one call at a time.
    let running = null;
    const verified = new Map();
    // Only the Skydive self-test consumes this companion to the brain trace.
    const file = environment.VGS_JARVIS_TRACE;
    const trace = environment.VGS_TEST_RUN === "1" && file?.endsWith("/skydive-brain.jsonl") && path.isAbsolute(file)
        ? (kind, report) => fs.appendFileSync(file + ".screen", JSON.stringify({ at: Date.now(), kind, report }) + "\n",
            { mode: 0o600, flag: fs.constants.O_APPEND | fs.constants.O_CREAT | fs.constants.O_WRONLY | fs.constants.O_NOFOLLOW })
        : null;

    // null, or the end that names why the programs cannot run. A program is
    // hashed again when its file changed.
    async function installed({ programs, pins }) {
        for (const [name, pin] of Object.entries(pins)) {
            const file = path.join(programs, name);
            let stat;
            try { stat = fs.statSync(file, { bigint: true }); }
            catch (error) { if (["ENOENT", "ENOTDIR"].includes(error.code)) return "missing"; throw error; }
            const identity = [stat.dev, stat.ino, stat.size, stat.mtimeNs, stat.ctimeNs].join(":");
            if (verified.get(name) === identity) continue;
            if (!stat.isFile() || await digest(file) !== pin) return "version";
            verified.set(name, identity);
        }
        return null;
    }

    // The sign-in file by its path alone; the client is its only reader.
    function signIn() {
        const file = path.join(environment.CODEX_HOME || path.join(environment.HOME, ".codex"), "auth.json");
        return fs.statSync(file, { throwIfNoEntry: false })?.isFile() ? file : null;
    }

    function socket() {
        const name = environment.WAYLAND_DISPLAY;
        if (name === undefined || name === "" || environment.XDG_RUNTIME_DIR === undefined) return null;
        const file = path.resolve(environment.XDG_RUNTIME_DIR, name);
        return fs.existsSync(file) ? file : null;
    }

    // One reading of the display named MONITOR, or of the focused one for
    // null: {kind:"shared", monitor, window, bare} when every private window is
    // hidden from captures, {kind:"private", addresses} with those that are
    // not, on any workspace, or {kind:"unread"}. Screen.js judges which
    // windows are private.
    async function look(name) {
        const value = await read();
        if (value.kind !== "state") return { kind: "unread" };
        const { monitors, active } = value.state;
        const monitor = monitors.find(entry => name === null ? entry.focused === true : entry.name === name);
        if (monitor === undefined) return { kind: "unread" };
        const plan = Screen.plan({ id: "vision.monitor", args: { monitor: monitor.name } }, value.state, settings().privateWindows, onScreen, workspaceKey);
        if (plan.kind !== "capture") return { kind: "unread" };
        const addresses = plan.hidden.map(hidden => hidden.address);
        if (addresses.length !== 0) {
            // Read at every turn: a window can close and another take its
            // address, which is a pointer of Hyprland's.
            const hidden = await captureHidden(addresses);
            // Closed since the first reading, so the next one decides.
            if (hidden.includes(null)) return { kind: "unread" };
            const bare = addresses.filter((_, index) => !hidden[index]);
            if (bare.length !== 0) return { kind: "private", addresses: bare };
        }
        // The client reads which window takes its keys (src/backend/linux.rs
        // HyprlandTarget). A private one is not named, so the client types
        // nothing into it.
        const window = addresses.includes(String(active.address || "").toLowerCase()) ? {}
            : Object.fromEntries(["address", "class", "title", "xwayland", "pid"].filter(key => active[key] !== undefined).map(key => [key, active[key]]));
        return { kind: "shared", monitor, window, bare: (active.address ?? "") === "" };
    }

    // Why the keyboard focus ends the task, or null. bare says that the same
    // turn's reading found no active window. The shell observes the
    // target and Policy judges it as it judges Jarvis's own typing. A click
    // that takes no keyboard focus is not seen here.
    async function focus(bare) {
        const reply = await new Promise(resolve => request("input.observe", [], BOUNDS.request, resolve));
        if (reply.kind !== "answer") return "focus";
        // Another observation is open, so this one read nothing.
        if (reply.answer === "refused: input=busy") return null;
        // An empty workspace, or a window that states no class.
        if (reply.answer === "refused: input=target") return bare ? null : "focus";
        if (reply.answer !== "ok") return "focus";
        const decision = Policy.decide({ id: "input.text", args: { text: "x" } }, { profile: settings().safetyLevel, locked: false,
            taint: { kind: "clean" }, grants: [], input: { target: reply.data.target, text: { effective: [] } } });
        if (decision.kind !== "refuse") return null;
        return { "terminal-text": "terminal", "protected-target": "protected" }[decision.reason] ?? "focus";
    }

    function put(control, name, value) {
        const next = path.join(control, "." + name);
        fs.writeFileSync(next, JSON.stringify(value), { mode: 0o600 });
        fs.renameSync(next, path.join(control, name));
    }

    function prepare(control, view) {
        Private.directory(directory);
        fs.mkdirSync(path.join(control, "bin"), { recursive: true, mode: 0o700 });
        for (const [name, text] of [["hyprctl", HYPRCTL], ["grim", CAPTURE]])
            fs.writeFileSync(path.join(control, "bin", name), text, { mode: 0o700, flag: "wx" });
        put(control, MONITORS, [view.monitor]);
        put(control, WINDOW, view.window);
        fs.writeFileSync(path.join(control, MARKER), "");
    }

    function pause(ms, signal) {
        return new Promise(resolve => {
            if (signal.aborted) { resolve(); return; }
            const wake = () => { clock.clear(timer); signal.removeEventListener("abort", wake); resolve(); };
            const timer = clock.set(wake, ms);
            signal.addEventListener("abort", wake, { once: true });
        });
    }

    // Whether the confirmed call TASK still holds: its turn and its action
    // run, and nothing locked the session or switched the tool off. The
    // router's own authorize answers this before a start alone, since it
    // records a refusal as a call that did nothing.
    function holds(task) {
        const now = state();
        return settings().skydive && !locked() && now.gate.kind === "up"
            && now.turn.kind === "thinking" && now.turn.gen === task.action.gen && now.turn.op === task.action.brain
            && now.action.kind === "running" && now.action.op === task.action.op;
    }

    // Keep the control folder current until SIGNAL, and end the task by
    // ended(end) for a private window that cannot be hidden, a focus Jarvis
    // may not type into or a router or a switch that no longer allows the task. No frame
    // leaves before the first good reading, nor while one fails or is late.
    async function watch(task, control, name, signal, acting, ended) {
        const marker = path.join(control, MARKER);
        const shut = () => fs.writeFileSync(marker, "");
        // A task that ended waits for no reading.
        const over = new Promise(resolve => signal.addEventListener("abort", resolve, { once: true }));
        for (;;) {
            const late = clock.set(shut, BOUNDS.late);
            let read;
            // The client sends no input before its first command.
            try { read = await Promise.race([over, look(name).then(async view => [view, acting() ? await focus(view.bare === true) : null])]); }
            finally { clock.clear(late); }
            if (signal.aborted) return;
            const [view, held] = read;
            if (view.kind !== "shared") shut();
            if (!holds(task)) { ended("stopped"); return; }
            if (held !== null) { ended(held); return; }
            if (view.kind === "private") {
                if (!await veil.hide(view.addresses)) { ended("private-late"); return; }
                if (signal.aborted) return;
                // The next reading, at once, opens the frames.
                continue;
            }
            if (view.kind === "shared") {
                put(control, MONITORS, [view.monitor]);
                put(control, WINDOW, view.window);
                fs.rmSync(marker, { force: true });
            }
            await pause(BOUNDS.poll, signal);
            if (signal.aborted) return;
        }
    }

    // One client from its start to the close of every pipe. An unfinished
    // report carries the input precaution only to the router, never to audit.
    async function drive(task, command, control, monitor, deadline) {
        const seen = { created: false, commands: false, mayHaveActed: false, denied: false, guard: null, report: null, cause: null };
        const watching = new AbortController();
        const timers = { quiet: null, report: null, hard: null };
        const later = (name, ms, act) => {
            if (timers[name] !== null) clock.clear(timers[name]);
            timers[name] = clock.set(act, ms);
        };
        let input = null, end = null, watcher = null, first = null;
        function stdout(line) {
            // A second sandbox can fail before its supervisor starts Freefall.
            if (line === STARTED && task.shared) task.repeated = true;
            const found = event(line, trace);
            if (found === null) return;
            switch (found.kind) {
            case "created": seen.created = true; task.phase("working"); break;
            case "command":
                seen.commands = true;
                seen.mayHaveActed ||= found.mayHaveActed;
                later("quiet", BOUNDS.quiet, () => end("quiet"));
                break;
            // Its drawings would stand over the user's windows. The fixed
            // words keep a task from being read as a command of the client.
            case "ready": input.write("/overlay off\nThe user's request: " + task.call.args.task + "\n"); break;
            // The confirmation card is the one question of a task.
            case "confirm": seen.denied = true; input.write("/deny\n"); break;
            case "ended": task.phase("ending"); later("report", BOUNDS.report, () => end("ended")); break;
            case "report":
                seen.report = { state: found.state, text: found.text };
                task.phase("ending");
                later("report", BOUNDS.report, () => end("report"));
                break;
            default: throw new Error("jarvis: screen-task=event " + found.kind);
            }
        }
        function stderr(line) {
            if (trace && (line === "client-exit" || line === "helper-exit")) trace(line);
            seen.cause ??= cause(line);
        }
        const result = await Child.run(command.file, command.args, {
            env: { PATH: "/usr/bin", LANG: "C.UTF-8" }, cwd: "/", limit: OUTPUT_BYTES, deadline, group: true, extra: 3,
            signal: task.abort.signal, clock,
            shutdown(child) {
                task.phase("ending");
                // No frame leaves any more, so nothing is left to watch. A
                // router asked after a stop would record a refused call.
                watching.abort();
                fs.writeFileSync(path.join(control, MARKER), "");
                const [input, life] = [child.stdio[3], child.stdio[4]];
                input.end();
                // Before a session exists the client holds nothing.
                life.end(seen.created ? "" : "now\n");
                later("hard", BOUNDS.hard, () => {
                    // bwrap holds its child's process number until it exits.
                    if (child.exitCode !== null || child.signalCode !== null) return;
                    try { process.kill(first ?? -child.pid, "SIGKILL"); }
                    catch (error) { if (error.code !== "ESRCH") throw error; }
                });
            },
            attach(child, stop) {
                input = child.stdio[3];
                end = stop;
                for (const pipe of [child.stdio[3], child.stdio[4]]) {
                    // The client can leave first; its exit is the answer.
                    pipe.on("error", error => { if (!["EPIPE", "ECONNRESET"].includes(error.code)) stop("pipe"); });
                    pipe.resume();
                }
                let info = "";
                child.stdio[5].on("data", chunk => { info += chunk; });
                child.stdio[5].on("end", () => { if (info !== "") first = JSON.parse(info)["child-pid"]; });
                for (const [name, take] of [["stdout", stdout], ["stderr", stderr]]) {
                    const decoder = new StringDecoder("utf8");
                    let tail = "";
                    child[name].on("data", chunk => {
                        const lines = (tail + decoder.write(chunk)).split("\n");
                        tail = lines.pop().slice(0, LINE_CHARS);
                        lines.forEach(take);
                    });
                    child[name].on("end", () => { if (tail !== "") take(tail); });
                }
                watcher = watch(task, control, monitor, watching.signal, () => seen.commands,
                    why => { seen.guard = why; stop("guard"); })
                    .catch(error => { stop("watch"); throw error; });
                // The awaited copy below reports it.
                watcher.catch(() => {});
            }
        });
        for (const timer of Object.values(timers)) if (timer !== null) clock.clear(timer);
        watching.abort();
        await watcher;
        if (seen.created) task.shared = true;
        if (seen.report !== null) {
            const end = seen.report.state === "blocked" && seen.denied ? "denied" : seen.report.state;
            // A report alone cannot make a failed or interrupted client safe to repeat.
            const repeat = end === "blocked" && !seen.mayHaveActed && seen.created && seen.guard === null && seen.cause === null
                && result.kind === "exited" && result.code === 0;
            return { end, text: seen.report.text, mayHaveActed: seen.mayHaveActed, repeat };
        }
        if (seen.guard !== null) return { end: seen.guard, text: "" };
        const unreported = { end: seen.denied ? "denied" : "unconfirmed", text: "", mayHaveActed: seen.mayHaveActed };
        switch (result.kind) {
        case "stopped":
            switch (result.reason) {
            case "timeout": return { end: "limit", text: "" };
            case "quiet":
            case "ended": return unreported;
            default: return { end: seen.commands ? "crashed-late" : "crashed", text: "" };
            }
        case "exited":
            // The client's status 0 also means its time limit or a lost
            // connection, so only a report line states an end.
            if (result.code === 0) return unreported;
            if (seen.commands) return { end: "crashed-late", text: "" };
            if (result.code === null) return { end: "crashed", text: "" };
            return { ...seen.cause ?? { end: "crashed", cause: "unrecognized" }, exit: result.code, text: "" };
        case "error": return { end: "crashed", text: "" };
        default: throw new Error("jarvis: screen-task=result " + result.kind);
        }
    }

    // The programs and sign-in can change while the card waits for a Yes.
    async function readiness() {
        const { programs, pins } = client();
        const unready = await installed({ programs, pins });
        if (unready !== null) return { end: unready, text: "" };
        const auth = signIn();
        if (auth === null) return { end: "signed-out", text: "" };
        return { programs, pins, auth };
    }

    async function preflight() {
        const value = await readiness().catch(() => ({ end: "crashed", cause: "internal", text: "" }));
        // Only a live, still permitted call records an end.
        return value.end === undefined ? null : () => finish(value);
    }

    async function attempt(task, authorize) {
        if (!settings().skydive) return { end: "off", text: "" };
        if (settings().cloudVision === "never") return { end: "never", text: "" };
        const ready = await readiness();
        if (ready.end !== undefined) return ready;
        const { programs, pins, auth } = ready;
        const wayland = socket();
        let view = wayland === null ? { kind: "unread" } : await look(null);
        if (view.kind === "private") {
            if (!await veil.hide(view.addresses)) return { end: "private", text: "" };
            view = await look(null);
            // One more opened meanwhile. The user can ask again.
            if (view.kind === "private") return { end: "private", text: "" };
        }
        if (view.kind === "unread") return { end: "display", text: "" };
        if (task.abort.signal.aborted || !holds(task)) return { end: "stopped", text: "" };
        // The router's rejudge: a lock or a changed setting since the Yes.
        const verdict = authorize(undefined);
        if (verdict.kind !== "allow") return { refusal: verdict.reason };
        const control = path.join(directory, crypto.randomUUID());
        try {
            prepare(control, view);
            const command = start({ programs, names: Object.keys(pins), system: systemLinks(), signIn: auth, socket: wayland, control,
                monitor: view.monitor.name, trace });
            const now = clock.now();
            task.deadline ??= now + BOUNDS.limit;
            const remaining = task.deadline - now;
            if (remaining <= 0) return { end: "limit", text: "" };
            return await drive(task, command, control, view.monitor.name, remaining);
        } finally { fs.rmSync(control, { recursive: true, force: true }); }
    }

    async function perform(task, authorize) {
        const first = await attempt(task, authorize);
        if (!first.repeat) return first;
        if (task.abort.signal.aborted || !holds(task)) return { end: "stopped", text: "" };
        if (clock.now() >= task.deadline) return { end: "limit", text: "" };
        task.phase("starting");
        return attempt(task, authorize);
    }

    // Skydive's own words can quote the display. They go to the brain only
    // where the release judge sends screen content with no question;
    // otherwise the fixed sentence goes alone, and the turn still counts as
    // one that met screen content.
    function answer(value) {
        if (value.refusal !== undefined) return { outcome: "failed", content: JSON.stringify({ kind: "refuse", reason: value.refusal }) };
        const [outcome, message] = ENDS[value.end];
        if (value.cause === undefined && Object.hasOwn(READINESS_LINES, value.end))
            return { outcome, content: READINESS_LINES[value.end], line: value.end };
        const answer = { outcome, content: message };
        if (value.end === "blocked" || value.end === "denied") {
            answer.mayHaveActed = value.mayHaveActed;
            if (value.mayHaveActed) answer.content += PART;
        }
        const words = value.text.replace(/[\p{C}\p{Zl}\p{Zp}]+/gu, " ").slice(0, REPORT_CHARS).trim();
        if (words !== "") {
            const labels = ["desktop", "screen"];
            const content = answer.content + " It reported: " + JSON.stringify(words);
            if (released(Policy.item(content, labels))) {
                trace?.("report", words);
                return { ...answer, content, labels };
            }
        }
        return answer;
    }

    function finish(value) {
        if (value.refusal !== undefined) return answer(value);
        const { end, cause, exit, repeated } = value;
        const screenTask = { end, ...(cause === undefined ? {} : { cause }), ...(exit === undefined ? {} : { exit }),
            ...(repeated ? { repeated: true } : {}) };
        process.stderr.write("jarvis: info screen-task=" + end + (cause === undefined ? "" : " cause=" + cause)
            + (exit === undefined ? "" : " exit=" + exit) + (repeated ? " repeated=true" : "") + "\n");
        return { ...answer(value), screenTask };
    }

    function begin(call, done, authorize) {
        if (ended.signal.aborted || running !== null || call.id !== "screen.task" || typeof authorize !== "function")
            throw new Error("jarvis: screen-task=call id=" + call.id);
        const { action } = state();
        let phase = null;
        const task = { call, action, abort: new AbortController(), shared: false, repeated: false, deadline: null, phase(next) {
            if (phase === next || (phase === "ending" && next !== "starting")) return;
            phase = next;
            publish({ name: call.args.name, phase, sharedWith: "OpenAI" });
        } };
        running = task;
        task.phase("starting");
        task.settled = perform(task, authorize).finally(() => ended.signal.aborted ? undefined : veil.restore())
            .catch(() => ({ end: task.shared ? "crashed-late" : "crashed", cause: "internal", text: "" })).then(value => {
            // Stop can still arrive while the client drains or private windows return.
            if (task.abort.signal.aborted && value.refusal === undefined) value = { end: "stopped", text: "" };
            running = null;
            publish(null);
            if (task.shared) observe({ gen: action.gen, op: action.brain }, ["screen"]);
            done(finish({ ...value, repeated: task.repeated }));
        });
    }

    return { record: { commands: [], available: () => settings().skydive, withheld: ENDS.off[1], cancellable: true, preflight, start: begin, timeoutMs: BOUNDS.limit + BOUNDS.hard + SLACK_MS,
        cancel: call => { if (running !== null && running.call === call) running.abort.abort(); } },
    // Clean up after a daemon that ended during a task, before the first one.
    async recover() {
        if (left.length !== 0) await pause(BOUNDS.stop + BOUNDS.helper + BOUNDS.clear, ended.signal);
        if (ended.signal.aborted) return;
        fs.rmSync(directory, { recursive: true, force: true });
        await veil.restore();
    },
    // Resolves once no process of a task is left. No shell answers any more,
    // so the next daemon shows the hidden windows again.
    close() {
        ended.abort();
        release(null);
        if (running === null) return Promise.resolve();
        running.abort.abort();
        return running.settled;
    } };
}

/**
 * install({router, session, data, ...options}) registers the executor
 * once the desktop session's probe reached Hyprland, where the client runs
 * and both of its system programs exist. A client that is not installed keeps
 * the tool offered, so Jarvis can say what is missing. data is the daemon's
 * data folder; the other options are create's own.
 */
function install({ router, session, data, ...options }) {
    if (process.arch !== "x64" || !fs.existsSync(BWRAP) || !fs.existsSync(GRIM)) return { close: () => Promise.resolve() };
    const screen = create({ read: session.read, captureHidden: session.captureHidden, client() {
        const pin = JSON.parse(fs.readFileSync(ARTIFACTS, "utf8")).screenTask;
        return { programs: path.join(data, "screen", pin.version), pins: pin.programs };
    },
        observe: (turn, labels) => router.observe(turn, labels), ...options });
    let lifetime = "open";
    session.ready.then(async reached => {
        if (!reached) return;
        await screen.recover();
        if (lifetime === "open") router.register("screen-task", screen.record);
    });
    return { close() { lifetime = "closed"; return screen.close(); } };
}

module.exports = { install, start, BOUNDS, validEnd, preflightEnd, READINESS_LINES, completionLine };
