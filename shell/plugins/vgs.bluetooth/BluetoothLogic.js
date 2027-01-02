.pragma library

// Pure decisions for vgs.bluetooth: what rfkill reports, what the power
// switch and the bar icon show, the power operation, the discovery leases,
// the pairing steps, the pairing dialog's prompts, the device rows and the
// link to connected AirPods. QML owns the processes, the timers and the Quickshell Bluetooth objects, and
// runs each effect these return.
//
// Power is one operation in which the rfkill soft block is the state:
// BlueZ never keeps an
// adapter's Powered across a boot, and systemd-rfkill keeps the block.
// On unblocks, then waits POWER_WAIT_MS for any adapter to report powered,
// then sets each adapter's Powered itself and waits again, then fails. Off
// blocks every Bluetooth radio at once. A failure lasts until what was
// asked for is observed, or until the next press.
//
var POWER_WAIT_MS = 2000;
// How long a Pair call that ended without the device reading paired, and
// with no agent prompt open, waits for the Paired change before it counts
// as failed. BlueZ answers Pair and emits the Paired change separately
// (g_dbus_emit_property_changed queues the change), so the two can arrive
// in either order.
var PAIR_SETTLE_MS = 2000;
// How long a pairing's result line shows before the pairing goes back to
// idle and the line clears: the device's row is the lasting status, and a
// line that stays reads as the current state. A failed line holds twice as
// long because it is up to three times the words and names the next step.
// No failure stays for a retry: every retry is the row's Pair action, which
// stays while the device is listed, and no failed line holds anything the
// retry needs. Both are several times the reading time of their longest
// line at 238 words a minute, the mean silent reading rate in Brysbaert,
// "How many words do we read per minute?", Journal of Memory and Language
// 109 (2019): about 1.3 s for the 5 words of "Paired with MX Master 4" and
// 4 s for the 16 words of its not-paired line.
var PAIR_DONE_SHOWN_MS = 5000;
var PAIR_FAILED_SHOWN_MS = 10000;
// BlueZ's longest name, 248 bytes (Core Specification, Vol 3, Part C,
// 3.2.2).
var ALIAS_MAX_BYTES = 248;

// The Lucide icon of each BlueZ device Icon name, the freedesktop names
// BlueZ derives from the device class (src/eir.c, class_to_icon).
var DEVICE_ICONS = {
    "audio-card": "speaker",
    "audio-headphones": "headphones",
    "audio-headset": "headphones",
    "camera-photo": "camera",
    "camera-video": "camera",
    "computer": "laptop",
    "input-gaming": "gamepad-2",
    "input-keyboard": "keyboard",
    "input-mouse": "mouse",
    "input-tablet": "pen-tool",
    "modem": "radio",
    "multimedia-player": "music",
    "network-wireless": "wifi",
    "phone": "smartphone",
    "printer": "printer",
    "scanner": "printer",
    "video-display": "monitor"
};

// --- rfkill ---------------------------------------------------------------

// The Bluetooth radios of one `rfkill -J` run: util-linux prints
// {"rfkilldevices": [{ id, type, device, soft, hard }]} with "blocked" or
// "unblocked". Answers { state: "read", radios, soft, hard }, soft or hard
// true when any Bluetooth radio holds that block, or { state: "failed",
// reason } for a run that failed or printed something else.
function rfkillReading(code, stdout) {
    if (code !== 0) return { state: "failed", reason: "exit=" + code };
    var doc;
    try {
        doc = JSON.parse(stdout);
    } catch (e) {
        return { state: "failed", reason: "unparsable" };
    }
    var rows = doc !== null && typeof doc === "object" ? doc.rfkilldevices : undefined;
    if (!Array.isArray(rows)) return { state: "failed", reason: "shape" };
    var radios = 0, soft = false, hard = false;
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row === null || typeof row !== "object" || row.type !== "bluetooth") continue;
        if (!isBlockValue(row.soft) || !isBlockValue(row.hard)) return { state: "failed", reason: "shape" };
        radios += 1;
        soft = soft || row.soft === "blocked";
        hard = hard || row.hard === "blocked";
    }
    return { state: "read", radios: radios, soft: soft, hard: hard };
}

function isBlockValue(value) { return value === "blocked" || value === "unblocked"; }

// --- the power view -------------------------------------------------------

// Each power view by key: where the switch stands (`on`), whether a press
// may start an operation (`canToggle`), the status state tone, the line,
// and whether the line draws as a hint, an error or not at all (`shows`).
// `failed` takes
// its text from FAILURE_TEXT; `failed` and `rfkill-failed` take `on` from
// the observed power.
var POWER_VIEWS = {
    "rfkill-missing": { on: false, canToggle: false, tone: "warning", text: "Install rfkill to turn Bluetooth on and off.", shows: "hint" },
    "hard-blocked": { on: false, canToggle: false, tone: "warning", text: "Turned off by a hardware switch", shows: "hint" },
    "service-needed": { on: false, canToggle: false, tone: "warning", text: "The Bluetooth service is off.", shows: "hint" },
    "no-adapter": { on: false, canToggle: false, tone: "info", text: "No Bluetooth adapter found", shows: "hint" },
    "turning-on": { on: true, canToggle: false, tone: "info", text: "Turning on", shows: "hint" },
    "turning-off": { on: false, canToggle: false, tone: "info", text: "Turning off", shows: "hint" },
    "failed": { on: false, canToggle: true, tone: "danger", text: "", shows: "error" },
    "rfkill-failed": { on: false, canToggle: true, tone: "danger", text: "", shows: "error" },
    "off": { on: false, canToggle: true, tone: "ok", text: "Off", shows: "none" },
    "on": { on: true, canToggle: true, tone: "ok", text: "On", shows: "none" }
};

// The user-facing line of each failure key the power operation leaves.
var FAILURE_TEXT = {
    "no-power": "Bluetooth did not turn on. No adapter reported power. Try the switch again.",
    "rfkill-failed": "VGS could not change the Bluetooth switch. It could not tell why. Try again.",
    "rfkill-not-started": "VGS could not start the tool that changes the Bluetooth switch. Try again."
};

