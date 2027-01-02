.pragma library

// The Dev Tools plugin's decisions, pure: the commands the service runs and
// when, how it reads each answer, the status values it publishes from them,
// and the sections and rows the window draws from the published `catalog`.
// Service.qml and Window.qml hold no rule of their own; each asks here.
// scripts/test-devtools-view.js pins every rule with a control.

// The catalog's sections in the order the window draws them, after the VGS
// section, each with the title the window heads it with. `other` is the
// engine's list of global mise tools no row declares. The keys are
// CatalogLogic.SECTION_NAMES plus `other`; the test holds them equal.
// `icon` is the Lucide icon of a row that names none, on a neutral tile:
// the catalog gives the CLI tools and the other mise tools no icon.
var TOOL_SECTIONS = [
    { key: "agents", title: "Agents", description: "", icon: "bot" },
    { key: "apps", title: "Apps", description: "", icon: "app-window" },
    { key: "tools", title: "Command-line tools", description: "", icon: "terminal" },
    { key: "envs", title: "Languages", description: "", icon: "code" },
    { key: "editors", title: "Editors", description: "", icon: "file-code" },
    { key: "databases", title: "Databases", description: "Only this computer can reach them", icon: "database" },
    { key: "terminals", title: "Terminals", description: "", icon: "square-terminal" },
    { key: "other", title: "Other tools", description: "", icon: "package" }
];

var VGS_SECTION = { key: "vgs", title: "VGS" };

// The commands the service runs, each read-only: `catalog` the engine's
// list, `requirements` the core's doctor report, `vgs` the core's
// self-status, `updates` the mise updates the core's package layer counts,
// and `launchers` the engine's launcher verb the writeLaunchers setting
// picks. `network` marks a command that asks a remote: the release API or
// the upstream checkout for `vgs`, the tool registries for `updates`.
var QUERIES = {
    launchers: { network: false },
    catalog: { network: false },
    requirements: { network: false },
    vgs: { network: true },
    updates: { network: true },
    latest: { network: true }
};

// What each trigger runs. `catalog` always follows `launchers` (next), since
// a launcher verb changes what the list reports. `start` is the service's
// first shell, `refresh` the IPC call, `open` the IPC call that summons the
// window, `tui` the end of a run of one of the plugin's own TUIs and
// `setting` a change of writeLaunchers, `scan` a change of the missing
// requirements the core's scan reports for the core and each enabled plugin
// (the `doctor` capability's `missing`), such as an install the core's
// requirement notice ran, which can bring mise itself.
var TRIGGERS = {
    start: ["launchers", "requirements", "vgs", "updates", "latest"],
    refresh: ["launchers", "requirements", "vgs", "updates", "latest"],
    open: ["launchers", "requirements", "vgs", "updates", "latest"],
    tui: ["launchers", "requirements", "updates", "latest"],
    setting: ["launchers"],
    scan: ["launchers", "requirements", "updates", "latest"]
};

// An `open` asks a remote again only when that query's last answer is
// older than this: a user who opens the window twice in a minute does not
// query the release API and every tool registry twice. A run of the
// plugin's own TUI and an explicit `refresh` always ask.
var NETWORK_FRESH_MS = 10 * 60 * 1000;

// The plugin's TUI names, as the manifest's `tui` key declares them: one
// per engine verb.
var VERBS = ["install", "update", "remove", "version", "pin", "unpin", "rollback", "update-all", "install-launch"];

// The group whose first listed TUI entry updates VGS: the launcher's Update
// row reads the same group.
var UPDATE_GROUP = "Update";

// A status `text` and `state` text are at most this long
// (PluginLogic.STATUS_TEXT_MAX).
var STATUS_TEXT_MAX = 200;

// The queries whose answers the `checks` status reports.
var CHECK_QUERIES = ["catalog", "requirements", "vgs", "updates", "latest"];

var METHOD_LABELS = { checkout: "From Git", package: "From a package", curl: "From the install script", nix: "Nix" };
var ORIGIN_CHIPS = { mise: "mise", installer: "Its own installer", foreign: "Other" };

function hasOwn(object, key) { return Object.prototype.hasOwnProperty.call(object, key); }
function isObject(value) { return value !== null && typeof value === "object" && !Array.isArray(value); }

function sectionOf(key) {
    for (var i = 0; i < TOOL_SECTIONS.length; i++)
        if (TOOL_SECTIONS[i].key === key) return TOOL_SECTIONS[i];
    throw new Error("devtools: section " + JSON.stringify(key) + " is not one of " + TOOL_SECTIONS.map(function (s) { return s.key; }).join(", "));
}

