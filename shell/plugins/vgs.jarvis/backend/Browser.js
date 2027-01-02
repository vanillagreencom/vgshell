// Owns a private vendor session. Model arguments pass Tools before vendor argv.
// No host HOME, vendor settings, credentials, profile or attachment is inherited.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const cp = require("node:child_process");
const crypto = require("node:crypto");
const Tools = require("./Tools.js");
const ComputerHelp = require("./ComputerHelp.js");
// The oldest agent-browser this driver works with: the floor the manifest
// gives the command, which the core reads to offer its update.
const FLOOR = require("../manifest.json").requirements.find(entry => entry.command === "agent-browser").floor;
if (typeof FLOOR !== "string") throw new Error("jarvis: browser=floor-undeclared");
const OUTPUT_BYTES = 16384;
const VENDOR_BYTES = 65536;
const COMMAND_MS = 10000;
const VENDOR_LOG_BYTES = 2048;
// One bounded guide persists across private sessions, keyed by the CLI version.
let guidanceCache = null;
// agent-browser 0.38.2 checks a launch action before every session command, close included.
// The launch's options come only from the private env and config; Tools.refine refuses the
// launch-selecting flags.
const ACTION_POLICY = Object.freeze({ default: "deny", allow: ["launch", "navigate", "snapshot", "url", "getattribute", "click", "fill", "close"],
    deny: ["eval", "upload", "download", "state", "network"] });

/** Probe the installed CLI without opening a browser. */
function versionRequest(environment) {
    const runtime = roots(environment).runtime;
    fs.mkdirSync(runtime, { recursive: true, mode: 0o700 });
    const scratch = fs.mkdtempSync(path.join(runtime, "browser-version-"));
    const config = path.join(scratch, "config.json");
    try { fs.writeFileSync(config, "{}", { mode: 0o600 }); }
    catch (error) { fs.rmSync(scratch, { recursive: true, force: true }); throw error; }
    return { options: { cwd: scratch,
        env: { PATH: environment.PATH, HOME: scratch, LANG: "C.UTF-8", AGENT_BROWSER_CONFIG: config },
        encoding: "utf8", timeout: COMMAND_MS, maxBuffer: 1024 },
        close: () => fs.rmSync(scratch, { recursive: true, force: true }) };
}
function versionResult(result) {
    if (result.error) throw new Error("jarvis: browser=version cause=" + result.error.code);
    if (result.status !== 0) throw new Error("jarvis: browser=version exit=" + result.status);
    const match = /^agent-browser (\d+)\.(\d+)\.(\d+)\s*$/.exec(result.stdout);
    if (match === null) throw new Error("jarvis: browser=version-shape");
    const found = match.slice(1).map(Number);
    const floor = FLOOR.split(".").map(Number);
    if (found[0] < floor[0] || found[0] === floor[0] && (found[1] < floor[1] || found[1] === floor[1] && found[2] < floor[2]))
        throw new Error("jarvis: browser=version-floor need=" + FLOOR);
    return found.join(".");
}
function version(environment) {
    const request = versionRequest(environment);
    try { return versionResult(cp.spawnSync("agent-browser", ["--version"], request.options)); }
    finally { request.close(); }
}

// Every vendor-log sink receives at most VENDOR_LOG_BYTES, cut on a character boundary.
function clip(text) {
    const bytes = Buffer.from(text);
    return bytes.length <= VENDOR_LOG_BYTES ? text
        : new TextDecoder().decode(bytes.subarray(0, VENDOR_LOG_BYTES), { stream: true });
}

/** browser-setup.js's vendor-log sink: its stderr reaches the Jarvis setup log. jarvisd passes
 * no sink, because Service.qml takes every daemon stderr line as its fatal cause. Only the
 * keyed error, never vendor text, reaches the model and the wire. */
function vendorLine(text) {
    process.stderr.write("jarvis: browser-vendor=" + JSON.stringify(text) + "\n");
}

