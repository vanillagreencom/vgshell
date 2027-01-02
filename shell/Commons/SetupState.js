.pragma library

// The one judge of what a plugin page and a plugin's own view say of its
// setup: what each step reads, the actions it offers, and the rows of
// Needs attention (setupProblems).

var CHECKING_LINE = "Checking…";
// The group of the problems at the top of Settings, and the key a page
// reference names it by. No schema or status key starts with a capital.
var ATTENTION_TITLE = "Needs attention";
var ATTENTION_KEY = "Attention";
// The names a setting's `blockedBySetup` gives the two tool groups
// (PluginLogic.schemaError).
var TOOL_KEYS = Object.freeze({ required: "required-tools", optional: "optional-tools" });

// The key a page reference names requirement NAME's own row by. A status
// key holds no colon (PluginLogic.STATUS_KEY_PATTERN), so a tool and a
// step of one name keep their rows apart.
function toolKey(name) { return "tool:" + name; }

function isStep(entry) { return entry.setup !== ""; }
function requirementApplies(row) { return row.state !== "present"; }
function installable(row) { return requirementApplies(row) && row.state !== "unavailable-architecture"; }
function passiveTools(requirements) { return requirements.filter(row => !row.requestOnly); }
function toolGroup(requirements, optional) { return passiveTools(requirements).filter(row => row.optional === optional); }
function toolReading(rows) {
    return rows.some(installable) ? "todo" : rows.some(requirementApplies) ? "unavailable" : "done";
}
function toolsText(rows) {
    return rows.filter(requirementApplies).map(row => row.title + (row.state === "unavailable-architecture" ? ": " + row.reason
        : row.state === "outdated" ? " (outdated)" : " (missing)")).join(", ");
}

function waitsOnTools(entry) {
    return entry.report === "reported" && entry.type === "state" && entry.value.action === "tools";
}
function blockedTools(entry, requirements) {
    if (!waitsOnTools(entry)) return null;
    const tools = passiveTools(requirements);
    return toolReading(tools) === "unavailable" ? tools : null;
}

// What step ENTRY reads for LIFECYCLE and REQUIREMENTS: `done`, `todo`,
// `unavailable`, which offers the user nothing now, or `checking`, which
// ends by itself. A step its running plugin has not published yet is
// still checked.
function stepReading(entry, lifecycle, requirements) {
    // A cached report can outlive a service's slot during a lending change.
    if (lifecycle.enabled) {
        if (lifecycle.startState === "failed") return "unavailable";
        if (lifecycle.startState === "starting" || entry.report !== "reported") return "checking";
    }
    if (entry.report === "reported" && entry.tone === "success") return "done";
    if (entry.report === "reported" && entry.type === "state") {
        if (entry.value.available === false || blockedTools(entry, requirements) !== null) return "unavailable";
        if (entry.value.pending === true) return "checking";
    }
    return "todo";
}

// General diagnostic styling does not decide the status service's lifecycle.
function problemTone(errors) {
    return errors.some(line => line.startsWith("build failed: ") || line.startsWith("refused: ")) ? "danger" : "warning";
}

function explanation(entry, lifecycle, requirements, reading) {
    if (reading === "unavailable" && lifecycle.startState === "failed") return lifecycle.failureExplanation;
    if (reading === "checking" || entry.report !== "reported") return CHECKING_LINE;
    const tools = blockedTools(entry, requirements);
    if (tools !== null) return toolsText(tools);
    return entry.hint || (entry.type === "state" ? entry.value.text : "");
}

// One hint of PARTS, what a line reads under its value, by the copy rule
// (docs/architecture/design-system.md § Copy): a part alone reads as
// written, a declared hint the manifest judge holds to that rule or one
// sentence of the page's own, which ends with no full stop; of two or
// more, each part that ends with no mark of its own ends with a full stop.
function hintOf(parts) {
    const shown = parts.filter(part => part !== "");
    return shown.length === 1 ? shown[0] : shown.map(part => /[.?!]$/.test(part) ? part : part + ".").join(" ");
}