function clip(text) {
    var chars = Array.from(String(text));
    return chars.length <= STATUS_TEXT_MAX ? chars.join("") : chars.slice(0, STATUS_TEXT_MAX - 1).join("") + "…";
}

// bin/devtools and vgshell produce these diagnostic fields. Keep their raw
// answers for logs; only the text at a display boundary uses this table.
var ERROR_TEXT = [
    [/start=failed|runner=failed/, "The check could not start.", "retry"],
    [/unparseable|not-json/, "The check returned an unreadable result.", "retry"],
    [/timeout=/, "The check took too long.", "retry"],
    [/mise=absent/, "To manage developer tools, VGS needs mise. Use Install to add it.", "install"],
    [/manager=\S+ reason=absent/, "To install this tool, VGS needs your system package manager. Check the requirements in Dev Tools.", "install"],
    [/runtime=/, "The database check failed.", "retry"],
    [/fetch|remote|curl|release/, "VGS could not check for updates. Check your connection.", "retry"],
    [/mise=|pkg=/, "The tool check failed.", "retry"]
];

// How the user retries a failed check: at once for a local query, after
// NETWORK_FRESH_MS for a network one, which an `open` skips until then.
var RETRY_LOCAL = "Close Dev Tools and open it again to retry.";
var RETRY_NETWORK = "Open Dev Tools again after 10 minutes to retry.";
var RETRY_BOTH = "Close Dev Tools and open it again to retry the tool checks, and again after 10 minutes to retry the update checks.";

function errorRule(reason) {
    for (var i = 0; i < ERROR_TEXT.length; i++)
        if (ERROR_TEXT[i][0].test(String(reason))) return ERROR_TEXT[i];
    return null;
}

// What failed, with no retry instruction: for a row that the `checks`
// row's instruction stands beside.
function errorMessage(reason) {
    var rule = errorRule(reason);
    return rule === null ? "The check failed." : rule[1];
}

// What failed and how to retry it, for a line that stands alone.
function errorText(reason, query) {
    var rule = errorRule(reason);
    if (rule !== null && rule[2] === "install") return rule[1];
    return errorMessage(reason) + " " + (query === "vgs" ? RETRY_NETWORK : RETRY_LOCAL);
}

// Refusals from an install, update or removal in bin/devtools.
var ACTION_ERRORS = [
    [/state=installed/, "This tool is already installed."],
    [/reason=unsupported|arch=/, "This tool is not available for this computer."],
    [/state=foreign|state=managedBy/, "Another installer manages this tool. VGS cannot change it."],
    [/state=absent/, "This tool is not installed."],
    [/mise=absent/, "To install this tool, VGS needs mise. Install it in Dev Tools."],
    [/channel=/, "This version is not available. Choose another version in Dev Tools."],
    [/reason=unknown|id=missing|mise-tool=/, "This tool is unavailable. Choose another tool in Dev Tools."],
    [/runner=failed|no-terminal|caller=shell/, "The tool action could not start. Open the action from Dev Tools."],
    [/step=failed|mise=failed|pkg=failed/, "The tool action failed. Read the output above and try again from Dev Tools."]
];

function actionErrorText(reason) {
    for (var i = 0; i < ACTION_ERRORS.length; i++)
        if (ACTION_ERRORS[i][0].test(String(reason))) return ACTION_ERRORS[i][1];
    return "The tool action failed. Close this window and try again from Dev Tools.";
}

// The queries TRIGGER runs now: every query the trigger names, less, for
// `open`, a network query whose last answer ended under NETWORK_FRESH_MS
// before NOW. ENDED maps a query name to the time its last answer ended.
function queriesFor(trigger, ended, now) {
    if (!hasOwn(TRIGGERS, trigger)) throw new Error("devtools: trigger " + JSON.stringify(trigger) + " is not one of " + Object.keys(TRIGGERS).join(", "));
    return TRIGGERS[trigger].filter(function (name) {
        if (trigger !== "open" || !QUERIES[name].network) return true;
        return !hasOwn(ended, name) || now - ended[name] >= NETWORK_FRESH_MS;
    });
}

// The query that runs once NAME's answer arrived, or "".
function next(name) {
    return name === "launchers" ? "catalog" : "";
}

// The argv of query NAME: TREE is the VGS tree the shell runs from, PLUGIN
// the plugin's own directory, WRITE the writeLaunchers setting.
function queryArgv(name, tree, plugin, write) {
    var engine = [plugin + "/bin/devtools", "--tree", tree];
    var vgshell = tree + "/bin/vgshell";
    switch (name) {
    case "launchers": return engine.concat(["launchers", write ? "refresh" : "remove"]);
    case "catalog": return engine.concat(["list", "--json"]);
    case "requirements": return [vgshell, "doctor", "--json"];
    case "vgs": return [vgshell, "self", "status", "--json"];
    case "updates": return [vgshell, "pkg", "check", "--json", "--source", "mise"];
    case "latest": return engine.concat(["latest", "--json"]);
    }
    throw new Error("devtools: query " + JSON.stringify(name) + " is not one of " + Object.keys(QUERIES).join(", "));
}

