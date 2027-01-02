#!/usr/bin/env node
// vgs.printers's decisions under the same loader as QML, and the program
// that makes its changes. The inputs are the shapes CUPS 2.4.20's own
// commands print: ipptool.c's print_csv for the list, print_attr and the
// failed-test report for a printer's settings, and ippfind.c's exec_program
// for the search, over the text ippAttributeString writes. bin/printers-change
// runs against a bus this test serves. Each control below plants one defect
// in a copy of the logic; the suite must turn red on every one.
// loads: scripts/smoke/fixtures/devices/cups.py -- the test executes the CUPS stand-in directly
// loads: shell/plugins/vgs.printers/ipp/list.test -- ipptool reads this file inside the private network namespace
// loads: bin/lib/dbus_wire.py -- the served bus and bin/printers-change import it from a folder they are given
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("node:assert/strict");
const { spawn, spawnSync } = require("child_process");
const { load } = require("../bin/lib/qml-library.js");
const repo = path.join(__dirname, "..");
const plugin = path.join(repo, "shell/plugins/vgs.printers");
const file = path.join(plugin, "PrintersLogic.js");
const pluginLogic = load(path.join(__dirname, "../shell/Core/PluginLogic.js"));
const setup = load(path.join(__dirname, "../shell/Commons/SetupState.js"));
const running = { enabled: true, startState: "running" };
const judged = pluginLogic.validateManifest(JSON.parse(fs.readFileSync(path.join(plugin, "manifest.json"), "utf8")), plugin);
assert.ok(judged.ok, `the Printers manifest is accepted: ${judged.error}`);
const plain = value => JSON.parse(JSON.stringify(value));

const HEADS = [
    "printer-name,printer-info,printer-state,printer-state-reasons,printer-state-message,printer-is-accepting-jobs,printer-uri-supported,printer-dns-sd-name,device-uri",
    "printer-name",
    "job-id,job-name,job-originating-user-name,job-printer-uri,job-state,job-k-octets"
];
const list = (printers, fallback, jobs) => [HEADS[0], ...printers, HEADS[1], ...fallback, HEADS[2], ...jobs, ""].join("\n");
const HALL = 'Hall,"Hall \\\\\\"big\\\\\\", 2nd floor",idle,none,Waiting for job to complete.,true,ipp://localhost/printers/Hall,no-value,"ipp://\\\\[2001:db8::7]:631/ipp/print"';
const busy = list([
    HALL,
    'Lab,,stopped,"media-jam-error,paused",Paper jam,true,ipp://localhost/printers/Lab,no-value,usb://Brother/HL',
    "Office,Office Printer,processing,none,,true,ipp://localhost/printers/Office,Office @ desk,ipp://office.local/ipp/print"
], ["Office"], [
    '100,"Report, final",ana,ipp://localhost/printers/Office,processing,2048',
    "101,,,ipp://localhost/printers/Office,pending-held,12"
]);
const hall = { name: "Hall", title: 'Hall "big", 2nd floor', state: "idle", reasons: ["none"], message: "Waiting for job to complete.", accepting: true,
    target: "ipp://localhost/printers/Hall", shared: "no-value", uri: "ipp://[2001:db8::7]:631/ipp/print", isDefault: false, jobs: [] };

// ipptool -t over ipp/settings.test: as it prints a driver's defaults, and
// after the queue got its own media and sides, whose names then repeat.
const offered = [
    "        media-default (keyword) = iso_a4_210x297mm",
    "        media-supported (1setOf keyword) = na_letter_8.5x11in,iso_a4_210x297mm,om_small-photo_100x150mm,custom_min_10x10mm,custom_max_216x356mm",
    "        sides-default (keyword) = one-sided",
    "        sides-supported (1setOf keyword) = one-sided,two-sided-long-edge,two-sided-short-edge",
    "        print-color-mode-default (keyword) = monochrome",
    "        print-color-mode-supported (keyword) = monochrome",
    "        print-quality-supported (1setOf enum) = draft,normal,high",
    ""
];
const passed = ['"settings.test":', "    Get the printer's settings                                           [PASS]", "        print-quality-default (enum) = normal"].concat(offered).join("\n");
const own = ['"settings.test":', "    Get the printer's settings                                           [FAIL]", "        RECEIVED: 4096 bytes in response",
    "        status-code = successful-ok (successful-ok)", '        Duplicate "media-default" attribute in printer-attributes-tag group',
    "        media-default (keyword) = na_letter_8.5x11in", "        sides-default (keyword) = two-sided-long-edge", "        print-quality-default (enum) = high"].concat(offered).join("\n");
const refusedSettings = ['"settings.test":', "    Get the printer's settings                                           [FAIL]", "        RECEIVED: 120 bytes in response",
    "        status-code = client-error-not-found (The printer or class does not exist.)", ""].join("\n");

const found = services => services.map(service => service.join("\0") + "\0").join("");

