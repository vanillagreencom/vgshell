.pragma library

// Pure decisions for vgs.printers: what CUPS's own commands report, which
// found printer VGS can add, the queue name a new printer gets, the address
// the field accepts, and the rows, settings and lines the pane draws.
// Service.qml runs the processes these plan.

// The CUPS D-Bus helper bin/printers-change calls, by the bus name the
// manifest requires.
var HELPER = "org.opensuse.CupsPkHelper.Mechanism";
// The requirements CUPS brings: without one of them VGS reads or finds no
// printer.
var CUPS_COMMANDS = ["lpstat", "ipptool", "ippfind"];
// cupsd's local domain socket, CUPS's own default server: every read asks
// this computer's service, whatever server the user's environment names.
var CUPS_SOCKET = "/run/cups/cups.sock";
// The socket as an ipp URI: ipptool decodes the host (httpSeparateURI with
// HTTP_URI_CODING_ALL) and connects to a host that starts with `/` as a
// domain socket (httpAddrGetList). There cupsd authenticates the peer by
// PeerCred, so the subscription's owner may renew and cancel it under the
// stock `Require user @OWNER @SYSTEM` policy, which refuses an
// unauthenticated TCP client; the same socket starts a socket-activated
// cupsd.
var CUPS_URI = "ipp://%2Frun%2Fcups%2Fcups.sock/";
// How long one ipptool request to CUPS may take, in seconds.
var IPP_TIMEOUT_S = 10;
// How long a printer may take to answer before it reads Offline, and how
// long ippfind listens for printers, in seconds.
var ONLINE_TIMEOUT_S = 3;
var FIND_TIMEOUT_S = 5;
// ippfind's search for printers of every kind, each found service printed
// as its name, address and document formats. A name can hold any character
// but NUL, so NUL ends each field.
var FIND_ARGV = ["ippfind", "_ipp._tcp", "_ipps._tcp", "_printer._tcp", "-T", String(FIND_TIMEOUT_S),
    "--exec", "printf", "%s\\0%s\\0%s\\0", "{service_name}", "{service_uri}", "{txt_pdl}", ";"];
// The document formats of IPP Everywhere and AirPrint: CUPS drives a
// printer that takes one of them with no driver.
var DRIVERLESS_FORMATS = ["application/pdf", "image/pwg-raster", "image/urf"];
// CUPS refuses a queue name longer than 127 bytes (lpadmin.c,
// validate_name); a suffix for a taken name needs room under it.
var NAME_ROOM = 100;
// The path IPP Everywhere printers serve, for an address given without one.
var DEFAULT_PATH = "/ipp/print";

// The user's sentence for each failure key a change ends with, as
// bin/printers-change names them, or the address field refuses with.
var PROBLEM_TEXT = {
    "refused": "You did not give permission. Nothing changed.",
    "helper-missing": "Install the printer helper to add or change printers.",
    "timeout": "The printer helper did not answer in time. Try again.",
    "cups": "Printing could not make this change.",
    "failed": "VGS could not reach the printer helper.",
    "address": "Enter a printer address, such as printer.local.",
    "scheme": "Enter an IPP address, such as ipp://printer.local.",
    "installed": "This printer is already added.",
    "added-stopped": "The printer was added, but it is paused. Open it and press Resume."
};

// The settings a printer's page offers, by IPP attribute. `names` holds the
// words for the values VGS knows, and `numbers` the value CUPS stores for a
// name it prints (ipp-support.c, ipp_print_qualities).
var SETTINGS = [
    { option: "media", label: "Paper size" },
    { option: "sides", label: "Two-sided", names: { "one-sided": "Off", "two-sided-long-edge": "Flip on the long edge", "two-sided-short-edge": "Flip on the short edge" } },
    { option: "print-color-mode", label: "Color", names: { "auto": "Automatic", "color": "Color", "monochrome": "Black and white" } },
    { option: "print-quality", label: "Quality", names: { "3": "Draft", "4": "Normal", "5": "High" }, numbers: { "draft": "3", "normal": "4", "high": "5" } }
];
// Paper sizes people know by name, by the PWG name's start (PWG 5101.1).
var PAPER_NAMES = { "na_letter": "US Letter", "na_legal": "US Legal", "na_ledger": "US Tabloid", "na_executive": "US Executive", "na_invoice": "US Statement",
    "na_number-10": "Envelope #10", "na_monarch": "Envelope Monarch", "iso_dl": "Envelope DL", "iso_c5": "Envelope C5", "jpn_hagaki": "Hagaki postcard" };

