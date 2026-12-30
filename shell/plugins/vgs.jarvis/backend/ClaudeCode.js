// One Claude Code conversation: Anthropic's unmodified `claude` program, which
// owns its login and its sockets, started with every built-in tool off and the
// tool bridge as its only MCP server. Every tool call it makes reaches the
// router through mcp-shim; this owner judges the stream-json wire, releases
// what each user turn carries and owns the process for the conversation.
// Contract: docs/architecture/jarvis.md § Adapters.
"use strict";
const cp = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { StringDecoder } = require("node:string_decoder");
const Core = require("./Core.js");
const Harness = require("./HarnessProgram.js");
const Policy = require("./Policy.js");
const Private = require("./Private.js");
const Tools = require("./Tools.js");
const { IMAGE_BYTES, TURN_LIMIT } = require("./Vision.js");
const { unlistedChoice } = require("../AccountProviders.js");

const COMMAND = "claude";
// The MCP server name; Claude Code names its tools mcp__<server>__<tool>.
const SERVER = "vgs-jarvis";
const PREFIX = "mcp__" + SERVER + "__";
// Claude Code keeps this one built-in while any MCP tool remains, and no flag
// removes it. It ends the harness conversation and reads or changes nothing
// (code.claude.com/docs/en/tools-reference, EndConversation tool behavior).
const END_CONVERSATION = "EndConversation";
// Claude Code 2.1.358 echoes a screen picture twice on one line, in base64
// (VGS-2930): message.content and tool_use_result. 1 MiB holds the rest.
const LINE_BYTES = 1024 * 1024 + 2 * 4 * Math.ceil(IMAGE_BYTES / 3);
// 8 MiB of reply beside the echoes of every picture one turn may take.
const TURN_BYTES = 8 * 1024 * 1024 + TURN_LIMIT * LINE_BYTES;
// The wire brains' request ceiling: the lowest documented provider limit.
const REQUEST_BYTES = 20 * 1024 * 1024;
const TOOLS = 64;
// The plan's context bound in user turns; nothing is summarised or dropped.
const TURNS = 40;
// The plan's cancel bound: the turn holds in cancelling at most 2 s.
const CANCEL_MS = 2000;
// A short look ahead after the opening sentence for a tool block. The
// message's stop reason arrives after its text, too late for a long answer.
const OPENING_MS = 150;
const MODELS_REQUEST = "vgs-models";
// Claude Code's own list entry that points at the model it runs unasked.
const OWN_DEFAULT = "default";
const IMAGE_TYPES = ["image/png", "image/jpeg"];
const RESULT_ERRORS = ["error_during_execution", "error_max_turns", "error_max_budget_usd",
    "error_max_structured_output_retries"];
const CLOCK = Object.freeze({ set: setTimeout, clear: clearTimeout });
// Only these reach the vendor program; no key variable, token or runner pid.
const ENVIRONMENT = ["PATH", "HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME",
    "XDG_CACHE_HOME", "XDG_RUNTIME_DIR"];

function fail(code) { throw new Error("jarvis: brain=" + code); }
function plain(value) { return value !== null && typeof value === "object" && !Array.isArray(value); }
// A vendor-supplied name enters a keyed error only in this spelling.
function named(value) { return typeof value === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(value) ? value : "invalid"; }
function textItem(item) {
    if (!item || typeof item.content !== "string") fail("item-text");
    return item;
}

/**
 * The one narrowing door for a stream-json output line. It returns the
 * tagged value the turn matches; fields it does not read pass unread.
 */
