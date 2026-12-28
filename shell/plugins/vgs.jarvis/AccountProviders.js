// Shared by the account judge and its environment-presence reader.
// Login tokens belong to the vendor program, never to the key picker. A cli
// row's id names its harness in shell/Commons/AccountDirectories.js, the
// core's account rule, which holds its folder, variable and marker. A key
// row's keyPage is the vendor's page that creates an API key, which the
// key editor offers beside its provider. A key row's models, where it has them,
// are the models its account runs, as the Jarvis page offers them.
//
// A key row's probe.model is the model the conversation engine runs for that
// key; "" is no AI model. The key's Check never reads it: it asks the newest
// member of probe.family the provider lists at probe.list, so retiring one
// model fails no working key. A family is the provider's small text model with
// no version named, its one group the part that orders its members: a version,
// or for gpt-oss a size. OpenAI's nano line ends in its Luna line. Each list
// is {data: [{id}]}, whole in one reply: OpenAI gives 10,000 models and
// Anthropic 20 unless a limit asks for up to 1000, OpenRouter gives all unless
// one is asked, and Groq, Cerebras, Mistral and Gemini document no paging.
// Read 2026-12-27:
// developers.openai.com/api/reference/resources/models/methods/list and
// /api/docs/deprecations, platform.claude.com/docs/en/api/models/list,
// openrouter.ai/docs/api/api-reference/models/get-models,
// console.groq.com/docs/models, inference-docs.cerebras.ai/api-reference/models/list-models,
// docs.mistral.ai/api/endpoint/models, ai.google.dev/gemini-api/docs/openai.
var PROVIDERS = [
    { id: "claude", label: "Claude Code", kind: "cli", origin: "https://api.anthropic.com", signIn: ["claude", "auth", "login"] },
    { id: "codex", label: "Codex", kind: "cli", signIn: ["codex", "login"] },
    // Copilot documents no status command; Verify proves the account answers.
    // Sign in runs `copilot login`, the sign-in GitHub documents for Copilot CLI.
    { id: "copilot", label: "GitHub Copilot", kind: "cli", signIn: ["copilot", "login"] },
    // Pi has no login command: `/login` inside Pi is its documented sign-in.
    // Sign in runs Pi's own app with backend/PiHarness.js's lockdown less RPC
    // mode and --offline, since a sign-in needs the network, and with no
    // tool, so a prompt typed there runs nothing. The app ends on Ctrl+D, a
    // second Ctrl-C, and on the SIGHUP or SIGTERM a closed window sends (Pi
    // 1.1.0's registerSignalHandlers, read in its release binary on
    // 2026-10-11). Pi's sign-in check needs a provider name; its own model
    // list proves a setup.
    { id: "pi", label: "Pi", kind: "cli", signIn: ["pi", "--no-session", "--no-extensions", "--no-skills",
        "--no-prompt-templates", "--no-themes", "--no-context-files", "--no-approve", "--no-tools", "--no-mcp"] },
    { id: "openai", label: "OpenAI", kind: "key", variable: "OPENAI_API_KEY", origin: "https://api.openai.com", keyPage: "https://platform.openai.com/api-keys",
        probe: { driver: "chat", path: "/v1/chat/completions", model: "gpt-4.1-nano", list: "/v1/models", family: /^gpt-([0-9.]+)-(?:nano|luna)$/, limit: "max_completion_tokens", header: "authorization", prefix: "Bearer " } },
    { id: "anthropic", label: "Anthropic", kind: "key", variable: "ANTHROPIC_API_KEY", origin: "https://api.anthropic.com", keyPage: "https://console.anthropic.com/settings/keys",
        probe: { driver: "messages", path: "/v1/messages", model: "claude-haiku-4-5", list: "/v1/models?limit=1000", family: /^claude-haiku-([0-9]{1,2}(?:-[0-9]{1,2})?)(?:-[0-9]{8})?$/, header: "x-api-key", prefix: "" },
        // A fixed list (2026-10-10): the models backend/AnthropicMessages.js
        // runs, each with the effort levels the Messages API takes for it
        // and the API's own default. The page reads no Models API for it:
        // only a Check the user asks for sends the key there.
        models: [
            { value: "claude-opus-5-5", label: "Claude Opus 5.5", efforts: ["low", "medium", "high", "xhigh", "max"], effort: "medium", own: false },
            { value: "claude-sonnet-5-5", label: "Claude Sonnet 5.5", efforts: ["low", "medium", "high", "xhigh", "max"], effort: "high", own: false },
            { value: "claude-haiku-4-5", label: "Claude Haiku 4.5", efforts: [], effort: "", own: false }] },
    { id: "openrouter", label: "OpenRouter", kind: "key", variable: "OPENROUTER_API_KEY", origin: "https://openrouter.ai", keyPage: "https://openrouter.ai/keys",
        probe: { driver: "chat", path: "/api/v1/chat/completions", model: "openai/gpt-4.1-nano", list: "/api/v1/models", family: /^openai\/gpt-([0-9.]+)-(?:nano|luna)$/, limit: "max_tokens", header: "authorization", prefix: "Bearer " } },
    { id: "groq", label: "Groq", kind: "key", variable: "GROQ_API_KEY", origin: "https://api.groq.com", keyPage: "https://console.groq.com/keys",
        probe: { driver: "chat", path: "/openai/v1/chat/completions", model: "llama-3.1-8b-instant", list: "/openai/v1/models", family: /^openai\/gpt-oss-([0-9]+)b$/, limit: "max_tokens", header: "authorization", prefix: "Bearer " } },
    { id: "cerebras", label: "Cerebras", kind: "key", variable: "CEREBRAS_API_KEY", origin: "https://api.cerebras.ai",
        probe: { driver: "chat", path: "/v1/chat/completions", model: "", list: "/v1/models", family: /^gpt-oss-([0-9]+)b$/, limit: "max_completion_tokens", header: "authorization", prefix: "Bearer " } },
    { id: "mistral", label: "Mistral", kind: "key", variable: "MISTRAL_API_KEY", origin: "https://api.mistral.ai", keyPage: "https://console.mistral.ai/api-keys",
        probe: { driver: "chat", path: "/v1/chat/completions", model: "mistral-small-latest", list: "/v1/models", family: /^mistral-small-([0-9]{4}|latest)$/, limit: "max_tokens", header: "authorization", prefix: "Bearer " } },
    { id: "gemini", label: "Gemini", kind: "key", variable: "GEMINI_API_KEY", origin: "https://generativelanguage.googleapis.com", keyPage: "https://aistudio.google.com/apikey",
        probe: { driver: "chat", path: "/v1beta/openai/chat/completions", model: "gemini-2.5-flash-lite", list: "/v1beta/openai/models", family: /^gemini-([0-9.]+)-flash-lite$/, limit: "max_tokens", header: "authorization", prefix: "Bearer " } },
    // A speech key: it serves the ElevenLabs voice, never an AI model.
    { id: "elevenlabs", label: "ElevenLabs", kind: "speech-key", variable: "ELEVENLABS_API_KEY", origin: "https://api.elevenlabs.io",
        keyPage: "https://elevenlabs.io/app/settings/api-keys" },
    { id: "ollama", label: "Ollama", kind: "local", port: 11434, origin: "http://127.0.0.1:11434",
        probe: { driver: "ollama", path: "/api/generate", model: "" } },
    { id: "llama-server", label: "llama-server", kind: "local", port: 8080, origin: "http://127.0.0.1:8080",
        probe: { driver: "llama", path: "/completion", model: "" } },
    { id: "lm-studio", label: "LM Studio", kind: "local", port: 1234, origin: "http://127.0.0.1:1234",
        probe: { driver: "chat", path: "/v1/chat/completions", model: "", limit: "max_tokens" } }
];