// --- reads --------------------------------------------------------------

// The argv of one ipptool request to CUPS: TEST, an ipp/ test file's path,
// printed in MODE, `-c` or `-t`, with each of VARIABLES as `-d name=value`.
function ippArgv(mode, test, variables) {
    var argv = ["ipptool", "-T", String(IPP_TIMEOUT_S), mode];
    for (var name in variables) argv.push("-d", name + "=" + variables[name]);
    return argv.concat([CUPS_URI, test]);
}

// The rows of `ipptool -c` output, or null for a last row cut short.
// Inside quotes a backslash escapes the next character (ipptool.c,
// print_csv).
function csvRows(text) {
    var rows = [], row = [], cell = "", quoted = false;
    for (var i = 0; i < text.length; i++) {
        var c = text.charAt(i);
        if (quoted && c === "\\") cell += text.charAt(++i);
        else if (c === "\"") quoted = !quoted;
        else if (quoted || (c !== "," && c !== "\n")) cell += c;
        else {
            row.push(cell);
            cell = "";
            if (c === "\n") {
                rows.push(row);
                row = [];
            }
        }
    }
    return quoted || cell !== "" || row.length > 0 ? null : rows;
}

// An attribute's text as CUPS holds it: ippAttributeString escapes `\`,
// `"` and `[` with a backslash, and an open `[` starts the language it adds.
function ippText(value) {
    var out = "";
    for (var i = 0; i < value.length && value.charAt(i) !== "["; i++) out += value.charAt(value.charAt(i) === "\\" ? ++i : i);
    return out;
}

// The tables of ipp/list.test, each by its header row, in order.
var LIST_TABLES = [
    ["printer-name", "printer-info", "printer-state", "printer-state-reasons", "printer-state-message", "printer-is-accepting-jobs", "printer-uri-supported", "printer-dns-sd-name", "device-uri"],
    ["printer-name"],
    ["job-id", "job-name", "job-originating-user-name", "job-printer-uri", "job-state", "job-k-octets"]
];
var PRINTER_STATES = { "idle": "idle", "processing": "printing", "stopped": "stopped" };

// What `lpstat -r` printed: { state: "running" }, { state: "down" }, or a
// failed reading for any other line.
function schedulerReading(stdout) {
    var line = String(stdout).split("\n")[0];
    return line === "scheduler is running" ? { state: "running" } : line === "scheduler is not running" ? { state: "down" }
        : { state: "failed", running: false, reason: "scheduler-line" };
}

