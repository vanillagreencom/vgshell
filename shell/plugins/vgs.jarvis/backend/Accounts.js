"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const cp = require("node:child_process");
const { Secrets, childEnvironment } = require("./Secrets.js");
const { PROVIDERS, keyPresence, keyProvider, modelProvider, runtimeDirectory } = require("../AccountProviders.js");
const Core = require("./Core.js");
const Anchored = Core.anchored();
const { accountFolders } = Core.folders();
const { HARNESSES, harness, accountVariables, loginStatus } = Core.accounts();
const Net = require("./net.js");
const Policy = require("./Policy.js");
const Audit = require("./Audit.js");
const ClaudeCode = require("./ClaudeCode.js");
const Providers = require("./Providers.js");
const CodexHarness = require("./CodexHarness.js");
const CopilotHarness = require("./CopilotHarness.js");
const Harness = require("./HarnessProgram.js");
const PiHarness = require("./PiHarness.js");
const MAX_ROWS = 32; // The core's presenceList and choices ceiling.
// The sign-in programs whose own model list the Jarvis page offers.
const MODEL_LISTS = { claude: ClaudeCode, codex: CodexHarness, copilot: CopilotHarness, pi: PiHarness };
const MAX_BYTES = 64 * 1024;
// A key's model list: OpenRouter's was 1,001,147 bytes for 496 models
// (GET https://openrouter.ai/api/v1/models, 2026-12-27).
const MAX_LIST_BYTES = 4 * 1024 * 1024;
const PROBE_TEXT = "Reply OK.";
// The output limit of a key's Check. OpenAI documents only a positive limit
// that counts reasoning, and OpenRouter that some providers refuse one under
// 16 (their chat completion references, 2026-12-27). A family member can
// reason by default, so this leaves it room; an answer the limit cuts off
// still counts its output tokens as proof.
const PROBE_TOKENS = 256;
// Every Verify route and local catalog's bound on a stalled provider or
// program, not a latency budget.
const PROBE_MS = 30000;
// One Codex account read: a bound on a stalled program, not a latency
// budget. AI usage bounds its read, which adds a rate-limit request, at
// 20000 ms.
const EMAIL_MS = 10000;
// One vendor command in the account reader process, which no deadline
// waits on: a bound on a stalled program, not a latency budget.
const COMMAND_MS = 5000;
// choose()'s status command blocks the daemon's one event loop inside every
// hello, so its bound sits well under Service.qml's 5000 ms helloDeadline;
// a timeout reads unavailable, which accepted() keeps. The raw status
// commands took 16-132 ms (reviewer-perf, spawnSync with run()'s options,
// n=10 each, 2026-10-08).
const CHOOSE_STATUS_MS = 1500;
// Who asks in the account read's initialize.
const CLIENT = Object.freeze({ name: "vgs-jarvis", title: "VGS Jarvis", version: "1" });
// The harness probe's whole system prompt, so the probe stays one short turn.
const HARNESS_INSTRUCTIONS = "Answer in one word.";

function fail(reason) { throw new Error("jarvis-accounts: " + reason); }
function printable(value, max) {
    return typeof value === "string" && value.length > 0 && value.length <= max && !/[\x00-\x1f\x7f]/.test(value);
}
function modelOf(value) {
    if (!Harness.isModel(value)) fail("verify=model-invalid");
    return value;
}
function provider(id) {
    const row = PROVIDERS.find(item => item.id === id);
    // A saved key reference names its provider by id. One this table does
    // not list stays visible but unavailable; it never selects a driver.
    return row || { id, label: id, kind: "unsupported" };
}
function signInProvider(id) {
    const row = provider(id);
    if (row.kind !== "cli" || !Array.isArray(row.signIn)) fail("sign-in=provider");
    return row;
}
// Whether a CLI account in STATE, its state kind, is signed out: its
// vendor's status command answered not logged in, or Pi listed no model.
// Copilot has no status command, so its folders read unchecked and stay
// offered.
function signedOut(source, state) {
    return source.kind === "cli" && state === "found";
}
/**
 * Whether the chained engine runs an account, read by the engine and by the
 * AI model list: RESOLVED, resolve()'s answer, and STATE, the account's
 * state kind, null where none was read, as { kind: "accepted", account } or
 * { kind: "refused", cause }.
 * A signed-out CLI account is refused signed-out; its provider row must be
 * one AccountProviders.modelProvider takes. An omitted MODEL offers a local
 * account in Settings. Selection supplies MODEL and LISTED, the answer of a
 * local server's readOffers or a stored key's readKeyModel.
 */
function accepted(resolved, state, model, listed = { kind: "none" }) {
    if (resolved === null) return { kind: "refused", cause: "account-unavailable" };
    if (signedOut(resolved.source, state)) return { kind: "refused", cause: "signed-out" };
    const row = provider(resolved.provider);
    if (!modelProvider(row)) return { kind: "refused", cause: "model-required" };
    if (row.catalog && model !== undefined) {
        // OpenRouter accepts routing suffixes that its catalog never lists.
        // https://openrouter.ai/docs/guides/routing/model-variants/overview
        if (model !== "") return { kind: "accepted", account: { ...resolved, model } };
        if (listed.kind === "none") return { kind: "refused", cause: "key-models-reading", list: resolved.id, catalog: true };
        if (listed.kind === "chosen") return { kind: "accepted", account: { ...resolved, model: listed.model } };
        return { kind: "refused", cause: "key-models-unavailable" };
    }
    if (resolved.source.kind === "local" && model !== undefined) {
        if (model === "") return { kind: "refused", cause: "model-required" };
        if (listed.kind === "none") return { kind: "refused", cause: "models-reading", list: resolved.id };
        if (listed.kind !== "read") return { kind: "refused", cause: "models-unavailable" };
        if (!listed.offers.some(offer => offer.value === model)) return { kind: "refused", cause: "model-unavailable" };
        return { kind: "accepted", account: { ...resolved, model } };
    }
    return { kind: "accepted", account: resolved };
}
// The label an account reads by on the Jarvis page, in the account
// window and on the session row: its provider, then for an app account its
// sign-in email, the provider alone while that email is unknown, since a
// folder's name is no name the user gave the account. A stored key reads
// by the name it was stored under alone, which a new key takes from its
// provider, so "OpenAI" never reads "OpenAI, OpenAI" (Jarvis decision,
// VGS-2335). "Claude Code, beijuan@vanillagreen.com".
function accountLabel(item) {
    if (item.source.kind === "keyring") return item.label.slice(0, 60);
    const name = item.source.kind === "cli" ? item.email || "" : item.label;
    return (provider(item.provider).label + (name === "" ? "" : ", " + name)).slice(0, 60);
}