// Opening Settings rescans the requirements. Service rereads the switch
// on that scan without asking the adapter to change power.
function readFailure(reason) {
    var cause = reason === "exit=-1" ? "VGS could not start the tool that reads the Bluetooth switch."
        : reason === "unparsable" || reason === "shape" ? "VGS could not read the answer from the Bluetooth switch."
        : "VGS could not read the Bluetooth switch. It could not tell why.";
    return cause + " " + RECHECK_HINT;
}

// What every surface shows for power, from INPUT:
//   rfkillMissing  the requirement scan did not find rfkill
//   rfkill         { state: "unread" } or rfkillReading's answer
//   adapters       how many adapters Quickshell lists
//   powered        any adapter reports Powered
//   op             the power operation, powerIdle() and on
//   step           the service-bluetooth system step's state, or ""
// Answers { key, on, canToggle, tone, text, shows } from POWER_VIEWS. The
// keys, in the order they win: rfkill-missing,
// hard-blocked, service-needed (no adapter and the service is not
// running), no-adapter, turning-on, turning-off, failed, rfkill-failed,
// off (soft-blocked, or unblocked with no adapter powered) and on.
function powerView(input) {
    var rfkill = input.rfkill;
    var read = rfkill.state === "read";
    if (input.rfkillMissing) return view("rfkill-missing", {});
    if (read && rfkill.hard) return view("hard-blocked", {});
    if (input.adapters === 0)
        return view(input.step === "needed" || input.step === "nixos" ? "service-needed" : "no-adapter", {});
    switch (input.op.phase) {
    case "unblocking":
    case "waiting": return view("turning-on", {});
    case "blocking": return view("turning-off", {});
    case "failed": return view("failed", { on: input.powered, text: FAILURE_TEXT[input.op.reason] });
    case "idle": break;
    default:
        throw new Error("bluetooth: power phase " + JSON.stringify(input.op.phase) + " is not one of idle, unblocking, waiting, blocking, failed");
    }
    if (rfkill.state === "failed") return view("rfkill-failed", { on: input.powered, text: readFailure(rfkill.reason) });
    if (read && rfkill.soft) return view("off", {});
    return view(input.powered ? "on" : "off", {});
}

function view(key, changes) {
    var base = POWER_VIEWS[key];
    var out = { key: key, on: base.on, canToggle: base.canToggle, tone: base.tone, text: base.text, shows: base.shows };
    for (var name in changes) out[name] = changes[name];
    return out;
}

// The unknown reasons of the service-bluetooth step that checking again
// can change: a system probe run that gave no report
// (PluginLogic.systemReport) and a systemctl call that failed
// (bin/vgshell-system probe_service). Settings probes again on each open:
// its open() rescans, and SystemSteps probes after each scan. Turning
// Bluetooth off and on probes nothing.
var RECHECK_REASONS = {
    "probe-failed": "VGS got no usable answer.",
    "probe-timeout": "The check timed out.",
    "systemctl-failed": "VGS could not read the service state."
};
var RECHECK_HINT = "Close and open Settings to check again.";
// The hint of each unknown reason no check changes: no systemctl
// (probe_service), a unit systemd cannot load (probe_service's other
// LoadState) and a package manager detector that failed (probe_all).
var LASTING_HINTS = {
    "systemctl-missing": "The tool that starts the Bluetooth service is missing. Ask an administrator to start it.",
    "load-state": "The computer could not load the Bluetooth service. Ask an administrator to repair it.",
    "system-undetected": "VGS cannot tell how programs are installed on this computer. Ask an administrator to start Bluetooth."
};

// The Settings setup step for the Bluetooth service from STEP, the
// service-bluetooth system step's { state, reason }, or null before its
// first report, and the ADAPTERS Quickshell lists. A listed adapter means
// the service runs, whatever the step reads. With none, a step with no
// report publishes nothing, so Settings reads it as Checking. The step
// reads absent when bluez is not installed, which the manifest's required
// org.bluez requirement installs through its own row
// (`action: "tools"`), and denied when the unit is masked, which only an
// administrator changes.
function serviceRow(step, adapters) {
    if (adapters > 0 || (step !== null && step.state === "ready")) return { tone: "ok", text: "Running" };
    if (step === null) return null;
    switch (step.state) {
    case "needed":
    case "nixos":
        return { tone: "warning", text: "Off", action: true };
    case "absent":
        return { tone: "warning", text: "Not installed", action: "tools", hint: "To pair with Bluetooth devices, VGS needs BlueZ." };
    case "denied":
        return { tone: "info", text: "Turned off", available: false,
            hint: "An administrator turned Bluetooth off. Only they can turn it on again." };
    case "unknown":
        if (Object.prototype.hasOwnProperty.call(RECHECK_REASONS, step.reason))
            return { tone: "info", text: "VGS could not check Bluetooth", available: false, hint: RECHECK_REASONS[step.reason] + " " + RECHECK_HINT };
        if (Object.prototype.hasOwnProperty.call(LASTING_HINTS, step.reason)) return { tone: "info", text: "Bluetooth unavailable", available: false, hint: LASTING_HINTS[step.reason] };
        throw new Error("bluetooth: service step unknown reason " + JSON.stringify(step.reason) + " is not one of " + Object.keys(RECHECK_REASONS).concat(Object.keys(LASTING_HINTS)).join(", "));
    }
    throw new Error("bluetooth: service step " + JSON.stringify(step.state) + " is not one of ready, needed, denied, absent, unknown or nixos");
}

// The lines under a power switch for VIEW and PROBLEM, the refusal the last
// press was answered with or "": { hint, error }, each "" for none.
function powerLine(current, problem) {
    if (current === null) return { hint: "", error: problem };
    return {
        hint: current.shows === "hint" ? current.text : "",
        error: problem !== "" ? problem : current.shows === "error" ? current.text : ""
    };
}