// A line action: { kind, key, name, label, tone, icon, enabled, reason },
// with the fields its KIND's route reads. `icon` is the mark a danger
// action leads with, "" for the trash mark (RowAction `markName`). KIND is
// the route its host takes: `status`, the entry's own action, which also
// opens a TUI, so its refusal and the successful retry belong to the same
// entry; `tui`, a listed screen; `install`, the install question for
// `commands`; `retry`, a failed install run again as it ran, for
// `commands`; `row`, the action `name` of the list row `row`; and `show`,
// the row of the page that holds the fix, at the tab `tab`.
function lineButton(kind, key, label, more = {}) {
    return Object.assign({ kind: kind, key: key, name: "", label: label, tone: "", icon: "", enabled: true, reason: "" }, more);
}
function installButton(rows) {
    const commands = rows.filter(installable).map(row => row.name);
    const updates = rows.filter(installable).every(row => row.state === "outdated");
    return lineButton("install", "install " + commands.join(" "), updates ? "Update" : "Install", { commands: commands });
}
function retryButton(rows) {
    const commands = rows.filter(installable).map(row => row.name);
    return lineButton("retry", "retry " + commands.join(" "), "Try again", { commands: commands });
}
// The action ENTRY's line offers while its plugin runs, or null. A
// required step whose value names `action: "tools"`
// (PluginLogic.STATUS_TOOLS_ACTION), which a missing or outdated tool
// blocks, required or optional, offers the install of REQUIREMENTS'
// lacking tools: the value names no tool, and its writer names `tools` only
// while a tool the step waits on is lacking. An extra offers none, since
// each tool it lacks has its own row beside it.
function stepButton(entry, requirements) {
    if (waitsOnTools(entry)) {
        if (entry.setup === "optional") return null;
        const tools = passiveTools(requirements);
        return toolReading(tools) === "todo" ? installButton(tools) : null;
    }
    if (entry.action === null || !entry.action.offered) return null;
    return lineButton("status", entry.key + " " + entry.action.label, entry.action.label, { name: entry.action.tui, tone: entry.action.tone, icon: entry.action.icon });
}
function asideButton(entry) {
    if (entry.aside === null || !entry.aside.offered) return null;
    return lineButton("tui", entry.key + " " + entry.aside.label, entry.aside.label, { name: entry.aside.tui, tone: entry.aside.tone, icon: entry.aside.icon });
}

// NAMES as one list in plain words: "a", "a and b", "a, b and c".
function namesText(names) {
    return names.length < 2 ? names.join("") : names.slice(0, -1).join(", ") + " and " + names[names.length - 1];
}
// What failed, in plain words, of FAILURE, the `manager` capability's
// installFailures entry: the package step and its packages, never its
// command line (D061).
var FAILURE_VERBS = { install: "Installing", update: "Updating" };
function failureText(failure) {
    const step = FAILURE_VERBS[failure.action] + " " + namesText(failure.packages);
    if (failure.run === null) return step + " could not start. VGS could not open the setup window.";
    return step + " did not finish" + (failure.lines.length === 0 ? ". VGS could not tell why." : "");
}
// Whether FAILURE, a failed install or null, held requirement ROW: a
// missing or outdated one whose package for FAILURE's manager is among its
// packages, as PackageManagers.installGroups names it.
function failedBy(row, failure) {
    return failure !== null && requirementApplies(row) && Object.prototype.hasOwnProperty.call(row.packages, failure.manager)
        && failure.packages.indexOf(row.packages[failure.manager]) !== -1;
}