// The printers from `ipptool -c` over ipp/list.test, CODE its exit status:
//   { state: "read", printers }   in CUPS's order, each { name, title, state,
//                                 reasons, message, accepting, target, shared,
//                                 uri, isDefault, jobs }: `target` its queue's
//                                 URI, `shared` the name CUPS announces it
//                                 under, a job { id, title, owner, held, kb }
//   { state: "failed", running: true, reason }   an exit or a row VGS does
//                                 not know from a service that runs
function listReading(code, stdout) {
    function failed(reason) { return { state: "failed", running: true, reason: reason }; }
    if (code !== 0) return failed("exit=" + code);
    var rows = csvRows(String(stdout));
    if (rows === null) return failed("cut");
    var tables = [];
    for (var i = 0; i < rows.length; i++) {
        if (tables.length < LIST_TABLES.length && rows[i].join() === LIST_TABLES[tables.length].join()) tables.push([]);
        else if (tables.length === 0 || rows[i].length !== LIST_TABLES[tables.length - 1].length) return failed("row=" + i);
        else tables[tables.length - 1].push(rows[i].map(ippText));
    }
    if (tables.length !== LIST_TABLES.length) return failed("tables=" + tables.length);
    if (tables[0].some(function (r) { return r[0] === "" || PRINTER_STATES[r[2]] === undefined; })) return failed("printer");
    var defaultName = tables[1].length === 0 ? "" : tables[1][0][0];
    return { state: "read", printers: tables[0].map(function (r) {
        return {
            name: r[0], title: r[1] || r[0], state: PRINTER_STATES[r[2]], reasons: r[3].split(","), message: r[4].trim(), accepting: r[5] === "true",
            target: r[6], shared: r[7], uri: r[8], isDefault: r[0] === defaultName,
            jobs: tables[2].filter(function (j) { return j[3] === r[6]; })
                .map(function (j) { return { id: Number(j[0]), title: j[1], owner: j[2], held: j[4] === "pending-held", kb: Number(j[5]) }; })
        };
    }) };
}

// The settings of one printer from `ipptool -t` over ipp/settings.test, or
// null when CUPS did not answer them. Each is { option, label, value,
// choices }, a choice { value, text }; one with no choice to make is left
// out. CUPS sends a queue's own default before its driver's (ipp.c,
// copy_printer_attrs), so the first line of a name counts. ipptool fails an
// answer that repeats a name, yet prints it whole with its status.
function settingsReading(code, stdout) {
    if (code !== 0 && !/^ +status-code = successful-ok\b/m.test(stdout)) return null;
    var found = {};
    String(stdout).split("\n").forEach(function (line) {
        var m = /^ +([a-z-]+) \([^)]*\) = (.*)$/.exec(line);
        if (m !== null && found[m[1]] === undefined) found[m[1]] = ippText(m[2]);
    });
    return SETTINGS.map(function (s) {
        function stored(value) { return s.numbers !== undefined && s.numbers[value] || value; }
        return {
            option: s.option, label: s.label, value: stored(found[s.option + "-default"] || ""),
            choices: (found[s.option + "-supported"] || "").split(",")
                .filter(function (value) { return value !== "" && !/^custom_(min|max)_/.test(value); })
                .map(function (value) { return { value: stored(value), text: choiceText(s, stored(value)) }; })
        };
    }).filter(function (s) { return s.choices.length > 1; });
}

// The words for VALUE of the setting S. A paper size VGS does not know by
// name reads with its size.
function choiceText(s, value) {
    if (s.names !== undefined) return s.names[value] || words(value);
    var m = /^([a-z]+_([a-z0-9.-]+))_([0-9.]+)x([0-9.]+)(mm|in)(.*)$/.exec(value);
    if (m === null) return words(value);
    var size = m[3] + " × " + m[4] + " " + m[5];
    var name = PAPER_NAMES[m[1]] || (/^iso_[ab][0-9]+$/.test(m[1]) ? m[2].toUpperCase()
        : /^[0-9.]+x[0-9.]+$/.test(m[2]) ? size : words(m[2]) + " (" + size + ")");
    return m[6] === "" ? name : name + ", " + words(m[6]).toLowerCase();
}
function words(value) {
    var text = String(value).replace(/[_-]+/g, " ").trim();
    return text.charAt(0).toUpperCase() + text.slice(1);
}