// The cloud voices, by the Voice provider setting's value: the PROVIDERS
// row whose stored key each speaks with, and the product the user chose.
// The company the user reads is that row's label. ChainedEngine's DUPLEX
// holds the engine of each voice that hears elsewhere.
var VOICES = {
    realtime: { provider: "openai", product: "OpenAI Realtime" },
    gemini: { provider: "gemini", product: "Gemini Live" },
    elevenlabs: { provider: "elevenlabs", product: "ElevenLabs" }
};

// The cloud voice VOICE, a Voice provider setting value, as { provider,
// product, company }, or null for a voice that uses no key, as Local.
function cloudVoice(voice) {
    if (!Object.prototype.hasOwnProperty.call(VOICES, voice)) return null;
    var row = PROVIDERS.filter(function (item) { return item.id === VOICES[voice].provider; })[0];
    return { provider: row.id, product: VOICES[voice].product, company: row.label };
}

// The daemon's runtime directory under the session's XDG_RUNTIME_DIR, empty
// without one. The service hands it to the daemon in hello and the account
// helper to Verify's harness handoff, so both place Codex in one directory.
function runtimeDirectory(base) {
    return base ? base + "/vgshell/jarvis" : "";
}

// Only booleans cross into the helper. No key value enters its environment.
function keyProvider(row) {
    return row.kind === "key" || row.kind === "speech-key";
}