function messageOf(line) {
    let value;
    try { value = JSON.parse(line); } catch { fail("harness-json"); }
    if (!plain(value) || typeof value.type !== "string") fail("harness-message");
    switch (value.type) {
    case "stream_event": {
        if (value.parent_tool_use_id !== null || !plain(value.event)) fail("harness-stream");
        const event = value.event;
        switch (event.type) {
        case "message_start":
            if (!plain(event.message) || typeof event.message.id !== "string") fail("harness-stream");
            return { kind: "stream-start", id: event.message.id };
        case "content_block_start":
            if (!plain(event.content_block)) fail("harness-stream");
            return { kind: "stream-block", tool: event.content_block.type === "tool_use" ? event.content_block.name : null };
        case "content_block_delta":
            if (!plain(event.delta)) fail("harness-stream");
            if (event.delta.type !== "text_delta") return { kind: "other" };
            if (typeof event.delta.text !== "string") fail("harness-stream");
            return { kind: "stream-text", text: event.delta.text };
        case "content_block_stop": return { kind: "stream-block-stop" };
        case "message_stop": return { kind: "stream-stop" };
        case "message_delta": return { kind: "stream-end", tool: event.delta?.stop_reason === "tool_use" };
        default: return fail("harness-stream");
        }
    }
    case "system":
        if (value.subtype !== "init") return { kind: "other" };
        if (!Array.isArray(value.tools) || !value.tools.every(tool => typeof tool === "string")
                || !Array.isArray(value.mcp_servers) || !value.mcp_servers.every(server =>
                    plain(server) && typeof server.name === "string" && typeof server.status === "string"))
            fail("harness-init");
        return { kind: "init", tools: value.tools, servers: value.mcp_servers };
    case "assistant": {
        // No Agent tool exists, so no subagent can speak in this stream.
        if (value.parent_tool_use_id !== null) fail("harness-subagent");
        // SDKAssistantMessageError.account_on_hold rejects the account
        // itself. A result status of 403 alone says nothing about scope.
        // https://code.claude.com/docs/en/agent-sdk/typescript#sdkassistantmessage
        if (value.error === "account_on_hold") return { kind: "account-refused" };
        // SDKAssistantMessageError (claude-agent-sdk 0.3.287 sdk.d.ts). Claude
        // Code 2.1.289 answered a model its account does not have with this
        // error on a message of its own words, then a result with
        // api_error_status 404, and ran no other model (a run on 2026-10-10).
        if (value.error === "model_not_found") return { kind: "model-refused" };
        if (value.error !== undefined) return { kind: "other" }; // Error text stays unread.
        const message = value.message;
        if (!plain(message) || message.role !== "assistant" || !Array.isArray(message.content))
            fail("harness-assistant");
        const blocks = message.content.map(block => {
            if (!plain(block) || typeof block.type !== "string") fail("harness-block");
            switch (block.type) {
            case "text":
                if (typeof block.text !== "string") fail("harness-block");
                return { kind: "text", text: block.text };
            case "tool_use":
                if (typeof block.name !== "string") fail("harness-block");
                return { kind: "tool", name: block.name };
            case "thinking": case "redacted_thinking": return { kind: "thinking" };
            // A server tool or any other block is an operation outside the gate.
            default: return fail("harness-block type=" + named(block.type));
            }
        });
        return { kind: "assistant", id: message.id, blocks };
    }
    // Tool result echoes carry what the bridge already released.
    case "user": return { kind: "other" };
    case "result":
        if (value.subtype === "success") {
            if (typeof value.is_error !== "boolean") fail("harness-result");
            return value.is_error ? { kind: "result", outcome: "api-error",
                status: Number.isSafeInteger(value.api_error_status) ? value.api_error_status : 0 }
                : { kind: "result", outcome: "success" };
        }
        // SDKResultError has errors (provider text), not api_error_status;
        // only SDKResultSuccess above supplies that optional typed field.
        // @anthropic-ai/claude-agent-sdk 0.3.287, package/sdk.d.ts:
        // https://unpkg.com/@anthropic-ai/claude-agent-sdk@0.3.287/sdk.d.ts
        if (RESULT_ERRORS.includes(value.subtype)) return { kind: "result", outcome: value.subtype };
        return fail("harness-result");
    case "control_response":
        if (!plain(value.response) || typeof value.response.request_id !== "string"
                || !["success", "error"].includes(value.response.subtype)) fail("harness-control");
        return { kind: "control", id: value.response.request_id, subtype: value.response.subtype,
            body: value.response.response };
    // A request needs an answer only a permission host gives; none exists.
    case "control_request": return { kind: "control-request" };
    default: return { kind: "other" };
    }
}

/**
 * The models a list_models answer lists, for Harness.offers. value is the
 * full name an entry resolves to, which --model takes, so two aliases of
 * one model are one offer; efforts are the levels --effort takes for it,
 * none for a model that takes no effort; effort is "", since the list names
 * no default level. The entry OWN_DEFAULT points at the model the program
 * runs unasked. Claude Code 2.1.289 answered {models}, 13 entries of
 * {value, resolvedModel, displayName, supportsEffort,
 * supportedEffortLevels}, "default" resolving to "claude-opus-5-5[1m]" and
 * "fable" to "claude-fable-5-1" (a run on 2026-10-09).
 */
function offersOf(body) {
    if (!plain(body) || !Array.isArray(body.models)) fail("harness-models");
    const entries = body.models.map(entry => {
        if (!plain(entry) || typeof entry.value !== "string" || typeof entry.displayName !== "string"
                || typeof (entry.resolvedModel ?? "") !== "string") fail("harness-models");
        const efforts = entry.supportsEffort === true ? entry.supportedEffortLevels : [];
        if (!Array.isArray(efforts) || !efforts.every(level => typeof level === "string")) fail("harness-models");
        return { alias: entry.value, value: entry.resolvedModel ?? entry.value, label: entry.displayName, efforts, effort: "" };
    });
    const own = entries.find(entry => entry.alias === OWN_DEFAULT)?.value;
    return Harness.offers(entries.filter(entry => entry.alias !== OWN_DEFAULT).map(entry => ({ ...entry, own: entry.value === own })));
}