// Why a command failed, from its exit CODE (null when it did not start)
// and its stderr: the value of its first `refused:` line, else its first
// line, else the code.
function failure(code, stderr) {
    if (code === null) return "start=failed";
    var lines = String(stderr).split("\n").filter(function (line) { return line.trim() !== ""; });
    for (var i = 0; i < lines.length; i++) {
        var at = lines[i].indexOf("refused: ");
        if (at !== -1) return clip(lines[i].slice(at + "refused: ".length));
    }
    return lines.length > 0 ? clip(lines[0]) : "exit=" + code;
}

// Whether VALUE has the shape query NAME prints on success.
function shaped(name, value) {
    switch (name) {
    case "catalog":
        return isObject(value) && isObject(value.mise) && typeof value.mise.present === "boolean" && isObject(value.sections)
            && Array.isArray(value.other) && TOOL_SECTIONS.every(function (s) { return s.key === "other" || Array.isArray(value.sections[s.key]); });
    case "requirements":
        return isObject(value) && Array.isArray(value.core) && isObject(value.plugins) && isObject(value.names)
            && Object.keys(value.plugins).every(function (id) { return Array.isArray(value.plugins[id]) && typeof value.names[id] === "string"; });
    case "vgs":
        return isObject(value) && hasOwn(value, "version") && hasOwn(value, "method") && hasOwn(value, "behind") && hasOwn(value, "error");
    case "updates":
        return Array.isArray(value) && value.length === 1 && isObject(value[0]) && value[0].source === "mise";
    case "latest":
        return isObject(value) && Object.keys(value).every(function (key) { return value[key] === null || typeof value[key] === "string"; });
    }
    throw new Error("devtools: query " + JSON.stringify(name) + " has no shape");
}

// Query NAME's answer from its exit CODE, stdout and stderr: { value,
// error }, `value` null beside an `error`. `launchers` prints lines, not
// JSON; its value is those lines. An `updates` answer whose mise source
// could not be read is that source's error.
function readAnswer(name, code, stdout, stderr) {
    if (code !== 0) return { value: null, error: failure(code, stderr) };
    if (name === "launchers")
        return { value: String(stdout).split("\n").filter(function (line) { return line !== ""; }), error: null };
    var value;
    try {
        value = JSON.parse(stdout);
    } catch (e) {
        return { value: null, error: "unparseable" };
    }
    if (!shaped(name, value)) return { value: null, error: "unparseable" };
    if (name === "updates") {
        var source = value[0];
        if (source.error !== null) return { value: null, error: clip(source.error) };
        return { value: { count: source.count, packages: source.packages }, error: null };
    }
    return { value: value, error: null };
}

// The missing requirements of a doctor report, the core's first and then
// each plugin's in id order: { owner, ownerName, name, title, purpose,
// optional, package }, `owner` "core" or the plugin id, `name` the command
// or service that Install takes, `ownerName` and `title` their names for a
// person, `package` { manager, name } or null.
function missingRequirements(report) {
    var out = [];
    function add(owner, ownerName, rows) {
        rows.forEach(function (row) {
            if (row.state !== "missing") return;
            out.push({ owner: owner, ownerName: ownerName, name: row.name, title: row.title, purpose: row.purpose, optional: row.optional === true, package: row.package === undefined ? null : row.package });
        });
    }
    add("core", "VGS", report.core);
    Object.keys(report.plugins).sort().forEach(function (id) { add(id, report.names[id], report.plugins[id]); });
    return out;
}

// The catalog rows the engine surveys for Update all. Other global mise
// tools may share a catalog ID but are never part of that operation.
function catalogRows(report) {
    var rows = [];
    TOOL_SECTIONS.forEach(function (section) {
        if (section.key !== "other") rows = rows.concat(report.sections[section.key]);
    });
    return rows;
}

// The installed count includes the other tools too.
function listedRows(report) {
    return catalogRows(report).concat(report.other);
}

function launcherReport(lines) {
    var out = { written: 0, skipped: [] };
    (lines || []).forEach(function (line) {
        var state = /(?:^| )launcher=([^ ]+)/.exec(line);
        var command = /(?:^| )command=([^ ]+)/.exec(line);
        if (state === null || command === null) return;
        if (state[1] === "written") out.written += 1;
        else if (state[1] === "foreign" || state[1] === "shadowed") out.skipped.push({ command: command[1], reason: state[1] });
    });
    return out;
}