// Each of ITEMS' labels (accountLabel), by item. A stored key whose name
// another label of ITEMS shares adds its provider in brackets, "Work
// (OpenAI)", unless its name holds the provider's name already, so a
// label never names its provider twice. Accounts that still read the same,
// such as two Pi folders or two Codex logins with no email, read by their
// place among them in ITEMS' order, "Pi, account 2", so the user can tell
// the account a choice stores, still without a folder's name.
function accountLabels(items) {
    const names = items.map(accountLabel);
    const plain = items.map((item, index) => {
        const label = names[index];
        const company = provider(item.provider).label;
        if (item.source.kind !== "keyring" || names.filter(other => other === label).length < 2
            || label.toLowerCase().includes(company.toLowerCase())) return label;
        const suffix = " (" + company + ")";
        return label.slice(0, 60 - suffix.length) + suffix;
    });
    const shared = label => plain.filter(other => other === label).length > 1;
    const seen = new Map();
    return new Map(items.map((item, index) => {
        const label = plain[index];
        if (!shared(label)) return [item, label];
        const place = (seen.get(label) ?? 0) + 1;
        seen.set(label, place);
        const suffix = ", account " + place;
        return [item, label.slice(0, 60 - suffix.length) + suffix];
    }));
}

// Only a label that is itself an email names an identity to compare.
function identityOf(label, email) {
    return { kind: email && label.includes("@") && email !== label ? "mismatch" : "match" };
}
function identity(kind, values) {
    const canonical = JSON.stringify(values, (_key, value) => value && typeof value === "object" && !Array.isArray(value)
        ? Object.fromEntries(Object.entries(value).sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0)) : value);
    return kind + ":" + crypto.createHash("sha256").update(canonical).digest("hex").slice(0, 32);
}

// The anchored walk checks each component, including explicit and hand-added
// paths, and refuses one that is no absolute normal path. An absent default
// is normal; a linked or unreadable input is not a different account. A
// control character, which a name in status cannot carry, is refused first.
function anchored(value) {
    if (!printable(value, 4096)) fail("directory=absolute-normal-path-required");
    const opened = Anchored.directory(value);
    if (opened.kind === "not-absolute") fail("directory=absolute-normal-path-required");
    return opened;
}
function directory(value, hold = false) {
    const opened = anchored(value);
    switch (opened.kind) {
    case "absent": return { kind: "absent" };
    case "directory":
        if (hold) return { kind: "directory", path: value, fd: opened.fd };
        fs.closeSync(opened.fd);
        return { kind: "directory", path: value };
    default: fail("directory=" + opened.kind);
    }
}

function added(value) {
    if (!value || typeof value !== "object" || Array.isArray(value)
        || Object.keys(value).sort().join(",") !== "directory,label,provider"
        || provider(value.provider).kind !== "cli" || !printable(value.label, 60))
        fail("added=shape");
    directory(value.directory);
    return { provider: value.provider, directory: value.directory, label: value.label };
}

// Hand-added rows from accounts.json. A malformed or unreadable file fails
// rather than discarding user additions; an absent file holds none.
function addedRows(file) {
    let fd;
    try {
        fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW);
        const stat = fs.fstatSync(fd);
        if (!stat.isFile() || stat.size > MAX_BYTES) fail("added=size");
        let values;
        try { values = JSON.parse(fs.readFileSync(fd)); } catch { fail("added=json"); }
        if (!Array.isArray(values) || values.length > MAX_ROWS) fail("added=limit");
        const result = values.map(added);
        if (new Set(result.map(item => item.provider + "\0" + item.directory)).size !== result.length)
            fail("added=duplicate");
        return result;
    } catch (error) {
        if (error.code === "ENOENT") return [];
        if (error.message.startsWith("jarvis-accounts:")) throw error;
        fail("added=read-failed");
    } finally { if (fd !== undefined) fs.closeSync(fd); }
}

// Each harness's explicit root from its variable in env, by provider id.
function explicitRoots(env) {
    const result = {};
    for (const row of HARNESSES) if (env[row.variable]) result[row.id] = env[row.variable];
    return result;
}

/**
 * The account roots named without the discovery scan: the explicit roots,
 * then the hand-added directories in stateDirectory's accounts.json. Denied
 * protects these beside its name rule. A malformed accounts.json or
 * hand-added directory throws its added= or directory= key.
 */
function accountRoots(stateDirectory, env) {
    return [...new Set(Object.values(explicitRoots(env))
        .concat(addedRows(path.join(stateDirectory, "accounts.json")).map(item => item.directory)))];
}

/**
 * One account judge. discovery holds metadata only; Verify never runs from
 * discovery and is not persisted. A future network-door consumer supplies
 * request(account), which must return an actual inference result.
 * runtimeDirectory is the daemon's, from AccountProviders.runtimeDirectory;
 * a subscription's Verify runs its program there and refuses without one.
 */
class Accounts {
    constructor(stateDirectory, env, presence = keyPresence(name => env[name]), runtime = runtimeDirectory(env.XDG_RUNTIME_DIR)) {
        directory(stateDirectory);
        this.directory = stateDirectory;
        this.runtime = runtime;
        this.file = path.join(stateDirectory, "accounts.json");
        this.env = childEnvironment(env);
        this.home = env.HOME;
        this.config = env.XDG_CONFIG_HOME || path.join(this.home, ".config");
        this.data = env.XDG_DATA_HOME || path.join(this.home, ".local/share");
        this.variables = accountVariables(name => env[name]);
        const expected = PROVIDERS.filter(keyProvider).map(row => row.variable).sort();
        if (!presence || Object.keys(presence).sort().join(",") !== expected.join(",")
            || Object.values(presence).some(value => typeof value !== "boolean")) fail("key-presence=shape");
        this.presence = { ...presence };
        this.secrets = new Secrets(stateDirectory, this.env);
        this.accounts = [];
        this.partial = "";
        this.epoch = 0;
        this.operation = 0;
        // The clock a Check's record takes its time from.
        this.now = () => Date.now();
    }

    added() {
        return addedRows(this.file);
    }
    signInFolders(providerId) {
        signInProvider(providerId);
        const found = this.candidates();
        if (found.partial) fail("sign-in=search-incomplete");
        return found.candidates.filter(item => item.provider === providerId
            && directory(item.directory).kind === "directory")
            .map(item => ({ ...item, label: item.label.slice(0, 60), id: identity("cli", [item.provider, item.directory]) }));
    }

    signInEntry(providerId, selected, label) {
        const folders = this.signInFolders(providerId);
        if (selected !== "new") {
            const entry = folders.find(item => item.id === selected);
            if (!entry) fail("sign-in=folder-unavailable");
            return { provider: entry.provider, directory: entry.directory, label: entry.label };
        }
        // A name becomes one folder component, never a path supplied by the user.
        if (typeof label !== "string" || !/^[A-Za-z0-9][A-Za-z0-9_-]{0,59}$/.test(label))
            fail("sign-in=name-invalid");
        const target = path.join(this.home, harness(providerId).home + (folders.length === 0 ? "" : "-" + label));
        if (folders.some(item => item.directory === target)) fail("sign-in=name-in-use");
        return added({ provider: providerId, directory: target, label });
    }

