// The action and release judges. Routing, approvals, audit and confinement
// belong to their separate owners.
"use strict";
const crypto = require("node:crypto");
const Tools = require("./Tools.js");
const Redact = require("./Redact.js");

/** @typedef {{kind: "clean"}|{kind: "tainted"}} Taint */
/** @typedef {import("./Tools.js").Effect} Effect */
/** @typedef {{kind: "allow", effect: Effect, grant?: string}|{kind: "confirm", effect: Effect, physical: boolean, scope?: string, grant?: string, line?: string}|{kind: "refuse", reason: string, safetyLevel?: "trusted", message?: string}} Decision */

const PROFILES = {
    cautious: { read: "allow", reversible: "allow", input: "confirm", persistent: "confirm", exec: "confirm", external: "confirm", destructive: "physical" },
    standard: { read: "allow", reversible: "allow", input: "application", persistent: "allow", exec: "confirm", external: "confirm", destructive: "physical" },
    trusted: { read: "allow", reversible: "allow", input: "allow", persistent: "allow", exec: "allow", external: "confirm", destructive: "physical" }
};
// "home" is the text of the user's Jarvis home folder, which only the user
// and VGS write (Denied.js refuses a model's write to it): it taints no turn
// and needs no grant (D105).
const SOURCES = Object.freeze(["speech", "desktop", "home", "clipboard", "file", "screen", "web", "command", "agent"]);
const TAINT_SOURCES = ["file", "screen", "web", "agent"];
const recipientSets = new WeakSet();
const answers = new WeakMap();
const ANSWER_CHARS = 800;

// A settings row id: the status rows judge takes one only as one TUI
// argument (PluginLogic.statusRowFits).
function grantKey(key) {
    return typeof key === "string" && require("./Core.js").tuiArguments().valid([key]);
}

// A saved key's line on its card and in Settings: the status rows judge
// takes a label of one printable line of at most STATUS_LABEL_MAX UTF-16
// units (PluginLogic.isPrintableLine), so the cut counts units and keeps
// each character whole.
const LINE_MAX = 60;
function grantLine(text) {
    const line = text.replace(new RegExp(require("./Core.js").settingValues().CONTROL_OR_SEPARATOR.source, "g"), " ");
    if (line.length <= LINE_MAX) return line;
    let cut = "";
    for (const char of line) {
        if (cut.length + char.length > LINE_MAX - 1) break;
        cut += char;
    }
    return cut + "…";
}

/** The saved Always allow keys of a context or a release, [] for none. */
function allowedKeys(value) {
    if (value === undefined) return [];
    if (!Array.isArray(value) || !value.every(grantKey)) throw new Error("jarvis: policy=allowed");
    return value;
}

/**
 * The standing grant key of a release of LABEL to SELECTED: the label and
 * the brain and speech recipients outside this computer, by provider,
 * account and origin. Another provider, account or origin asks again.
 */
function releaseKey(selected, label) {
    assertRecipients(selected);
    const remote = [selected.brain, ...selected.speech]
        .filter(value => value.kind === "network" && !require("./net.js").endpoint(value.origin).loopback)
        .map(value => "recipient=" + [value.provider, value.account, value.origin].map(escaped).join("|"));
    return ["release", label, ...[...new Set(remote)].sort()].join(":");
}

function labels(value) {
    if (!Array.isArray(value) || value.length === 0 || !value.every(source => SOURCES.includes(source)))
        throw new Error("jarvis: release=labels");
    return Object.freeze(SOURCES.filter(source => value.includes(source)));
}

/** Copy a producer's labelled text or bytes. Tool sources come from Tools.refine. */
function item(content, sources) {
    if (typeof content !== "string" && !(content instanceof Uint8Array))
        throw new Error("jarvis: release=content");
    return Object.freeze({ content: typeof content === "string" ? content : Buffer.from(content), labels: labels(sources) });
}

/** The session's summarizer retains every contributing source for the conversation. */
function summary(content, items) {
    if (!Array.isArray(items) || items.length === 0)
        throw new Error("jarvis: release=summary");
    return item(content, items.flatMap(value => labels(value.labels)));
}