// The service can reject a press after the view has already read a
// different state. Only the fixed refusal key can explain that press.
function powerRefusal(reply, on, inPane) {
    if (reply === "ok") return "";
    if (reply === "unknown: power") return "The Bluetooth service is unavailable. Close this view and open it again.";
    var match = /^refused: power=(?:on|off) reason=([a-z-]+)$/.exec(reply);
    switch (match === null ? "" : match[1]) {
    case "hard-blocked": return "A hardware switch blocks Bluetooth. Turn it on there first.";
    case "rfkill-missing": return inPane ? POWER_VIEWS["rfkill-missing"].text : "rfkill is missing. Choose Bluetooth Settings to install it.";
    case "no-adapter": return "No Bluetooth adapter found. Check that your adapter is connected.";
    case "service-needed": return inPane ? "The Bluetooth service is off. Choose Turn on the service." : "The Bluetooth service is off. Choose Bluetooth Settings to start it.";
    case "turning-on":
    case "turning-off": return "Bluetooth is already changing. Wait for the switch to settle and try again.";
    }
    return "VGS could not turn Bluetooth " + (on ? "on" : "off") + ". It could not tell why. Try again.";
}

// The power view the service published, or null before it published.
function publishedPower(values) {
    var published = values === null || values === undefined ? undefined : values.bluetooth;
    return published === undefined ? null : published.power;
}

// --- the power operation --------------------------------------------------

// The operation's state: { phase, want, fallback, reason }. `phase` is
// idle, unblocking (rfkill unblock runs), waiting (for an adapter to
// report powered; `fallback` once Powered was set directly), blocking
// (rfkill block runs) or failed (`reason` a FAILURE_TEXT key). `want` is
// the power asked for, "on" or "off", "" while idle.
//
// Every step answers { op, effects }, and a press also `reply`. Each effect
// is { type } with its payload, run in order:
//   { type: "run", verb }  start rfkill with VERB, block or unblock
//   { type: "arm", ms }    start the wait's one timer
//   { type: "disarm" }     stop it
//   { type: "enable" }     set Powered on every unpowered, unblocked adapter
//   { type: "read" }       read rfkill again
function powerIdle() { return { phase: "idle", want: "", fallback: false, reason: "" }; }

function opOf(phase, want, fallback, reason) { return { phase: phase, want: want, fallback: fallback, reason: reason }; }

// A press of the switch: WANT is "on" or "off", CURRENT powerView's answer.
// `reply` is `ok` or a refusal the caller logs.
function powerRequest(op, want, current) {
    if (want !== "on" && want !== "off") return { op: op, effects: [], reply: "refused: power=" + JSON.stringify(want) + " want=on|off" };
    if (!current.canToggle) return { op: op, effects: [], reply: "refused: power=" + want + " reason=" + current.key };
    if (current.key !== "failed" && current.on === (want === "on")) return { op: op, effects: [], reply: "ok" };
    if (want === "on") return { op: opOf("unblocking", "on", false, ""), effects: [{ type: "run", verb: "unblock" }], reply: "ok" };
    return { op: opOf("blocking", "off", false, ""), effects: [{ type: "run", verb: "block" }], reply: "ok" };
}

// Whether SEEN, { powered, rfkill }, is the power WANT asked for: on is any
// adapter powered, off is rfkill reading the soft block.
function reached(want, seen) {
    if (want === "on") return seen.powered;
    return seen.rfkill.state === "read" && seen.rfkill.soft;
}

// One event of the operation. EVENT is one of
//   { type: "rfkill-exit", code }  the rfkill block or unblock ended
//   { type: "observed" }           an adapter's power or rfkill's reading
//                                  changed
//   { type: "deadline" }           POWER_WAIT_MS passed while waiting
// and SEEN, { powered, rfkill }, what is observed now.
function powerEvent(op, event, seen) {
    switch (event.type) {
    case "rfkill-exit":
        if (event.code === -1 && (op.phase === "blocking" || op.phase === "unblocking"))
            return failed(op.want, "rfkill-not-started");
        if (op.phase === "blocking")
            return event.code === 0 ? { op: powerIdle(), effects: [{ type: "read" }] } : failed("off", "rfkill-failed");
        if (op.phase === "unblocking") {
            if (event.code !== 0) return failed("on", "rfkill-failed");
            if (seen.powered) return { op: powerIdle(), effects: [{ type: "read" }] };
            return { op: opOf("waiting", "on", false, ""), effects: [{ type: "read" }, { type: "arm", ms: POWER_WAIT_MS }] };
        }
        throw new Error("bluetooth: rfkill exit with no rfkill run, phase " + op.phase);
    case "observed":
        if (op.phase === "waiting" && seen.powered) return { op: powerIdle(), effects: [{ type: "disarm" }] };
        if (op.phase === "failed" && reached(op.want, seen)) return { op: powerIdle(), effects: [] };
        return { op: op, effects: [] };
    case "deadline":
        if (op.phase !== "waiting") return { op: op, effects: [] };
        if (seen.powered) return { op: powerIdle(), effects: [] };
        if (!op.fallback) return { op: opOf("waiting", "on", true, ""), effects: [{ type: "enable" }, { type: "arm", ms: POWER_WAIT_MS }] };
        return failed("on", "no-power");
    default:
        throw new Error("bluetooth: power event " + JSON.stringify(event.type) + " is not one of rfkill-exit, observed, deadline");
    }
}

function failed(want, reason) {
    return { op: opOf("failed", want, false, reason), effects: [{ type: "read" }] };
}

// --- discovery ------------------------------------------------------------

// The helper owns one BlueZ connection. Closing it releases a pending or
// active start (BlueZ 5.88 src/adapter.c discovery_disconnect). CTX.running
// is this plugin's intent, independent of other clients' Discovering.
function discoveryIdle() { return { leases: [], next: 1 }; }

function discoveryTick(state, ctx) {
    var wanted = ctx.powered && state.leases.length > 0;
    var effects = [];
    if (wanted !== ctx.running) effects.push(wanted ? "start" : "stop");
    return { state: state, effects: effects };
}

function discoveryBegin(state, ctx) {
    var next = { leases: state.leases.concat([state.next]), next: state.next + 1 };
    return Object.assign(discoveryTick(next, ctx), { id: state.next });
}