    accountConfig(providerId, directory) {
        if (providerId === "claude") return ClaudeCode.accountConfig(this.home, directory);
        return { [harness(providerId).variable]: directory };
    }

    // The vendor owns its login and token store. Its output and prompts stay
    // on the terminal, never in our metadata, parser or setup log.
    async signIn(value) {
        const entry = added(value);
        const row = signInProvider(entry.provider);
        if (process.stdin.isTTY !== true) fail("sign-in=terminal-required");
        const make = file => {
            const opened = directory(file, true);
            if (opened.kind === "directory") return opened;
            const parent = make(path.dirname(file));
            try { fs.mkdirSync(Anchored.child(parent.fd, path.basename(file)), { mode: 0o700 }); }
            catch { fail("sign-in=directory-create-failed"); }
            finally { fs.closeSync(parent.fd); }
            return directory(file, true);
        };
        const opened = make(entry.directory);
        fs.closeSync(opened.fd);
        const result = cp.spawnSync(row.signIn[0], row.signIn.slice(1), {
            env: { ...this.env, ...this.accountConfig(row.id, entry.directory) }, cwd: this.home, stdio: "inherit"
        });
        if (result.error || result.signal || result.status !== 0)
            return { kind: "refused", cause: result.error?.code === "ENOENT" ? "command-missing" : "login-failed" };
        const account = this.cliAccount({ provider: entry.provider, directory: entry.directory, label: entry.label });
        // Pi proves its sign-in by its own model list, never by the auth.json
        // it writes before any sign-in. A row with no status command or model
        // list proves its sign-in by the marker the login writes, Copilot's
        // config.json.
        if (row.id === "pi") account.state = await this.piState(entry.directory);
        const signedIn = account.state.kind === "signed-in" || (account.state.kind === "unchecked" && account.marker === "present");
        if (!signedIn) return { kind: "refused", cause: "not-signed-in" };
        this.add(entry);
        return { kind: "signed-in" };
    }

    add(value) {
        const entry = added(value);
        if (directory(entry.directory).kind !== "directory") fail("added=directory-absent");
        const entries = this.added();
        const index = entries.findIndex(item => item.provider === entry.provider && item.directory === entry.directory);
        if (index < 0) entries.push(entry); else entries[index] = entry;
        if (entries.length > MAX_ROWS) fail("added=limit");
        const bytes = JSON.stringify(entries) + "\n";
        if (Buffer.byteLength(bytes) > MAX_BYTES) fail("added=size");
        let temporary;
        try {
            directory(this.directory);
            fs.mkdirSync(this.directory, { recursive: true, mode: 0o700 });
            temporary = fs.mkdtempSync(path.join(this.directory, ".accounts-"));
            const file = path.join(temporary, "metadata");
            fs.writeFileSync(file, bytes, { flag: "wx", mode: 0o600 });
            fs.renameSync(file, this.file);
        } catch { fail("added=write-failed"); }
        finally {
            if (temporary) {
                try { fs.rmSync(temporary, { recursive: true }); }
                catch { fail("added=cleanup-failed"); }
            }
        }
    }

    /**
     * The CLI account candidates: the core's explicit roots and default
     * folders, the hand-added rows, then the account folders beside them,
     * as { candidates, partial }, partial the core search's. A linked or
     * unreadable explicit root or hand-added directory throws its
     * directory= key.
     */
    candidates() {
        const candidates = new Map();
        const insert = (row, dir, label) => {
            directory(dir);
            const key = row.id + "\0" + dir;
            if (!candidates.has(key)) candidates.set(key, { provider: row.id, directory: dir, label });
        };
        let found;
        try { found = accountFolders({ home: this.home, config: this.config, data: this.data, env: this.variables }); }
        catch (error) {
            const key = /^account-folders: (directory=[a-z-]+)$/.exec(error.message);
            if (key !== null) fail(key[1]);
            throw error;
        }
        for (const folder of found.folders) {
            const row = provider(folder.provider);
            if (folder.source !== "folder" && row.kind === "cli") insert(row, folder.directory, folder.label);
        }
        // Hand-added labels win over a generated label for the same path.
        for (const item of this.added()) {
            insert(provider(item.provider), item.directory, item.label);
            candidates.set(item.provider + "\0" + item.directory, item);
        }
        for (const folder of found.folders) {
            const row = provider(folder.provider);
            if (folder.source === "folder" && row.kind === "cli") insert(row, folder.directory, folder.label);
        }
        return { candidates: Array.from(candidates.values()), partial: found.partial };
    }

    run(command, args, extra = {}, timeout = COMMAND_MS) {
        return cp.spawnSync(command, args, { env: { ...this.env, ...extra }, cwd: this.home,
            timeout, maxBuffer: MAX_BYTES, stdio: ["ignore", "pipe", "pipe"] });
    }

    // A candidate's account, or null for an absent folder, which is neither
    // probed nor listed: Claude Code creates the folder its status command
    // names. The held folder's marker is read after the command, which
    // TIMEOUT bounds.
    cliAccount(candidate, timeout = COMMAND_MS) {
        const row = provider(candidate.provider);
        const opened = directory(candidate.directory, true);
        if (opened.kind === "absent") return null;
        let state = { kind: "unchecked" };
        let marker = "absent";
        try {
            const command = harness(row.id).statusCommand;
            if (command) {
                const result = this.run(command[0], command.slice(1), this.accountConfig(row.id, candidate.directory), timeout);
                try { state = loginStatus(row.id, result); }
                finally { result.stdout?.fill(0); result.stderr?.fill(0); }
            }
            // Fallback metadata only. No marker is opened, even when mode 000.
            try {
                const markerPath = "/proc/self/fd/" + opened.fd + "/" + harness(row.id).marker;
                const stat = fs.lstatSync(markerPath);
                if (stat.isSymbolicLink()) fail("marker=link");
                marker = stat.isFile() ? "present" : "absent";
            } catch (error) {
                if (error.code !== "ENOENT") {
                    state = { kind: "unavailable", reason: error.message.startsWith("jarvis-accounts:") ? "marker-link" : "marker-unreadable" };
                }
            }
        } finally { fs.closeSync(opened.fd); }
        const email = state.email || "";
        const plan = state.plan || "";
        if (state.kind === "signed-in") state = { kind: "signed-in" };
        const label = candidate.label.slice(0, 60);
        return { id: identity("cli", [row.id, candidate.directory]), provider: row.id, label,
            source: { kind: "cli", directory: candidate.directory }, state, marker,
            email, plan, identity: identityOf(label, email) };
    }