// The argv that asks the printer at URI whether it is there. ipptool's `-T`
// starts only once it has connected, which it tries for 30 seconds
// (ipptool.c, do_tests), so timeout bounds the whole request.
function onlineArgv(uri, test) { return ["timeout", "--foreground", String(ONLINE_TIMEOUT_S), "ipptool", "-t", uri, test]; }
// Whether that printed an answer, a refusal included.
function answered(stdout) { return /^ +(printer-state \([^)]*\) = |status-code = client-error-)/m.test(stdout); }
// The addresses of PRINTERS that take the question, each once.
function askable(printers) {
    return printers.map(function (p) { return p.uri; }).filter(function (uri, at, all) { return /^ipps?:\/\//.test(uri) && all.indexOf(uri) === at; });
}

// --- the watcher --------------------------------------------------------

// One line of bin/printers-watch: { kind: "ready" }, { kind: "event",
// name } for a CUPS notification, else { kind: "unknown" }.
function watchLine(line) {
    if (/^ready subscription=[0-9]+$/.test(line)) return { kind: "ready" };
    var m = /^event ([A-Za-z]+)$/.exec(line);
    if (m !== null) return { kind: "event", name: m[1] };
    return { kind: "unknown" };
}

// --- the pane's views ---------------------------------------------------

// The open views of the pane: { leases, next }. The watcher, and with it
// the CUPS subscription, runs only while a lease is open, since nothing but
// the pane shows live printer state.
function viewIdle() { return { leases: [], next: 1 }; }

// A new lease: { state, id }.
function viewBegin(state) { return { state: { leases: state.leases.concat([state.next]), next: state.next + 1 }, id: state.next }; }

// The end of lease ID: { state, known }, `known` false for an id no lease
// holds.
function viewEnd(state, id) {
    var at = state.leases.indexOf(id);
    if (at === -1) return { state: state, known: false };
    var leases = state.leases.slice();
    leases.splice(at, 1);
    return { state: { leases: leases, next: state.next }, known: true };
}

// --- changes ------------------------------------------------------------

// A change: { kind, target, phase, problem }, `kind` add, default, remove,
// resume, option or cancel, `phase` idle, running, done or failed, `problem`
// a PROBLEM_TEXT key once failed.
function opIdle() { return { kind: "", target: "", phase: "idle", problem: "" }; }
function opBegin(kind, target) { return { kind: kind, target: target, phase: "running", problem: "" }; }
// OP after bin/printers-change ended and printed STDOUT.
function opEnd(op, stdout) {
    var m = /^change=(?:done|failed problem=([a-z-]+))/.exec(stdout);
    var problem = m === null ? "failed" : m[1] || "";
    return { kind: op.kind, target: op.target, phase: problem === "" ? "done" : "failed", problem: problem };
}

// The sentence for a failure KEY, "" for none.
function problemText(key) { return key === "" ? "" : PROBLEM_TEXT[key] || PROBLEM_TEXT.failed; }

// --- found printers -----------------------------------------------------

// Where URI's printer listens, "" for no network address. The port counts:
// ipp-usb serves every USB printer at one host name and path.
function endpoint(uri) {
    var m = /^(?:ipps?|lpd):\/\/(\[[^\]]*\]|[^:\/?]+)(?::([0-9]+))?(\/[^?]*)?/i.exec(uri);
    return m === null ? "" : m[1].toLowerCase().replace(/\.$/, "") + ":" + (m[2] || "631") + (m[3] || "/");
}

// Whether PRINTERS hold the printer at one of URIS, or the one that
// announces itself as NAME: a queue's dnssd address holds that name, and
// CUPS announces a queue this computer shares under its own.
function alreadyAdded(printers, uris, name) {
    return printers.some(function (p) {
        var service = /^dnssd:\/\/(.*?)\._[a-z-]+\._tcp/.exec(p.uri);
        return name !== "" && (p.shared === name || service !== null && decodeURIComponent(service[1]) === name)
            || uris.some(function (uri) { return endpoint(uri) === endpoint(p.uri); });
    });
}

// What FIND_ARGV printed, CODE its exit status: { state: "found"|"failed",
// printers }, each { key, title, uri, uris }: `uri` the address VGS adds it
// at, plain ipp before ipps, "" for one that needs its maker's driver. A
// printer that announces itself more than once is one entry. Exit 0 and 1
// are a finished search and 2 a failed one, which can still have found some.
function foundReading(code, stdout) {
    var fields = String(stdout).split("\0");
    if (code < 0 || code > 2 || fields.length % 3 !== 1) return { state: "failed", printers: [] };
    var printers = [];
    for (var i = 0; i + 3 < fields.length; i += 3) {
        var name = fields[i], uri = fields[i + 1], formats = fields[i + 2].toLowerCase().split(",");
        if (printable(name) === "" || endpoint(uri) === "") continue;
        var entry = printers.find(function (p) { return p.key === name; });
        if (entry === undefined) printers.push(entry = { key: name, title: printable(name), uri: "", uris: [] });
        entry.uris.push(uri);
        var driverless = /^ipps?:/.test(uri) && DRIVERLESS_FORMATS.some(function (f) { return formats.indexOf(f) !== -1; });
        if (driverless && (entry.uri === "" || /^ipp:/.test(uri))) entry.uri = uri;
    }
    return { state: code === 2 && printers.length === 0 ? "failed" : "found", printers: printers };
}
// The printers of FOUND that PRINTERS do not hold.
function newPrinters(found, printers) { return found.filter(function (f) { return !alreadyAdded(printers, f.uris, f.key); }); }

function printable(text) { return String(text).replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, 127); }