function discoveryEnd(state, id, ctx) {
    var at = state.leases.indexOf(id);
    if (at === -1) return { state: state, effects: [], known: false };
    var leases = state.leases.slice();
    leases.splice(at, 1);
    return Object.assign(discoveryTick({ leases: leases, next: state.next }, ctx), { known: true });
}

// Release the old sender before a replacement starts with the same leases.
function discoveryReplaced(state) {
    return { state: state, effects: ["stop"] };
}

function discoveryTeardown() {
    return { state: discoveryIdle(), effects: ["stop"] };
}

// --- pairing --------------------------------------------------------------

// One pairing from the pane: { phase, address, name, ended, reason }.
// `phase` is idle, leasing (the agent lease is pending), pairing (Pair was
// called), settling (Pair ended with the device unpaired and no prompt
// open), done or failed (`reason` canceled, an agent refusal, not-paired or
// gone). `name` is the device's name when the pairing started; `ended`
// records that Pair answered. Every step answers { state, effects },
// effects run in order, each one of "begin-lease", "pair", "cancel-pair",
// "release-lease", "trust-connect", "arm-clock" and "disarm-clock". The one
// clock waits pairWaitMs of the state the step answered; settling, done and
// failed each arm it on entry, and its elapse ends that phase.
function pairIdle() { return { phase: "idle", address: "", name: "", ended: false, reason: "" }; }

function pairActive(state) { return state.phase === "leasing" || state.phase === "pairing" || state.phase === "settling"; }

// How long the clock waits in STATE's phase, the phase an "arm-clock"
// effect enters.
function pairWaitMs(state) {
    switch (state.phase) {
    case "settling": return PAIR_SETTLE_MS;
    case "done": return PAIR_DONE_SHOWN_MS;
    case "failed": return PAIR_FAILED_SHOWN_MS;
    default:
        throw new Error("bluetooth: pair phase " + JSON.stringify(state.phase) + " is not one of settling, done, failed");
    }
}

function pairWith(state, changes) {
    var out = { phase: state.phase, address: state.address, name: state.name, ended: state.ended, reason: state.reason };
    for (var key in changes) out[key] = changes[key];
    return out;
}

// EVENT is one of
//   { type: "start", address, name }  the user asked to pair ADDRESS,
//                                     or absent if it left the list
//   { type: "lease", state, refusal } the agent lease's state changed
//   { type: "pair-ended", open }      the Pair call answered, OPEN agent
//                                     prompts still open
//   { type: "paired" }                the device reads paired
//   { type: "prompts", open }         how many agent prompts are open
//   { type: "elapsed" }               the clock's pairWaitMs passed
//   { type: "cancel" }                the user canceled, or BlueZ did
//   { type: "gone" }                  the device left the list
// A start while a pairing runs changes nothing, its name included; a start
// over a result line drops the line's clock.
function pairStep(state, event) {
    switch (event.type) {
    case "start":
        if (pairActive(state)) return { state: state, effects: [] };
        if (event.absent) return { state: pairWith(pairIdle(), { phase: "failed", name: "This device", reason: "gone" }), effects: ["arm-clock"] };
        return { state: { phase: "leasing", address: event.address, name: event.name, ended: false, reason: "" }, effects: state.phase === "idle" ? ["begin-lease"] : ["disarm-clock", "begin-lease"] };
    case "lease":
        if (event.state === "refused" && pairActive(state)) {
            var reason = agentReason(event.refusal);
            // A Pair already sent can still finish. Keep its outcome in
            // charge, but remember why the agent stopped if Pair fails.
            if (state.phase !== "leasing") return { state: pairWith(state, { reason: reason }), effects: [] };
            return { state: pairWith(state, { phase: "failed", reason: reason }), effects: ["release-lease", "arm-clock"] };
        }
        if (state.phase !== "leasing") return { state: state, effects: [] };
        if (event.state === "ready") return { state: pairWith(state, { phase: "pairing" }), effects: ["pair"] };
        return { state: state, effects: [] };
    case "pair-ended":
        if (state.phase !== "pairing") return { state: state, effects: [] };
        if (event.open > 0) return { state: pairWith(state, { ended: true }), effects: [] };
        return { state: pairWith(state, { phase: "settling", ended: true }), effects: ["arm-clock"] };
    case "prompts":
        if (state.phase === "settling" && event.open > 0) return { state: pairWith(state, { phase: "pairing" }), effects: ["disarm-clock"] };
        if (state.phase === "pairing" && state.ended && event.open === 0) return { state: pairWith(state, { phase: "settling" }), effects: ["arm-clock"] };
        return { state: state, effects: [] };
    case "paired":
        if (!pairActive(state)) return { state: state, effects: [] };
        return { state: pairWith(state, { phase: "done", reason: "" }), effects: ["release-lease", "trust-connect", "arm-clock"] };
    case "elapsed":
        if (state.phase === "settling") return { state: pairWith(state, { phase: "failed", reason: state.reason || "not-paired" }), effects: ["release-lease", "arm-clock"] };
        if (state.phase === "done" || state.phase === "failed") return { state: pairIdle(), effects: [] };
        return { state: state, effects: [] };
    case "cancel":
        if (!pairActive(state)) return { state: state, effects: [] };
        return { state: pairWith(state, { phase: "failed", reason: "canceled" }), effects: ["cancel-pair", "release-lease", "arm-clock"] };
    case "gone":
        if (!pairActive(state)) return { state: state, effects: [] };
        return { state: pairWith(state, { phase: "failed", reason: "gone" }), effects: ["release-lease", "arm-clock"] };
    default:
        throw new Error("bluetooth: pair event " + JSON.stringify(event.type) + " is not one of start, lease, pair-ended, prompts, paired, elapsed, cancel, gone");
    }
}

// The agent's diagnostic can include an error name. Keep only the cause
// that the lease reports, never the diagnostic itself or an answer.
function agentReason(refusal) {
    if (refusal === "refused: agent=busy reason=register-failed error=org.bluez.Error.AlreadyExists") return "agent-registered";
    if (/^refused: agent=busy reason=register-failed error=\S+$/.test(refusal)) return "agent-register";
    if (/^refused: agent=busy reason=default-failed error=\S+$/.test(refusal)) return "agent-default";
    if (refusal === "refused: agent=busy reason=timeout") return "agent-timeout";
    if (refusal === "refused: agent=busy reason=ended code=none") return "agent-start";
    if (/^refused: agent=busy reason=ended code=-?\d+$/.test(refusal)) return "agent-ended";
    return "agent-busy";
}