// An explicit override moves .claude.json out of HOME, even when it points
// to the default folder (https://code.claude.com/docs/en/claude-directory).
function accountConfig(home, directory) {
    const row = Core.accounts().harness("claude");
    if (typeof home === "string" && directory === path.join(home, row.home)) return {};
    return { [row.variable]: directory };
}

/**
 * The child's whole environment: the daemon's paths, the account's directory
 * and the vendor's switches for its nonessential traffic and its own memory:
 * what Jarvis knows lives in the user's home folder, never in the account's
 * auto memory (code.claude.com/docs/en/memory, CLAUDE_CODE_DISABLE_AUTO_MEMORY).
 * Nothing else passes.
 */
function environmentOf(environment, directory) {
    const result = { LANG: "C.UTF-8" };
    for (const name of ENVIRONMENT)
        if (typeof environment[name] === "string" && environment[name] !== "") result[name] = environment[name];
    result.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
    result.CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";
    return { ...result, ...accountConfig(result.HOME, directory) };
}

/**
 * The argv every harness conversation starts with. Built-in tools are off,
 * the bridge is the only MCP server and its tools run without a prompt, since
 * the router is the gate. Hooks, slash commands and session files are off,
 * and the account's own settings, CLAUDE.md, rules, skills and agents do not
 * load: only the project source remains, and the working directory is empty.
 * prompt is the path of the file holding the start text, or null for none.
 */
function argvOf({ config, prompt, model, effort }) {
    // https://code.claude.com/docs/en/headless#stream-responses
    const args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
        "--tools", "", "--strict-mcp-config", "--mcp-config", config,
        "--allowedTools", "mcp__" + SERVER, "--permission-mode", "dontAsk",
        "--settings", JSON.stringify({ disableAllHooks: true }), "--setting-sources", "project",
        "--disable-slash-commands", "--no-session-persistence"];
    // https://code.claude.com/docs/en/cli-reference, --system-prompt-file:
    // "Load system prompt from a file, replacing the default prompt". The
    // claude 2.1.289 --help names it beside --system-prompt.
    if (prompt !== null) args.push("--system-prompt-file", prompt);
    if (model !== "") args.push("--model", model);
    if (effort !== "") args.push("--effort", effort);
    return args;
}

// A program's private folder under parent, the runtime directory: mode
// 0700, holding `cwd`, the empty working directory the program starts in.
function privateFolder(parent) {
    Private.directory(parent);
    const workdir = fs.mkdtempSync(path.join(parent, "claude-"));
    fs.chmodSync(workdir, 0o700);
    fs.mkdirSync(path.join(workdir, "cwd"), { mode: 0o700 });
    return workdir;
}

// setpriv execs the program under the spawned pid: the group signals still
// reach it, and a daemon that dies outright takes it along.
function program(args, options) {
    return cp.spawn("setpriv", ["--pdeathsig", "KILL", "--", COMMAND, ...args], options);
}

// Signal the program's process group; one already gone takes none.
function signal(child, name) {
    if (child.pid === undefined) return; // The spawn failed; close reports its cause.
    try { process.kill(-child.pid, name); }
    catch (error) { if (error.code !== "ESRCH") throw error; }
}

// Hand each line of the program's stdout to line(text), and to refuse(error)
// a line, complete or not, past LINE_BYTES; no later line of that chunk
// is read.
function readLines(child, line, refuse) {
    const decoder = new StringDecoder("utf8");
    let tail = "";
    child.stdout.on("data", chunk => {
        tail += decoder.write(chunk);
        let end;
        while ((end = tail.indexOf("\n")) >= 0) {
            const text = tail.slice(0, end);
            tail = tail.slice(end + 1);
            if (Buffer.byteLength(text) > LINE_BYTES) { refuse(new Error("jarvis: brain=harness-line-limit")); return; }
            if (text.trim() !== "") line(text);
        }
        // An unterminated line past the bound fails before it completes.
        if (Buffer.byteLength(tail) > LINE_BYTES) refuse(new Error("jarvis: brain=harness-line-limit"));
    });
}

// The keyed end of a program: cause is its failed start's, else null.
function exitError(cause, code, signalName) {
    return new Error("jarvis: brain=harness-exit " + (cause !== null ? "cause=" + cause
        : signalName !== null ? "signal=" + signalName : "code=" + code));
}

/**
 * The one owner of a harness conversation, shared by the engine's brain and
 * Verify. directory is the selected Claude account directory;
 * model and effort are each "" for the program's own default; recipients is the
 * conversation's frozen set; bridge is null or the tool bridge, whose session
 * opens with {gen, recipients}; parent is the private runtime directory the
 * working directory is made in; environment is the daemon's environment.
 */