// A receipt lends its own answer to one relay. Only these immutable items
// carry the permission, never a copy, a label or a summary.
function requestAnswer(content, issue, current, screenOnly = false) {
    if (screenOnly || Redact.secret(content))
        return Object.freeze({ ...item(content, ["agent"]), screen_only: true });
    const value = item(content, ["agent"]);
    if (issue != null && issue.current() && current()) {
        assertRecipients(issue.recipients);
        const hash = crypto.createHash("sha256").update(content).digest("hex");
        answers.set(value, { ref: issue.ref, recipients: issue.recipients, hash,
            current: () => current() && issue.current(), stage: "answer" });
    }
    return value;
}

// The presented question has one exact speech item. Its receipt expires
// independently of the final answer, including on a change of recipients.
function questionSpeech(question, issue, live) {
    const value = requestAnswer(question.text, issue, live);
    const record = answers.get(value);
    if (record?.hash !== question.digest || record.ref === undefined) return null;
    record.stage = "speaking";
    record.live = live;
    return value;
}

// Longer answers take an extractive opening summary. Code, tables and
// tool status do not become spoken instructions.
function answerLine(value) {
    if (value.screen_only === true) return null;
    const flat = value.content.replace(/[\x00-\x09\x0b-\x1f\x7f]/g, " ").trim();
    const long = flat.length > ANSWER_CHARS;
    let text = flat;
    if (long) {
        const head = flat.slice(0, ANSWER_CHARS);
        const sentences = [...head.matchAll(/[.!?](?=\s)/g)];
        const end = sentences.at(-1)?.index;
        text = end === undefined ? head.slice(0, head.lastIndexOf(" ") > 0 ? head.lastIndexOf(" ") : head.length) + "…"
            : head.slice(0, end + 1);
    }
    const speech = require("./Speakable.js").create("en", { tools: Object.keys(Tools.TABLE) });
    const words = [...speech.push(text), ...speech.finish()].join(" ");
    if (words === "") return null;
    const line = summary((long ? "From my main brain, in brief: " : "From my main brain: ") + words, [value]);
    const record = answers.get(value);
    if (record?.stage === "answer" && record.hash === crypto.createHash("sha256").update(value.content).digest("hex")) {
        record.stage = "line";
        answers.set(line, record);
    }
    return line;
}

function answerSentences(line, selected, live) {
    if (line.screen_only === true) return null;
    const record = answers.get(line);
    if (record !== undefined && record.stage !== "line") return null;
    const speech = require("./Speakable.js").create("");
    const sentences = [...speech.push(line.content), ...speech.finish()].map(text => item(text, line.labels));
    if (record !== undefined) {
        record.stage = "used";
        if (record.recipients === selected && record.current()) {
            const claim = { ...record, stage: "speaking", live };
            for (const sentence of sentences) answers.set(sentence, claim);
        }
    }
    return sentences;
}

// The readers split a sentence before framing. Only a single exact input
// in the adapter's own envelope can inherit the sentence's permission.
function readerFrame(family, reader, words) {
    if (!["realtime", "gemini"].includes(family) || typeof reader !== "string" || typeof words.text !== "string")
        throw new Error("jarvis: release=reader");
    const text = JSON.stringify(words.text);
    const value = family === "realtime"
        ? { type: "response.create", response: { conversation: "none", output_modalities: ["audio"],
            instructions: reader, input: [{ type: "message", role: "user", content: [{ type: "input_text", text }] }] } }
        : { clientContent: { turns: [{ role: "user", parts: [{ text: reader + "\n\n" + text }] }], turnComplete: true } };
    const frame = item(JSON.stringify(value), words.item.labels);
    if (answers.has(words.item) && words.text && words.item.content.includes(words.text))
        answers.set(frame, answers.get(words.item));
    return frame;
}

function speechBody(sentence, model) {
    const body = item(JSON.stringify({ text: sentence.content, model_id: model }), sentence.labels);
    if (answers.has(sentence)) answers.set(body, answers.get(sentence));
    return body;
}

function claimed(value) { return answers.get(value)?.stage === "speaking"; }

/**
 * Freeze one whole conversation recipient set, never one transfer's destination.
 * The session creates a new set when provider, account or policy changes and
 * closes its old net owner. Grants reference this exact set, not its text ids.
 * brain and each speech entry: {kind:"local"|"network", provider, account, origin?}.
 * A harness with cloud inference is network, even though its vendor owns sockets.
 */