var AGENT_FAILURES = {
    "agent-registered": "A pairing service is already registered. Close other pairing apps.",
    "agent-register": "VGS could not register for pairing.",
    "agent-default": "VGS could not become the default pairing service.",
    "agent-timeout": "The pairing service timed out.",
    "agent-start": "VGS could not start the pairing service.",
    "agent-ended": "The pairing service stopped.",
    "agent-busy": "VGS could not start pairing. It could not tell why."
};

// The line the pane shows for a pairing STATE, "" for none.
function pairText(state) {
    switch (state.phase) {
    case "idle": return "";
    case "leasing":
    case "pairing":
    case "settling": return "Pairing with " + state.name;
    case "done": return "Paired with " + state.name;
    case "failed":
        if (Object.prototype.hasOwnProperty.call(AGENT_FAILURES, state.reason)) return AGENT_FAILURES[state.reason] + " Try again.";
        switch (state.reason) {
        case "canceled": return "Pairing was canceled. Choose Pair to try again.";
        case "not-paired": return state.name + " did not pair. VGS could not tell why. Check pairing mode and try again.";
        case "gone": return state.name + " left the list. Keep it nearby and try again when it appears.";
        default: throw new Error("bluetooth: unknown pairing failure");
        }
    default:
        throw new Error("bluetooth: pair phase " + JSON.stringify(state.phase) + " is not one of idle, leasing, pairing, settling, done, failed");
    }
}

// --- the pairing dialog ---------------------------------------------------

// Each prompt of the pairing dialog, by kind: the agent's request kinds
// (docs/decisions/D085-bluetooth-agent-core-lent-over-bluetoothctl.md) and `rename`. `field`
// is what the dialog's text field takes, "" for no field; `accept` how
// Pair, Allow or Rename answers: `true`, the field's text, the field's
// number, or the field's name (`alias`); `dismiss` the value Cancel,
// Decline, OK or Escape sends the agent, and `cancels` whether it ends the
// pairing. `actions` are the Dialog's, each kind with one of role
// `cancel` and the accept action last; its `needsField` is disabled while
// the field is empty.
var PROMPTS = {
    "confirm": {
        field: "", accept: "true", dismiss: false, cancels: true,
        title: function (who, entry) { return "Pair with " + who + "?"; },
        message: function (who, entry) { return "Make sure " + who + " shows " + entry.code + "."; },
        actions: [{ label: "Cancel", role: "cancel" }, { label: "Pair", role: "accept" }]
    },
    "pin": {
        field: "PIN", accept: "text", dismiss: false, cancels: true,
        title: function (who, entry) { return "Enter the PIN for " + who; },
        message: function (who, entry) { return "Find the PIN on the device or in its manual."; },
        actions: [{ label: "Cancel", role: "cancel" }, { label: "Pair", role: "accept", needsField: true }]
    },
    "passkey-entry": {
        field: "Passkey", accept: "number", dismiss: false, cancels: true,
        title: function (who, entry) { return "Enter the passkey for " + who; },
        message: function (who, entry) { return "Enter the number " + who + " shows."; },
        actions: [{ label: "Cancel", role: "cancel" }, { label: "Pair", role: "accept", needsField: true }]
    },
    "passkey-display": {
        field: "", accept: "true", dismiss: true, cancels: true,
        title: function (who, entry) { return "Type this code on " + who; },
        message: function (who, entry) { return entry.code + (entry.entered > 0 ? "\n" + entry.entered + " of " + entry.code.length + " typed" : ""); },
        actions: [{ label: "Cancel", role: "cancel" }]
    },
    "authorize": {
        field: "", accept: "true", dismiss: false, cancels: true,
        title: function (who, entry) { return entry.service !== "" ? "Allow " + who + " to connect?" : "Pair with " + who + "?"; },
        message: function (who, entry) { return entry.service !== "" ? "Allow it only if you know this device." : "Another device asks to pair with this computer."; },
        actions: [{ label: "Decline", role: "cancel" }, { label: "Allow", role: "accept" }]
    },
    "cancel": {
        field: "", accept: "true", dismiss: true, cancels: false,
        title: function (who, entry) { return "Pairing was canceled"; },
        message: function (who, entry) { return "The other device ended pairing."; },
        actions: [{ label: "OK", role: "cancel" }]
    },
    "rename": {
        field: "Name", accept: "alias", dismiss: null, cancels: false,
        title: function (who, entry) { return "Rename " + who; },
        message: function (who, entry) { return "The new name shows on this computer only."; },
        actions: [{ label: "Cancel", role: "cancel" }, { label: "Rename", role: "accept", needsField: true }]
    }
};

function promptOf(kind) {
    var prompt = PROMPTS[kind];
    if (prompt === undefined) throw new Error("bluetooth: prompt kind " + JSON.stringify(kind) + " is not one of " + Object.keys(PROMPTS).join(", "));
    return prompt;
}

// What the dialog draws for KIND: { title, message, field, actions }, WHO
// the device it names and ENTRY the agent's request, null for a rename.
// FIELDTEXT disables an accept action that needs the field while it is
// blank.
function promptView(kind, who, entry, fieldText) {
    var prompt = promptOf(kind);
    var blank = String(fieldText).trim() === "";
    return {
        title: prompt.title(who, entry),
        message: prompt.message(who, entry),
        field: prompt.field,
        actions: prompt.actions.map(function (action) {
            return { label: action.label, role: action.role, enabled: !(action.needsField === true && blank) };
        })
    };
}