    /**
     * The sign-in email of each signed-in Codex account, which its login
     * status does not name, read by the core's Codex account reader, which
     * AI usage reads with too: one program per account, all at once, each
     * bounded. A failed or late read leaves "", which the list words as no
     * email found; its cause stays out of the helper's keyed diagnostics.
     */
    async readEmails({ deadlineMs } = {}) {
        await Promise.all(this.accounts.filter(item => item.provider === "codex" && item.source.kind === "cli"
            && item.state.kind === "signed-in").map(async item => {
            item.email = await this.codexEmail(item.source.directory, deadlineMs ?? EMAIL_MS);
            item.identity = identityOf(item.label, item.email);
        }));
    }

    // The sign-in email of the Codex account in DIRECTORY, "" for none.
    async codexEmail(directory, deadlineMs) {
        try {
            const { account } = await Core.codexAccount().read({ directory, env: this.env, cwd: this.home,
                deadlineMs, clientInfo: { ...CLIENT } });
            return account.kind === "chatgpt" ? account.email : "";
        } catch (error) {
            if (error.reason === undefined) throw error;
            return "";
        }
    }

    /**
     * The label (accountLabel) of the app account PROVIDERID signs in from
     * DIRECTORY, read now as the account read reads it: the running Jarvis
     * session's account, which session-control.js names. Its vendor status
     * command runs under COMMAND_MS and a Codex email read under EMAIL_MS,
     * as on the Jarvis page; an absent folder or a provider that is no app
     * reads by its provider alone.
     */
    async label(providerId, directory) {
        const item = provider(providerId).kind === "cli" ? this.cliAccount({ provider: providerId, directory, label: "" }) : null;
        if (item === null) return accountLabel({ provider: providerId, source: { kind: "cli" }, email: "" });
        if (item.provider === "codex" && item.state.kind === "signed-in") item.email = await this.codexEmail(directory, EMAIL_MS);
        return accountLabel(item);
    }

    // Whether each found Pi setup lists a model, all at once.
    async readModels() {
        await Promise.all(this.accounts.filter(item => item.provider === "pi" && item.source.kind === "cli")
            .map(async item => { item.state = await this.piState(item.source.directory); }));
    }

    /**
     * Whether the Pi setup in DIRECTORY lists a model, read by the user's own
     * Pi from its own list, bounded, with no prompt sent: a setup that lists
     * one is signed in, one that lists none is found, and a failed read is
     * unavailable with its keyed cause.
     */
    async piState(directory) {
        if (this.runtime === "") return { kind: "unavailable", reason: "runtime-directory" };
        try {
            const menu = await PiHarness.menu({ directory, env: this.env, runtime: this.runtime });
            return { kind: menu.length === 0 ? "found" : "signed-in" };
        } catch (error) {
            // One setup's failed read leaves the other accounts listed.
            const key = /^jarvis: brain=(pi-[a-z0-9-]+)(?: |$)/.exec(error?.message ?? "");
            // setpriv exits 127 when it finds no pi to run.
            return { kind: "unavailable", reason: key === null ? "pi-models-failed"
                : /^jarvis: brain=pi-exited code=127 /.test(error.message) ? "command-missing" : key[1] };
        }
    }

    /**
     * The models the sign-in the saved Brain choice ID names offers, read by
     * its own program from its own list, bounded, with no prompt sent:
     * { kind: "read", offers }, Harness.offers' list, MAX_ROWS at most. A
     * stored key whose row lists its models offers that list, with no
     * command run and nothing sent. A local server lists its models through
     * the outbound door, without inference. Another key has no such list,
     * and a signed-out or unavailable account is not asked:
     * { kind: "none" }. A failed read is { kind: "failed", reason }, its
     * program's keyed cause. The Jarvis page asks while it is open; engine
     * configuration also asks a local server before it accepts a model.
     * It needs no discovery: of the vendor status commands only
     * this sign-in's runs.
     */
    async readOffers(id, stop, writer) {
        const resolved = this.resolve(id);
        if (resolved?.source.kind === "local") return this.localOffers(resolved, stop, writer);
        const listed = resolved === null || resolved.source.kind !== "keyring" ? undefined : provider(resolved.provider).models;
        if (listed !== undefined) return { kind: "read", offers: Harness.offers(listed).slice(0, MAX_ROWS) };
        if (resolved === null || resolved.source.kind !== "cli" || !Object.hasOwn(MODEL_LISTS, resolved.provider)) return { kind: "none" };
        const account = this.cliAccount({ provider: resolved.provider, directory: resolved.source.directory, label: resolved.label });
        if (account === null || account.state.kind === "unavailable" || signedOut(account.source, account.state.kind)) return { kind: "none" };
        try {
            const offers = await MODEL_LISTS[resolved.provider].models({ directory: resolved.source.directory, env: this.env, runtime: this.runtime });
            return { kind: "read", offers: offers.slice(0, MAX_ROWS) };
        } catch (error) {
            const key = /^jarvis: brain=([a-z0-9-]+)(?: |$)/.exec(error?.message ?? "");
            return { kind: "failed", reason: key === null ? "models-failed" : key[1] };
        }
    }

    // Ollama, llama-server and LM Studio document GET /v1/models, each as
    // {data: [{id}]}. The provider table already owns each server's base:
    // docs.ollama.com/api/openai-compatibility, llama.cpp tools/server README,
    // lmstudio.ai/docs/developer/openai-compat/models (read 2026-10-13).
    // No inference, credential or provider error text is read.
    async localOffers(resolved, stop, writer) {
        const target = Net.endpoint(Providers.select(resolved.provider).base + "/models");
        const account = { ...resolved, state: { operation: ++this.operation } };
        const controller = new AbortController();
        const deadline = AbortSignal.timeout(PROBE_MS);
        const abort = () => controller.abort();
        for (const signal of [stop, deadline]) {
            if (signal?.aborted) abort();
            else signal?.addEventListener("abort", abort, { once: true });
        }
        let offers;
        try {
            await this.released(account, resolved.provider, target.origin, "", async ({ selected, item, grants, start }) => {
                const door = Net.create(selected);
                let response;
                try {
                    response = await start(() => door.request(item, { url: target.url, method: "GET", signal: controller.signal }, grants));
                    if (response.kind !== "response") fail("models=release-refused");
                    if (!response.response.ok) fail("models=http");
                    const value = await this.reply(response.response, "models");
                    if (!Array.isArray(value?.data) || value.data.some(model => typeof model?.id !== "string")) fail("models=shape");
                    offers = Harness.offers(value.data.map(model => ({ value: model.id, label: model.id.slice(0, 60), efforts: [], effort: "", own: false }))).slice(0, MAX_ROWS);
                    return true;
                } finally { response?.close(); door.close(); }
            }, "none", writer);
            return { kind: "read", offers };
        } catch (error) {
            const key = /^jarvis(?:-accounts)?: (?:models|verify|net)=([a-z0-9-]+)$/.exec(error?.message ?? "");
            if (key === null) throw error;
            return { kind: "failed", reason: key[1] };
        } finally {
            for (const signal of [stop, deadline]) signal?.removeEventListener("abort", abort);
        }
    }