function roots(environment) {
    const home = environment.HOME;
    const data = environment.XDG_DATA_HOME || path.join(home, ".local/share");
    const runtime = environment.XDG_RUNTIME_DIR;
    if (![home, data, runtime].every(value => typeof value === "string" && path.isAbsolute(value)))
        throw new Error("jarvis: browser=directories");
    return { home: path.join(data, "vgshell/jarvis/browser-home"), runtime: path.join(runtime, "vgshell/jarvis"),
        marker: path.join(data, "vgshell/jarvis/browser-ready.json") };
}

/** Readiness is tied to the CLI version verified by setup, never a stale pass. */
function status(environment) {
    let installed;
    try { installed = version(environment); }
    catch (error) { return { tone: "warning", text: error.message.includes("version-floor") ? "The browser of Jarvis needs an update" : "Browser tools unavailable", action: true }; }
    return installedStatus(environment, installed);
}
function installedStatus(environment, installed) {
    try {
        const bytes = fs.readFileSync(roots(environment).marker);
        if (bytes.length > 1024) throw new Error("marker-size");
        const marker = JSON.parse(bytes);
        if (marker.version !== installed) throw new Error("marker-version");
        return { tone: "ok", text: "Ready", action: false };
    } catch (error) {
        return { tone: "warning", text: "Not set up", action: true };
    }
}