function recipients({ conversation, profile, cloudVision, brain, speech }) {
    if (typeof conversation !== "string" || conversation === "" || !Object.hasOwn(PROFILES, profile)
            || !["ask", "allow", "never"].includes(cloudVision))
        throw new Error("jarvis: release=context");
    if (!Array.isArray(speech) || speech.length === 0)
        throw new Error("jarvis: release=speech-recipients");
    function recipient(value) {
        if (!value || !["local", "network"].includes(value.kind)
                || typeof value.provider !== "string" || value.provider === "" || typeof value.account !== "string")
            throw new Error("jarvis: release=recipient");
        if (value.kind === "local") {
            if (value.origin !== undefined) throw new Error("jarvis: release=local-origin");
            return Object.freeze({ kind: "local", provider: value.provider, account: value.account });
        }
        const target = require("./net.js").endpoint(value.origin);
        if (value.origin !== target.origin) throw new Error("jarvis: release=recipient-origin");
        return Object.freeze({ kind: "network", provider: value.provider, account: value.account, origin: target.origin });
    }
    const selectedBrain = recipient(brain);
    const selectedSpeech = Object.freeze(speech.map(recipient));
    const offline = [selectedBrain, ...selectedSpeech].every(value =>
        value.kind === "local" || require("./net.js").endpoint(value.origin).loopback);
    const result = Object.freeze({ conversation, profile, cloudVision,
        brain: selectedBrain, speech: selectedSpeech, offline });
    recipientSets.add(result);
    return result;
}

/** Check the session-owned set without reimplementing its shape in transports. */
function assertRecipients(value) {
    if (!recipientSets.has(value)) throw new Error("jarvis: release=recipient-set");
}

/**
 * Judge a transfer against brain AND speech. Conversation-local grants are
 * {recipients, labels}, issued only by the user approval owner, from a Yes
 * or a saved Always allow key (releaseGrants). A new immutable
 * set invalidates old grants, including an identical selection in a new session.
 * Non-send answers contain a marker, never the withheld original bytes.
 * @returns {{kind:"send"|"withhold", content:string|Buffer, labels:readonly string[]}|{kind:"ask", content:string, labels:readonly string[], needed:readonly string[]}}
 */
function release(value, selected, grants = []) {
    assertRecipients(selected);
    const current = item(value.content, value.labels);
    if (!Array.isArray(grants)) throw new Error("jarvis: release=grants");
    for (const grant of grants) {
        if (!grant || !recipientSets.has(grant.recipients)) throw new Error("jarvis: release=grant-context");
        labels(grant.labels);
    }
    if (value.screen_only === true)
        return { kind: "withhold", content: "[withheld: agent content]", labels: current.labels };
    const record = answers.get(value);
    if (record?.stage === "speaking") {
        if (record.recipients === selected && record.current() && record.live())
            return { kind: "send", ...current, forwardRef: record.ref };
        return { kind: "withhold", content: "[withheld: agent content]", labels: current.labels };
    }
    if (selected.offline) return { kind: "send", ...current };
    const marker = "[withheld: " + current.labels.map(source => source === "file" ? "file text" : source + " content").join(", ") + "]";
    if (current.labels.includes("screen") && selected.cloudVision === "never")
        return { kind: "withhold", content: marker, labels: current.labels };
    const missing = current.labels.filter(source => {
        if (source === "speech" || source === "desktop" || source === "home") return false;
        if (source === "screen" && selected.cloudVision === "allow") return false;
        if (source !== "screen" && selected.profile === "trusted") return false;
        return !grants.some(grant => grant.recipients === selected && grant.labels.includes(source));
    });
    if (missing.length !== 0) return { kind: "ask", content: marker, labels: current.labels, needed: Object.freeze(missing) };
    return { kind: "send", ...current };
}

/**
 * The standing grants of a release ask's NEEDED labels to SELECTED: `keys`
 * names each label's key, a label whose key is no settings row id having
 * none, and `standing` the labels whose key ALLOWED, the saved Always allow
 * keys, holds. The approval owner records those as the user's Yes and asks
 * for the rest.
 */