// The rows of Needs attention, in drawn order, of a plugin's STATUS rows
// (PluginLogic.statusRows), its REQUIREMENTS, its LIFECYCLE and
// INSTALL_FAILURE, its failed install or null: the failed ones, then those
// only the user can finish, then those that wait. Each is { key, slot,
// kind, label, text, lines, output, link, checking, buttons, disabled }. KEY is
// the page reference's key of its row and KIND `failed`, `todo` or
// `waiting`; a waiting row counts nowhere (attentionCount). TEXT is why,
// LINES what the state adds to it and OUTPUT the last lines of the failed
// install, on the first tool that failed alone; LINK names the words of
// TEXT that open an address, { text, url } or null. BUTTONS are its line
// actions, none while it waits; DISABLED is the label of the action a
// waiting step offers later, "" for none. A plugin that is off has none.
// The tools come first, since a step can need one, and one question
// installs every required tool that is missing. An optional tool is never
// a problem, and an optional step only once it failed after the user added
// it: its own row on Settings holds each.
var KINDS = ["failed", "todo", "waiting"];
function setupProblems(status, requirements, lifecycle, installFailure = null) {
    if (!lifecycle.enabled) return [];
    const found = toolProblems(toolGroup(requirements, false), installFailure)
        .concat(stepProblems(status, requirements, lifecycle), listProblems(status));
    return KINDS.reduce((rows, kind) => rows.concat(found.filter(row => row.kind === kind)), []);
}
function problem(key, slot, kind, label, text, more) {
    return Object.assign({ key: key, slot: slot, kind: kind, label: label, text: text, lines: [], output: [], link: null, checking: false, buttons: [], disabled: "" }, more);
}
function toolProblems(tools, installFailure) {
    let output = installFailure === null ? [] : installFailure.lines;
    return tools.filter(requirementApplies).map(row => {
        const key = toolKey(row.name);
        if (!installable(row)) return problem(key, key, "waiting", row.title, row.reason);
        if (!failedBy(row, installFailure)) return problem(key, key, "todo", row.title, row.purpose, { buttons: [installButton(tools)] });
        const lines = output;
        output = [];
        return problem(key, key, "failed", row.title, failureText(installFailure), { output: lines.slice(), buttons: [retryButton(tools)] });
    });
}
function stepProblems(status, requirements, lifecycle) {
    const toolsLack = toolReading(toolGroup(requirements, false)) === "todo";
    return status.filter(isStep).reduce((rows, entry) => {
        const reading = stepReading(entry, lifecycle, requirements);
        const running = lifecycle.startState === "running";
        const failed = running && entry.report === "reported" && entry.tone === "danger";
        if (!failed && (entry.setup === "optional" || reading === "done")) return rows;
        // A step a missing required tool blocks waits for that tool's row.
        const waits = !failed && (reading !== "todo" || waitsOnTools(entry) && toolsLack);
        const text = explanation(entry, lifecycle, requirements, reading);
        const state = entry.report === "reported" && entry.type === "state" ? entry.value : null;
        rows.push(problem(entry.key, entry.key, failed ? "failed" : waits ? "waiting" : "todo", entry.label,
            failed && state !== null && state.text !== text ? hintOf([state.text, text]) : text, {
                lines: running && state !== null && state.lines !== undefined ? state.lines : [],
                link: entry.hint === text ? entry.link : null,
                checking: reading === "checking",
                buttons: waits ? [] : [stepButton(entry, requirements), asideButton(entry)].filter(button => button !== null),
                disabled: waits && entry.action !== null ? entry.action.label : ""
            }));
        return rows;
    }, []);
}
// The rows of each list on Settings whose state has the danger tone, such
// as a refused key. The fix is the list's own action, so there is one route
// to it: the row's first action that removes nothing and asks nothing,
// else the list itself, shown. A stored key's own danger is one another
// account can read (PluginLogic.STATUS_PRESENCE_TONES), whose masked field
// replaces it.
var UNSAFE_KEY = "Other users can read this key";
function listProblems(status) {
    const show = entry => lineButton("show", "show " + entry.key, "Show", { tab: "Settings/" + entry.key });
    return status.filter(entry => entry.report === "reported").reduce((rows, entry) => {
        if (entry.placement === "rows" && entry.settings) entry.value.filter(row => row.tone === "danger").forEach(row => {
            const fix = row.actions.find(action => action.tone !== "danger" && !action.confirm);
            rows.push(problem(entry.key, entry.key + "/" + row.id, "failed", row.label, hintOf([row.state, row.secondary]),
                { buttons: [fix === undefined ? show(entry) : lineButton("row", entry.key + " " + row.id + " " + fix.name, fix.label, { name: fix.name, row: row.id })] }));
        });
        if (entry.placement === "settings") entry.value.filter(item => item.tone === "danger").forEach(item => {
            rows.push(problem(entry.key, entry.key + "/" + item.label, "failed", item.label, UNSAFE_KEY,
                { account: item.secret, buttons: [show(entry)] }));
        });
        return rows;
    }, []);
}

// How many of PROBLEMS, setupProblems' rows, need the user, and the tone
// their count draws in.
function attentionCount(problems) { return problems.filter(row => row.kind !== "waiting").length; }
function attentionTone(problems) { return problems.some(row => row.kind === "failed") ? "danger" : "warning"; }