    // The server metadata, model list and Verify replies this owner reads,
    // each to BOUND bytes.
    async reply(response, area, bound = MAX_BYTES) {
        if (response.body === null) fail(area + "=reply-empty");
        const reader = response.body.getReader();
        const chunks = [];
        let size = 0;
        try {
            for (;;) {
                let part;
                try { part = await reader.read(); } catch { fail(area + "=reply-stream"); }
                if (part.done) break;
                size += part.value.byteLength;
                if (size > bound) fail(area + "=reply-limit");
                chunks.push(Buffer.from(part.value));
            }
        } finally { reader.releaseLock(); }
        try { return JSON.parse(Buffer.concat(chunks)); } catch { fail(area + "=reply-json"); }
    }

    // Secret Service labels/attributes only. CLI login items are not API keys.
    keyItems() {
        return this.secrets.items().filter(item => !this.vendorLogin(item));
    }

    vendorLogin(item) {
        // Add key is the producer of this service's API-key attributes.
        // A user's account alias is not a vendor credential-store label.
        if (item.attributes.service === "vgs-jarvis") return false;
        const text = JSON.stringify([item.label, item.attributes]).toLowerCase();
        return /(claude[ -]?code|codex|copilot|oauth|refresh[ _-]?token|access[ _-]?token)/.test(text);
    }

    remember(itemPath, providerId, label) {
        const row = provider(providerId);
        if (!keyProvider(row)) fail("reference=provider");
        const item = this.keyItems().find(value => value.path === itemPath);
        if (!item) fail("reference=item-unavailable");
        this.secrets.remember({ provider: row.id, account: label, origin: row.origin, attributes: item.attributes });
    }

    localAccounts() {
        const result = this.run("ss", ["-H", "-ltn"]);
        try {
            if (result.error || result.status !== 0) return this.localRows()
                .map(({ row, label, source }) => this.account(row, label, { kind: "unavailable", reason: "ports-unavailable" }, source));
            const ports = new Set();
            for (const line of result.stdout.toString("utf8").split("\n").filter(Boolean)) {
                const fields = line.trim().split(/\s+/);
                if (fields.length < 5 || fields[0] !== "LISTEN") fail("ports=reply");
                const match = /^(127\.0\.0\.1|\[::1\]|0\.0\.0\.0|\*|\[::\]):([0-9]+)$/.exec(fields[3]);
                if (match) ports.add(Number(match[2]));
            }
            return this.localRows().filter(({ row }) => ports.has(row.port))
                .map(({ row, label, source }) => this.account(row, label, { kind: "found" }, source));
        } finally { result.stdout?.fill(0); result.stderr?.fill(0); }
    }

    // The keyring and local rows discovery and resolution share. A vendor
    // login item refuses both: it is never an API key.
    keyringRows() {
        return this.secrets.references().map(reference => {
            if (this.vendorLogin({ label: reference.account, attributes: reference.attributes }))
                fail("reference=vendor-login-or-provider");
            return { row: provider(reference.provider), label: reference.account, source: { kind: "keyring", reference } };
        });
    }

    localRows() {
        return PROVIDERS.filter(row => row.kind === "local")
            .map(row => ({ row, label: "local", source: { kind: "local", origin: row.origin } }));
    }

    account(row, label, state, source) {
        return { id: identity(source.kind, [row.id, source, label]), provider: row.id, label,
            source, state, identity: { kind: "match" } };
    }

    // Past MAX_ROWS candidates or accounts, the first MAX_ROWS are kept and
    // the search is partial "account-limit".
    discover() {
        this.epoch++;
        this.accounts = [];
        const { candidates, partial } = this.candidates();
        this.partial = partial;
        if (candidates.length > MAX_ROWS) this.partial ||= "account-limit";
        const result = candidates.slice(0, MAX_ROWS).map(item => this.cliAccount(item)).filter(Boolean);
        for (const row of PROVIDERS) if (keyProvider(row) && this.presence[row.variable])
            result.push(this.account(row, "environment", { kind: "found" }, { kind: "variable", name: row.variable, origin: row.origin }));
        for (const { row, label, source } of this.keyringRows()) {
            if (!keyProvider(row)) {
                result.push(this.account(row, label, { kind: "unavailable", reason: "provider-unsupported" }, source));
                continue;
            }
            const present = this.secrets.presence(source.reference);
            const state = present.value === "present" ? { kind: "found" } : present.value === "locked"
                ? { kind: "locked" } : { kind: "unavailable", reason: present.value === "absent" ? "key-absent" : "keyring-unavailable" };
            result.push(this.account(row, label, state, source));
        }
        result.push(...this.localAccounts());
        if (result.length > MAX_ROWS) this.partial ||= "account-limit";
        this.accounts = result.slice(0, MAX_ROWS);
        return this.accounts;
    }

    /**
     * The saved Brain account id's account among keyring references, local
     * servers and subscription directories. The model starts unset;
     * accepted() supplies it when this account needs a catalog.
     * Whether the engine runs it is accepted()'s. It runs no vendor command
     * and reads no port, so it proves neither login nor a listening server;
     * choose() runs a subscription's status command. A reference to an
     * unsupported provider and an unknown id are null.
     */
    resolve(id) {
        return this.resolver()(id);
    }

    // resolve() over one read of the saved references and the candidates,
    // so the AI model list judges every account against the same read.
    resolver() {
        const rows = [...this.keyringRows(), ...this.localRows()];
        const candidates = this.candidates().candidates;
        return id => {
            for (const { row, label, source } of rows) {
                if (this.account(row, label, { kind: "found" }, source).id !== id) continue;
                if (source.kind === "keyring" && !keyProvider(row)) return null;
                return { id, provider: row.id, label, source, model: "" };
            }
            for (const candidate of candidates) {
                if (identity("cli", [candidate.provider, candidate.directory]) !== id) continue;
                return { id, provider: candidate.provider, label: candidate.label.slice(0, 60),
                    source: { kind: "cli", directory: candidate.directory }, model: "" };
            }
            return null;
        };
    }

    // Read only account metadata for the local model question. A missing
    // account cannot prove it runs here. No sign-in, probe or model list.
    modelChoices(settings) {
        const resolve = this.resolver();
        const describe = ({ brain, model }) => {
            const account = resolve(brain);
            const label = account === null ? "Unknown account" : accountLabel(account);
            const text = [label, model || "Jarvis default"].join(" · ").replace(/[\p{Cc}\p{Cf}]/gu, " ");
            return { brain, model, text, local: account?.source.kind === "local", known: account !== null,
                ollama: account?.provider === "ollama" };
        };
        return { active: settings.brain ? describe(settings) : null, backups: settings.fallbacks.map(describe) };
    }