function releaseGrants(selected, needed, allowed) {
    const saved = allowedKeys(allowed);
    const keys = Object.freeze(Object.fromEntries(labels(needed).map(label => [label, releaseKey(selected, label)])
        .filter(([, key]) => grantKey(key))));
    return { keys, standing: Object.freeze(needed.filter(label => saved.includes(keys[label]))) };
}

/** Session owns the turn. The router observes only content reaching that turn. */
function observe(taint, source) {
    if (!taint || !["clean", "tainted"].includes(taint.kind) || !SOURCES.includes(source))
        throw new Error("jarvis: taint=invalid");
    return { kind: taint.kind === "tainted" || TAINT_SOURCES.includes(source) ? "tainted" : "clean" };
}

function chord(value) {
    return value && Array.isArray(value.modifiers)
        && value.modifiers.every(mod => typeof mod === "string" && mod !== "")
        && new Set(value.modifiers).size === value.modifiers.length
        && Number.isSafeInteger(value.keycode) && value.keycode > 0;
}

function sameChord(left, right) {
    return left.keycode === right.keycode
        // Hyprland ORs modifiers from physical and virtual keyboards. The
        // public read-only interfaces expose no held physical mask.
        && left.modifiers.every(mod => right.modifiers.includes(mod));
}

function textChord(bound, symbols) {
    // wtype assigns raw XKB codes from 9 in distinct-character order. Its
    // symbol map remaps newline to Return, tab to Tab and escape to Escape.
    return bound.modifiers.length === 0
        || bound.keycode >= 9 && bound.keycode < 9 + symbols.length
        || bound.codepoint !== 0 && symbols.some(symbol =>
            symbol.toLowerCase() === String.fromCodePoint(bound.codepoint).toLowerCase());
}

/**
 * Decide one model call using executor-owned facts.
 *
 * context: {profile, locked, taint, denied, input?, grants?, forwardGranted?}.
 * forwardGranted is the router's exact live-session sending grant. Missing or
 * unknown lock refuses. denied is Denied.create's current snapshot; it is
 * read only when the call carries a path, so a producer may build it lazily.
 * J47/J51 supply input {target:{kind,id,password?}, key?} at send time.
 * For a key, key is {request, chord, effective, emitted, emittedEffective}.
 * Each identity is a layout-resolved {modifiers, keycode} record. J47 uses the core key
 * judge, then resolves symbols against the live keymap. A literal comparison
 * cannot distinguish keycode/symbol aliases. A missing resolution refuses.
 * grants are J19-owned application/site ids for this conversation only.
 * allowed are the saved Always allow keys (D139). A confirm a key can cover
 * names it in `grant`, and in `line` what it covers (standing); a call whose
 * key is saved is allowed with it: a physical step, a tainted turn's request
 * and an external one alike. A key that is no settings row id is not named.
 * forwardMode is the package's current consent mode for the admitted route.
 * forwardScope is that route's {home, main} a standing forward grant names,
 * home canonical as the package resolves it, or null where the package
 * accepts no standing record (Satellite.js): then a forward card offers no
 * Always allow.
 *
 * Allow is not an execution permit: J19 must also enforce held-action
 * serialization, approval and J21's pre-action audit. Rejudge fresh targets
 * and paths before execution. No digest, timer or approval matching lives here.
 * @param {unknown} call
 * @returns {Decision}
 */