// The account id can outlive a renamed label. A presence list with no
// account ids can identify only the list itself in the state file.
function failureId(row) {
    return row.account === undefined ? row.slot : row.key + "/" + row.account;
}

// A failure belongs to one plugin and one problem slot. A list can publish
// only some of its rows, so only a reading of the same row can clear it.
// A missing tool waiting for a retry still lacks a successful reading.
function finishedSlots(status, requirements, lifecycle) {
    const slots = toolGroup(requirements, false).filter(row => row.state === "present").map(row => toolKey(row.name));
    if (lifecycle.startState !== "running") return slots;
    for (const entry of status) {
        if (entry.report !== "reported") continue;
        if (isStep(entry) && stepReading(entry, lifecycle, requirements) === "done") slots.push(entry.key);
        if (entry.placement === "rows" && entry.settings)
            for (const row of entry.value) if (row.tone === "success") slots.push(entry.key + "/" + row.id);
        if (entry.placement === "settings")
            for (const item of entry.value) if (item.tone === "success") slots.push(entry.key + "/" + item.secret);
    }
    return slots;
}

// Null is the first reading on a new installation. A restart supplies the
// saved slots, including those whose service has yet to publish again.
function failureUpdate(id, previous, status, requirements, lifecycle, installFailure, initial, plain) {
    if (!lifecycle.enabled) return { slots: [], notice: null, recorded: [] };
    const finished = finishedSlots(status, requirements, lifecycle);
    const failures = setupProblems(lifecycle.startState === "running" ? status : [], requirements, lifecycle, installFailure)
        .filter(row => row.kind === "failed" && !row.checking);
    const slots = (previous || []).filter(slot => !finished.includes(slot));
    for (const row of failures) if (!slots.includes(failureId(row))) slots.push(failureId(row));
    const fresh = previous === null ? [] : failures.filter(row => !previous.includes(failureId(row)) && !initial.includes(row.key));
    const notice = fresh.length === 0 ? null : failureNotice(id, fresh, plain);
    // A busy sender has yet to accept these slots. Keep the earlier failures
    // and the silent baseline, so the next check can retry from live rows.
    const recorded = fresh.length === 0 ? slots : slots.filter(slot => !fresh.some(row => failureId(row) === slot));
    return { slots: slots.sort(), notice: notice, recorded: recorded };
}

function failureNotice(id, rows, plain) {
    const key = rows.length === 1 ? rows[0].key : ATTENTION_KEY;
    const link = "[Open Settings](page:" + id + "/Settings/" + key + ")";
    const reasons = rows.map(row => plain(row.label + ": " + row.text)).join("\n");
    // PluginLogic.NOTIFY_MESSAGE_MAX. Keep the link whole even for a long
    // list of failures. The first reference always belongs to this notice.
    const limit = 600 - link.length - 1;
    return { tone: "danger", message: link + "\n" + (reasons.length <= limit ? reasons : reasons.slice(0, limit - 1) + "…") };
}

// What blocks a setting whose `blockedBySetup` names KEYS, or null. Each
// blocker the user can act on links its row on Settings, a missing
// required tool the group that lists them all.
function block(pluginId, keys, status, requirements, lifecycle) {
    if (!lifecycle.enabled || keys === undefined || keys.length === 0) return null;
    const blockers = [];
    for (const key of keys) {
        const optional = key === TOOL_KEYS.optional;
        const tools = optional || key === TOOL_KEYS.required;
        const entry = tools ? null : status.find(row => row.key === key && isStep(row));
        if (!tools && entry === undefined) continue;
        const rows = tools ? toolGroup(requirements, optional) : [];
        const state = tools ? toolReading(rows) : stepReading(entry, lifecycle, requirements);
        if (state === "done") continue;
        const target = !tools ? key : optional && state === "todo" ? toolKey(rows.find(installable).name) : ATTENTION_KEY;
        blockers.push({ key: key, state: state, label: tools ? optional ? "Optional tools" : "Tools" : entry.label,
            explanation: tools ? toolsText(rows) : explanation(entry, lifecycle, requirements, state),
            pageReference: state === "todo" ? { page: pluginId, tab: "Settings/" + target } : null });
    }
    return blockers.length === 0 ? null : blockers;
}