// The accept action's answer for KIND from FIELDTEXT: { answer } or
// { error }, the line under the field. A rename answers the alias
// aliasOf allows; UTF8BYTES counts a name's bytes.
function promptAccept(kind, fieldText, utf8Bytes) {
    switch (promptOf(kind).accept) {
    case "true": return { answer: true };
    case "text": return { answer: String(fieldText) };
    case "number":
        if (!/^[0-9]{1,6}$/.test(fieldText)) return { error: "Enter a number from 0 to 999999." };
        return { answer: Number(fieldText) };
    case "alias":
        var alias = aliasOf(fieldText, utf8Bytes);
        if (alias.refused === "empty") return { error: "Enter a name." };
        if (alias.refused === "too-long") return { error: "Enter a shorter name." };
        return { answer: alias.alias };
    default:
        throw new Error("bluetooth: prompt accept " + JSON.stringify(promptOf(kind).accept) + " is not one of true, text, number, alias");
    }
}

// The agent can refuse an answer because the request has gone away or
// because it needs a different value. Only the latter asks for a correction.
function promptRefusal(reply) {
    if (reply === null || /^refused: request=\d+ reason=unknown$/.test(reply)) return "This request has ended. Start pairing again.";
    if (/^refused: request=\d+ reason=value want=pin$/.test(reply)) return "Use 1 to 16 English letters, digits or symbols. Avoid spaces at either end and # at the start.";
    if (/^refused: request=\d+ reason=value want=passkey$/.test(reply)) return "Enter a number from 0 to 999999.";
    if (/^refused: request=\d+ reason=value want=boolean$/.test(reply)) return "The device needs a yes or no answer. Choose an action again.";
    return "VGS could not send that answer. It could not tell why. Try again.";
}

// What dismissing KIND does: { answer, cancels }, `answer` the value the
// agent receives, null for a rename, which answers nothing.
function promptDismiss(kind) {
    var prompt = promptOf(kind);
    return { answer: prompt.dismiss, cancels: prompt.cancels };
}

// A rename the pane may write: { alias }, the trimmed TEXT, or
// { refused: "empty" | "too-long" } past ALIAS_MAX_BYTES. UTF8BYTES counts
// the bytes, qs.Commons SettingValues.utf8Bytes in the shell.
function aliasOf(text, utf8Bytes) {
    var value = String(text).trim();
    if (value === "") return { refused: "empty" };
    if (utf8Bytes(value) > ALIAS_MAX_BYTES) return { refused: "too-long" };
    return { alias: value };
}

// --- devices --------------------------------------------------------------

// A device's display name: its alias, else its own name, else its address.
function deviceName(device) {
    var alias = String(device.name || "").trim();
    if (alias !== "") return alias;
    var own = String(device.deviceName || "").trim();
    return own !== "" ? own : String(device.address || "");
}

// Whether a nearby device names itself: an alias that is only its address
// or a UUID is a beacon or a phone's random address, which the list hides.
function namesItself(device) {
    var label = String(device.name || device.deviceName || "").trim();
    if (label === "") return false;
    if (/^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(label)) return false;
    return !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(label);
}

// Device1 (BlueZ 5.88 doc/org.bluez.Device.rst). Missing evidence keeps
// a row without Pair. HID over GATT takes priority over the LE flags.
// Flags bit 2: BR/EDR Not Supported. Zero can mean absent (src/adapter.c:7773).
function nearbyOffer(facts) {
    if (!facts) return "show";
    if (facts.AddressType === "public" && facts.Class !== undefined) return "pair";
    var services = facts.UUIDs || [];
    var suffix = "-0000-1000-8000-00805f9b34fb";
    if (services.indexOf("00001812" + suffix) !== -1) return facts.Connectable === false ? "show" : "pair";
    if (services.indexOf("0000fe2c" + suffix) !== -1) return "hide";
    var flags = facts.AdvertisingFlags && facts.AdvertisingFlags[0];
    if (flags && !(flags & 4)) return "hide";
    return facts.Connectable === true ? "pair" : "show";
}

function knownDevice(d) { return d.paired || d.bonded || d.trusted; }

// Two adapters can report one address. Prefer a known device, keeping
// the first among equals for both the row and its actions.
function deviceAt(devices, address) {
    var first = null;
    for (var i = 0; i < devices.length; i++) {
        var device = devices[i];
        if (!device || device.address !== address) continue;
        if (knownDevice(device)) return device;
        if (first === null) first = device;
    }
    return first;
}

// Plain rows of DEVICES, Quickshell BluetoothDevice objects, for the lists:
// { mine, nearby }, My devices sorted by name, in the shape a qs.Ui DeviceList
// takes ({ key, text, iconName, iconState, stateText, battery, busy }) plus
// `connected`, `paired`, `trusted`, `state` and `failed`. A row holds plain
// values, including a pending name and its start time, so no delegate
// keeps a device object BlueZ may remove
// while it is built; actions find the device by address, the key. `mine`
// is every paired, bonded or trusted device; `nearby` every other named
// device nearbyOffer admits. Facts belong only to the searching adapter.
// A vanished Nearby row stays for 3 s. Retained presentation holds at most
// 256 rows; discovery beyond that joins after a row leaves. These are view
// policy, tested with injected time in scripts/test-bluetooth-logic.js.
var NEARBY_GRACE_MS = 3000;
var NEARBY_LIMIT = 256;
var DEVICE_REFRESH_MS = 500;
// Adopt a changed name at the next full publication after the same
// candidate has held for 3 s; each new candidate restarts that hold.
// scripts/test-bluetooth-logic.js exercises the boundary with injected time.
var NEARBY_NAME_HOLD_MS = 3000;