function decide(call, context) {
    if (!context || context.locked !== false) return { kind: "refuse", reason: "session-locked" };
    if (!Object.hasOwn(PROFILES, context.profile)) return { kind: "refuse", reason: "policy-profile" };
    let allowed;
    try { allowed = allowedKeys(context.allowed); }
    catch { return { kind: "refuse", reason: "allowed-grants" }; }
    if (!context.taint || !["clean", "tainted"].includes(context.taint.kind))
        return { kind: "refuse", reason: "turn-taint" };
    const refined = Tools.refine(call);
    if (refined.kind === "refuse") return refined;
    let effect = refined.effect;
    // The snapshot is read only for a call that carries a path; the daemon
    // builds it on that read.
    if (refined.paths.length > 0) {
        const denied = context.denied;
        if (!denied || typeof denied.inspectPaths !== "function")
            return { kind: "refuse", reason: "path-context" };
        // A field holds one path, or a list a harness program proposes at once.
        // An optional path field left out names no path to judge.
        const pairs = refined.paths.filter(([field]) => Object.hasOwn(refined.call.args, field))
            .flatMap(([field, role]) => [refined.call.args[field]].flat().map(file => [file, role]));
        const judged = denied.inspectPaths(pairs);
        if (judged.kind === "refuse") return { kind: "refuse", reason: judged.reason };
        // Creating a folder never changes an existing entry, so there is no
        // action to approve, even when the judged path resolves a link.
        if (call.id === "files.mkdir" && judged.paths[0].exists)
            return { kind: "refuse", reason: "path-occupied", message: "An entry already exists at " + call.args.path + "." };
        const destructive = pairs.some(([, role], index) => {
            const target = judged.paths[index];
            return target.execution || role === "remove" || (role === "write" && target.exists);
        });
        if (destructive) effect = "destructive";
    }
    // A program's own command escapes Sandbox.js, as text typed at a terminal does.
    if (refined.unconfined) {
        if (context.profile === "trusted") effect = "destructive";
        else return { kind: "refuse", reason: "unconfined-command", safetyLevel: "trusted",
            message: "Running a command outside the sandbox needs the Trusted safety level in Jarvis settings." };
    }
    let scope = null;
    let target = null;
    if (refined.input !== null) {
        const input = context.input;
        if (input && typeof input.refusal === "string") return { kind: "refuse", reason: input.refusal };
        if (!input || !input.target || !["application", "terminal", "site", "vgs", "lock", "polkit"].includes(input.target.kind))
            return { kind: "refuse", reason: "input-target" };
        if (["vgs", "lock", "polkit"].includes(input.target.kind))
            return { kind: "refuse", reason: "protected-target" };
        if (typeof input.target.id !== "string" || input.target.id === "")
            return { kind: "refuse", reason: "input-identity" };
        if (refined.input === "browser") {
            if (input.target.kind !== "site") return { kind: "refuse", reason: "browser-target" };
            if (input.target.password !== false) return { kind: "refuse", reason: "password-target" };
            if (input.target.submit === true) effect = "external";
        } else if (input.target.kind === "site") return { kind: "refuse", reason: "desktop-target" };
        // J47 keys and pointer calls can enter or paste commands without
        // showing their text. Only the explicit text tool can hold that text.
        if (input.target.kind === "terminal" && refined.input !== "text")
            return { kind: "refuse", reason: "terminal-input" };
        if (refined.input === "key") {
            const key = input.key;
            if (!key || key.request !== call.args.chord || !chord(key.chord)
                    || !Array.isArray(key.effective) || !key.effective.every(chord)
                    || !chord(key.emitted) || !Array.isArray(key.emittedEffective) || !key.emittedEffective.every(chord))
                return { kind: "refuse", reason: "key-context" };
            if (key.effective.some(bound => sameChord(key.chord, bound)))
                return { kind: "refuse", reason: "jarvis-chord" };
            if (key.emittedEffective.some(bound => sameChord(key.emitted, bound)))
                return { kind: "refuse", reason: "jarvis-chord" };
        }
        if (refined.input === "text") {
            if (!input.text || !Array.isArray(input.text.effective) || !input.text.effective.every(bound => chord(bound)
                    && Number.isSafeInteger(bound.codepoint) && bound.codepoint >= 0 && bound.codepoint <= 0x10ffff
                    && !(bound.codepoint >= 0xd800 && bound.codepoint <= 0xdfff)))
                return { kind: "refuse", reason: "text-context" };
            // Model text travels through Node's UTF-8 encoder; an unpaired
            // surrogate becomes U+FFFD before wtype reads it.
            const symbols = [...new Set(Buffer.from(call.args.text).toString("utf8"))]
                .map(symbol => symbol === "\n" ? "\r" : symbol);
            if (input.text.effective.some(bound => textChord(bound, symbols)))
                return { kind: "refuse", reason: "own-shortcut" };
            if (input.target.kind === "terminal") {
                if (context.profile !== "trusted") return { kind: "refuse", reason: "terminal-text", safetyLevel: "trusted",
                    message: "Typing into a terminal needs the Trusted safety level in Jarvis settings." };
                effect = "destructive";
            }
        }
        target = { kind: input.target.kind, id: input.target.id };
        if (input.target.kind !== "terminal") scope = input.target.kind + ":" + input.target.id;
        // D070: only direct speech can waive the question, after every
        // target, key and shortcut refusal has run.
        if (context.spoken === true && context.taint.kind === "clean" && Tools.navigation(refined.call))
            return { kind: "allow", effect };
    }
    // The package's consent mode, never the Safety level, decides whether
    // a forward asks (D147): in on mode it asks as a confirm does.
    const forward = refined.call.id === "fleet.forward";
    if (forward) {
        const clean = context.taint.kind === "clean";
        switch (context.forwardMode) {
        case "on":
            // D134 sending grants and saved forward keys cover only clean
            // turns. A tainted turn asks for the exact request (D148).
            if (clean && context.forwardGranted === true) return { kind: "allow", effect };
            break;
        case "off":
            // Off removes the package's consent question, so a tainted
            // request has no per-request approval path, and the package
            // refuses a standing record there.
            return clean ? { kind: "allow", effect } : { kind: "refuse", reason: "turn-taint" };
        default:
            // A legacy, invalid or unread package status carries no authority.
            return { kind: "refuse", reason: "executor-unavailable" };
        }
    }
    const rule = forward ? "confirm" : PROFILES[context.profile][effect];
    const { key, line } = standing(refined, effect, target, rule === "application" && scope !== null, context.forwardScope);
    const grant = line !== null && grantKey(key) ? key : undefined;
    // A saved forward key covers a clean turn alone, and a live-session
    // grant's card, whose text says Stop forwarding ends it, offers no box
    // (D148).
    const covered = grant !== undefined && allowed.includes(grant) && !(forward && context.taint.kind !== "clean");
    const offered = forward && refined.call.args.scope === "session" ? undefined : grant;
    // A confirm, unless its key is saved.
    const asked = (physical, extra = {}) => covered ? { kind: "allow", effect, grant }
        : { kind: "confirm", effect, physical, ...extra, ...(offered === undefined ? {} : { grant: offered, line: grantLine(line) }) };
    if (rule === "physical") return asked(true);
    if (context.taint.kind === "tainted" && refined.executor === "memory-write")
        return { kind: "allow", effect };
    if (context.taint.kind === "tainted" && ["persistent", "exec", "input", "external"].includes(effect))
        return asked(false);
    if (rule === "confirm") return asked(false);
    if (rule === "application") {
        if (!Array.isArray(context.grants) || !context.grants.every(grant => typeof grant === "string"))
            return { kind: "refuse", reason: "input-grants" };
        if (!context.grants.includes(scope)) return asked(false, { scope });
        return { kind: "allow", effect };
    }
    if (rule === "allow") return { kind: "allow", effect };
    throw new Error("jarvis: policy=unhandled-effect");
}