function conversation({ directory, model, effort = "", recipients, bridge, gen, parent, environment, clock, modelFallback = false, modelUsed = () => {}, traceTool }) {
    if (typeof directory !== "string" || !path.isAbsolute(directory) || path.normalize(directory) !== directory)
        fail("harness-directory");
    if (!Harness.isModel(model)) fail("model");
    if (!Harness.isEffort(effort)) fail("effort");
    Policy.assertRecipients(recipients);
    if (bridge !== null && typeof bridge?.open !== "function") fail("harness-bridge");
    if (typeof parent !== "string" || !path.isAbsolute(parent)) fail("harness-runtime");
    const childEnvironment = environmentOf(environment, directory);
    let context = null;
    // none: not started; starting; running; ended: the conversation's
    // process is gone and no later turn can reach it.
    let process_ = { kind: "none" };
    // The one program this conversation started, kept for close after a fault.
    let owned = null;
    let launch = null;
    let workdir = null;
    let active = null;
    let suspended = false;
    let sent = 0;
    // null while open; once closing, the one promise every close returns.
    let closing = null;
    let requests = 0;
    const savedModel = model;
    const preferred = unlistedChoice({ model: "", effort: "" }, "claude");
    const fallbackModel = preferred.model === model ? "" : preferred.model;
    let retried = false, notified = false;
    // Interrupts and model changes written and not yet answered. A turn can
    // end before its answer arrives; each is accepted once, between turns
    // or in a later turn too.
    const interrupts = new Set();

    function usable() {
        if (closing !== null) fail("closed");
        if (active !== null) fail("busy");
    }

    function start({ instructions, tools }) {
        usable();
        if (context !== null) fail("started");
        if (typeof instructions !== "string") fail("instructions");
        if (!Array.isArray(tools) || tools.length > TOOLS) fail("tools");
        const names = Tools.wireNames(tools.map(tool => tool.id));
        if (names === null) fail("tool-name");
        if (names.size !== 0 && bridge === null) fail("harness-bridge");
        context = { instructions, tools: structuredClone(tools), offered: new Set([...names.keys()].map(name => PREFIX + name)) };
    }

    function allowed(name) {
        return context.offered.has(name) || (name === END_CONVERSATION && context.offered.size !== 0);
    }

    // The init message names every tool the model can call. Anything outside
    // the offer, or a server other than the connected bridge, refuses the brain.
    function admit(record, init) {
        for (const name of init.tools) if (!allowed(name)) fail("harness-tool name=" + named(name));
        const servers = init.servers;
        if (context.offered.size === 0 ? servers.length !== 0
            : servers.length !== 1 || servers[0].name !== SERVER || servers[0].status !== "connected")
            fail("harness-mcp");
        record.initialized = true;
    }

    function acknowledge(message) {
        if (!interrupts.delete(message.id)) fail("harness-control");
    }

    async function spawn() {
        process_ = { kind: "starting" };
        workdir = privateFolder(parent);
        const cwd = path.join(workdir, "cwd");
        if (context.offered.size !== 0) launch = await bridge.open({ gen, recipients, tools: context.tools });
        if (suspended) launch?.suspend();
        else launch?.resume({ gen, recipients });
        // close() ran while the session opened; it could not close it then.
        if (closing !== null) { launch?.close(); fail("closed"); }
        const config = path.join(workdir, "mcp.json");
        Private.mcpConfig(config, SERVER, launch);
        // The start text goes in a file, never in argv: Linux refuses one
        // argument over 128 KiB (MAX_ARG_STRLEN), and the home folder's text
        // has no bound (Guidance homeLayers).
        const prompt = context.instructions === "" ? null : path.join(workdir, "instructions.md");
        if (prompt !== null) fs.writeFileSync(prompt, context.instructions, { flag: "wx", mode: 0o600 });
        const child = program(argvOf({ config, prompt, model, effort }),
            { cwd, env: childEnvironment, stdio: ["pipe", "pipe", "pipe"], detached: true });
        const record = { kind: "running", child, initialized: false, consumer: null, cause: null,
            exited: null };
        record.exited = new Promise(resolve => child.once("close", (code, signalName) => {
            record.kind = "exited";
            if (process_ === record) process_ = { kind: "ended" };
            record.consumer?.fault(exitError(record.cause, code, signalName));
            resolve();
        }));
        child.once("error", error => { record.cause = named(error.code ?? "unknown"); });
        child.stdin.on("error", () => {});
        // Stderr can echo conversation text; it is drained and never kept.
        child.stderr.resume();
        readLines(child, line => deliver(record, line), error => fault(record, error));
        process_ = record;
        owned = record;
        return record;
    }

    function deliver(record, line) {
        if (record.kind !== "running") return;
        try {
            const consumer = record.consumer;
            if (consumer !== null) { consumer.handle(line); return; }
            // Between turns only notices may arrive. A reply with no turn is
            // a harness fault, and the conversation ends with its process.
            const message = messageOf(line);
            switch (message.kind) {
            case "other": return;
            case "init": admit(record, message); return;
            case "control": acknowledge(message); return; // A late interrupt answer.
            default: fail("harness-order");
            }
        } catch (error) { fault(record, error); }
    }

    // A fault ends the conversation: the group is killed and the live turn
    // fails with the fault's key once the process is gone.
    function fault(record, error) {
        if (record.kind !== "running") return;
        record.kind = "faulted";
        if (process_ === record) process_ = { kind: "ended" };
        record.consumer?.fault(error);
        signal(record.child, "SIGKILL");
    }

    function encode(turn, grants) {
        if (turn?.kind === "tool-results") fail("tool-results"); // The bridge answers each call.
        if (turn?.kind !== "user") fail("turn");
        if (sent >= TURNS) fail("context-limit");
        const images = turn.images ?? [];
        if (!Array.isArray(turn.items) || !Array.isArray(images) || turn.items.length + images.length === 0)
            fail("turn");
        for (const image of images) {
            if (!plain(image) || !IMAGE_TYPES.includes(image.type)) fail("image-type");
            if (!image.item || !(image.item.content instanceof Uint8Array)) fail("image-bytes");
        }
        const labels = new Set(), withheld = new Set(), needed = new Set();
        function released(item) {
            const decision = Policy.release(item, recipients, grants);
            switch (decision.kind) {
            case "send": for (const label of item.labels) labels.add(label); break;
            case "ask": for (const label of decision.needed) needed.add(label); break;
            case "withhold": for (const label of decision.labels) withheld.add(label); break;
            default: throw new Error("jarvis: brain=release-kind");
            }
            return decision;
        }
        const content = [
            ...turn.items.map(item => ({ type: "text", text: released(textItem(item)).content })),
            ...images.map(image => {
                const decision = released(image.item);
                return decision.kind === "send"
                    ? { type: "image", source: { type: "base64", media_type: image.type, data: decision.content.toString("base64") } }
                    : { type: "text", text: decision.content };
            })];
        const line = JSON.stringify({ type: "user", message: { role: "user", content }, parent_tool_use_id: null });
        if (Buffer.byteLength(line) > REQUEST_BYTES) fail("request-limit");
        return { line, release: Object.freeze({ withheld: Object.freeze([...withheld]),
            needed: Object.freeze([...needed]), labels: Object.freeze([...labels]) }) };
    }

    function send(turn, grants = []) {
        usable();
        if (suspended) fail("suspended");
        if (context === null) fail("not-started");
        if (process_.kind === "ended") fail("harness-ended");
        const request = encode(turn, grants);
        const queue = [];
        // unstarted, streaming, complete (result read), failed, cancelling,
        // cancelled, ended (the caller read done or the error).
        let state = { kind: "unstarted" };
        let written = false;
        let bytes = 0;
        let timer = null;
        let record = null;
        let streaming = null;
        let opening = null;
        let refused = false, retryId = null;
        let wake = () => {};
        let settle;
        const finished = new Promise(resolve => { settle = resolve; });
        const notify = () => wake();
        function release() { if (active === current) active = null; }
        // Keep the original chunks so the engine sees the same boundaries as
        // on the direct path. The first tool block ends the look ahead even
        // when its arguments or result take much longer to arrive.
        function finishOpening(speak) {
            if (opening === null) return;
            if (opening.timer !== null) clock.clear(opening.timer);
            if (speak) {
                if (opening.parts.length !== 0) streaming.released = true;
                for (const text of opening.parts) queue.push({ kind: "text", text });
                notify();
            }
            opening = null;
        }

        function emitText(text) {
            if (text === "" || state.kind !== "streaming") return;
            if (opening === null) {
                if (traceTool && streaming !== null && !streaming.step) streaming.lastText = performance.now();
                queue.push({ kind: "text", text });
                notify();
                return;
            }
            // A progress step belongs to the user even when Claude prefaced
            // it with a note. A delta can split the opening tag anywhere.
            const fragment = opening.prefix + text;
            const step = fragment.indexOf("<step>");
            if (step !== -1) {
                streaming.step = true;
                finishOpening(false);
                queue.push({ kind: "text", text: fragment.slice(step) });
                notify();
                return;
            }
            const start = fragment.lastIndexOf("<");
            const suffix = start < 0 ? "" : fragment.slice(start);
            opening.prefix = "<step>".startsWith(suffix) ? suffix : "";
            opening.parts.push(text);
            if (traceTool) streaming.lastText = performance.now();
            // A second sentence can still be part of the same tool preface.
            // Never extend the deadline for a continuing answer.
            if (opening.timer !== null || !/[.!?](?=\s|$)/u.test(text)) return;
            const pending = opening;
            opening.timer = clock.set(() => {
                if (opening === pending) finishOpening(true);
            }, OPENING_MS);
        }

        function detach() {
            finishOpening(false);
            if (record !== null && record.consumer === current) record.consumer = null;
            if (timer !== null) { clock.clear(timer); timer = null; }
        }
        // A failed turn has ended its process; it settles once the exit is read.
        function failed(error) {
            if (state.kind === "streaming") state = { kind: "failed", error };
            else if (state.kind === "cancelling") state = { kind: "cancelled" };
            detach();
            notify();
            if (record === null) settle();
            else void record.exited.then(settle);
        }

        const current = {
            handle(line) {
                bytes += Buffer.byteLength(line) + 1;
                if (bytes > TURN_BYTES) fail("harness-turn-limit");
                const message = messageOf(line);
                switch (message.kind) {
                case "other": return;
                case "init": admit(record, message); return;
                case "control":
                    if (message.id !== retryId) return acknowledge(message);
                    acknowledge(message);
                    retryId = null;
                    if (message.subtype !== "success") fail("harness-model-refused model=" + model);
                    if (state.kind === "streaming") record.child.stdin.write(request.line + "\n");
                    return;
                case "control-request": return fail("harness-control-request");
                case "account-refused": return fail("harness-account-refused");
                case "model-refused":
                    // Claude's model_not_found rejects inference before it acts.
                    // Let a later configured brain take over before retrying here.
                    if (!modelFallback || retried || model === "") return fail("harness-model-refused model=" + model);
                    refused = true;
                    return;
                case "stream-start":
                    if (!record.initialized) fail("harness-order");
                    finishOpening(true);
                    if (context.offered.size !== 0 && state.kind === "streaming") opening = { parts: [], prefix: "", timer: null };
                    streaming = { id: message.id, block: null, lastText: null, released: false, step: false };
                    return;
                case "stream-block":
                    if (!record.initialized || streaming === null) fail("harness-order");
                    streaming.block = { text: "" };
                    if (message.tool !== null && !allowed(message.tool)) fail("harness-tool name=" + named(message.tool));
                    if (message.tool !== null) {
                        if (traceTool && state.kind === "streaming") traceTool({
                            gapMs: streaming.lastText === null ? null : Math.round(performance.now() - streaming.lastText),
                            late: streaming.released
                        });
                        finishOpening(false);
                    }
                    return;
                case "stream-block-stop":
                    if (streaming !== null) streaming.block = null;
                    return;
                case "stream-end":
                    finishOpening(!message.tool);
                    return;
                case "stream-stop":
                    finishOpening(true);
                    streaming = null;
                    return;
                case "stream-text":
                    if (!record.initialized || streaming === null || streaming.block === null) fail("harness-order");
                    streaming.block.text += message.text;
                    emitText(message.text);
                    return;
                case "assistant":
                    if (!record.initialized) fail("harness-order");
                    // Claude completes each block before content_block_stop;
                    // thinking and later text blocks share the API message id.
                    // https://code.claude.com/docs/en/agent-sdk/streaming-output#message-flow
                    const streamed = streaming !== null && streaming.id === message.id ? streaming.block : null;
                    if (message.blocks.some(block => block.kind === "tool")) finishOpening(false);
                    let partial = streamed === null ? "" : streamed.text;
                    let completed = "";
                    for (const block of message.blocks) {
                        if (block.kind === "tool" && !allowed(block.name)) fail("harness-tool name=" + named(block.name));
                        if (block.kind === "text" && block.text !== "") {
                            completed += block.text;
                            const consumed = Math.min(partial.length, block.text.length);
                            if (block.text.slice(0, consumed) !== partial.slice(0, consumed)) fail("harness-stream-text");
                            const remainder = block.text.slice(consumed);
                            partial = partial.slice(consumed);
                            emitText(remainder);
                        }
                    }
                    if (partial !== "") fail("harness-stream-text");
                    if (streamed !== null) streamed.text = completed;
                    notify();
                    return;
                case "result":
                    if (state.kind === "cancelling") {
                        state = { kind: "cancelled" };
                    } else if (refused) {
                        refused = false;
                        retried = true;
                        model = fallbackModel;
                        finishOpening(false);
                        streaming = null;
                        retryId = "jarvis-model-" + ++requests;
                        interrupts.add(retryId);
                        // set_model keeps the program's history. null resets its
                        // default (claude-agent-sdk 0.3.287 sdk.d.ts,
                        // SDKControlSetModelRequest; code.claude.com/docs/en/agent-sdk/typescript#methods).
                        record.child.stdin.write(JSON.stringify({ type: "control_request", request_id: retryId,
                            request: { subtype: "set_model", model: model || null } }) + "\n");
                        return;
                    } else if (message.outcome === "success") {
                        finishOpening(true);
                        if (retried && !notified) { notified = true; modelUsed({ saved: savedModel, used: model }); }
                        queue.push({ kind: "done", reason: "stop" });
                        state = { kind: "complete" };
                    } else fail(message.outcome === "api-error" ? "harness-api-error status=" + message.status
                        : "harness-" + message.outcome.replaceAll("_", "-"));
                    detach();
                    settle();
                    notify();
                    return;
                default: throw new Error("jarvis: brain=harness-message-kind");
                }
            },
            fault: failed,
            cancel() {
                switch (state.kind) {
                case "unstarted":
                    state = { kind: "cancelled" };
                    settle();
                    break;
                case "streaming": {
                    if (!written) { state = { kind: "cancelled" }; break; } // begin() settles.
                    const id = "jarvis-interrupt-" + ++requests;
                    state = { kind: "cancelling" };
                    finishOpening(false);
                    interrupts.add(id);
                    record.child.stdin.write(JSON.stringify({ type: "control_request", request_id: id,
                        request: { subtype: "interrupt" } }) + "\n");
                    // An unanswered interrupt ends the conversation's process.
                    timer = clock.set(() => { timer = null; fault(record, new Error("jarvis: brain=harness-cancel-timeout")); }, CANCEL_MS);
                    break;
                }
                case "complete": case "failed":
                    state = { kind: "cancelled" };
                    notify();
                    break;
                case "cancelling": case "cancelled": case "ended": break;
                default: throw new Error("jarvis: brain=turn-state");
                }
                return finished.then(release);
            }
        };

        async function begin() {
            try {
                if (request.release.labels.length === 0) fail("release-empty");
                record = process_.kind === "running" ? process_ : await spawn();
                if (state.kind !== "streaming") { settle(); return; } // Cancelled while it started.
                if (record.kind !== "running") fail("harness-ended");
                record.consumer = current;
                record.child.stdin.write(request.line + "\n");
                written = true;
                sent++;
            } catch (error) {
                if (process_.kind === "starting") process_ = { kind: "ended" };
                failed(error);
            }
        }

        const events = {
            [Symbol.asyncIterator]() { return this; },
            async next() {
                if (state.kind === "unstarted") {
                    state = { kind: "streaming" };
                    void begin();
                }
                for (;;) {
                    switch (state.kind) {
                    case "cancelled":
                        state = { kind: "ended" };
                        release();
                        throw new Error("jarvis: brain=cancelled");
                    case "ended": return { value: undefined, done: true };
                    // Text queued before or read after the interrupt never
                    // reaches the caller: a cancelled turn only throws.
                    case "cancelling": break;
                    case "streaming": case "complete": case "failed":
                        if (queue.length !== 0) {
                            const value = queue.shift();
                            if (value.kind === "done") { state = { kind: "ended" }; release(); }
                            return { value, done: false };
                        }
                        if (state.kind === "failed") {
                            const error = state.error;
                            state = { kind: "ended" };
                            release();
                            throw error;
                        }
                        if (state.kind === "complete") throw new Error("jarvis: brain=turn-state");
                        break;
                    default: throw new Error("jarvis: brain=turn-state");
                    }
                    await new Promise(resolve => { wake = resolve; });
                }
            },
            async return() {
                await current.cancel();
                return { value: undefined, done: true };
            }
        };
        active = current;
        return Object.freeze({ release: request.release, events });
    }

    function cancel() { return active === null ? Promise.resolve() : active.cancel(); }

    /**
     * End the conversation: the live turn is cancelled, stdin closes and the
     * process group gets SIGTERM, then SIGKILL after the cancel bound. The
     * bridge session closes and the working directory is removed once the
     * process is gone. Resolves then, for every call; callers may ignore it.
     */
    function close() {
        if (closing !== null) return closing;
        let ended;
        closing = new Promise(resolve => { ended = resolve; });
        if (active !== null) void active.cancel();
        const record = owned;
        process_ = { kind: "ended" };
        launch?.close();
        let exited = Promise.resolve();
        if (record !== null && record.kind !== "exited") {
            record.child.stdin.end();
            signal(record.child, "SIGTERM");
            const timer = clock.set(() => signal(record.child, "SIGKILL"), CANCEL_MS);
            exited = record.exited.finally(() => clock.clear(timer));
        }
        ended(exited.then(() => {
            if (workdir !== null) fs.rmSync(workdir, { recursive: true, force: true });
        }));
        return closing;
    }

    return Object.freeze({ start, send, cancel, close,
        suspend() {
            suspended = true;
            launch?.suspend();
            return cancel();
        },
        resume(next) {
            usable();
            Policy.assertRecipients(next.recipients);
            gen = next.gen;
            recipients = next.recipients;
            launch?.resume({ gen, recipients });
            suspended = false;
        }
    });
}