/** The owner holds the CLI calls, settings, session, output and skill cache. */
function create({ environment, commandMs = COMMAND_MS, log = null }) {
    const installed = version(environment);
    const dirs = roots(environment);
    fs.mkdirSync(dirs.home, { recursive: true, mode: 0o700 });
    fs.mkdirSync(dirs.runtime, { recursive: true, mode: 0o700 });
    const directory = fs.mkdtempSync(path.join(dirs.runtime, "browser-"));
    const privateHome = path.join(directory, "home");
    const downloads = path.join(dirs.home, ".agent-browser/browsers");
    fs.mkdirSync(downloads, { recursive: true, mode: 0o700 });
    fs.mkdirSync(path.join(privateHome, ".agent-browser"), { recursive: true, mode: 0o700 });
    // Only the downloaded browser cache persists. All vendor session data is private.
    fs.symlinkSync(downloads, path.join(privateHome, ".agent-browser/browsers"), "dir");
    const policyFile = path.join(directory, "policy.json");
    const configFile = path.join(directory, "config.json");
    fs.writeFileSync(policyFile, JSON.stringify(ACTION_POLICY), { mode: 0o600 });
    fs.writeFileSync(configFile, JSON.stringify({ noWebmcp: true, idleTimeout: "60s" }), { mode: 0o600 });
    // The private XDG_RUNTIME_DIR already isolates this owner's daemon socket and the private
    // HOME its restore state. A vendor namespace or a long name only lengthens the socket path,
    // which agent-browser 0.38.2 refuses past 103 bytes.
    const session = "jarvis-" + crypto.randomBytes(4).toString("hex");
    const env = { PATH: environment.PATH, HOME: privateHome, LANG: "C.UTF-8",
        XDG_RUNTIME_DIR: directory, XDG_CONFIG_HOME: path.join(directory, "config"),
        XDG_CACHE_HOME: path.join(directory, "cache"), XDG_DATA_HOME: path.join(directory, "data"),
        AGENT_BROWSER_CONFIG: configFile };
    const prefix = ["--session", session, "--action-policy", policyFile, "--content-boundaries", "--max-output", String(OUTPUT_BYTES), "--json"];
    let closed = false;
    // none: no session command ran, or the vendor answered the launch as failed;
    // unknown: a launch ran but no vendor answer came back; open: the launch answered success.
    let state = { kind: "none" };
    let active = null;
    let observation = null;

    function options() { return { env, cwd: directory, encoding: "utf8", timeout: commandMs, maxBuffer: VENDOR_BYTES }; }
    // silent: no vendor answer came back; refused: the vendor answered a failure. Vendor
    // stdout can carry page content, so only its size reaches the log text.
    function read(result) {
        if (result.error) return { kind: "silent", key: "command cause=" + result.error.code, text: result.stderr ?? "" };
        const size = "stdout bytes=" + Buffer.byteLength(result.stdout ?? "");
        let reply;
        try { reply = JSON.parse(result.stdout); } catch { reply = null; }
        if (reply === null || typeof reply !== "object")
            return { kind: "silent", key: "reply-json", text: [size, result.stderr].filter(Boolean).join("\n") };
        if (typeof reply.success !== "boolean" || reply.success && result.status !== 0)
            return { kind: "silent", key: "reply-shape", text: [size, result.stderr].filter(Boolean).join("\n") };
        if (!reply.success) {
            const error = typeof reply.error === "string" ? reply.error : null;
            // v0.38.1 browser launch reports this cause. No other failure installs.
            return { kind: "refused", key: error?.startsWith("Chrome not found.") ? "missing" : "command-failed",
                text: error ?? size };
        }
        return { kind: "reply", reply };
    }
    function accept(answer) {
        if (answer.kind !== "reply") {
            if (log !== null && answer.text !== "") log(clip(answer.text));
            throw new Error("jarvis: browser=" + answer.key);
        }
        const reply = answer.reply;
        if (!reply.data || typeof reply.data !== "object" || !reply._boundary || typeof reply._boundary.nonce !== "string")
            throw new Error("jarvis: browser=reply-shape");
        return reply;
    }
    function decode(result) { return accept(read(result)); }
    // The first session command launches the browser. A browser may exist from the spawn on,
    // so close() sends the vendor close until the launch's answer says none opened.
    function launching() {
        if (state.kind !== "none") return false;
        state = { kind: "unknown" };
        return true;
    }
    function settle(result) {
        const answer = read(result);
        state = { kind: answer.kind === "reply" ? "open" : answer.kind === "refused" ? "none" : "unknown" };
        accept(answer);
    }
    function launch() {
        if (launching()) settle(cp.spawnSync("agent-browser", [...prefix, "get", "url"], options()));
    }
    // The child stays in active until it exits, so close() can kill it.
    function spawn(argv) {
        return new Promise(resolve => {
            const child = cp.execFile("agent-browser", [...prefix, ...argv], options(), (error, stdout, stderr) => {
                active = null;
                resolve({ error: error && !Number.isInteger(error.code) ? error : null, status: error ? error.code : 0,
                    stdout, stderr, started: child.pid !== undefined });
            });
            active = child;
        });
    }
    function run(argv) {
        if (closed) throw new Error("jarvis: browser=closed");
        launch();
        return decode(cp.spawnSync("agent-browser", [...prefix, ...argv], options()));
    }
    function page(reply) {
        const raw = reply.data.origin ?? reply.data.url;
        const refined = Tools.refine({ id: "browser", args: { command: "open", args: { url: raw } } });
        if (refined.kind !== "call") throw new Error("jarvis: browser=page-url");
        return new URL(raw).origin;
    }
    function snapshot() {
        const reply = run(["snapshot"]);
        page(reply);
        if (typeof reply.data.snapshot !== "string" || !reply.data.refs || typeof reply.data.refs !== "object")
            throw new Error("jarvis: browser=snapshot-shape");
        return reply;
    }
    function bounded(text) {
        const bytes = Buffer.from(text);
        return bytes.length <= OUTPUT_BYTES ? text
            : new TextDecoder().decode(bytes.subarray(0, OUTPUT_BYTES - 32), { stream: true }) + "\n[result clipped]";
    }
    function content(reply) {
        // Preserve the vendor nonce and origin around untrusted page text.
        return bounded(JSON.stringify({ _boundary: reply._boundary, data: { origin: reply.data.origin,
            snapshot: reply.data.snapshot } }));
    }
    function narrow(call) {
        const refined = Tools.refine(call);
        if (refined.kind !== "call" || call.id !== "browser") throw new Error("jarvis: browser=call");
        return refined.call.args;
    }
    function inspect(call) {
        const { command, args } = narrow(call);
        if (!["click", "fill", "submit"].includes(command)) return undefined;
        const before = snapshot();
        const ref = before.data.refs[args.ref.slice(1)];
        if (!ref || typeof ref.role !== "string") return { refusal: "browser-reference" };
        const attribute = run(["get", "attr", args.ref, "type"]);
        const site = page(attribute);
        if (site !== page(before) || !(attribute.data.value === null || typeof attribute.data.value === "string"))
            return { refusal: "input-target-changed" };
        const type = (attribute.data.value ?? "").toLowerCase();
        const submit = command === "submit" || command === "click" && (type === "submit" || type === "image"
            || ref.role === "button" && type !== "button");
        // Bind a click's displayed name to the same observation as its role and type.
        return { target: { kind: "site", id: site, password: type === "password", submit }, ref: args.ref, type,
            ...(command === "click" && typeof ref.name === "string" ? { name: ref.name } : {}) };
    }
    function observe(call) {
        try { observation = inspect(call); return observation; }
        catch { observation = null; return { refusal: "input-observation" }; }
    }
    async function execute(call, authorize) {
        const { command, args } = narrow(call);
        if (closed) throw new Error("jarvis: browser=closed");
        // A cold browser start runs off the daemon's event loop, where cancel can kill it.
        if (launching()) {
            const result = await spawn(["get", "url"]);
            if (closed) throw new Error("jarvis: browser=closed");
            settle(result);
        }
        if (command === "open") page(decode(await spawn(["open", args.url])));
        if (command === "open" || command === "read") return { outcome: "completed", content: content(snapshot()) };

        let fresh;
        try { fresh = inspect(call); }
        catch { return { outcome: "refused", reason: "input-observation" }; }
        if (fresh.refusal !== undefined) return { outcome: "refused", reason: fresh.refusal };
        if (fresh.target.password) return { outcome: "refused", reason: "password-target" };
        if (observation === null || JSON.stringify(fresh) !== JSON.stringify(observation))
            return { outcome: "refused", reason: "input-target-changed" };
        if (typeof authorize !== "function") throw new Error("jarvis: browser=input-authority");
        const permission = authorize(fresh);
        if (permission.kind !== "allow") return { outcome: "refused", reason: permission.reason };

        const argv = command === "fill" ? ["fill", args.ref, args.text] : ["click", args.ref];
        const result = await spawn(argv);
        const unconfirmed = { outcome: "unknown",
            content: "Jarvis could not confirm whether the browser received the input. Check the page for the result." };
        let reply;
        try { reply = decode(result); }
        catch (error) {
            // A vendor error can follow dispatch. Only a child that never
            // started proves this command could not have delivered input.
            if (!result.started) throw error;
            return unconfirmed;
        }
        // The v0.38.1 native action handlers echo the requested selector
        // in clicked or filled only on success (cli/src/native/actions.rs).
        const acknowledgement = command === "fill" ? reply.data.filled : reply.data.clicked;
        if (acknowledgement !== args.ref) return unconfirmed;
        // Readback may fail or reach a non-web document after delivery.
        try { return { outcome: "completed", content: content(snapshot()), deliveryAcknowledged: true }; }
        catch {
            return { outcome: "unknown", content: "The browser received the input, but Jarvis could not read the result. Check the page.",
                deliveryAcknowledged: true };
        }
    }
    const record = { commands: ["agent-browser"], timeoutMs: commandMs * 5 + 1000, cancellable: true, observe,
        start(call, done, authorize) {
            void execute(call, authorize).then(done,
                error => done({ outcome: "failed", content: error.message }));
        },
        cancel() { close(); } };
    function close() {
        if (closed) return;
        closed = true;
        if (active !== null) active.kill("SIGKILL");
        try {
            // A session the vendor never opened is not closed: its close answers the same launch
            // error, and a daemon a failed launch left holds no browser and exits on idleTimeout.
            if (state.kind !== "none") {
                const result = cp.spawnSync("agent-browser", [...prefix, "close"], options());
                try { decode(result); } catch { throw new Error("jarvis: browser=close-failed"); }
            }
        } finally { fs.rmSync(directory, { recursive: true, force: true }); }
    }
    function guidance() {
        if (version(environment) !== installed) throw new Error("jarvis: browser=version-changed");
        if (guidanceCache === null || guidanceCache.version !== installed) {
            const result = cp.spawnSync("agent-browser", ["skills", "get", "core"], options());
            if (result.error || result.status !== 0 || !result.stdout.trim()) throw new Error("jarvis: browser=skill");
            const stub = fs.readFileSync(path.join(__dirname, "skills/browser/SKILL.md"), "utf8");
            guidanceCache = { version: installed, text: bounded(stub + "\n\n" + result.stdout) };
        }
        return guidanceCache.text;
    }
    function verify() {
        try { fs.unlinkSync(dirs.marker); } catch (error) { if (error.code !== "ENOENT") throw error; }
        run(["open", "about:blank"]);
        const answer = run(["get", "url"]);
        if (answer.data.url !== "about:blank") throw new Error("jarvis: browser=verify-url");
        // Ready appears only after the private browser closes successfully.
        close();
        const temporary = dirs.marker + "." + crypto.randomUUID();
        fs.writeFileSync(temporary, JSON.stringify({ version: installed }) + "\n", { mode: 0o600 });
        fs.renameSync(temporary, dirs.marker);
    }
    function download() {
        const result = cp.spawnSync("agent-browser", ["install"], { ...options(), env: { ...env, HOME: dirs.home }, timeout: 120000,
            stdio: ["ignore", "inherit", "inherit"] });
        if (result.error || result.status !== 0) throw new Error("jarvis: browser=install-failed");
    }
    return Object.freeze({ record, close, guidance, verify, download });
}