// A key part's value, with each character that joins parts, names a part
// or joins a recipient's fields escaped, so two requests share a key only
// when every part is equal.
function escaped(value) {
    return String(value).replace(/[%:=,|]/g, char => "%" + char.charCodeAt(0).toString(16).toUpperCase());
}

// The router binds an individual approval to the site or concrete window
// Policy judged. A standing grant deliberately uses the broader id below.
function inputApprovalTarget(target) {
    if (target.kind === "site") return JSON.stringify([target.kind, target.id]);
    if (typeof target.window !== "string" || target.window === "") return null;
    return JSON.stringify([target.kind, target.id, target.window]);
}

/**
 * The Always allow key of a refined call and the line that names what it
 * covers, built from the same parts so the line never claims less than the
 * key allows; line null for a call no key covers. Every role and wildcard
 * word comes before the first path, so grantLine's cut shortens path text
 * alone. An application's or
 * site's input scope covers every input tool there. Otherwise the key is the
 * tool, its effect, its input target and each judged path by its field; a
 * coding task's also names its agent and account as the call gives them.
 * TaskRunner resolves an omitted one at launch and releases the goal to it
 * through the release gate, whose key names the provider and account, so a
 * changed default asks there. A forward's key is the Jarvis package's own
 * (forward.py active_standing): `fleet.forward:` and the SHA-256 of the
 * canonical satellite home, LF and the package's JARVIS_MAIN_HOST, from
 * FORWARD, the route's scope; a route with none gives no key (D148).
 */