// A queue name for a printer called TEXT that no name of TAKEN holds:
// letters, digits, `_`, `.` and `-`, other runs as one `_`, then `_2`,
// `_3` and on for a name taken. CUPS compares names without case.
function queueName(text, taken) {
    var base = String(text).replace(/[^A-Za-z0-9_.-]+/g, "_").replace(/^[_.-]+|[_.-]+$/g, "").slice(0, NAME_ROOM);
    if (base === "") base = "Printer";
    var lower = taken.map(function (name) { return String(name).toLowerCase(); });
    var name = base;
    for (var n = 2; lower.indexOf(name.toLowerCase()) !== -1; n++) name = base + "_" + n;
    return name;
}

// The address field's TEXT as a printer: { ok: true, uri, host }, or
// { ok: false, problem } with `address` or `scheme`. A host alone, a host
// and port, or an ipp:// or ipps:// address; a missing path is the IPP
// Everywhere path.
function addressDevice(text) {
    var t = String(text).trim();
    if (t === "" || t.length > 512 || /[\s\x00-\x1f\x7f]/.test(t)) return { ok: false, problem: "address" };
    var scheme = "ipp";
    var rest = t;
    var m = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/(.*)$/.exec(t);
    if (m !== null) {
        scheme = m[1].toLowerCase();
        if (scheme !== "ipp" && scheme !== "ipps") return { ok: false, problem: "scheme" };
        rest = m[2];
    }
    var slash = rest.indexOf("/");
    var authority = slash === -1 ? rest : rest.slice(0, slash);
    var path = slash === -1 ? "" : rest.slice(slash);
    var hm = /^(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?)(?::([0-9]{1,5}))?$/.exec(authority);
    if (hm === null || (hm[2] !== undefined && Number(hm[2]) > 65535)) return { ok: false, problem: "address" };
    if (path === "" || path === "/") path = DEFAULT_PATH;
    return { ok: true, uri: scheme + "://" + authority + path, host: hm[1] };
}

// --- what the screens draw ----------------------------------------------