function keyPresence(read) {
    var result = {};
    for (var i = 0; i < PROVIDERS.length; i++) {
        var row = PROVIDERS[i];
        if (keyProvider(row))
            result[row.variable] = Boolean(read(row.variable));
    }
    return result;
}

// The one rule for a row whose account the conversation engine can run as
// its AI model: a sign-in program, whose model modelChoice picks, or a row
// whose probe names the model the account judge hands the engine, or a
// local server whose offered model Accounts.accepted judges.
function modelProvider(row) {
    return row.kind === "cli" || row.kind === "local" || (row.probe !== undefined && row.probe.model !== "");
}

// An API-key row the engine can use as its AI model; a speech-only key is
// no AI model.
function modelKeyProvider(row) {
    return row.kind === "key" && modelProvider(row);
}

// A key row Add key and Use keyring item store: an AI model's key, or the
// speech key a voice speaks with. A key row with no model is neither.
function storedKeyProvider(row) {
    return modelKeyProvider(row) || row.kind === "speech-key";
}

// The models Jarvis prefers, first to last, each at PREFERRED_EFFORT (owner,
// 2026-10-09): the first one the selected sign-in offers is its default. A
// sign-in that offers none runs its program's own default model and effort.
var PREFERRED_MODELS = ["claude-fable-5-1", "claude-opus-5-5"];
var PREFERRED_EFFORT = "high";
// The sign-in program that offers the first preferred model (owner,
// 2026-10-10): with no model saved Jarvis hands it that model, with no list
// read. Every other program then runs its own.
var PREFERRED_PROGRAM = "claude";
// The effort choice that hands the program no effort, where a model takes
// levels and its program names no default among them, as Claude Code's
// list does for a model Jarvis does not prefer. No program's level has this
// name: Claude Code 2.1.289 lists low to max and Codex 0.160.0 low to ultra.
var OWN_EFFORT = "default";
// The one model choice a failed read shows for a program that runs its own
// model. It leads its list, so the page keeps the setting unset.
var OWN_MODEL = "default";
var EFFORT_LABELS = { xhigh: "Extra high" };

// Whether VALUE, a model as its program lists it, is the model ID. Claude
// Code 2.1.289 appends the context size, "claude-opus-5-5[1m]"; Copilot
// 1.0.91 writes a version with a dot, "claude-opus-5.5".
function namesModel(value, id) {
    return value.replace(/\[[^\]]*\]$/, "").replace(/\./g, "-") === id;
}

// The preferred model OFFERS holds, or null: the first of PREFERRED_MODELS
// that an offer names.
function preferredOffer(offers) {
    for (var i = 0; i < PREFERRED_MODELS.length; i++) {
        var found = offers.filter(function (offer) { return namesModel(offer.value, PREFERRED_MODELS[i]); })[0];
        if (found !== undefined) return found;
    }
    return null;
}