function deviceRows(devices, stateOf, attempts, previous, now, mineOnly, facts, adapter) {
    var oldRows = previous.nearby;
    var oldByKey = {};
    for (var p = 0; p < oldRows.length; p++) oldByKey[oldRows[p].key] = oldRows[p];
    var mine = [], nearby = [], addresses = {};
    for (var n = 0; n < devices.length; n++) {
        var device = devices[n];
        if (!device) continue;
        var key = String(device.address);
        if (!own(addresses, key) || (!knownDevice(addresses[key]) && knownDevice(device)))
            addresses[key] = device;
    }
    for (var address in addresses) {
        var d = addresses[address];
        var known = knownDevice(d);
        if (!known && !namesItself(d) && !own(oldByKey, address)) continue;
        var offer = known ? "pair" : nearbyOffer(d.adapter === adapter ? facts[address] : undefined);
        if (offer === "hide") continue;
        var state = String(stateOf(d));
        var paired = d.paired === true || d.bonded === true;
        var failed = attempts !== null && attempts !== undefined && attempts[address] === "failed";
        var row = {
            key: address,
            text: deviceName(d),
            iconName: DEVICE_ICONS[d.icon] || "bluetooth",
            iconState: state === "Connected" ? "on" : "off",
            stateText: stateText(state, d.pairing === true, paired, failed),
            battery: d.batteryAvailable ? d.battery : NaN,
            connected: d.connected === true,
            paired: paired,
            pairable: offer === "pair",
            trusted: d.trusted === true,
            state: state,
            failed: failed,
            busy: state === "Connecting" || state === "Disconnecting" || d.pairing === true
        };
        (known ? mine : nearby).push(row);
    }
    var byName = function (a, b) { return a.text.localeCompare(b.text) || a.key.localeCompare(b.key); };
    mine.sort(byName);
    if (mineOnly) return { mine: mine, nearby: previous.nearby };
    // A batch of new devices has a fixed address order; existing rows
    // retain their slots when this batch joins below them.
    nearby.sort(function (a, b) { return a.key.localeCompare(b.key); });
    var current = {}, held = [];
    for (var c = 0; c < nearby.length; c++) current[nearby[c].key] = nearby[c];
    for (var o = 0; o < oldRows.length; o++) {
        var old = oldRows[o], fresh = current[old.key];
        if (fresh === undefined && own(addresses, old.key)) continue;
        if (fresh !== undefined) {
            if (fresh.text !== old.text) {
                var pending = old.pendingName !== undefined && old.pendingName.text === fresh.text
                    ? old.pendingName : { text: fresh.text, since: now };
                if (now - pending.since < NEARBY_NAME_HOLD_MS) {
                    fresh.pendingName = pending;
                    fresh.text = old.text;
                }
            }
            // Discovery can change the icon without changing the device.
            fresh.iconName = old.iconName;
            held.push(fresh);
            delete current[old.key];
        } else {
            var missingSince = old.missingSince === undefined ? now : old.missingSince;
            if (now - missingSince < NEARBY_GRACE_MS) {
                var missing = Object.assign({}, old, { missingSince: missingSince, pairable: false });
                // Absence gives no evidence that a candidate stayed unchanged.
                delete missing.pendingName;
                held.push(missing);
            }
        }
    }
    for (var a = 0; a < nearby.length && held.length < NEARBY_LIMIT; a++)
        if (own(current, nearby[a].key)) held.push(nearby[a]);
    return { mine: mine, nearby: held };
}

// A device's state in words, which its icon's ground shows by colour. The
// row draws the words only while it is busy.
function stateText(state, pairing, paired, failed) {
    if (pairing) return "Pairing…";
    if (state === "Connecting") return "Connecting…";
    if (state === "Disconnecting") return "Disconnecting…";
    if (state === "Connected") return "Connected";
    if (failed) return "Did not connect";
    return paired ? "Not connected" : "Not paired";
}

// What a click on a device's row asks for, a menu key of deviceMenu:
// "disconnect" for a connected device, "pair" for one that is not paired,
// else "connect"; null while the row is busy, and for a pair while PAIRING,
// a pairing this section runs.
function clickAction(row, pairing) {
    if (row.busy) return null;
    if (row.state === "Connected") return "disconnect";
    if (!row.paired) return pairing || !row.pairable ? null : "pair";
    return "connect";
}

// The one action a device's row draws in words: Pair. Connect and
// Disconnect are a toggle, which the icon's ground shows.
function drawnAction(row, pairing) {
    return clickAction(row, pairing) === "pair" ? { text: "Pair" } : null;
}

// The operation a press on one of your devices asks for.
function pressAction(state) {
    switch (state) {
    case "Disconnected": return "connect";
    case "Connected": return "disconnect";
    case "Connecting":
    case "Disconnecting": return null;
    default:
        throw new Error("bluetooth: device state " + JSON.stringify(state) + " is not one of Disconnected, Connected, Disconnecting, Connecting");
    }
}

// The press a page pairing sends once its device reads paired: Connect for
// a device that reads Disconnected, else none. It is sent and recorded as a
// row's Connect is, so settleAttempts shows a connect that fails.
function pairFollowUp(state) { return pressAction(state) === "connect" ? "connect" : null; }

function own(map, key) { return Object.prototype.hasOwnProperty.call(map, key); }

function copyMap(map) {
    var out = {};
    for (var key in map) if (own(map, key)) out[key] = map[key];
    return out;
}

// The connection attempts after ACTION was sent to ADDRESS.
function attemptPressed(attempts, address, action) {
    var out = copyMap(attempts || {});
    switch (action) {
    case "connect":
        out[address] = "pending";
        return out;
    case "disconnect":
        delete out[address];
        return out;
    default:
        throw new Error("bluetooth: device action " + JSON.stringify(action) + " is not one of connect, disconnect");
    }
}

// Settled connection attempts. The same object is returned when nothing
// changed, so assigning it from QML does not start a property loop.
function settleAttempts(attempts, states) {
    var input = attempts || {};
    var seen = states || {};
    var out = null;
    for (var address in input) {
        if (!own(input, address)) continue;
        var old = input[address];
        var state = own(seen, address) ? seen[address] : undefined;
        var keep = state !== undefined && state !== "Connected";
        var next = old;
        if (keep && old === "pending" && state === "Disconnected") next = "failed";
        if (!keep) {
            if (out === null) out = copyMap(input);
            delete out[address];
        } else if (next !== old) {
            if (out === null) out = copyMap(input);
            out[address] = next;
        }
    }
    return out === null ? attempts : out;
}

// Each device address to its BluetoothDeviceState name.
function stateMap(devices, stateOf) {
    var out = {};
    for (var i = 0; i < devices.length; i++) {
        var d = devices[i];
        if (d !== null && d !== undefined) out[String(d.address)] = String(stateOf(d));
    }
    return out;
}