// The status `printing`, the Setup step. CUPSMISSING says the scan found a
// command of CUPS_COMMANDS missing, READING is the last read, and STEP the
// service-cups system step's state, "" before the core's first probe ends.
// A service that answered beats a step read earlier, and a list VGS could
// not read says nothing about the service. Printing that is not installed
// names the one install action (`action: "tools"`,
// PluginLogic.STATUS_TOOLS_ACTION).
function printingView(reading, cupsMissing, step) {
    if (cupsMissing) return { tone: "warning", text: "Printing is not installed.", action: "tools", hint: "Install printing to use printers" };
    if (reading.state === "read") {
        var count = reading.printers.length;
        return { tone: "ok", text: count === 0 ? "No printers" : count === 1 ? "1 printer" : count + " printers" };
    }
    if (reading.running === true) return { tone: "ok", text: "Printing is on." };
    switch (step) {
    case "": return { tone: "info", text: "Checking printing", pending: true };
    case "ready": return { tone: "ok", text: "Printing is on." };
    case "needed":
    case "nixos": return { tone: "warning", text: "Printing is off.", action: true };
    case "denied": return { tone: "warning", text: "Turned off", available: false,
        hint: "An administrator turned printing off on this computer. It stays off until they turn it back on." };
    case "absent": return { tone: "warning", text: "Printing is off.", available: false, hint: "VGS found no printing service on this computer that it can turn on." };
    default: return { tone: "warning", text: "Printing is off.", available: false, hint: "VGS could not check printing. Turn Printers off and on to check again." };
    }
}

// What the printer P does now: { text, tone, resume }, `tone` "" where all
// is well and `resume` whether Resume helps. UNREACHED lists the addresses
// that did not answer. CUPS's message for a printer a person paused is
// "Paused" (ipp.c, stop_printer).
function printerState(p, unreached) {
    if (p.state === "stopped" && p.message !== "" && p.message !== "Paused") return { text: "Stopped: " + p.message, tone: "danger", resume: true };
    if (p.state === "stopped" || !p.accepting) return { text: "Paused", tone: "warning", resume: true };
    if (unreached.indexOf(p.uri) !== -1 || p.reasons.indexOf("offline-report") !== -1) return { text: "Offline", tone: "warning", resume: false };
    return { text: p.state === "printing" ? "Printing" : p.reasons.indexOf("hold-new-jobs") !== -1 ? "Holding new jobs" : "Ready", tone: "", resume: false };
}
function jobCount(n) { return n === 1 ? "1 job" : n + " jobs"; }

// One DeviceList row per printer, which opens its page; `printer`, `state`
// and `tone` are the page's.
function printerRows(printers, unreached) {
    return printers.map(function (p) {
        var state = printerState(p, unreached);
        return {
            key: p.name, text: p.title, opens: true, printer: p, state: state.text, tone: state.tone, secondary: state.text + (p.jobs.length === 0 ? "" : " · " + jobCount(p.jobs.length)),
            secondaryTone: state.tone === "danger" ? "danger" : "", iconName: state.tone === "" ? "printer" : "printer-x",
            badge: p.isDefault ? "Default" : "", badgeTone: "accent", isDefault: p.isDefault, resume: state.resume
        };
    });
}
function printerMenu(row) {
    return (row.resume ? [{ key: "resume", text: "Resume", iconName: "play" }] : [])
        .concat(row.isDefault ? [] : [{ key: "default", text: "Set as default", iconName: "printer-check" }], [{ key: "remove", text: "Remove", iconName: "trash" }]);
}

// A waiting job's name and its line. CUPS hides the title and the owner of
// another person's job.
function jobTitle(job) { return job.owner === "" ? "Another person's job" : job.title || "Untitled"; }
function jobDetail(job) {
    var size = !(job.kb > 0) ? "" : job.kb < 1024 ? job.kb + " KB" : (job.kb / 1024).toFixed(1) + " MB";
    return [job.owner, size, job.held ? "On hold" : ""].filter(function (part) { return part !== ""; }).join(" · ");
}

// One DeviceList row per found printer.
function foundRows(found) {
    return found.map(function (f) {
        return { key: f.key, text: f.title, iconName: "printer", addable: f.uri !== "", secondary: f.uri === "" ? "Needs its maker's driver, so VGS cannot add it" : "" };
    });
}
// The line beside the search, STATE the search's and COUNT the rows shown.
function searchLine(state, count) {
    if (state === "finding") return "Searching your network";
    if (state === "failed") return "VGS could not search your network. Add the printer by its address.";
    return state === "found" && count === 0 ? "No new printer answered in " + FIND_TIMEOUT_S + " seconds. Search again, or add the printer by its address." : "";
}