    /**
     * The saved Brain account id as the engine takes it: accepted()'s
     * answer. A subscription's login is its vendor status command's answer
     * through cliAccount, bounded by CHOOSE_STATUS_MS, once per engine
     * configure, each hello; an absent folder is account-unavailable. Pi
     * has no status command: its version is read instead, under the same
     * bound, and refused pi-update below the Pi brain's floor; a version it
     * cannot read leaves the turn to report its own failure, as a status
     * command's timeout does. No other account runs a command or reads a
     * port here. A local account or an unset key model asks the engine
     * for its model list answer before it can run.
     */
    choose(id, model = "", listed = { kind: "none" }) {
        const resolved = this.resolve(id);
        if (resolved === null || resolved.source.kind !== "cli") return accepted(resolved, null, model, listed);
        const account = this.cliAccount({ provider: resolved.provider, directory: resolved.source.directory, label: resolved.label }, CHOOSE_STATUS_MS);
        if (account === null) return accepted(null, null);
        if (resolved.provider === "pi") {
            try { PiHarness.version(this.env, CHOOSE_STATUS_MS); } catch (error) {
                if (/^jarvis: brain=pi-update /.test(error.message)) return { kind: "refused", cause: "pi-update" };
            }
        }
        return accepted(resolved, account.state.kind);
    }

    /**
     * Explicit user action only. Each operation names the current discovery
     * epoch. A refresh or a replacement Verify invalidates its late result.
     * Production uses the origin-bound door; a caller may supply a transport
     * port for an isolated state-machine consumer.
     */
    async verify(id, initiation, request = (account, selectedModel) => this.inference(account, selectedModel), model = "") {
        if (initiation !== "user") fail("verify=explicit-user-required");
        const account = this.accounts.find(item => item.id === id);
        if (!account) fail("verify=account-unavailable");
        const row = provider(account.provider);
        if (row.kind === "unsupported" || (account.source.kind === "keyring" && !keyProvider(row)))
            fail("verify=provider-unsupported");
        if (account.state.kind === "verifying") fail("verify=busy");
        if (account.state.kind === "locked") fail("verify=keyring-locked");
        const epoch = this.epoch, operation = ++this.operation;
        // A key stored or removed while the Check ran is not the key it
        // sent, so its answer is recorded only over the list it started on.
        const revision = account.source.kind === "keyring" ? this.secrets.revision() : "";
        account.state = { kind: "verifying", operation };
        let state;
        try {
            if (typeof request !== "function") fail("verify=request-unavailable");
            const answer = await request(structuredClone(account), model);
            if (!answer || answer.kind !== "inference" || typeof answer.text !== "string" || answer.text.trim() === "")
                fail("verify=no-inference");
            state = { kind: "verified" };
        } catch (error) {
            const keyed = /^jarvis-accounts: verify=([a-z0-9-]+)$/.exec(error.message);
            const network = /^jarvis: net=([a-z0-9-]+)$/.exec(error.message);
            const secret = /^jarvis-keys: secret-tool=([a-z-]+)$/.exec(error.message);
            const harness = /^jarvis: brain=((?:harness|codex|copilot|pi)-[a-z0-9-]+)(?: |$)/.exec(error.message);
            state = { kind: "unavailable", reason: keyed ? keyed[1] : network ? "network-" + network[1] : secret ? "key-" + secret[1]
                : harness ? harness[1] : typeof request === "function" ? "verification-failed" : "verification-request-unavailable" };
        }
        if (this.epoch !== epoch || account.state.kind !== "verifying" || account.state.operation !== operation)
            return { kind: "superseded" };
        account.state = state;
        // A stored key keeps its last Check for the Providers and keys list
        // (AccountStatus.keyStatus); an app's sign-in keeps none.
        if (account.source.kind === "keyring" && this.secrets.revision() === revision)
            this.secrets.recordCheck(account.source.reference,
                state.kind === "verified" ? { kind: "working" } : { kind: "failed", reason: state.reason }, this.now());
        return state;
    }