// Publish only the tool fields the window reads. Launch decisions use the
// service's raw answers; repeating unused engine metadata and requested
// versions in status grows the reply per catalog row.
function catalogTools(report) {
    function row(r) {
        var out = {};
        ["id", "name", "icon", "brand", "installed", "version", "origin", "package",
            "launcher", "pinned", "rollbackVersion", "latest", "failed", "channels", "actions", "error"].forEach(function (key) {
            if (hasOwn(r, key)) out[key] = r[key];
        });
        return out;
    }
    var sections = {};
    Object.keys(report.sections).forEach(function (key) { sections[key] = report.sections[key].map(row); });
    return { mise: report.mise, sections: sections, other: report.other.map(row) };
}

// The `catalog` status value, everything the window draws: each query's
// answer as { value, error }, null before its first answer. The
// requirements are reduced to the missing ones.
function catalogValue(answers) {
    function pick(name, reduce) {
        if (!hasOwn(answers, name)) return null;
        var a = answers[name];
        return { value: a.value === null ? null : reduce(a.value), error: a.error };
    }
    function same(v) { return v; }
    return {
        tools: pick("catalog", catalogTools),
        requirements: pick("requirements", missingRequirements),
        vgs: pick("vgs", same),
        updates: pick("updates", same),
        latest: pick("latest", same),
        launchers: pick("launchers", launcherReport)
    };
}

// Why query NAME's ANSWER failed, or null: its own error, or for `vgs` the
// error the self-status reports inside an answer that exited 0.
function answerError(name, answer) {
    if (answer.error !== null) return answer.error;
    if (name === "vgs" && answer.value.error !== null) return answer.value.error;
    return null;
}

// The `checks` status: whether every query that answered did so without a
// failure. A published count keeps the value of its query's last answer
// that succeeded, since a status key is never unset. A failure carries the
// one retry instruction the Status section shows, for the failed queries.
function checksValue(answers) {
    var failed = CHECK_QUERIES.filter(function (name) { return hasOwn(answers, name) && answerError(name, answers[name]) !== null; });
    if (failed.length === 0) return { tone: "ok", text: "All checks passed" };
    var network = failed.some(function (name) { return QUERIES[name].network; });
    var local = failed.some(function (name) { return !QUERIES[name].network; });
    return { tone: "warning", text: "Checks failed", hint: network && local ? RETRY_BOTH : network ? RETRY_NETWORK : RETRY_LOCAL };
}

// The status values ANSWERS support now, by key, for Service.qml to
// publish: `catalog` always; `checks` once a query answered; `mise`,
// `installed` and `outdated` from the list and the mise updates;
// `missingRequirements` from the doctor report. A value no answer supports
// yet is left out, so Settings reads it as not reported rather than as a
// guess. A failed list draws a short chip and what failed as the state's
// hint: a chip elides at its column's width, and a hint wraps. The retry
// instruction is the `checks` hint alone.
function statusValues(answers) {
    var out = { catalog: catalogValue(answers) };
    if (CHECK_QUERIES.some(function (name) { return hasOwn(answers, name); })) out.checks = checksValue(answers);
    var tools = answers.catalog;
    if (tools !== undefined) {
        if (tools.value === null) {
            out.mise = { tone: "danger", text: "Check failed", hint: errorMessage(tools.error) };
        } else {
            out.mise = tools.value.mise.present ? { tone: "ok", text: clip(tools.value.mise.version) } : { tone: "warning", text: "Not installed" };
            out.installed = listedRows(tools.value).filter(function (row) { return row.installed === true; }).length;
        }
    }
    var updates = answers.updates;
    if (updates !== undefined && updates.value !== null && typeof updates.value.count === "number") out.outdated = updates.value.count;
    var requirements = answers.requirements;
    if (requirements !== undefined && requirements.value !== null) out.missingRequirements = missingRequirements(requirements.value).length;
    return out;
}

// The TUI runs of the plugin's own scripts that ended since SEEN, as names:
// STATE is `shell.tui.state`, SEEN a map of name to the `endedAt` last
// seen. The first reading, SEEN null, reports none: a run that ended
// before the service started is already in the list the service starts
// with.
function endedSince(seen, state) {
    if (seen === null) return [];
    return Object.keys(state).filter(function (name) {
        var at = state[name].endedAt;
        return at !== null && (!hasOwn(seen, name) || seen[name] !== at);
    });
}