/**
 * The conversation's brain behind the plan's interface, as CodexHarness's:
 * start, send as a stream of text and done, cancel and close. options
 * carries the engine's {model, effort, recipients} and the harness facts: account
 * ({kind: "cli", directory}, a Claude account directory), gen, and
 * {bridge, env, runtime}, runtime answering the runtime directory. The gate
 * goes unused: built-in tools are off, so no approval request reaches it. A
 * harness turn yields no tool-call event: the program's calls reach the
 * router through the bridge.
 */
function create({ model = "", effort = "", recipients, account, gen, harness, clock = CLOCK, modelFallback = false, modelUsed = () => {}, traceTool }) {
    // An engine made without the daemon's harness facts cannot run a program.
    if (!plain(harness) || typeof harness.runtime !== "function") fail("harness-unwired");
    const brain = conversation({ directory: account.directory, model, effort, recipients, bridge: harness.bridge, gen,
        parent: harness.runtime(), environment: harness.env, clock, modelFallback, modelUsed, traceTool });
    return Object.freeze({ ...brain,
        /** A harness turn is never answered by tool results. */
        record() { fail("record"); } });
}

/**
 * Account verification: one tool-less harness conversation sends the release
 * item the caller judged and audited, and resolves the reply text only after
 * a successful result. start(events) runs the first read inside the caller's
 * audit record. Past deadline ms the conversation closes, so its process
 * group dies and its directory goes, and Verify fails `harness-timeout`.
 * Login status or a model list never reaches here.
 */