    /**
     * One minimal inference request, after the user's explicit Verify. An API
     * or local route sends one non-streaming HTTP request through the outbound
     * door, a stored key with no REQUESTEDMODEL after reading its test model
     * from the provider's list (listedModel), both under one deadline. A
     * subscription never takes that route: its vendor program owns the
     * login, so the mediated harness handoff runs it, and Claude Code and Codex each have
     * one. Every route passes the same release and pre-transfer audit record.
     */
    async inference(account, requestedModel = "") {
        const row = provider(account.provider);
        if (account.source.kind === "cli") {
            const model = modelOf(requestedModel); // Refused before any audit record.
            // Checked again, link-free, before the vendor program starts.
            if (directory(account.source.directory).kind !== "directory") fail("verify=account-directory");
            if (this.runtime === "") fail("verify=runtime-directory");
            switch (row.id) {
            case "claude":
                return this.released(account, row.id, row.origin, PROBE_TEXT, release => ClaudeCode.verify({
                    directory: account.source.directory, model, recipients: release.selected, item: release.item,
                    grants: release.grants, parent: this.runtime,
                    environment: this.env, instructions: HARNESS_INSTRUCTIONS, deadline: PROBE_MS,
                    start: events => release.start(() => events.next())
                }).then(text => text.trim() !== ""));
            case "codex":
                // The probe resolves only with the program's nonempty reply.
                return this.released(account, row.id, Providers.select(row.id).base, PROBE_TEXT, release =>
                    release.start(() => CodexHarness.probe({ directory: account.source.directory, env: this.env,
                        runtime: this.runtime, model, text: release.item.content })).then(() => true));
            case "copilot":
                return this.released(account, row.id, Providers.select(row.id).base, PROBE_TEXT, release =>
                    release.start(() => CopilotHarness.probe({ provider: row.id, directory: account.source.directory,
                        env: this.env, runtime: this.runtime, model, text: release.item.content })).then(() => true));
            case "pi":
                return this.released(account, row.id, Providers.select(row.id).base, PROBE_TEXT, release =>
                    release.start(() => PiHarness.probe({ directory: account.source.directory, env: this.env,
                        runtime: this.runtime, model, text: release.item.content })).then(() => true));
            default:
                fail("verify=subscription-handoff-unavailable");
            }
        }
        if (account.source.kind === "variable") fail("verify=key-reference-required");
        if (!row.probe) fail("verify=speech-inference-unavailable");
        const ref = account.source.kind === "keyring" ? account.source.reference : null;
        const signal = AbortSignal.timeout(PROBE_MS);
        const model = modelOf(requestedModel) || (ref === null ? "" : await this.listedModel(account, row, signal));
        const limit = ref === null ? 1 : PROBE_TOKENS;
        if (row.probe.driver !== "llama" && !model) fail("verify=model-required");
        let body;
        switch (row.probe.driver) {
        case "chat":
            body = { model, messages: [{ role: "user", content: PROBE_TEXT }], stream: false,
                [row.probe.limit]: limit };
            break;
        case "messages":
            body = { model, max_tokens: limit, messages: [{ role: "user", content: PROBE_TEXT }], stream: false };
            break;
        case "ollama":
            body = { model, prompt: PROBE_TEXT, stream: false, options: { num_predict: 1 } };
            break;
        case "llama":
            if (requestedModel !== "") fail("verify=model-unselectable");
            body = { prompt: PROBE_TEXT, n_predict: 1, stream: false };
            break;
        default: fail("verify=driver-invariant");
        }
        // The provider row's no-store fields, which every brain request carries too.
        Object.assign(body, Providers.select(row.id).noStore);
        return this.exchange(account, row, row.probe.path, { method: "POST", signal }, JSON.stringify(body), async (response, usage) => {
            let counted = false;
            try {
                if (!response.ok) fail("verify=http-" + response.status);
                const result = await this.reply(response, "verify");
                if (row.id === "openai") {
                    counted = true;
                    usage({ call: "verify", model, account: ref?.account, tier: result.service_tier, usage: result.usage });
                }
                let text, tokens;
                switch (row.probe.driver) {
                case "chat":
                    if (!Array.isArray(result.choices) || result.choices.length !== 1
                        || result.choices[0].message?.role !== "assistant") fail("verify=no-inference");
                    text = result.choices[0].message.content;
                    tokens = result.usage?.completion_tokens;
                    break;
                case "messages":
                    if (result.type !== "message" || result.role !== "assistant" || !Array.isArray(result.content))
                        fail("verify=no-inference");
                    if (result.content.some(part => !part || (part.type === "text" && typeof part.text !== "string")))
                        fail("verify=no-inference");
                    text = result.content.filter(part => part.type === "text").map(part => part.text).join("");
                    tokens = result.usage?.output_tokens;
                    break;
                case "ollama":
                    if (result.done !== true) fail("verify=no-inference");
                    text = result.response; tokens = result.eval_count;
                    break;
                case "llama":
                    text = result.content; tokens = result.tokens_predicted;
                    break;
                default: fail("verify=driver-invariant");
                }
                return (typeof text === "string" && text.trim() !== "") || (Number.isSafeInteger(tokens) && tokens > 0);
            } finally {
                if (row.id === "openai" && !counted) usage({ call: "verify", model, account: ref?.account });
            }
        });
    }