// The `endedAt` of each of the plugin's TUIs in STATE, by name.
function endings(state) {
    var out = {};
    Object.keys(state).forEach(function (name) { out[name] = state[name].endedAt; });
    return out;
}

// The arguments shell.tui.run hands verb VERB's script for ROW: a catalog
// row by id, with --channel CHANNEL for an install on a channel other than
// its default, or an other mise tool by --mise and its key.
function verbArgs(verb, row, channel) {
    if (VERBS.indexOf(verb) === -1) throw new Error("devtools: verb " + JSON.stringify(verb) + " is not one of " + VERBS.join(", "));
    if (row.section === "other") return ["--mise", row.id];
    var args = [row.id];
    if (verb === "install" && channel !== "" && Array.isArray(row.channels) && channel !== row.channels[0]) args.push("--channel", channel);
    return args;
}

// The key of the first listed TUI entry of UPDATE_GROUP, or "".
function updateEntry(entries) {
    for (var i = 0; i < entries.length; i++)
        if (entries[i].group === UPDATE_GROUP) return entries[i].key;
    return "";
}

var ACTION_LABELS = { install: "Install", update: "Update", remove: "Remove", version: "Version", pin: "Keep version", unpin: "Allow updates", rollback: "Roll back" };
// Remove draws in the danger tone, every other action in the accent.
var ACTION_TONES = { install: "accent", update: "accent", remove: "danger" };

function latestFor(row, catalog) {
    if (row.latest !== undefined && row.latest !== null) return row.latest;
    if (catalog !== null && catalog !== undefined && catalog.latest !== null && catalog.latest.value !== null && catalog.latest.value[row.id] !== undefined)
        return catalog.latest.value[row.id];
    return null;
}

function stateText(row, catalog) {
    if (row.failed !== null && row.failed !== undefined) return "Failed";
    if (row.installed === null) return "Could not check";
    if (row.origin === "foreign" || row.origin === "managedBy") return "Installed outside VGS";
    if (row.installed) {
        var latest = latestFor(row, catalog);
        if (row.pinned === true) return latest !== null && latest !== row.version ? "Stays at " + row.version + ", " + latest + " is out" : "Stays at " + row.version;
        if (latest !== null && latest !== row.version) return "Update available";
        if (row.version !== null) return "Installed " + row.version;
        return "Installed";
    }
    if (row.origin === "foreign" || row.origin === "managedBy") return "Installed outside VGS";
    return row.actions.length === 0 ? "Not installed" : "Not installed";
}

function stateChip(row, catalog) {
    if (row.failed !== null && row.failed !== undefined) return { text: "Failed", tone: "danger" };
    if (row.installed === null) return { text: "Could not check", tone: "warning" };
    if (row.origin === "foreign" || row.origin === "managedBy") return { text: "Installed outside VGS", tone: "warning" };
    if (row.installed) {
        if (row.pinned === true) return { text: "Version kept", tone: "warning" };
        if (latestFor(row, catalog) !== null && latestFor(row, catalog) !== row.version) return { text: "Update available", tone: "warning" };
        return { text: "Installed", tone: "success" };
    }
    return { text: "Not installed", tone: row.actions.length === 0 ? "neutral" : "warning" };
}