async function verify({ directory, model, recipients, item, grants, parent, environment, instructions, deadline, start,
    clock = CLOCK }) {
    const brain = conversation({ directory, model, recipients, bridge: null, gen: null, parent, environment, clock });
    let expired = false;
    const timer = clock.set(() => { expired = true; void brain.close(); }, deadline);
    try {
        brain.start({ instructions, tools: [] });
        const reply = brain.send({ kind: "user", items: [item] }, grants);
        let text = "";
        for (let step = await start(reply.events); ; step = await reply.events.next()) {
            if (step.done) fail("harness-unfinished");
            if (step.value.kind === "text") text += step.value.text;
            else if (step.value.kind === "done") return text;
            else fail("harness-event");
        }
    } catch (error) {
        if (expired) fail("harness-timeout");
        throw error;
    } finally {
        clock.clear(timer);
        await brain.close();
    }
}

/**
 * The models the account's own program offers, offersOf's list, from its
 * answer to one stream-json list_models request. No prompt is sent and no
 * tool or MCP server is offered. directory is the account's, env the
 * caller's environment and runtime the private runtime directory. Past
 * Harness.MODELS_MS the program is ended and the read fails with its exit;
 * its group is ended and its folder removed either way.
 */
async function models({ directory, env, runtime, clock = CLOCK }) {
    const workdir = privateFolder(runtime);
    const config = path.join(workdir, "mcp.json");
    Private.mcpConfig(config, SERVER, null);
    const child = program(argvOf({ config, prompt: null, model: "", effort: "" }),
        { cwd: path.join(workdir, "cwd"), env: environmentOf(env, directory), stdio: ["pipe", "pipe", "ignore"], detached: true });
    const closed = new Promise(resolve => child.once("close", resolve));
    const timer = clock.set(() => signal(child, "SIGKILL"), Harness.MODELS_MS);
    try {
        return await new Promise((resolve, reject) => {
            let cause = null;
            child.once("error", error => { cause = named(error.code ?? "unknown"); });
            child.once("close", (code, signalName) => reject(exitError(cause, code, signalName)));
            child.stdin.on("error", () => {});
            readLines(child, line => {
                try {
                    const message = messageOf(line);
                    if (message.kind !== "control" || message.id !== MODELS_REQUEST) return;
                    if (message.subtype !== "success") fail("harness-models");
                    resolve(offersOf(message.body));
                } catch (error) { reject(error); }
            }, reject);
            // SDKControlListModelsRequest; the answer's `models` are ModelInfo
            // (claude-agent-sdk 0.3.287 sdk.d.ts).
            child.stdin.write(JSON.stringify({ type: "control_request", request_id: MODELS_REQUEST, request: { subtype: "list_models" } }) + "\n");
        });
    } finally {
        clock.clear(timer);
        signal(child, "SIGKILL");
        await closed;
        fs.rmSync(workdir, { recursive: true, force: true });
    }
}

module.exports = { create, verify, models, accountConfig };