function failureText(name) {
    return name + " did not answer. Check that it is on, nearby and not connected to another device.";
}

// The entries a device's menu names its connection and its pairing by, the
// one its click runs first and marked `repeats`. Connect needs a device
// that is paired or trusted: BlueZ connects a trusted one that never
// paired, whose click pairs it. A busy row has none.
function deviceMenu(row, pairing) {
    if (row.busy) return [];
    var click = clickAction(row, pairing);
    var entries = [];
    if (row.state === "Connected") entries.push({ key: "disconnect", text: "Disconnect", iconName: "unplug" });
    else if (row.paired || row.trusted) entries.push({ key: "connect", text: "Connect", iconName: "plug" });
    if (!row.paired && row.pairable && !pairing) entries.push({ key: "pair", text: "Pair", iconName: "link" });
    entries.forEach(function (entry) { entry.repeats = entry.key === click; });
    return entries.sort(function (a, b) { return Number(b.repeats) - Number(a.repeats); });
}

// The menu of one of your devices where the view manages them: its
// deviceMenu, then Rename, whether it connects by itself, and Forget.
function manageMenu(row, pairing) {
    return deviceMenu(row, pairing).concat([
        { key: "rename", text: "Rename", iconName: "pencil" },
        row.trusted ? { key: "untrust", text: "Do not let it connect by itself", iconName: "shield-off" } : { key: "trust", text: "Let it connect by itself", iconName: "shield-check" },
        { key: "forget", text: "Forget", iconName: "trash" }
    ]);
}

// --- AirPods --------------------------------------------------------------

// The AirPods with a block of their own, by the product id of their
// Modalias: the listening modes and the battery parts each has, in the
// order the block draws them, by the names airpods.py uses. A model that is
// not here gets no link.
var AIRPODS = {
    "2027": { modes: ["anc", "transparency", "adaptive", "off"], parts: ["left", "right", "case"] }, // AirPods Pro 3
    "200A": { modes: ["anc", "transparency", "off"], parts: [] } // AirPods Max with a Lightning port
};
var LISTENING_MODES = { "anc": "Noise cancellation", "transparency": "Transparency", "adaptive": "Adaptive", "off": "Off" };
var BATTERY_PARTS = { "left": "Left", "right": "Right", "case": "Case" };

// The AirPods a link may serve, as keys airpodsPair reads. FACTS are
// search.py's and belong to ADAPTER, the one it searches; null for none.
// A device on another adapter, or one that connects or disconnects, is
// none: the link's own connect would call AirPods that are not connected.
function airpodsKeys(devices, stateOf, facts, adapter) {
    var keys = [];
    if (adapter === null) return keys;
    for (var i = 0; i < devices.length; i++) {
        var device = devices[i];
        var known = device && own(facts, device.address) ? facts[device.address] : {};
        var model = /^bluetooth:v004Cp([0-9A-F]{4})/.exec(known.Modalias || "");
        if (model === null || !own(AIRPODS, model[1])) continue;
        if (device.adapter !== adapter || stateOf(device) !== "Connected") continue;
        keys.push([adapter.adapterId, known.Local, device.address, model[1]].join(" "));
    }
    return keys;
}

function airpodsPair(key) {
    var words = key.split(" ");
    return { adapter: words[0], local: words[1], address: words[2], product: words[3] };
}

// The one key to serve, "" for none. CURRENT stays while it can, so a
// second pair takes no link from the first, and a pair whose link ended by
// itself is not tried again until it left KEYS.
function airpodsTarget(keys, current) {
    return keys.indexOf(current) !== -1 ? current : keys.length > 0 ? keys[0] : "";
}

// What the block shows from REPORT, one line of airpods.py for KEY:
// { address, product, mode, battery }, or null for nothing. `mode` is null
// before one was reported and "" for one airpods.py does not know.
// `battery` holds only the parts this model has.
function airpodsState(key, report) {
    var pair = airpodsPair(key);
    var levels = report.battery || {};
    var battery = {};
    AIRPODS[pair.product].parts.forEach(function (part) { if (own(levels, part)) battery[part] = levels[part]; });
    var mode = report.mode === undefined ? null : report.mode;
    return mode === null && Object.keys(battery).length === 0 ? null
        : { address: pair.address, product: pair.product, mode: mode, battery: battery };
}

// The choices and the battery rows of PRODUCT, "" for no AirPods. They
// follow from the product alone, so a new report rebuilds no open list.
function listeningModes(product) {
    return product === "" ? [] : AIRPODS[product].modes.map(function (mode) { return { value: mode, label: LISTENING_MODES[mode] }; });
}

function batteryParts(product) {
    return product === "" ? [] : AIRPODS[product].parts.map(function (part) { return { value: part, label: BATTERY_PARTS[part] }; });
}

// `ok` when the AirPods of STATE, airpodsState's or null, can take MODE,
// else a refusal.
function listeningReply(state, mode) {
    if (state === null) return "refused: listening=" + JSON.stringify(mode) + " reason=no-airpods";
    var modes = AIRPODS[state.product].modes;
    return modes.indexOf(mode) !== -1 ? "ok" : "refused: listening=" + JSON.stringify(mode) + " want=" + modes.join("|");
}

// --- the bar --------------------------------------------------------------

// What the bar icon shows for POWER, the published power view or null,
// CONNECTED, the count of connected devices, and HIDEWHENOFF, the setting:
// { shown, icon, tooltip }. It hides before the service published,
// with no adapter, and while off when HIDEWHENOFF holds.
function barView(power, connected, hideWhenOff) {
    if (power === null) return { shown: false, icon: "bluetooth", tooltip: "Bluetooth" };
    var linked = power.on && connected > 0;
    return {
        shown: power.key !== "no-adapter" && power.key !== "service-needed" && !(hideWhenOff && !power.on),
        icon: !power.on ? "bluetooth-off" : linked ? "bluetooth-connected" : "bluetooth",
        tooltip: linked ? "Bluetooth: " + connected + " connected" : "Bluetooth: " + power.text
    };
}