// One catalog or other-tool ROW as the window draws it: { key, name, icon,
// brand, tile, secondary, chips, channels, actions, lines }. `tile` is
// "brand", "neutral" or "accent"; `chips` { text, tone }; `actions`
// { kind, verb, label, tone }, `tone` a RowAction tone; `channels` the choices a Select offers,
// empty for none. WRITE is the writeLaunchers setting: a foreign launcher
// is named only while VGS would write one.
function toolRow(section, row, write, catalog) {
    var branded = section !== "other" && row.icon !== null && row.brand !== null;
    var out = {
        key: section + "/" + row.id,
        section: section,
        id: row.id,
        name: section === "other" ? row.id : row.name,
        icon: branded ? row.icon : sectionOf(section).icon,
        brand: branded ? row.brand : "",
        tile: branded ? "brand" : "neutral",
        secondary: "",
        chips: [],
        channels: [],
        actions: [],
        lines: []
    };
    if (row.failed !== null && row.failed !== undefined) {
        out.secondary = "Failed";
        out.chips.push(stateChip(row, catalog));
        out.lines.push(row.failed.line);
    } else if (row.installed === null) {
        out.secondary = "Not known";
        out.chips.push(stateChip(row, catalog));
        out.lines.push(errorText(row.error));
    } else if (row.installed) {
        var latest = latestFor(row, catalog);
        out.secondary = row.version === null ? "Installed" : row.version;
        if (row.pinned === true && latest !== null && latest !== row.version) out.secondary = "Stays at " + row.version + ", " + latest + " is out";
        else if (latest !== null && latest !== row.version) out.secondary += " · " + latest + " available";
        if (row.origin === "foreign") out.secondary += " · outside VGS";
        if (row.origin === "managedBy") out.secondary += " · From the package " + row.package;
        out.chips.push(stateChip(row, catalog));
    } else {
        out.secondary = row.actions.length === 0 ? "Not installed · Not available for this computer" : "Not installed";
        out.chips.push(stateChip(row, catalog));
    }
    if (write && row.launcher === "foreign") out.lines.push("Another program owns this command.");
    if (section !== "other" && Array.isArray(row.channels) && row.channels.length > 1 && row.actions.indexOf("install") !== -1) out.channels = row.channels;
    ["install", "update", "remove"].forEach(function (verb) {
        if (row.actions.indexOf(verb) !== -1) out.actions.push({ kind: "verb", verb: verb, label: ACTION_LABELS[verb], tone: ACTION_TONES[verb] });
    });
    if (row.installed === true && row.origin === "mise") {
        out.actions.push({ kind: "verb", verb: "version", label: "Version", tone: "accent" });
        out.actions.push({ kind: "verb", verb: row.pinned === true ? "unpin" : "pin", label: row.pinned === true ? "Allow updates" : "Keep version", tone: "accent" });
        if (row.rollbackVersion !== null && row.rollbackVersion !== undefined) out.actions.push({ kind: "verb", verb: "rollback", label: "Roll back", tone: "accent" });
    }
    if (row.failed !== null && row.failed !== undefined && row.actions.indexOf("install") !== -1)
        out.actions.unshift({ kind: "verb", verb: "install", label: "Retry", tone: "accent" });
    return out;
}

// The VGS row: the install method and version from the self-status ANSWER,
// with an Update action while it is behind and ENTRY, the Update group's
// first TUI key, is listed.
function vgsRow(answer, entry) {
    var out = { key: "vgs/self", section: "vgs", id: "self", name: "VGS", icon: "layers", brand: "", tile: "accent", secondary: "", chips: [], channels: [], actions: [], lines: [], networkRetry: answer !== null && (answer.value === null || answer.value.error !== null) };
    if (answer === null) {
        out.secondary = "Checking";
        return out;
    }
    if (answer.value === null) {
        out.chips.push({ text: "Version unavailable", tone: "danger" });
        out.lines.push(errorText(answer.error, "vgs"));
        return out;
    }
    var s = answer.value;
    var method = s.method === null ? "Installed in an unknown way" : hasOwn(METHOD_LABELS, s.method) ? METHOD_LABELS[s.method] : s.method;
    if (s.method === "package" && s.package !== null) method = "From the package " + s.package;
    out.secondary = (s.current !== null ? s.current : s.version) + " · " + method;
    if (s.behind === true) {
        out.chips.push({ text: s.latest === null ? "Update available" : "Update to " + s.latest, tone: "warning" });
        if (entry !== "") out.actions.push({ kind: "entry", verb: entry, label: "Update", tone: "accent" });
        else out.lines.push("Turn on Updates in [Plugins](page:vgs.updates) to update VGS here.");
    } else if (s.behind === false) {
        out.chips.push({ text: "Up to date", tone: "success" });
    } else {
        out.chips.push({ text: "Update unavailable", tone: "neutral" });
    }
    if (s.error !== null) out.lines.push(errorText(s.error, "vgs"));
    return out;
}

// One missing requirement as a row, with Install when this system has a
// package for it: the core's requirement notice for its owner and name,
// through the `doctor` capability.
function requirementRow(requirement, index) {
    var out = {
        key: "vgs/requirement/" + index + "/" + requirement.owner + "/" + requirement.name,
        section: "vgs",
        id: requirement.name,
        name: requirement.title,
        icon: "package",
        brand: "",
        tile: "neutral",
        secondary: requirement.ownerName + " · " + requirement.purpose,
        chips: [{ text: "Not installed", tone: requirement.optional ? "neutral" : "warning" }],
        channels: [],
        actions: [],
        lines: [],
        requirement: requirement
    };
    if (requirement.optional) out.chips.push({ text: "Optional", tone: "neutral" });
    if (requirement.package === null) out.lines.push("VGS cannot install this tool on this system.");
    else out.actions.push({ kind: "doctor", verb: "", label: "Install", tone: "accent" });
    return out;
}