function standing(refined, effect, target, scoped, forward) {
    const id = refined.call.id;
    const args = refined.call.args;
    if (id === "fleet.forward") {
        const key = forwardKey(forward);
        return { key, line: key === null ? null : "Forward any request to Jarvis main at " + forward.main };
    }
    const where = target === null ? "" : (target.kind === "site" ? " on " : " in ") + target.id;
    if (scoped) return { key: target.kind + ":" + escaped(target.id),
        line: target.kind === "site" ? "Click and type anything on " + target.id : "Any input anywhere in " + target.id };
    const named = (field, value) => field + "=" + escaped(value);
    const key = [id, effect, ...(target === null ? [] : [named(target.kind, target.id)]),
        ...refined.paths.filter(([field]) => args[field] !== undefined).flatMap(([field]) => [args[field]].flat().map(value => named(field, value))),
        ...(id === "task.start" ? ["agent", "account"].filter(field => args[field] !== undefined).map(field => named(field, args[field])) : [])].join(":");
    const folder = args.cwd === undefined ? "a new empty folder" : args.cwd;
    const roles = [["remove", args.remove], ["move", args.move], ["write any text to", args.write]]
        .filter(([, list]) => Array.isArray(list) && list.length > 0);
    const verbs = roles.map(([verb]) => verb);
    const files = roles.length === 0 ? "" : (verbs.length === 1 ? verbs[0] : verbs.slice(0, -1).join(", ") + " and " + verbs.at(-1))
        + " files: " + roles.map(([, list]) => list.join(", ")).join("; ");
    const lines = {
        "input.text": () => "Type any text" + where,
        "input.key": () => "Press any keys" + where,
        "input.click": () => "Click anywhere" + where,
        "input.scroll": () => "Scroll anywhere" + where,
        "browser": () => (effect === "external" ? "Submit anything" : "Click and type anything") + where,
        "memory.replace": () => "Replace any memory note",
        "fleet.request": () => "Put any request in your Jarvis session mailbox",
        "windows.close": () => "Close any window",
        "files.write": () => "Write any text to " + args.path,
        "files.mkdir": () => "Create a folder at " + args.path,
        "files.move": () => "Move a file, from and to: " + args.from + " → " + args.to,
        "files.delete": () => "Delete " + args.path,
        "shell.argv": () => "Run any " + (effect === "external" ? "online " : "") + "command in " + folder,
        "shell.line": () => "Run any " + (effect === "external" ? "online " : "") + "command in " + folder,
        "task.start": () => "Start any " + (args.agent === undefined ? "" : args.agent + " ") + "task"
            + (args.account === undefined ? "" : " with account " + args.account) + " in " + folder,
        "harness.command": () => "Run any command outside the sandbox in " + folder,
        "harness.files": () => files === "" ? null : files.charAt(0).toUpperCase() + files.slice(1)
    };
    return { key, line: Object.hasOwn(lines, id) ? lines[id]() : null };
}

// The forward key of SCOPE, a route's {home, main}, or null for none.
function forwardKey(scope) {
    if (!scope || typeof scope.home !== "string" || scope.home === "" || typeof scope.main !== "string" || scope.main === "")
        return null;
    return "fleet.forward:" + crypto.createHash("sha256").update(scope.home + "\n" + scope.main, "utf8").digest("hex");
}

/**
 * Whether ALLOWED, the saved Always allow keys, holds the forward key of
 * SCOPE: a saved grant that outlives a conversation's own permission.
 */
function standingForward(scope, allowed) {
    const key = forwardKey(scope);
    return key !== null && allowedKeys(allowed).includes(key);
}

/**
 * What an audit row records of a saved key: its kind with no request value,
 * the tool and effect, the input kind, the forward, or the released label.
 * A key whose next part is a value, an application's or site's id or a
 * forward's digest, records its head alone.
 */
function grantKind(key) {
    const [head, second] = key.split(":");
    return head === "application" || head === "site" || head === "fleet.forward" ? head : head + ":" + second;
}

module.exports = { grantKind, grantLine, standingForward, inputApprovalTarget, decide, observe, item, summary,
    requestAnswer, questionSpeech, answerLine, answerSentences, readerFrame, speechBody, claimed,
    recipients, assertRecipients, release, releaseGrants, labels, SOURCES, TAINT_SOURCES };