    /**
     * The newest member of a stored key's model family. The id orders the
     * family since Cerebras documents created as 0.
     */
    async listedModel(account, row, signal, release) {
        let models;
        await this.exchange(account, row, row.probe.list, { method: "GET", signal }, "", async response => {
            // A 404 here says nothing of the test model, and a 403 nothing of
            // the key's other calls: a restricted key can lack the list alone.
            if (!response.ok) fail("verify=" + ([403, 404].includes(response.status) ? "list-http-" : "http-") + response.status);
            const value = await this.reply(response, "verify", MAX_LIST_BYTES);
            if (!Array.isArray(value?.data) || value.data.some(model => typeof model?.id !== "string")) fail("verify=list-shape");
            // Gemini lists models/ID and documents ID for a chat request.
            models = value.data.map(model => row.probe.family.exec(row.id === "gemini" ? model.id.replace(/^models\//, "") : model.id))
                .filter(match => match !== null && Harness.isModel(match[0]));
            return true;
        }, release);
        // Numeric collation puts 5.10 above 5.4, and latest above a number.
        models.sort((left, right) => right[1].localeCompare(left[1], "en", { numeric: true }) || (left[0] < right[0] ? -1 : 1));
        if (models.length === 0) fail("verify=model-unavailable");
        return models[0][0];
    }

    async readKeyModel(id, stop, writer) {
        try {
            const resolved = this.resolve(id);
            if (resolved === null) return { kind: "failed", cause: "account-unavailable" };
            const account = { ...resolved, state: { operation: ++this.operation } };
            const signal = AbortSignal.any([stop, AbortSignal.timeout(PROBE_MS)]);
            const model = await this.listedModel(account, provider(resolved.provider), signal, { confirmed: "none", writer });
            return { kind: "chosen", model };
        } catch (error) {
            // Only fixed causes and the numeric status may reach the daemon log.
            const message = error.message;
            if (/^jarvis-keys: /.test(message)) return { kind: "failed", cause: "key-unavailable" };
            if (/^jarvis: net=/.test(message)) return { kind: "failed", cause: "network" };
            if (!/^jarvis-accounts: /.test(message)) throw error;
            const cause = /^jarvis-accounts: verify=(audit-unavailable|release-refused|model-unavailable|(?:list-)?http-\d{3})$/.exec(message);
            return { kind: "failed", cause: cause?.[1] ?? "list-unreadable" };
        }
    }

    /**
     * One audited request to PATH at ACCOUNT's own origin, a
     * stored key attached to its stored origin alone. read(response, usage)
     * judges the answer while the door is open; the door closes and the key
     * bytes are cleared however it ends.
     */
    async exchange(account, row, path, { method, signal }, content, read, { confirmed, writer } = {}) {
        const ref = account.source.kind === "keyring" ? account.source.reference : null;
        const target = Net.endpoint((ref === null ? account.source.origin : ref.origin) + path);
        return this.released(account, row.id, target.origin, content, async ({ selected, item, grants, start, usage }) => {
            const door = Net.create(selected);
            let keyBytes, response;
            try {
                let key;
                if (ref !== null) {
                    Net.assertKeyTarget(target.url, ref.origin);
                    keyBytes = this.secrets.lookup(ref);
                    const value = keyBytes.toString("utf8");
                    key = { origin: ref.origin, value, header: row.probe.header, prefix: row.probe.prefix };
                }
                const headers = { "content-type": "application/json" };
                if (row.probe.driver === "messages") headers["anthropic-version"] = "2023-06-01";
                response = await start(() => door.request(item, { url: target.url, method, headers, key, signal }, grants));
                if (response.kind !== "response") fail("verify=release-refused");
                return await read(response.response, usage);
            } finally {
                response?.close();
                door.close();
                keyBytes?.fill(0);
            }
        }, confirmed, writer);
    }

    /**
     * The one release and audit owner of a Verify probe or model catalog.
     * A catalog sends no content and needs no explicit transfer grant. The fixed
     * command-labelled content passes Policy.release for the account's
     * recipient set under the user's Verify grant. transfer({selected, item,
     * grants, start}) sends it, calling start(fn) to run its first transfer
     * inside the pre-transfer audit record, and answers whether the reply
     * proved inference. Every outcome is recorded before this returns.
     */
    async released(account, providerId, origin, content, transfer, confirmed = "physical", writer) {
        const selected = Policy.recipients({ conversation: "verify:" + account.id + ":" + account.state.operation,
            profile: "standard", cloudVision: "never",
            brain: { kind: "network", provider: providerId, account: account.id, origin },
            speech: [{ kind: "local", provider: "verification-result", account: account.id }] });
        const item = Policy.item(content, [content === "" ? "desktop" : "command"]);
        // Verify has the user's explicit consent. A catalog sends no content.
        const grants = [{ recipients: selected, labels: ["command"] }];
        if (confirmed !== "physical") grants.length = 0;
        const decision = Policy.release(item, selected, grants);
        // The daemon lends its writer to catalog reads. Stand-alone account
        // helpers acquire their own writer and close only that ownership.
        const ownsAudit = writer === undefined;
        const audit = ownsAudit ? Audit.create({ state: this.directory }) : writer;
        const event = { kind: "release", gen: this.epoch, op: account.state.operation, tool: "release",
            args: { labels: item.labels, recipients: selected }, effect: "external",
            decision: decision.kind, confirmed, outcome: "pending" };
        try {
            if (decision.kind !== "send") {
                const saved = audit.record({ ...event, outcome: "completed" });
                if (saved.kind !== "recorded") fail("verify=audit-unavailable");
                fail("verify=release-refused");
            }
            const proven = await transfer({ selected, item, grants, usage: event => {
                if (audit.usage(event).kind !== "recorded") fail("verify=audit-unavailable");
            }, start: send => {
                const started = audit.before(event, send);
                if (started.kind !== "started") fail("verify=audit-unavailable");
                return started.value;
            } });
            if (proven !== true) fail("verify=no-inference");
            const saved = audit.record({ ...event, outcome: "completed" });
            if (saved.kind !== "recorded") fail("verify=audit-unavailable");
            return { kind: "inference", text: "Inference completed" };
        } catch (error) {
            const saved = audit.record({ ...event, outcome: "failed" });
            if (saved.kind !== "recorded") fail("verify=audit-unavailable");
            throw error;
        } finally { if (ownsAudit) audit.close(); }
    }

    /**
     * The page's account facts: each account's label, provider, presence and the
     * typed facts AccountStatus.js words its hint from, whether Sign in
     * serves it (a signed-out account of a provider with a sign-in),
     * whether its Pi is older than the Pi brain's floor, the brain choices, and the search's found count and partial reason. No
     * reason code leaves. A signed-out account reads signed-out. The brain
     * choices are the accounts accepted() takes, grouped by
     * provider and sorted by email. Every label is accountLabels'.
     */
    status() {
        const labels = accountLabels(this.accounts);
        const accounts = this.accounts.map(item => {
            const row = provider(item.provider);
            const out = signedOut(item.source, item.state.kind);
            let value;
            switch (item.state.kind) {
            case "found": case "unchecked": case "signed-in": case "verifying": case "verified": value = out ? "signed-out" : "present"; break;
            case "locked": value = "locked"; break;
            case "unavailable": value = "unavailable"; break;
            default: fail("state=unknown");
            }
            return { label: labels.get(item), value, provider: item.provider, state: item.state.kind,
                source: item.source.kind, plan: item.plan || "", email: item.email || "",
                mismatch: item.identity.kind === "mismatch", signIn: out && Array.isArray(row.signIn),
                update: item.state.kind === "unavailable" && item.state.reason === "pi-update" };
        });
        const resolve = this.resolver();
        const usable = this.accounts.filter(item => ["found", "unchecked", "signed-in", "verified"].includes(item.state.kind));
        const offered = usable.filter(item => accepted(resolve(item.id), item.state.kind).kind === "accepted");
        const order = (left, right) => left < right ? -1 : left > right ? 1 : 0;
        // Every label starts with its provider's name, so label order groups
        // the choices by provider and orders a harness's by email.
        const brains = offered.map(item => ({ value: item.id, label: labels.get(item) })).sort((left, right) => order(left.label, right.label) || order(left.value, right.value)).slice(0, MAX_ROWS);
        // The keys of the cloud voices' providers: OpenAI's serve Realtime,
        // Gemini's serve Gemini Live and ElevenLabs's speak the replies. An
        // ElevenLabs key runs no AI model, so its stored key alone offers it.
        // The service offers the selected voice's.
        const voiced = item => ["openai", "gemini"].includes(item.provider) ? offered.includes(item)
            : item.provider === "elevenlabs" && resolve(item.id)?.source.kind === "keyring";
        const voiceAccounts = usable.filter(voiced)
            .map(item => ({ value: item.id, label: labels.get(item), provider: item.provider }))
            .sort((left, right) => order(left.label, right.label) || order(left.value, right.value));
        // Each offered account's provider by its id: the service chooses an
        // unset model by it (AccountProviders.unlistedChoice).
        const providers = Object.fromEntries(offered.map(item => [item.id, item.provider]));
        // The stored keys, the Providers and keys list's rows, each with its
        // last Check (Secrets.checks), and the apps and local models apart
        // from them, so no count mixes the two (Jarvis decision, VGS-2335).
        const checks = this.secrets.checks();
        const keys = this.accounts.filter(item => item.source.kind === "keyring").map(item => {
            const row = provider(item.provider);
            const reference = item.source.reference;
            const presence = item.state.kind === "locked" ? "locked" : item.state.kind === "unavailable"
                ? (item.state.reason === "key-absent" ? "absent" : item.state.reason === "provider-unsupported" ? "unsupported" : "unavailable") : "present";
            const check = checks.kind !== "read" ? { kind: "unreadable" }
                : checks.checks.get(this.secrets.identity(reference)) || { kind: "none" };
            return { id: item.id, label: labels.get(item), name: item.label, provider: item.provider, providerLabel: row.label, own: this.secrets.isOwn(reference),
                presence, checkable: row.kind === "key" && modelProvider(row), check };
        });
        const apps = this.accounts.map((item, index) => item.source.kind === "keyring" ? null : { ...accounts[index], id: item.id })
            .filter(item => item !== null);
        // Accounts.qml needs the stable identity even when setup starts
        // Ollama after discovery or Remove stops it before the next scan.
        // Only a discovered server gets an entry in brains.
        const localIds = Object.fromEntries(this.localRows().map(({ row, label, source }) =>
            [row.id, this.account(row, label, { kind: "found" }, source).id]));
        return { accounts, brains, providers, ollama: localIds.ollama, localIds, voiceAccounts, keys, apps,
            search: { partial: this.partial } };
    }
}

module.exports = { Accounts, accountRoots, accountLabel, provider };