// Every section the window draws from CATALOG, the published `catalog`
// value, or [] before the service published one: { key, title,
// description, rows, lines }. ENTRY is the Update group's first TUI key, ""
// for none; WRITE the writeLaunchers setting. A query that failed puts its
// error under the section it feeds.
function sections(catalog, entry, write) {
    if (catalog === null || catalog === undefined) return [];
    var vgs = { key: VGS_SECTION.key, title: VGS_SECTION.title, description: "", rows: [vgsRow(catalog.vgs, entry)], lines: [] };
    var req = catalog.requirements;
    if (req !== null && req.value === null) vgs.lines.push(errorText(req.error));
    else if (req !== null && req.value.length === 0) vgs.lines.push("All required tools are installed");
    else if (req !== null) vgs.rows = vgs.rows.concat(req.value.map(requirementRow));
    var out = [vgs];
    var tools = catalog.tools;
    TOOL_SECTIONS.forEach(function (section) {
        var drawn = { key: section.key, title: section.title, description: section.description, rows: [], lines: [] };
        if (tools === null) drawn.lines.push("Loading");
        else if (tools.value === null) drawn.lines.push(errorText(tools.error));
        else drawn.rows = (section.key === "other" ? tools.value.other : tools.value.sections[section.key]).map(function (row) { return toolRow(section.key, row, write, catalog); });
        if (drawn.rows.length > 0 || drawn.lines.length > 0) out.push(drawn);
    });
    return out;
}

// The window's summary line from CATALOG: what mise reports, how many tools
// are installed and how many Update all can act on.
function summary(catalog) {
    if (catalog === null || catalog === undefined || catalog.tools === null) return "Loading the tools";
    var parts = [];
    var tools = catalog.tools.value;
    if (tools === null) return "The tool list failed";
    parts.push(tools.mise.present ? "mise " + tools.mise.version : "mise is not installed");
    parts.push(listedRows(tools).filter(function (row) { return row.installed === true; }).length + " installed");
    if (catalog.latest === null || catalog.latest === undefined) return parts.join(" · ");
    if (catalog.latest.value === null) parts.push("Update check failed");
    else {
        var count = updateAllCount(catalog);
        parts.push(count + (count === 1 ? " update" : " updates"));
    }
    return parts.join(" · ");
}

var RUN_LABELS = { install: "An install", update: "An update", remove: "A removal" };

// One line per TUI of the plugin whose run is live in STATE,
// `shell.tui.state`, in RUN_LABELS order.
function runningLines(state) {
    return Object.keys(RUN_LABELS).filter(function (name) {
        return hasOwn(state, name) && state[name].running === true;
    }).map(function (name) {
        return RUN_LABELS[name] + " is running. The list updates when it ends.";
    });
}

function printableAlias(value) {
    return typeof value === "string" && value !== "" && /^[^\x00-\x1f\x7f]+$/.test(value);
}

function aliasesFor(row) {
    var seen = {};
    var out = [];
    [row.command, row.id].forEach(function (value) {
        if (!printableAlias(value) || seen[value]) return;
        seen[value] = true;
        out.push(value);
    });
    return out;
}

// scripts/test-devtools-view.js computes the worst-case status payload from
// the real catalog and holds it at 47135 bytes (VGS-2615), below
// PluginLogic.STATUS_MAX_BYTES, 64 KiB. Keep launcher rows compact:
// ids, labels, icons, one state line and search aliases only.
function launcherRows(report, show, catalog) {
    if (!show || report === null || report === undefined) return [];
    var rows = [];
    TOOL_SECTIONS.forEach(function (section) {
        if (section.key === "other") return;
        var listed = report.sections[section.key] || [];
        if (listed.length === 0) return;
        rows.push({ id: section.key, label: section.title, icon: section.icon, menu: true });
        listed.forEach(function (row) {
            rows.push({ id: section.key + "." + row.id, label: row.name, icon: row.icon || section.icon,
                description: stateText(row, catalog || null), aliases: aliasesFor(row) });
        });
    });
    return rows;
}

function launcherRowById(report, id) {
    if (report === null || report === undefined || typeof id !== "string") return null;
    var dot = id.indexOf(".");
    if (dot <= 0) return null;
    var section = id.slice(0, dot);
    var rowId = id.slice(dot + 1);
    var rows = report.sections[section];
    if (!Array.isArray(rows)) return null;
    for (var i = 0; i < rows.length; i++)
        if (rows[i].id === rowId) return rows[i];
    return null;
}

function rowLaunchArgv(row, section) {
    var launch = Array.isArray(row.launch) ? row.launch : row.command ? [row.command] : [];
    if (launch.length === 0) return null;
    return row.kind === "gui" && section !== "terminals" ? launch : ["xdg-terminal-exec"].concat(launch);
}

function catalogPayload(row) {
    return JSON.stringify({ row: row.section + "/" + row.id });
}