// A level as the page reads it: the program's own by name, else its word.
function effortLabel(level) {
    return level === OWN_EFFORT ? "Model default"
        : Object.prototype.hasOwnProperty.call(EFFORT_LABELS, level) ? EFFORT_LABELS[level]
        : level.charAt(0).toUpperCase() + level.slice(1);
}

// The effort levels the page offers for OFFER, the unset one first: the
// preferred effort for a preferred model that takes it, else the level its
// program names as its own, else OWN_EFFORT. A model that takes no level
// offers none, so the page shows no effort field.
function effortOffers(offer, preferred) {
    if (offer.efforts.length === 0) return [];
    var first = preferred && offer.efforts.indexOf(PREFERRED_EFFORT) !== -1 ? PREFERRED_EFFORT
        : offer.efforts.indexOf(offer.effort) !== -1 ? offer.effort : OWN_EFFORT;
    return [first].concat(offer.efforts.filter(function (level) { return level !== first; })).map(function (level) {
        return { label: effortLabel(level), value: level };
    });
}

// The model and effort Jarvis runs for SETTINGS, the plugin's, while no list
// names them, each "" for the program's own: the saved ones, and with no
// model saved, at the saved effort or the preferred one, the first
// preferred model for a sign-in of PROVIDER PREFERRED_PROGRAM, or the
// preferred model of a key row of PROVIDER that lists its models. The
// service sends them to the daemon.
function unlistedChoice(settings, provider) {
    var model = settings.model !== "" ? "" : provider === PREFERRED_PROGRAM ? PREFERRED_MODELS[0] : listedKeyModel(provider);
    return model === "" ? { model: settings.model, effort: settings.effort }
        : { model: model, effort: settings.effort || PREFERRED_EFFORT };
}

// The preferred model of the key row PROVIDER names, where the row lists its
// models, else "".
function listedKeyModel(provider) {
    var row = PROVIDERS.filter(function (each) { return each.id === provider && each.models !== undefined; })[0];
    return row === undefined ? "" : preferredOffer(row.models).value;
}

// What the Jarvis page offers as model and effort for SETTINGS, and the
// model and effort it saves. LISTED is the page's read of the chosen
// sign-in's own list, { kind, offers }: "read" with offers, each
// { value, label, efforts, effort }, its program's own default first;
// "failed" for a read its program did not answer; else no read, as while
// the page is closed. PROVIDER is the sign-in's. With no list `models` and
// `efforts` hold the saved choice alone, and after a failed read what
// unlistedChoice runs, the model marked. With a list they are the page's
// choices, `models` led by the choice the page fills while none is saved
// and `efforts` by what an unset effort runs
// (docs/architecture/design-system.md § Settings pages); what an unset
// model runs is `shown`. `model` and `effort` are what the page saves: the
// first choice while none is saved, and "" for the program's own. A saved
// model the list does not name stays saved with its effort, and the core
// shows it as unavailable. `shown` is
// the value of `models` a model field shows: the saved model, or for an
// unset one the offer that runs, as unlistedChoice, the rule the daemon
// takes, picks it (unsetOffer); "" while it runs none, as a local server's
// unset model does. A `shown` that no entry of `models` names shows none.
function modelChoice(settings, listed, provider) {
    var local = PROVIDERS.some(function (row) { return row.id === provider && row.kind === "local"; });
    var one = function (effort) { return effort === "" ? [] : [{ label: effortLabel(effort), value: effort }]; };
    if (listed.kind !== "read") {
        var failed = listed.kind === "failed";
        var runs = failed ? unlistedChoice(settings, provider) : settings;
        var mark = failed ? " (list not read)" : "";
        var unlisted = runs.model !== "" ? [{ label: runs.model + mark, value: runs.model }]
            : failed && !local ? [{ label: "App default" + mark, value: OWN_MODEL }] : [];
        return { model: settings.model, effort: settings.effort, models: unlisted,
            shown: unlisted.length === 0 ? "" : unlisted[0].value, efforts: one(runs.effort) };
    }
    var offers = listed.offers;
    if (offers.length === 0) return { model: settings.model, effort: settings.effort, models: [], shown: "", efforts: [] };
    var preferred = preferredOffer(offers);
    var ordered = preferred === null ? offers
        : [preferred].concat(offers.filter(function (offer) { return offer !== preferred; }));
    var models = ordered.map(function (offer) { return { label: offer.label, value: offer.value }; });
    if (local && settings.model === "") return { model: "", effort: "", models: models, shown: "", efforts: [] };
    var chosen = ordered.filter(function (offer) { return settings.model === "" || offer.value === settings.model; })[0];
    if (chosen === undefined) return { model: settings.model, effort: settings.effort, models: models, shown: settings.model, efforts: one(settings.effort) };
    var efforts = effortOffers(chosen, PREFERRED_MODELS.some(function (id) { return namesModel(chosen.value, id); }));
    var effort = efforts.some(function (level) { return level.value === settings.effort; }) ? settings.effort
        : efforts.length === 0 ? "" : efforts[0].value;
    return { model: chosen.value, effort: effort === OWN_EFFORT ? "" : effort, models: models,
        shown: settings.model !== "" ? chosen.value : unsetOffer(offers, settings, provider), efforts: efforts };
}

