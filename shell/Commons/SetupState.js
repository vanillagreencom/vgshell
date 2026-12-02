.pragma library

var CHECKING_LINE = "Checking…";
var TOOL_KEYS = Object.freeze({ required: "required-tools", optional: "optional-tools" });
function isToolKey(key) { return key === TOOL_KEYS.required || key === TOOL_KEYS.optional; }

function declaresStep(entry) { return entry.placement === "setup"; }
function requirementApplies(row) { return row.state !== "present"; }
function passiveTools(requirements) { return requirements.filter(row => !row.requestOnly); }
function toolGroup(requirements, optional) { return passiveTools(requirements).filter(row => row.optional === optional); }
function toolReading(rows) {
    return rows.some(row => requirementApplies(row) && row.state !== "unavailable-architecture") ? "todo"
        : rows.some(requirementApplies) ? "unavailable" : "done";
}
function toolsLabel(optional) { return optional ? "Optional tools" : "Tools"; }
function toolsText(rows) {
    return rows.filter(requirementApplies).map(row => row.title + (row.state === "unavailable-architecture" ? ": " + row.reason
        : row.state === "outdated" ? " (outdated)" : " (missing)")).join(", ");
}

function blockedTools(entry, requirements) {
    if (entry.report !== "reported" || entry.type !== "state" || entry.value.action !== "tools") return null;
    const tools = passiveTools(requirements);
    return toolReading(tools) === "unavailable" ? tools : null;
}

function stepReading(entry, lifecycle, requirements) {
    // A cached report can outlive a service's slot during a lending change.
    if (lifecycle.enabled && !isToolKey(entry.key)) {
        if (lifecycle.startState === "failed") return "unavailable";
        if (lifecycle.startState === "starting") return "checking";
    }
    if (entry.report === "reported" && entry.tone === "success") return "done";
    if (entry.report === "reported" && entry.type === "state") {
        if (entry.value.available === false || blockedTools(entry, requirements) !== null) return "unavailable";
        if (entry.value.pending === true) return "checking";
    }
    return "todo";
}

function setupNeeds(status, requirements, lifecycle) {
    return lifecycle.enabled && (toolReading(toolGroup(requirements, false)) === "todo"
        || status.some(entry => declaresStep(entry) && entry.setup !== "optional" && stepReading(entry, lifecycle, requirements) === "todo"));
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

function block(pluginId, keys, status, requirements, lifecycle) {
    if (!lifecycle.enabled || keys === undefined || keys.length === 0) return null;
    const blockers = [];
    for (const key of keys) {
        const optional = key === TOOL_KEYS.optional;
        const tools = isToolKey(key);
        const entry = tools ? null : status.find(row => row.key === key && declaresStep(row));
        if (!tools && entry === undefined) continue;
        const rows = tools ? toolGroup(requirements, optional) : [];
        const state = tools ? toolReading(rows) : stepReading(entry, lifecycle, requirements);
        if (state === "done") continue;
        blockers.push({ key: key, state: state, label: tools ? toolsLabel(optional) : entry.label,
            explanation: tools ? toolsText(rows) : explanation(entry, lifecycle, requirements, state),
            pageReference: state === "todo" ? { page: pluginId, tab: "Setup/" + key } : null });
    }
    return blockers.length === 0 ? null : blockers;
}