function launchDecision(report, id) {
    var row = launcherRowById(report, id);
    if (row === null) return { kind: "window", payload: "{}" };
    var argv = rowLaunchArgv(row, id.slice(0, id.indexOf(".")));
    if (argv === null) return { kind: "window", payload: catalogPayload(row) };
    if (row.installed === true || row.origin === "foreign" || row.origin === "managedBy") return { kind: "run", argv: argv };
    if (row.installed === false && row.actions.indexOf("install") !== -1) return { kind: "install", id: row.id };
    return { kind: "window", payload: catalogPayload(row) };
}

function launchAfterInstall(report, id) {
    var row = launcherRowById(report, id);
    if (row === null) return { kind: "window", payload: "{}" };
    var argv = rowLaunchArgv(row, id.slice(0, id.indexOf(".")));
    return argv === null ? { kind: "window", payload: catalogPayload(row) } : { kind: "run", argv: argv };
}

function filteredSections(sections, query, filter) {
    var needle = String(query || "").toLowerCase();
    return sections.map(function (section) {
        var next = Object.assign({}, section);
        next.rows = section.rows.filter(function (row) {
            var state = row.chips.length > 0 ? row.chips[0].text : "";
            var matchesFilter = filter === "All" || (filter === "Installed" && (state === "Installed" || state === "Version kept" || state === "Installed outside VGS"))
                || (filter === "Updates" && state === "Update available")
                || (filter === "Not installed" && state === "Not installed");
            if (!matchesFilter) return false;
            if (needle === "") return true;
            return row.name.toLowerCase().indexOf(needle) !== -1 || (row.id || "").toLowerCase().indexOf(needle) !== -1;
        });
        return next;
    }).filter(function (section) { return section.key === "vgs" || section.rows.length > 0 || section.lines.length > 0; });
}

function updateAllCount(catalog) {
    if (catalog === null || catalog === undefined || catalog.tools === null || catalog.tools.value === null) return 0;
    if (catalog.latest === null || catalog.latest === undefined || catalog.latest.value === null) return 0;
    // bin/devtools updateAll uses the fresh latestMap keyed by catalog ID.
    // mise decides which versions are newer. Only equality matters here.
    var latest = catalog.latest.value;
    return catalogRows(catalog.tools.value).filter(function (row) {
        var version = latest[row.id];
        return row.installed === true && row.actions.indexOf("update") !== -1 && row.pinned !== true
            && typeof row.version === "string" && row.version !== ""
            && typeof version === "string" && version !== "" && version !== row.version;
    }).length;
}

function writeReportLine(catalog) {
    if (catalog === null || catalog === undefined || catalog.launchers === null || catalog.launchers.value === null) return "";
    var report = catalog.launchers.value;
    var skipped = report.skipped.map(function (row) { return row.command + " " + row.reason; });
    var text = report.written + (report.written === 1 ? " command added" : " commands added");
    if (skipped.length > 0) text += "; skipped " + skipped.join(", ");
    return text;
}

// Plugins.writeSetting and Config.writeUser produce configuration refusals.
var SETTING_ERRORS = [
    [/^refused: user-config=pending(?: |$)/, "VGS is loading your settings. Try again shortly."],
    [/^refused: user-config=(?:unparseable|unreadable|malformed)(?: |$)/, "VGS could not read your settings. Close Dev Tools and open it again to retry."],
    [/^refused: setting=|^unknown:/, "VGS could not change this setting. Close Dev Tools and open it again to retry."]
];

// The line the window shows for REPLY in its action or setting context:
// none for `ok`, and none for a TUI's `busy`, whose live window is raised.
function replyLine(reply, context) {
    if (reply === "ok") return "";
    if (context === "setting") {
        for (var i = 0; i < SETTING_ERRORS.length; i++)
            if (SETTING_ERRORS[i][0].test(String(reply))) return SETTING_ERRORS[i][1];
        return "VGS could not save this change. Try again.";
    }
    if (/^refused: tui=\S+ reason=busy$/.test(reply)) return "";
    if (/reason=launcher-missing/.test(reply)) return "The setup window could not open. VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it.";
    if (/reason=resting/.test(reply)) return "The install request is paused. Try again later.";
    if (/notices=full/.test(reply)) return "Too many install requests are waiting. Try again later.";
    return "VGS could not open this action. Try again.";
}

// The owners and commands of MISSING, the `doctor` capability's `missing`,
// as one comparable text: a change is a scan that found another set.
function missingKey(missing) {
    return JSON.stringify(Object.keys(missing).sort().map(function (owner) { return [owner, missing[owner]]; }));
}