// The value of OFFERS, a read list with its program's own entry first, that
// an unset model of SETTINGS runs for PROVIDER: the offer that names the
// model unlistedChoice sends the daemon, or the program's own entry while it
// sends none; "" when no offer names the model it sends.
function unsetOffer(offers, settings, provider) {
    var model = unlistedChoice(settings, provider).model;
    if (model === "") return offers[0].value;
    var named = offers.filter(function (offer) { return namesModel(offer.value, model); })[0];
    return named === undefined ? "" : named.value;
}

// The setup terminal's choice lines, LABEL<TAB>VALUE for
// `gum choose --label-delimiter=$'\t'`, which prints VALUE alone: an id goes
// back to its judge and never reaches the screen. Each label fits a terminal
// width columns wide, cut with an ellipsis, after gum's two-column "> "
// cursor. Labels come from judges that refuse control characters, so none
// holds a tab. Width counts code points, so a wide character can overflow.
var MIN_WIDTH = 20;
var MAX_WIDTH = 1000;
var CHOICE_CURSOR = 2;

// The terminal width argument of the setup helpers, or null when it is no
// integer from MIN_WIDTH to MAX_WIDTH.
function parseWidth(text) {
    if (typeof text !== "string" || !/^[0-9]{1,4}$/.test(text)) return null;
    var value = Number(text);
    return value >= MIN_WIDTH && value <= MAX_WIDTH ? value : null;
}

function fitText(text, width) {
    var points = Array.from(text);
    return points.length <= width ? text : points.slice(0, width - 1).join("") + "\u2026";
}

function choiceLine(label, value, width) {
    return fitText(label, width - CHOICE_CURSOR) + "\t" + value;
}

