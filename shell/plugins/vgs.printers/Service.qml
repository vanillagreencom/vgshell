import QtQuick
import Quickshell
import Quickshell.Io
import "PrintersLogic.js" as Logic

// The Printers service: the one owner of the reads of CUPS, the change
// watcher bin/printers-watch, the network search and the changes
// bin/printers-change makes (PrintersLogic.js decides; this runs the
// processes). The pane asks it through the plugin's own IPC, which
// `vgshell ipc call vgs.printers invoke <name> <arg>` reaches too:
//   default NAME    make printer NAME the default
//   remove NAME     remove printer NAME
//   resume NAME     start printer NAME again and let it take jobs
//   option JSON     {"name", "option", "value"}, a default of a printer
//   cancel ID       cancel the waiting job ID
//   add KEY         add the found printer KEY
//   address TEXT    add the printer at the address TEXT
//   find            search the network for printers
//   settings NAME   printer NAME's page opened: publish its waiting jobs
//                   and read its settings; "" once the page closed
//   retry           read everything again, and start the watcher again
//                   after it ended
//   view begin      the pane opened; answers `lease=<id>`
//   view end ID     the pane with lease ID closed; answers `ok`
// Each other answers `ok`, `busy` while a change runs, or a refusal; a
// change's end is published, never answered.
//
// It publishes the status `printing`, the required step, which reads the tool
// scan and the core's service-cups step and so needs no open pane, and
// `printers`, the data the pane draws.
//
// Only the pane shows live printer state, so the watcher, and with it the
// CUPS subscription and dbus-monitor, runs only while a pane holds a view
// lease (Pane.qml takes one when it opens and ends it when it closes or is
// destroyed). With no lease open the service holds no subscription and no
// process but one that ends by itself; the last lease's end stops the watcher, whose own trap
// cancels the subscription.
//
// A read is `lpstat -r -d` for whether the service runs, then ipptool over
// ipp/list.test for the printers, the default one and the waiting jobs. The
// list is never polled. The service reads once when a view opens, when the
// Settings page shows the plugin (`status.viewed`), after the watcher's
// `ready` and each CUPS notification it prints, after each change ends, and
// on `retry`; a read that comes while one runs reads once more after it.
// While a view or the Settings page is shown and the printers are unread, a
// requirement scan or a change of the core's step reads them again too.
// Each reading of the list reads the open page's settings again, and closes
// the page of a printer that went.
//
// CUPS learns that a printer is off only when it sends it a job, so the
// first read of a view, and of a `retry`, is followed by one question to
// each network printer, one after another.
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation.
    property var shell: null
    // Whether the IPC handlers are registered, so a settings change that
    // hands over a new object registers nothing twice.
    property bool registered: false
    // Set while the service is destroyed, so the end of a process it causes
    // is not taken for a failure.
    property bool closing: false
    // The pane's open views, PrintersLogic.viewIdle() and on.
    property var views: Logic.viewIdle()
    readonly property bool shown: views.leases.length > 0
    readonly property bool viewed: shell !== null && shell.status.viewed

    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property bool cupsMissing: Logic.CUPS_COMMANDS.some(command => missing.indexOf(command) !== -1)
    readonly property bool watchMissing: Logic.watchTools(missing).length !== 0
    readonly property bool helperMissing: missing.indexOf(Logic.HELPER) !== -1
    readonly property int scans: shell === null ? 0 : shell.requirements.revision
    readonly property string step: {
        if (shell === null) return "";
        const found = shell.system.state["service-cups"];
        return found === undefined ? "" : found.state;
    }

    // The last read: { state: "unread" }, or one of PrintersLogic's.
    property var reading: ({ state: "unread" })
    // The watcher: off, starting, ready, stopping once the last view
    // closed, or ended once it exited on its own. The missing CUPS library
    // has its own remedy.
    property string watch: "off"
    property var op: Logic.opIdle()
    // The last search: { state: idle|finding|found|failed, printers }.
    property var found: ({ state: "idle", printers: [] })
    // The settings of the printer whose page is open: { name, state:
    // idle|reading|read|failed, list }, `name` "" with no page open.
    readonly property var noSettings: ({ name: "", state: "idle", list: [] })
    property var settings: noSettings
    // The addresses that did not answer their last question, those still to
    // ask, and whether the next read is followed by the questions.
    property var unreached: []
    property var asking: []
    property bool askDue: false

    readonly property var printers: reading.state === "read" ? reading.printers : []
    readonly property var printing: Logic.printingView(reading, cupsMissing, step)
    readonly property var view: Logic.printersView({
        cups: cupsMissing ? "missing" : reading.state,
        fault: Logic.listFault(reading),
        printers: printers,
        unreached: unreached,
        asking: asker.running,
        watch: watch,
        op: op,
        found: found,
        settings: settings,
        helper: helperMissing ? "missing" : "present"
    })

    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        for (const kind of ["default", "remove", "resume"])
            shell.ipc.handle(kind, arg => root.printerNamed(arg) === undefined ? root.unknown("printer", arg) : root.begin(kind, arg, [arg]));
        shell.ipc.handle("option", arg => root.setOption(JSON.parse(arg)));
        shell.ipc.handle("cancel", arg => root.printers.some(p => p.jobs.some(job => String(job.id) === arg)) ? root.begin("cancel", arg, [arg]) : root.unknown("job", arg));
        shell.ipc.handle("add", arg => root.addFound(arg));
        shell.ipc.handle("address", arg => root.addAddress(arg));
        shell.ipc.handle("find", () => root.find());
        shell.ipc.handle("settings", arg => root.openSettings(arg));
        shell.ipc.handle("retry", () => root.retry());
        shell.ipc.handle("view", arg => root.viewCall(arg));
        publish();
    }
    onViewChanged: publish()
    onPrintingChanged: publish()
    onShownChanged: {
        if (shown) {
            if (watch === "ended" || watch === "missing-library") watch = "off";
            forgetProblem();
            askDue = true;
            checkStep();
            read();
        } else {
            asking = [];
            settings = noSettings;
            stopWatch();
        }
    }
    onViewedChanged: if (viewed) read()
    onScansChanged: if ((shown || viewed) && (reading.state !== "read" || (shown && watch === "off" && !watchMissing))) read()
    // A step that changed is newer than the last read: one that disagrees
    // is read again, and one nobody looks at is dropped.
    onStepChanged: {
        if (!shown && !viewed) reading = { state: "unread" };
        else if ((step === "ready") === (reading.state === "down")) read();
    }
    Component.onDestruction: closing = true

    function publish() {
        if (shell === null) return;
        const line = shell.status.set("printing", printing);
        if (!shell.status.isOk(line)) console.error("printers: status printing " + line);
        const data = shell.status.set("printers", view);
        if (!shell.status.isOk(data)) console.error("printers: status printers " + data);
    }

    // The core probes the step at its own times, and a service can stop
    // after one.
    function checkStep() {
        const reply = shell.system.refresh();
        if (reply !== "ok") console.warn("printers: step " + reply);
    }

    function read() {
        if (shell === null || cupsMissing) return;
        if (scheduler.running || lister.running) {
            scheduler.again = true;
            return;
        }
        scheduler.begin(Logic.timedArgv(Logic.IPP_TIMEOUT_S, Logic.SCHEDULER_ARGV));
    }

    function readEnded(next) {
        reading = next;
        if (next.state === "failed") console.warn("printers: read reason=" + next.reason);
        if (next.state === "down") checkStep();
        if (next.state === "read") readSettings();
        if (shown && next.state === "read") {
            if (watch === "off" && !watchMissing) startWatch();
            if (askDue) {
                askDue = false;
                asking = Logic.askable(next.printers);
                askNext();
            }
        }
        if (scheduler.again) {
            scheduler.again = false;
            read();
        }
    }

    function askNext() {
        if (asker.running || asking.length === 0) return;
        asker.uri = asking[0];
        asking = asking.slice(1);
        asker.begin(Logic.onlineArgv(asker.uri, file("ipp/online.test")));
    }

    function retry() {
        if (!watcher.running) watch = "off";
        askDue = true;
        read();
        return "ok";
    }

    function startWatch() {
        watch = "starting";
        watcher.completion = null;
        watcher.running = true;
    }

    // Setting `running` to false sends SIGTERM (Quickshell 0.3.1,
    // Process.running), which the watcher forwards to its second process,
    // whose trap cancels the subscription.
    function stopWatch() {
        if (watcher.running) {
            watch = "stopping";
            watcher.running = false;
        } else {
            watch = "off";
        }
    }

    // `begin`, or `end <id>`.
    function viewCall(arg) {
        if (arg === "begin") {
            const begun = Logic.viewBegin(views);
            views = begun.state;
            return "lease=" + begun.id;
        }
        const match = /^end ([1-9][0-9]*)$/.exec(arg);
        if (match === null) return "refused: view=" + JSON.stringify(arg) + " want=begin|end <id>";
        const ended = Logic.viewEnd(views, Number(match[1]));
        if (!ended.known) return "refused: lease=" + match[1] + " reason=unknown";
        views = ended.state;
        return "ok";
    }

    // The path of the plugin's own file PATH.
    function file(path) { return String(Qt.resolvedUrl(path)).replace(/^file:\/\//, ""); }
    function unknown(what, value) { return "refused: " + what + "=" + JSON.stringify(value) + " reason=unknown"; }
    // NAME's printer of the last reading, or undefined.
    function printerNamed(name) { return printers.find(p => p.name === name); }

    function find() {
        forgetProblem();
        if (finder.running) return "ok";
        found = { state: "finding", printers: found.printers };
        finder.begin(Logic.FIND_ARGV);
        return "ok";
    }

    function openSettings(name) {
        if (name === "") {
            settings = noSettings;
            return "ok";
        }
        if (printerNamed(name) === undefined) return unknown("printer", name);
        forgetProblem();
        settings = { name: name, state: "reading", list: [] };
        readSettings();
        return "ok";
    }
    function readSettings() {
        if (settings.name === "") return;
        const printer = printerNamed(settings.name);
        if (printer === undefined) settings = noSettings;
        else if (settler.running) settler.again = true;
        else settler.begin(Logic.ippArgv("-t", file("ipp/settings.test"), { printer: printer.target }));
    }

    function setOption(request) {
        const setting = settings.name === request.name ? settings.list.find(s => s.option === request.option) : undefined;
        if (setting === undefined || !setting.choices.some(choice => choice.value === request.value)) return unknown("option", request);
        return begin("option", request.name, [request.name, request.option, request.value]);
    }

    function addFound(key) {
        const printer = found.printers.find(f => f.name === key);
        if (printer === undefined) return unknown("found", key);
        if (printer.uri === "") return "refused: found=" + JSON.stringify(key) + " reason=driver";
        if (Logic.alreadyAdded(printers, printer.uris, key)) return "refused: found=" + JSON.stringify(key) + " reason=installed";
        return add(printer.name, printer.uri);
    }

    function addAddress(text) {
        const device = Logic.addressDevice(text);
        if (!device.ok) return "refused: address=" + device.problem;
        if (Logic.alreadyAdded(printers, [device.uri], "")) return "refused: address=installed";
        return add(device.host, device.uri);
    }

    function add(title, uri) {
        const name = Logic.queueName(title, printers.map(p => p.name));
        return begin("add", name, [name, uri, title]);
    }

    // Start the change KIND on TARGET with bin/printers-change's ARGS.
    function begin(kind, target, args) {
        if (op.phase === "running") return "busy";
        if (helperMissing) return "refused: helper=missing";
        if (missing.indexOf("python3") !== -1) return "refused: python3=missing";
        op = Logic.opBegin(kind, target);
        changer.begin([file("bin/printers-change"), "--tree", Quickshell.shellDir + "/..", kind].concat(args));
        return "ok";
    }
    // An ended change's problem is about the view it was asked in.
    function forgetProblem() { if (op.phase !== "running") op = Logic.opIdle(); }

    // One command at a time: `begin` runs ARGV, and `ended` gives its exit
    // status, -1 for a command that never started, and what it printed. A
    // failed start emits only runningChanged, so the end is read there, and
    // it leaves the last run's text in the collector.
    // Each child gets PATH, HOME, which holds the CUPS server certificates
    // ipptool trusts, and the system bus address, with the C locale, whose
    // lines PrintersLogic reads. Under clearEnvironment a null value passes
    // the shell's own value through (Quickshell 0.3.1,
    // Process.clearEnvironment).
    component Command: Process {
        id: child
        property int code: -1
        property bool again: false
        signal ended(int code, string output, string error)
        function begin(argv) {
            code = -1;
            command = argv;
            running = true;
        }
        clearEnvironment: true
        environment: ({ PATH: null, HOME: null, CUPS_SERVER: Logic.CUPS_SOCKET, DBUS_SYSTEM_BUS_ADDRESS: null, LC_ALL: "C" })
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (code, status) => { child.code = code; }
        onRunningChanged: {
            if (running || root.closing) return;
            if (child.code !== -1 && errors.text.trim() !== "") console.warn("printers: " + (command[0] === "timeout" ? command[5] : command[0]).replace(/^.*\//, "") + " exit=" + child.code + " " + errors.text.trim().split("\n")[0]);
            ended(child.code, child.code === -1 ? "" : output.text, child.code === -1 ? "" : errors.text);
        }
    }

    Command {
        id: scheduler
        onEnded: (code, output) => {
            const answer = Logic.schedulerReading(output, code);
            if (answer.state === "running") lister.begin(Logic.timedArgv(Logic.IPP_TIMEOUT_S, Logic.ippArgv("-c", root.file("ipp/list.test"), {})));
            else root.readEnded(answer);
        }
    }
    Command {
        id: lister
        onEnded: (code, output, error) => root.readEnded(Logic.listReading(code, output, error))
    }
    Command {
        id: settler
        onEnded: (code, output) => {
            if (again) {
                again = false;
                root.readSettings();
                return;
            }
            if (root.settings.name === "") return;
            const list = Logic.settingsReading(code, output);
            if (list === null) console.warn("printers: settings " + JSON.stringify(root.settings.name) + " exit=" + code + " " + Logic.statusLine(output));
            root.settings = { name: root.settings.name, state: list === null ? "failed" : "read", list: list === null ? [] : list };
        }
    }
    Command {
        id: asker
        property string uri: ""
        onEnded: (code, output) => {
            const others = root.unreached.filter(address => address !== asker.uri);
            root.unreached = Logic.answered(output) ? others : others.concat([asker.uri]);
            root.askNext();
        }
    }
    Command {
        id: finder
        // Exit 0 and 1 are a finished search (PrintersLogic.foundReading).
        onEnded: (code, output) => {
            if (code !== 0 && code !== 1) console.warn("printers: search exit=" + code);
            root.found = Logic.foundReading(code, output);
        }
    }
    Command {
        id: changer
        onEnded: (code, output) => {
            root.op = Logic.opEnd(root.op, output);
            if (root.op.phase === "failed") console.warn("printers: " + root.op.kind + " " + JSON.stringify(root.op.target) + " " + output.trim());
            root.read();
        }
    }

    // The watcher's second process cancels the subscription when Process
    // destruction kills its parent. Its stdin lease also ends it when
    // its connection to the shell closes.
    Process {
        id: watcher
        property var completion: null
        stdinEnabled: true
        command: [root.file("bin/printers-watch"), Logic.CUPS_SOCKET]
        clearEnvironment: true
        environment: scheduler.environment
        stdout: SplitParser {
            onRead: line => {
                const event = Logic.watchLine(line);
                if (event.kind === "unknown") {
                    console.warn("printers: watcher line unknown: " + line);
                    return;
                }
                // A queued ready can arrive after the last lease sent TERM.
                if (root.watch === "stopping") return;
                if (event.kind === "ready") root.watch = "ready";
                root.read();
            }
        }
        stderr: StdioCollector { id: watchErrors }
        onExited: (code, status) => { watcher.completion = { code: code }; }
        onRunningChanged: {
            if (running || root.closing) return;
            if (root.watch === "stopping") {
                root.watch = "off";
                // TERM can end the wrapper before the held watch checks
                // PPID. Only that refusal on this stop is expected.
                const errors = watchErrors.text.trim();
                const parentGone = errors === "printers-watch: refused: parent=gone";
                if (errors !== "" && !parentGone) console.warn("printers: watcher stopped " + errors.split("\n").join(" "));
                // A view that opened while the watcher stopped starts it again.
                if (root.shown) root.read();
                return;
            }
            const code = watcher.completion === null ? "not-started" : watcher.completion.code;
            console.warn("printers: watcher ended exit=" + code + " " + watchErrors.text.trim().split("\n")[0]);
            root.watch = Logic.watchEnd(watcher.completion === null ? "" : watchErrors.text);
            root.read();
        }
    }
}