function suite(logic) {
    // The list, one row per output, no printer first.
    for (const [name, code, text, want] of [
        ["no printer, no default and no job is an empty list", 0, list([], [], []), { state: "read", printers: [] }],
        ["escaped, quoted, hidden and empty values", 0, busy, { state: "read", printers: [hall,
            { name: "Lab", title: "Lab", state: "stopped", reasons: ["media-jam-error", "paused"], message: "Paper jam", accepting: true,
                target: "ipp://localhost/printers/Lab", shared: "no-value", uri: "usb://Brother/HL", isDefault: false, jobs: [] },
            { name: "Office", title: "Office Printer", state: "printing", reasons: ["none"], message: "", accepting: true,
                target: "ipp://localhost/printers/Office", shared: "Office @ desk", uri: "ipp://office.local/ipp/print", isDefault: true, jobs: [
                    { id: 100, title: "Report, final", owner: "ana", held: false, kb: 2048 }, { id: 101, title: "", owner: "", held: true, kb: 12 }] }] }],
        ["a failed request", 1, "", { state: "failed", running: true, reason: "exit=1" }],
        ["a command that never started", -1, "", { state: "failed", running: true, reason: "exit=-1" }],
        ["a table missing", 0, HEADS[0] + "\n" + HEADS[1] + "\n", { state: "failed", running: true, reason: "tables=2" }],
        ["a row cut short", 0, HEADS[0] + '\nHall,"Hall', { state: "failed", running: true, reason: "cut" }],
        ["a row before any table", 0, "Hall\n" + list([], [], []), { state: "failed", running: true, reason: "cut" }],
        ["a line break in a description, a message and a job's name, none of them quoted", 0, list([
            "Lab,Lab\nprinter-name,stopped,none,No\npaper,true,ipp://localhost/printers/Lab,no-value,usb://Brother/HL", HALL], [], ["7,Two\nlines,ana,ipp://localhost/printers/Lab,pending,1"]),
            { state: "read", printers: [{ name: "Lab", title: "Lab printer-name", state: "stopped", reasons: ["none"], message: "No paper", accepting: true,
                target: "ipp://localhost/printers/Lab", shared: "no-value", uri: "usb://Brother/HL", isDefault: false, jobs: [{ id: 7, title: "Two lines", owner: "ana", held: false, kb: 1 }] }, hall] }],
        ["a state CUPS does not name", 0, list([HALL.replace(",idle,", ",7,")], [], []), { state: "failed", running: true, reason: "printer" }]
    ]) assert.deepEqual(plain(logic.listReading(code, text)), want, name);
    for (const [line, want] of [["scheduler is running\nno system default destination\n", "running"], ["scheduler is running\nsystem default destination: Lab\n", "running"], ["scheduler is not running\n", "down"], ["", "failed"], ["lpstat: other\n", "failed"]])
        assert.equal(logic.schedulerReading(line).state, want, JSON.stringify(line));

    // A printer's settings.
    const settings = logic.settingsReading(0, passed);
    assert.deepEqual(plain(settings.map(s => [s.option, s.value])), [["media", "iso_a4_210x297mm"], ["sides", "one-sided"], ["print-quality", "4"]], "a setting with one choice is left out");
    assert.deepEqual(plain(settings[0].choices.map(c => c.text)), ["US Letter", "A4", "Small photo (100 × 150 mm)"]);
    assert.deepEqual(plain(settings[2].choices), [{ value: "3", text: "Draft" }, { value: "4", text: "Normal" }, { value: "5", text: "High" }]);
    assert.deepEqual(plain((logic.settingsReading(1, own) || []).map(s => s.value)), ["na_letter_8.5x11in", "two-sided-long-edge", "5"], "the queue's own default comes before its driver's");
    assert.equal(logic.settingsReading(1, refusedSettings), null, "a refusal is no reading");
    assert.equal(logic.statusLine(refusedSettings), "status-code = client-error-not-found (The printer or class does not exist.)");
    assert.deepEqual(plain(logic.settingsReading(0, passed.replace("na_letter_8.5x11in", "<img src=x>"))[0].choices.map(c => c.text)), ["A4", "Small photo (100 × 150 mm)"], "a name with markup is no choice");
    assert.equal(logic.settingsReading(-1, ""), null, "no answer is no reading");
    for (const [value, want] of [["na_5x7_5x7in", "5 × 7 in"], ["jis_b5_182x257mm", "B5 (182 × 257 mm)"], ["iso_a4_210x297mm_borderless", "A4, borderless"], ["A4", "A4"]])
        assert.equal(logic.choiceText(logic.SETTINGS[0], value), want, value);

    // Whether a printer answers.
    for (const [name, text, want] of [
        ["an answer", "    Ask the printer  [PASS]\n        printer-state (enum) = idle\n", true],
        ["an answer ipptool fails for its version", "    Ask the printer  [FAIL]\n        status-code = successful-ok (successful-ok)\n        printer-state (enum) = idle\n", true],
        ["a printer that asks for a sign-in", "    Ask the printer  [FAIL]\n        status-code = client-error-not-authenticated (Unauthorized)\n", true],
        ["no answer in time", "    Ask the printer  [FAIL]\n        status-code = server-error-service-unavailable (Connection timed out)\n", false],
        ["no connection", "", false]
    ]) assert.equal(logic.answered(text), want, name);
    assert.deepEqual(plain(logic.askable([{ uri: "ipp://a/" }, { uri: "usb://b" }, { uri: "ipps://c/" }, { uri: "ipp://a/" }])), ["ipp://a/", "ipps://c/"]);

    for (const [line, want] of [
        ["ready subscription=7", { kind: "ready" }],
        ["event PrinterAdded", { kind: "event", name: "PrinterAdded" }],
        ["event Printer Added", { kind: "unknown" }],
        ["ready", { kind: "unknown" }]
    ]) assert.deepEqual(plain(logic.watchLine(line)), want, line);

    // A change's end.
    const begun = logic.opBegin("add", "Lab");
    assert.equal(begun.phase, "running");
    for (const [text, phase, problem] of [["change=done\n", "done", ""], ["change=failed problem=added-stopped call=PrinterSetEnabled detail=x\n", "failed", "added-stopped"], ["", "failed", "failed"]])
        assert.deepEqual(plain(logic.opEnd(begun, text)), { kind: "add", target: "Lab", phase, problem }, JSON.stringify(text));

    // The pane's view leases: each end closes its own lease once.
    let views = logic.viewIdle();
    const first = logic.viewBegin(views);
    const second = logic.viewBegin(first.state);
    assert.deepEqual([first.id, second.id], [1, 2]);
    assert.deepEqual(plain(second.state.leases), [1, 2]);
    assert.deepEqual(plain(logic.viewEnd(second.state, 2).state.leases), [1]);
    const ended = logic.viewEnd(second.state, 1);
    assert.deepEqual([ended.known, plain(ended.state.leases)], [true, [2]]);
    assert.deepEqual([logic.viewEnd(ended.state, 1).known, plain(logic.viewEnd(ended.state, 1).state.leases)], [false, [2]]);
    assert.deepEqual(plain(logic.viewEnd(ended.state, 2).state.leases), []);
    assert.equal(logic.viewBegin(logic.viewEnd(ended.state, 2).state).id, 3);

    // The search: one entry per printer, plain ipp first, addable by format.
    const ipp = "ipp://hall.local:631/ipp/print", ipps = "ipps://hall.local:443/ipp/print", pdf = "application/postscript,application/pdf";
    const entry = (name, uri, uris) => ({ name, uri, uris });
    for (const [name, code, services, state, want] of [
        ["nothing announced", 1, [], "found", []],
        ["a failed search", 2, [], "failed", []],
        ["a printer found before the search failed", 2, [["Hall", ipp, pdf]], "found", [entry("Hall", ipp, [ipp])]],
        ["one printer, three announcements", 0, [["Hall", ipps, pdf], ["Hall", ipp, "IMAGE/URF"], ["Hall", "lpd://hall.local:515/", ""]], "found", [entry("Hall", ipp, [ipps, ipp, "lpd://hall.local:515/"])]],
        ["a printer that needs its maker's driver", 0, [["Old", "lpd://old.local:515/", pdf], ["Older", "ipp://older.local/", "application/postscript"]], "found",
            [entry("Old", "", ["lpd://old.local:515/"]), entry("Older", "", ["ipp://older.local/"])]],
        ["a name with line breaks and quotes", 0, [["Lab\n\"x\"", ipp, pdf]], "found", [entry("Lab \"x\"", ipp, [ipp])]]
    ]) assert.deepEqual(plain(logic.foundReading(code, found(services))), { state, printers: want }, name);
    for (const [name, code, text] of [["a record cut short", 0, "Hall\0" + ipp], ["a refused argument", 3, ""], ["a failed start", -1, ""]])
        assert.equal(logic.foundReading(code, text).state, "failed", name);
    // Already added, by address or by the name a dnssd address or CUPS's own
    // announcement holds; two USB printers differ by port alone.
    for (const [name, printer, want] of [
        ["the same host and path over ipps", { uri: "ipps://HALL.local./ipp/print", shared: "no-value" }, true],
        ["its service name", { uri: "dnssd://Hall%20%C3%A9._ipp._tcp.local/?uuid=1", shared: "no-value" }, true],
        ["this computer's own shared printer", { uri: "usb://Hall", shared: "Hall é" }, true],
        ["another port of the host", { uri: "ipp://hall.local:60001/ipp/print", shared: "no-value" }, false],
        ["another printer", { uri: "usb://Hall", shared: "no-value" }, false]
    ]) assert.equal(logic.newPrinters([entry("Hall é", ipp, [ipp])], [printer]).length === 0, want, name);

    for (const [text, taken, want] of [
        ["Lab Printer", [], "Lab_Printer"],
        ["HP LaserJet 400 (M401)", [], "HP_LaserJet_400_M401"],
        ["Büro", [], "B_ro"],
        ["  ", [], "Printer"],
        ["lab.local", [], "lab.local"],
        ["Lab", ["lab"], "Lab_2"],
        ["Lab", ["Lab", "Lab_2"], "Lab_3"],
        ["#/", [], "Printer"],
        ["x".repeat(200), [], "x".repeat(100)]
    ]) assert.equal(logic.queueName(text, taken), want, text);

    for (const [text, want] of [
        ["printer.local", { ok: true, uri: "ipp://printer.local/ipp/print", host: "printer.local" }],
        [" 192.0.2.7 ", { ok: true, uri: "ipp://192.0.2.7/ipp/print", host: "192.0.2.7" }],
        ["printer.local:8631", { ok: true, uri: "ipp://printer.local:8631/ipp/print", host: "printer.local" }],
        ["ipps://printer.local/ipp/print", { ok: true, uri: "ipps://printer.local/ipp/print", host: "printer.local" }],
        ["IPP://printer.local/", { ok: true, uri: "ipp://printer.local/ipp/print", host: "printer.local" }],
        ["ipp://[2001:db8::7]:631/printers/lab", { ok: true, uri: "ipp://[2001:db8::7]:631/printers/lab", host: "[2001:db8::7]" }],
        ["", { ok: false, problem: "address" }],
        ["printer local", { ok: false, problem: "address" }],
        ["lpd://printer.local/queue", { ok: false, problem: "scheme" }],
        ["user@printer.local", { ok: false, problem: "address" }],
        ["printer.local:99999", { ok: false, problem: "address" }],
        ["-printer", { ok: false, problem: "address" }],
        ["printer.local/a\tb", { ok: false, problem: "address" }]
    ]) assert.deepEqual(plain(logic.addressDevice(text)), want, JSON.stringify(text));

    // The step against Settings' own judge: every state of the core's
    // step, with no pane open and nothing read, then a reading against it.
    const unread = { state: "unread" }, down = { state: "down" }, read = n => ({ state: "read", printers: Array(n).fill({}) }), failed = { state: "failed", running: true, reason: "row" };
    const cupsMissing = pluginLogic.requirementRows(judged.manifest, logic.CUPS_COMMANDS, {});
    for (const [name, reading, missing, step, shown, button, needed] of [
        ["not installed", unread, true, "absent", "todo", "install", true],
        ["the first check still open", unread, false, "", "checking", null, false],
        ["on, with no pane open", unread, false, "ready", "done", null, false],
        ["off", unread, false, "needed", "todo", "status", true],
        ["off on NixOS", unread, false, "nixos", "todo", "status", true],
        ["turned off by an administrator", unread, false, "denied", "unavailable", null, false],
        ["no service", unread, false, "absent", "unavailable", null, false],
        ["a check that failed", unread, false, "unknown", "unavailable", null, false],
        ["a read that finds it off", down, false, "needed", "todo", "status", true],
        ["a read that finds it off beats a step that says it runs", down, false, "ready", "unavailable", null, false],
        ["a check with no clear answer says nothing about a step that says it runs", { state: "failed", running: false, reason: "scheduler-line" }, false, "ready", "unavailable", null, false],
        ["no printer is no fault", read(0), false, "ready", "done", null, false],
        ["an answer beats an older step", read(2), false, "needed", "done", null, false],
        ["a list VGS could not read is no setup step", failed, false, "ready", "done", null, false],
        ["a list VGS could not read proves the service runs", failed, false, "needed", "done", null, false]
    ]) {
        const value = plain(logic.printingView(reading, missing, step));
        const written = pluginLogic.statusWrite(judged.manifest, {}, "printing", value);
        assert.equal(written.ok, true, name + ": the status judge admits the value " + JSON.stringify(written));
        const entryRow = pluginLogic.statusRows(judged.manifest, { printing: value }).find(row => row.key === "printing");
        const requirements = missing ? cupsMissing : [];
        const drawn = setup.stepButton(entryRow, requirements);
        assert.deepEqual([setup.stepReading(entryRow, running, requirements), setup.attentionCount(setup.setupProblems([entryRow], [], running)) === 1, drawn === null ? null : drawn.kind],
            [shown, needed, button], name);
    }

    // A refusal before the first table and a damaged reply require
    // different guidance. Neither can stand for an empty printer list.
    const refused = logic.listReading(1, "", 'ipptool: Unable to connect to "localhost" on port 631 - Connection refused');
    const damaged = logic.listReading(0, HEADS[0] + "\n");
    const printingRow = state => pluginLogic.statusRows(judged.manifest, { printing: logic.printingView(down, false, state) }).find(row => row.key === "printing");
    for (const [name, reading, cups, helper, state, text, action, canAdd, empty] of [
        ["no printing", unread, "missing", "present", "absent", "Printing is not installed.", "Install printing", false, false],
        ["scheduler stopped", down, "down", "present", "needed", "The printing service is stopped.", "Turn on printing", false, false],
        ["masked", down, "down", "present", "denied", "An administrator turned printing off on this computer.", "", false, false],
        ["no answer", refused, "failed", "present", "ready", "The printing service did not answer. Try again, or restart the computer if this stays.", "", true, false],
        ["bad answer", damaged, "failed", "present", "ready", "The printing service answered, but VGS could not read its list. Try again.", "", true, false],
        ["a silent scheduler", logic.schedulerReading("", 137), "failed", "present", "unknown", "The printing service did not answer. Try again, or restart the computer if this stays.", "", false, false],
        ["a silent list", logic.listReading(137, ""), "failed", "present", "ready", "The printing service did not answer. Try again, or restart the computer if this stays.", "", true, false],
        ["unknown scheduler", logic.schedulerReading(""), "failed", "present", "unknown", "VGS could not check if the printing service is running.", "", false, false],
        ["could not start the reader", logic.listReading(-1, ""), "failed", "present", "ready", "VGS could not start the program that reads the printer list.", "", true, false],
        ["empty list", read(0), "read", "present", "ready", "", "", true, true],
        ["listed", read(1), "read", "present", "ready", "", "", true, false],
        ["missing helper", read(0), "read", "missing", "ready", "", "", false, false],
        ["missing helper and a bad answer", damaged, "failed", "missing", "ready", "The printing service answered, but VGS could not read its list. Try again.", "", false, false]
    ]) {
        const view = { cups, fault: logic.listFault(reading), helper, printers: reading.printers || [], watch: "ready" };
        const page = logic.pageState(view, printingRow(state), helper === "missing" ? [logic.HELPER] : []);
        assert.deepEqual([page.canAdd, page.empty, page.helper !== null], [canAdd, empty, helper === "missing"], name);
        assert.equal(page.notice === null, text === "", name);
        if (page.notice === null) continue;
        assert.ok(page.notice.text.startsWith(text), name);
        assert.equal(page.notice.action, action, name);
        assert.equal(page.notice.retry, cups !== "missing", name);
        if (cups === "missing") assert.deepEqual(plain(page.notice.tools), plain(logic.CUPS_COMMANDS));
    }
    const missingLibrary = logic.watchEnd("printers-watch: refused: subscribe=failed\nprinters-subscription: missing=libcups.so.2\n");
    for (const [watch, missing, action, text] of [
        ["off", ["dbus-monitor"], "Install dbus-monitor", "The program dbus-monitor is missing. Try again reads it anew."],
        [missingLibrary, [], "", "Printing is damaged on this computer. A part of CUPS, libcups.so.2, is missing. Install CUPS again."],
        [logic.watchEnd("printers-watch: refused: subscribe=failed"), [], "", "This list does not update by itself at the moment. Try again to see changes."]
    ]) {
        const page = logic.pageState({ cups: "read", printers: [], helper: "present", watch }, printingRow("ready"), missing);
        assert.ok(page.canAdd && page.empty && page.notice.text.includes(text), text);
        assert.equal(page.notice.action, action, text);
        assert.deepEqual(plain(page.notice.tools).sort(), missing.slice().sort(), text);
        assert.equal(page.notice.retry, true, text);
    }

    for (const [missing, action] of [
        [["python3"], "Install Python"],
        [[logic.HELPER], "Install the printer helper"],
        [["python3", logic.HELPER], "Install Python and the printer helper"]
    ]) {
        for (const cups of ["read", "failed"]) {
            const page = logic.pageState({ cups, fault: "unreadable", printers: [], watch: "off" }, printingRow("ready"), missing);
            assert.equal(page.canAdd, false, action);
            assert.equal(page.empty, false, action);
            assert.equal(page.helper.action, action);
            assert.deepEqual(plain(page.helper.tools), missing);
            assert.ok(page.helper.text.includes("add or change printers"));
            assert.equal(page.helper.text.includes("update the list automatically"), missing.includes("python3"));
        }
    }

    // The rows and the words.
    const printers = logic.listReading(0, busy).printers;
    const service = { cups: "read", printers, unreached: ["ipp://[2001:db8::7]:631/ipp/print"], asking: false, watch: "ready", op: logic.opIdle(),
        found: { state: "found", printers: [entry("Hall", ipp, [ipp]), entry("Old", "", ["lpd://old.local:515/"])] }, settings: { name: "Office", state: "read", list: settings }, helper: "present" };
    const view = plain(logic.printersView(service));
    assert.deepEqual([view.found.printers, view.jobs.map(job => job.id)], [[{ name: "Hall", addable: true }, { name: "Old", addable: false }], [100, 101]]);
    assert.equal(/:\/\//.test(JSON.stringify(view)), false, "no address is published");
    const rows = logic.printerRows(view.printers);
    assert.deepEqual(plain(rows.map(r => [r.key, r.secondary, r.secondaryTone, r.badge, r.opens])), [
        ["Hall", "Offline", "", "", true], ["Lab", "Stopped: Paper jam", "danger", "", true], ["Office", "Printing · 2 jobs", "", "Default", true]]);
    assert.deepEqual(plain(rows.map(row => logic.printerMenu(row).map(item => item.key))), [["default", "remove"], ["resume", "default", "remove"], ["remove"]]);
    const twins = [["Lab", "Lab"], ["Lab_2", "Lab"], ["Hall", "Hall"]].map(([name, title]) => ({ name, title, state: "Ready", tone: "", resume: false, isDefault: false, waiting: 0 }));
    assert.deepEqual(plain(logic.printerRows(twins).map(row => row.text)), ["Lab", "Lab (Lab_2)", "Hall"], "printers of one description read apart");

    // The longest lists CUPS and the network can send, each value as long
    // and as wide as it can be, against the core's own judge: the lists and
    // the end of a change are published, and an ordinary list is whole.
    const wide = "\u65e5".repeat(127), many = (n, make) => Array.from({ length: n }, (_, i) => make(i));
    const queue = (i, title) => Object.assign({}, hall, { name: '"'.repeat(120) + i, title, state: "stopped", message: wide, target: "t" + i, uri: "ipp://p" + i + "/", jobs: [] });
    const long = Object.assign({}, service, {
        printers: [Object.assign(queue(0, wide), { jobs: many(500, i => ({ id: i, title: wide, owner: wide, held: false, kb: 1e9 })) }), ...many(400, i => queue(i + 1, wide))],
        found: { state: "found", printers: many(400, i => entry(wide.slice(4) + i, "", ["lpd://x" + i + "/"])) },
        settings: { name: '"'.repeat(120) + 0, state: "read", list: logic.settingsReading(0, logic.SETTINGS.map(s => {
            const values = many(400, i => (i + "x").padEnd(255, "x"));
            return "        " + s.option + "-default (keyword) = " + values[0] + "\n        " + s.option + "-supported (1setOf keyword) = " + values.join() + "\n";
        }).join("")) },
        op: logic.opBegin("remove", '"'.repeat(127))
    });
    const step = pluginLogic.statusWrite(judged.manifest, {}, "printing", plain(logic.printingView(unread, false, "denied")));
    const first_ = pluginLogic.statusWrite(judged.manifest, step.values, "printers", plain(logic.printersView(long)));
    assert.equal(first_.ok, true, "the longest lists fit the status: " + first_.error);
    const last = pluginLogic.statusWrite(judged.manifest, first_.values, "printers", plain(logic.printersView(Object.assign({}, long, { op: logic.opEnd(long.op, "change=done\n") }))));
    assert.deepEqual([last.ok, last.values.printers.op.phase, last.values.printers.printers[0].waiting], [true, "done", 500]);
    assert.ok(last.values.printers.jobs.length > 0 && last.values.printers.found.printers.length > 0, "each list keeps its first entries");
    const site = logic.printersView(Object.assign({}, service, { printers: many(150, i => Object.assign({}, hall, { name: "Room_" + i, title: "Room " + i + " Printer" })) }));
    assert.equal(site.printers.length, 150, "a large site's printers are all listed");
    assert.deepEqual([0, 1, 2].map(logic.moreJobs), ["", "1 more job waiting", "2 more jobs waiting"]);
    const state = change => { const s = logic.printerState(Object.assign({}, hall, change), []); return [s.text, s.resume]; };
    for (const [name, change, want] of [
        ["ready", {}, ["Ready", false]],
        ["paused by a person", { state: "stopped", message: "Paused" }, ["Paused", true]],
        ["enabled but refusing jobs", { accepting: false, message: "Rejecting Jobs" }, ["Paused", true]],
        ["offline by CUPS's own report", { reasons: ["offline-report"] }, ["Offline", false]],
        ["holding new jobs", { reasons: ["hold-new-jobs"] }, ["Not printing new jobs", false]]
    ]) assert.deepEqual(plain(state(change)), want, name);
    assert.deepEqual(plain(printers[2].jobs.map(job => [logic.jobTitle(job), logic.jobDetail(job)])), [["Report, final", "ana · 2.0 MB"], ["Another person's job", "12 KB · On hold"]]);
    for (const key of Object.keys(logic.PROBLEM_TEXT)) assert.notEqual(logic.problemText(key), "", "a sentence for " + key);
    assert.equal(logic.problemText(""), "");
    assert.equal(logic.problemText("unheard-of"), logic.PROBLEM_TEXT.failed);
}

// The program that makes a change, against a bus in SCRATCH that answers
// call N with ANSWERS[N]: "" for done, text for CUPS's refusal, "!NAME" for
// a D-Bus error. It gives the calls, whether a second connection came, and
// what the program printed.
const BUS = `
import json, socket, sys, time
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import dbus_wire as wire
server = socket.socket(socket.AF_UNIX)
server.bind(sys.argv[2])
server.listen()
print("listening", flush=True)
sock, _ = server.accept()
until, answers, calls = time.monotonic() + 20, json.loads(sys.argv[3]), []
wire.read_exact(sock, 1, until)
wire.read_auth_line(sock, until)
wire.send(sock, b"OK 0\\r\\n", until)
wire.read_auth_line(sock, until)
while True:
    try:
        _, _, serial, fields, body = wire.read_message(sock, until)
    except OSError:
        break
    if fields[wire.MEMBER] == "Hello":
        wire.send(sock, wire.method_return(1, serial, ":1.1", "s", wire.pack_string(":1.1")), until)
        continue
    calls.append([fields[wire.MEMBER], fields[wire.SIGNATURE], body.hex()])
    answer = answers.pop(0)
    wire.send(sock, wire.error(9, serial, ":1.1", answer[1:], "text") if answer.startswith("!") else wire.method_return(9, serial, ":1.1", "s", wire.pack_string(answer)), until)
sys.stdin.read()
server.setblocking(False)
try:
    server.accept()
    more = True
except BlockingIOError:
    more = False
print(json.dumps({"calls": calls, "more": more}))
`;
const text = value => Buffer.concat([Buffer.from(Uint32Array.of(Buffer.byteLength(value)).buffer), Buffer.from(value + "\0")]);
const aligned = parts => parts.reduce((all, part) => Buffer.concat([all, Buffer.alloc((4 - all.length % 4) % 4), part]), Buffer.alloc(0)).toString("hex");
const word = value => Buffer.from(Uint32Array.of(value).buffer);

async function changes(scratch) {
    const program = path.join(plugin, "bin/printers-change");
    const helper = "!org.opensuse.CupsPkHelper.Mechanism.NotPrivileged";
    const addCalls = [["PrinterAdd", "sssss", aligned(["Lab", "ipp://lab.local/", "everywhere", "Lab é", ""].map(text))],
        ["PrinterSetEnabled", "sb", aligned([text("Lab"), word(1)])], ["PrinterSetAcceptJobs", "sbs", aligned([text("Lab"), word(1), text("")])]];
    let n = 0;
    for (const [name, args, answers, calls, printed] of [
        ["add makes its three calls", ["add", "Lab", "ipp://lab.local/", "Lab é"], ["", "", ""], addCalls, /^change=done\n$/],
        ["a refused prompt ends the change", ["add", "Lab", "ipp://lab.local/", "Lab é"], [helper], addCalls.slice(0, 1), /^change=failed problem=refused call=PrinterAdd /],
        ["a printer added and left paused", ["add", "Lab", "ipp://lab.local/", "Lab é"], ["", helper], addCalls.slice(0, 2), /^change=failed problem=added-stopped call=PrinterSetEnabled /],
        ["CUPS's refusal", ["default", "Lab"], ["The printer or class\ndoes not exist."], [["PrinterSetDefault", "s", aligned([text("Lab")])]], /^change=failed problem=cups call=PrinterSetDefault detail=The printer or class does not exist\.\n$/],
        ["an address where nothing answers", ["add", "Lab", "ipp://lab.local/", "Lab é"], ["server-error-device-error"], addCalls.slice(0, 1), /^change=failed problem=no-printer call=PrinterAdd detail=server-error-device-error\n$/],
        ["a printer started that still refuses jobs", ["resume", "Lab"], ["", helper], addCalls.slice(1), /^change=failed problem=resumed-refusing call=PrinterSetAcceptJobs /],
        ["no helper", ["remove", "Lab"], ["!org.freedesktop.DBus.Error.ServiceUnknown"], [["PrinterDelete", "s", aligned([text("Lab")])]], /^change=failed problem=helper-missing /],
        ["no answer from the helper", ["resume", "Lab"], ["!org.freedesktop.DBus.Error.NoReply"], addCalls.slice(1, 2), /^change=failed problem=timeout /],
        ["another failure", ["cancel", "7"], ["!org.freedesktop.DBus.Error.AccessDenied"], [["JobCancelPurge", "ib", aligned([word(7), word(0)])]], /^change=failed problem=failed /],
        // An array is its length in bytes, then its strings.
        ["a setting goes as an array of one", ["option", "Lab", "sides", "one-sided"], [""], [["PrinterAddOptionDefault", "ssas", aligned([text("Lab"), text("sides"), word(14), text("one-sided")])]], /^change=done\n$/]
    ]) {
        // Relative to SCRATCH: a socket's path holds 107 bytes at most.
        const socket = "bus-" + n++;
        const bus = spawn("python3", ["-c", BUS, path.join(repo, "bin/lib"), socket, JSON.stringify(answers)], { cwd: scratch, stdio: ["pipe", "pipe", "inherit"] });
        let said = "";
        const closed = new Promise(resolve => bus.on("close", resolve));
        await new Promise((resolve, reject) => {
            bus.stdout.on("data", data => { said += data; if (said === "listening\n") resolve(); });
            closed.then(code => reject(new Error(name + ": the bus ended before it listened, exit=" + code)));
        });
        const run = spawnSync(program, ["--tree", repo, ...args], { env: { PATH: process.env.PATH, LC_ALL: "C", DBUS_SYSTEM_BUS_ADDRESS: "unix:path=" + socket }, cwd: scratch, encoding: "utf8", timeout: 30000 });
        bus.stdin.end();
        assert.equal(await closed, 0, name + ": the bus ended well");
        const seen = JSON.parse(said.split("\n")[1]);
        assert.match(run.stdout, printed, name + ": " + run.stderr);
        assert.deepEqual(seen.calls, calls, name + ": the calls");
        assert.equal(seen.more, false, name + ": one connection, so polkit asks once");
    }
    const none = spawnSync(program, ["--tree", repo, "remove", "Lab"], { env: { PATH: process.env.PATH, DBUS_SYSTEM_BUS_ADDRESS: "unix:path=none" }, cwd: scratch, encoding: "utf8" });
    assert.match(none.stdout, /^change=failed problem=failed call=connect /, "no bus");
}

// A private socket receives lpstat's request before the loopback listener
// can answer ipptool. The queue is idle, with no default or waiting jobs.
const LIST_SERVER = String.raw`
import http.server, json, os, pathlib, socketserver, struct, subprocess, sys, threading

pathlib.Path("/etc/hosts").write_text("127.0.0.1 localhost\n")
subprocess.run(["ip", "link", "set", "lo", "up"], check=True)

def attribute(tag, name, value):
    return bytes([tag]) + struct.pack("!H", len(name)) + name + struct.pack("!H", len(value)) + value

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def address_string(self):
        return "private"

    def do_POST(self):
        req = self.rfile.read(int(self.headers["Content-Length"]))
        operation = int.from_bytes(req[2:4], "big")
        if self.server is socket_server and not active.is_set():
            listener.server_activate()
            threading.Thread(target=listener.serve_forever, daemon=True).start()
            active.set()
        status = b"\4\6" if operation == 0x4001 else b"\0\0"
        body = req[:2] + status + req[4:8] + b"\1"
        body += attribute(0x47, b"attributes-charset", b"utf-8")
        body += attribute(0x48, b"attributes-natural-language", b"en")
        if operation == 0x4002:
            body += b"\4" + attribute(0x42, b"printer-name", b"Lab")
            body += attribute(0x23, b"printer-state", b"\0\0\0\3")
            body += attribute(0x22, b"printer-is-accepting-jobs", b"\1")
            body += attribute(0x45, b"printer-uri-supported", b"ipp://localhost/printers/Lab")
        body += b"\3"
        self.send_response(200)
        self.send_header("Content-Type", "application/ipp")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

# A socket-activated service can accept a connection before it starts
# listening on TCP. Open TCP only on the first actual IPP request.
active = threading.Event()
socket_path = pathlib.Path(os.environ["CUPS_SERVER"])
socket_path.parent.mkdir(parents=True, exist_ok=True)
with socketserver.UnixStreamServer(str(socket_path), Handler) as socket_server, \
        http.server.HTTPServer(("127.0.0.1", 631), Handler, bind_and_activate=False) as listener:
    listener.server_bind()
    threading.Thread(target=socket_server.serve_forever, daemon=True).start()
    scheduler = subprocess.run(json.loads(sys.argv[1]), capture_output=True, text=True, timeout=4)
    print(scheduler.stdout, scheduler.stderr, file=sys.stderr)
    if scheduler.returncode or not scheduler.stdout.startswith("scheduler is running\n"):
        sys.exit("scheduler check failed")
    if not active.is_set():
        sys.exit("scheduler check returned before an IPP request opened the listener")
    sys.exit(subprocess.run(sys.argv[2:], timeout=5).returncode)
`;

function address(logic, scratch) {
    const test = path.join(plugin, "ipp/list.test");
    const argv = plain(logic.ippArgv("-c", test, {}));
    const fixture = path.join(repo, "scripts/smoke/fixtures/devices/cups.py");
    const bad = "ipp://%2Frun%2Fcups%2Fcups.sock/";
    const fake = args => spawnSync("python3", ["-I", fixture, "ipptool", scratch, JSON.stringify(args)], { encoding: "utf8" });
    const world = path.join(scratch, "cups.json");
    for (const [listFault, code, fault] of [["no-answer", 1, "no-answer"], ["unreadable", 0, "unreadable"], ["timeout", 137, "no-answer"]]) {
        fs.writeFileSync(world, JSON.stringify({ listFault }));
        const run = fake(argv.slice(1));
        assert.equal(run.status, code, listFault);
        assert.equal(logic.listFault(logic.listReading(run.status, run.stdout, run.stderr)), fault, listFault);
    }
    fs.writeFileSync(world, JSON.stringify({ watchFailed: true }));
    const watch = spawnSync("python3", ["-I", fixture, "subscription", scratch, logic.CUPS_SOCKET, "10", "create", "0", "600"], { encoding: "utf8", timeout: 4000 });
    assert.equal(watch.status, 1);
    assert.equal(logic.watchEnd(watch.stderr), "ended");
    fs.writeFileSync(world, "{}");
    const refused = fake(["-c", bad, test]);
    assert.equal(refused.status, 1);
    assert.equal(refused.stderr.trim(), 'ipptool: Bad URI "' + bad + '".');
    assert.equal(logic.CUPS_URI, "ipp://localhost/");
    const accepted = fake(argv.slice(1));
    assert.equal(logic.listReading(accepted.status, accepted.stdout).state, "read", accepted.stderr);
    if (!fs.existsSync("/usr/bin/ipptool") || !fs.existsSync("/usr/bin/lpstat")) {
        console.log("printers-logic: installed ipptool or lpstat unavailable");
        return;
    }
    const run = spawnSync("/usr/bin/bwrap", [
        "--unshare-user", "--uid", "0", "--gid", "0", "--unshare-net", "--die-with-parent",
        "--cap-add", "CAP_NET_ADMIN", "--cap-add", "CAP_NET_BIND_SERVICE",
        "--clearenv", "--setenv", "PATH", "/usr/bin", "--setenv", "HOME", "/run", "--setenv", "LC_ALL", "C",
        "--setenv", "CUPS_SERVER", logic.CUPS_SOCKET, "--ro-bind", "/usr", "/usr",
        "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin",
        "--dev", "/dev", "--dir", "/etc", "--dir", "/run", "--ro-bind", test, test,
        "python3", "-I", "-c", LIST_SERVER, JSON.stringify(logic.timedArgv(logic.IPP_TIMEOUT_S, logic.SCHEDULER_ARGV)), ...logic.timedArgv(logic.IPP_TIMEOUT_S, argv)
    ], { encoding: "utf8", timeout: 15000 });
    assert.equal(run.status, 0, run.stderr);
    const result = logic.listReading(run.status, run.stdout);
    assert.equal(result.state, "read", run.stdout);
    assert.deepEqual(plain(result.printers.map(printer => printer.name)), ["Lab"]);
    assert.equal(result.printers[0].isDefault, false);
    console.log("printers-logic: real lpstat activated the listener, ipptool read Lab with no default, stand-in rejected the socket URI");
}

// The limit of the question to a printer, against an ipptool that ignores
// TERM and would end by itself long after it.
function online(logic, scratch) {
    fs.writeFileSync(path.join(scratch, "ipptool"), "#!/bin/sh\ntrap '' TERM\necho asked\nexec sleep 20\n", { mode: 0o755 });
    const [program, ...args] = logic.onlineArgv("ipp://lab.local/", "online.test");
    const run = spawnSync(program, args, { env: { PATH: scratch + ":" + process.env.PATH, LC_ALL: "C" }, encoding: "utf8" });
    assert.equal(run.stdout, "asked\n");
    assert.ok(run.signal === "SIGKILL" || run.status === 137, "the limit kills the question: signal=" + run.signal + " status=" + run.status);
}

assert.equal(judged.manifest.capabilities.includes("run"), false, "the core refuses the plugin shell.run, which opened a separate printer program");

suite(load(file));
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "printers-logic-"));
address(load(file), scratch);
online(load(file), scratch);
changes(scratch).then(() => {
    const source = fs.readFileSync(file, "utf8");
    for (const [name, needle, replacement] of [
        ["no printer reads as a failure", "    if (tables.length !== LIST_TABLES.length) return", "    if (tables.length !== LIST_TABLES.length || tables[0].length === 0) return"],
        ["a comma in quotes parts a value", "else if (quoted || c !== (row", "else if (c !== (row"],
        ["a line break in a value ends its row", "c !== (row.length === width - 1 ? \"\\n\" : \",\")", "(c !== \",\" && c !== \"\\n\")"],
        ["a list is published whole", "if (bytes < 0) return", "if (false) return"],
        ["a repeated name keeps its last value", "if (m !== null && found[m[1]] === undefined)", "if (m !== null)"],
        ["an answer ipptool failed is dropped", "if (code !== 0 && !/^ +status-code = successful-ok\\b/m.test(stdout)) return null;", "if (code !== 0) return null;"],
        ["an ipps address wins over ipp", "(entry.uri === \"\" || /^ipp:/.test(uri))", "(entry.uri === \"\" || /^ipps:/.test(uri))"],
        ["a printer that needs a driver is offered", "return formats.indexOf(f) !== -1;", "return true;"],
        ["an added printer is offered again", "return endpoint(uri) === endpoint(p.uri);", "return false;"],
        ["an empty search reads as a failed one", "state: code === 2 && printers.length === 0", "state: code !== 0 && printers.length === 0"],
        ["the first check counts as a problem", "case \"\": return { tone: \"info\", text: \"Checking printing\", pending: true };", "case \"\": return { tone: \"info\", text: \"Checking printing\" };"],
        ["a damaged list hides Add printer", 'view.cups === "failed" && view.fault !== "scheduler" && view.fault !== "scheduler-timeout"', 'false'],
        ["a failed list shows the empty state", 'empty: read && !helper && view.printers.length === 0', 'empty: view.printers.length === 0'],
        ["a missing helper still permits Add printer", 'canAdd: available && !helper', 'canAdd: available'],
        ["no answer counts as a damaged reply", 'return failed("no-answer");', 'return failed("cut");'],
        ["a failed list counts as a problem", "if (reading.running === true) return", "if (false) return"],
        ["a printer that refuses jobs reads Ready", "p.state === \"stopped\" || !p.accepting", "p.state === \"stopped\""],
        ["a printer that does not answer reads Ready", "unreached.indexOf(p.uri) !== -1 || ", ""],
        ["another scheme passes the field", 'if (scheme !== "ipp" && scheme !== "ipps") return { ok: false, problem: "scheme" };', ""],
        ["a view's end closes another lease", "leases.splice(at, 1);", "leases.splice(0, 1);"]
    ]) {
        assert.equal(source.split(needle).length - 1, 1, name + " mutation must match once");
        const mutant = path.join(scratch, "PrintersLogic.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        assert.throws(() => suite(load(mutant)), assert.AssertionError, "control: " + name);
        console.log("printers-logic: control=" + name + " red");
    }
    console.log("printers-logic: passed");
}).finally(() => fs.rmSync(scratch, { recursive: true, force: true }));