// Add directory offers the sign-in programs, "cli"; Add key and Use keyring
// item the key providers they store, "key", Add key with the page that
// creates a key.
function providerChoices(kind, width, pages) {
    var rows = PROVIDERS.filter(function (row) {
        if (kind === "cli") return row.kind === "cli";
        if (kind === "sign-in") return row.kind === "cli" && Array.isArray(row.signIn);
        if (kind === "key") return storedKeyProvider(row);
        throw new Error("jarvis-providers: kind=" + kind);
    });
    return rows.map(function (row) {
        return choiceLine(pages ? row.label + ": get a key at " + row.keyPage.replace(/^https:\/\//, "") : row.label, row.id, width);
    });
}

// The Provider choices of the Providers and keys editor (the manifest's
// `keyProviders`): each key provider Jarvis stores a key of, by its
// label, with its key page as the link the editor offers beside it, the
// one route by which adding a key opens the browser, as the keys rules
// of docs/architecture/jarvis.md state.
function keyProviderChoices() {
    return PROVIDERS.filter(storedKeyProvider).map(function (row) {
        var choice = { value: row.id, label: row.label };
        if (row.keyPage !== undefined) choice.link = { text: row.label + " key page", url: row.keyPage };
        return choice;
    });
}

// The account CLI and its QML reader share this exact safe error protocol.
// Only producer-owned keys can leave stderr; values and native errors cannot.
var FAILURE_KEYS = {
    "jarvis-accounts": {
        directory: ["absolute-normal-path-required", "unreadable", "link", "not-directory", "unreadable-or-changed"],
        added: ["shape", "size", "json", "limit", "duplicate", "read-failed", "directory-absent", "write-failed", "cleanup-failed"],
        "key-presence": ["shape"],
        ports: ["reply"],
        reference: ["provider", "item-unavailable", "vendor-login-or-provider"],
        arguments: ["tree", "presence", "list", "table", "accounts", "providers", "items", "add", "remember", "verb", "width", "sign-in-folders", "sign-in-entry"],
        "sign-in": ["terminal-required", "directory-create-failed", "provider", "search-incomplete", "folder-unavailable", "name-invalid", "name-in-use"],
        verify: ["explicit-user-required", "account-unavailable", "provider-unsupported", "busy", "keyring-locked"],
        state: ["unknown"],
        operation: ["failed"]
    },
    "jarvis-keys": {
        reference: ["shape", "identity", "origin", "attributes"],
        references: ["directory", "size", "read-failed", "json", "limit", "duplicate", "write-failed", "cleanup-failed"],
        busctl: ["missing", "timeout", "failed", "reply"],
        "secret-tool": ["missing", "timeout", "failed", "empty-or-oversize"],
        items: ["limit-or-duplicate", "reply", "label"],
        store: ["terminal-required"]
    }
};
var MAX_DIAGNOSTIC_CHARS = 256;

function feedDiagnostic(state, chunk) {
    if (state.kind === "oversize") return state;
    var text = state.text + chunk;
    if (text.length > MAX_DIAGNOSTIC_CHARS) return { kind: "oversize" };
    return { kind: "collected", text: text };
}

function helperFailure(text) {
    if (typeof text !== "string" || text.length > MAX_DIAGNOSTIC_CHARS) return "";
    var match = /^([a-z-]+): ([a-z-]+)=([a-z0-9-]+)\n?$/.exec(text);
    if (match === null) return "";
    var fields = FAILURE_KEYS[match[1]];
    var codes = fields === undefined ? undefined : fields[match[2]];
    if (!Array.isArray(codes) || codes.indexOf(match[3]) === -1) return "";
    return match[1] + ": " + match[2] + "=" + match[3];
}

function probeFailure(completion, diagnostic) {
    switch (completion.kind) {
    case "starting": return "jarvis-accounts: process=start-failed";
    case "crashed": return "jarvis-accounts: process=crashed";
    case "exited":
        if (completion.code === 0) return "jarvis-accounts: output=invalid";
        if (diagnostic.kind === "oversize") return "jarvis-accounts: diagnostic=oversize";
        return helperFailure(diagnostic.text) || "jarvis-accounts: process=failed";
    default: throw new Error("jarvis-accounts: process=invalid-outcome");
    }
}

if (typeof module !== "undefined") module.exports = { PROVIDERS: PROVIDERS, cloudVoice: cloudVoice, runtimeDirectory: runtimeDirectory,
    keyPresence: keyPresence, keyProvider: keyProvider, modelProvider: modelProvider, storedKeyProvider: storedKeyProvider, unlistedChoice: unlistedChoice, modelChoice: modelChoice, parseWidth: parseWidth, fitText: fitText, choiceLine: choiceLine,
    providerChoices: providerChoices, keyProviderChoices: keyProviderChoices, FAILURE_KEYS: FAILURE_KEYS, feedDiagnostic: feedDiagnostic,
    helperFailure: helperFailure, probeFailure: probeFailure };