/**
 * Register only a setup-verified driver and browser. Help uses the same
 * owner; home() answers the Jarvis home folder its skills are read from, or
 * null, and environment is the daemon's, which help's mail tool run picks
 * from; main() answers whether this computer runs the main Jarvis, the one
 * place fleet.request hands a request to (ComputerHelp.create).
 */
function install({ router, environment, home = () => null, main = () => true, answer = null, log = () => {}, shared = {} }) {
    let registered = false;
    let current = null;
    let generation = null;
    let ended = false;
    let closed = false;
    let checking = null;
    let probe = null;
    function owner() {
        if (closed || ended) throw new Error("jarvis: browser=conversation-ended");
        if (current === null) {
            if (status(environment).tone !== "ok") throw new Error("jarvis: browser=unverified");
            current = create({ environment });
        }
        return current;
    }
    function clear() {
        if (current === null) return;
        const previous = current;
        current = null;
        previous.close();
    }
    const guidance = ComputerHelp.create(undefined, { timeoutMs: COMMAND_MS + 1000,
        start(call, done) {
            try { done({ outcome: "completed", content: owner().guidance() }); }
            catch (error) { done({ outcome: "failed", content: error.message }); }
        } }, home, environment, main, { answer, log, shared });
    router.register("guidance", guidance);
    function register() {
        if (registered || closed) return;
        router.register("browser", { commands: ["agent-browser"], timeoutMs: COMMAND_MS * 5 + 1000, cancellable: true,
            observe(call) {
                try { return owner().record.observe(call); } catch { return undefined; }
            },
            start(call, done, authorize) { owner().record.start(call, done, authorize); },
            cancel() { clear(); } });
        guidance.enableBrowser();
        registered = true;
    }
    function prepare() {
        if (registered || closed || checking !== null) return;
        // The optional CLI probe must never block hello or a desktop turn.
        checking = (async () => {
            let request = null;
            try {
                request = versionRequest(environment);
                const result = await new Promise(resolve => {
                    probe = cp.execFile("setpriv", ["--pdeathsig", "KILL", "--", "agent-browser", "--version"], request.options, (error, stdout) => {
                        probe = null;
                        resolve({ error: error && !Number.isInteger(error.code) ? error : null,
                            status: error ? error.code : 0, stdout });
                    });
                });
                if (!closed && installedStatus(environment, versionResult(result)).tone === "ok") register();
            } catch (error) {
                // An optional unavailable browser remains unoffered.
            } finally { request?.close(); }
        })().finally(() => { checking = null; });
    }
    prepare();
    return Object.freeze({
        sync(state) {
            guidance.sync();
            const changed = generation !== state.gen || ended;
            if (generation !== state.gen || state.conversation.kind === "ended") clear();
            generation = state.gen;
            ended = state.conversation.kind === "ended";
            if (changed && !ended) prepare();
        },
        close() { closed = true; guidance.close(); if (probe !== null) probe.kill("SIGKILL"); clear(); }
    });
}
module.exports = { create, install, status, vendorLine };
