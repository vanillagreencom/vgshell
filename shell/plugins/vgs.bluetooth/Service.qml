import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import "BluetoothLogic.js" as Logic

// The Bluetooth service: the one owner of the power operation, the rfkill
// reads and writes, and the discovery leases (BluetoothLogic.js decides; this
// runs the effects). Every other instance asks it through the plugin's own
// IPC, which `vgshell ipc call vgs.bluetooth invoke <name> <arg>` reaches too:
//   power on|off      turn Bluetooth on or off; answers `ok` or a refusal
//   discovery begin   take a discovery lease; answers `lease=<id>`
//   discovery end ID  end lease ID; answers `ok` or a refusal
//   refresh           read rfkill again; answers `ok`
//   listening MODE    set the listening mode of the connected AirPods to
//                     anc, transparency, adaptive or off; answers `ok` or
//                     a refusal
// A panel or pane takes a discovery lease while it is shown and ends it
// from its own teardown (DiscoveryLease.qml).
//
// It publishes the status `power`, the line the Settings page draws, the
// status `service`, the setup row for service-bluetooth, and `bluetooth`,
// the power view, the search's device facts and failure state, and what the
// connected AirPods report (BluetoothLogic.airpodsState), null for nothing.
//
// The link to connected AirPods (airpods.py) needs the search's facts, so
// it lives only while a view holds a discovery lease.
//
// rfkill is read when the service starts, after each of its own block and
// unblock runs, after each requirement scan and whenever an adapter's
// Powered or PowerState changes, which BlueZ moves when a radio is
// blocked or unblocked by anything. It is never polled.
Item {
    id: root

    property var shell: null
    property bool registered: false

    readonly property var adapters: Bluetooth.adapters.values
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapters.some(a => a.enabled)
    readonly property bool adapterPowered: adapter !== null && adapter.enabled
    // Every adapter's Powered and PowerState, so a change re-reads rfkill.
    readonly property string adapterStates: adapters.map(a => a.adapterId + "=" + a.enabled + "/" + a.state).join(",")
    readonly property bool rfkillMissing: shell !== null && shell.requirements.missing.indexOf("rfkill") !== -1
    readonly property int scans: shell === null ? 0 : shell.requirements.revision
    // The service-bluetooth system step, { state, reason }, read once so
    // the two always come from one report; null before the plugin's shell
    // or the step's first report.
    readonly property var stepEntry: {
        const found = shell === null ? undefined : shell.system.state["service-bluetooth"];
        return found === undefined ? null : found;
    }
    readonly property string step: stepEntry === null ? "" : stepEntry.state

    property var rfkill: ({ state: "unread" })
    property var op: Logic.powerIdle()
    property var discovery: Logic.discoveryIdle()
    property var facts: ({})
    property bool searchFailed: false
    property var airpods: null
    // Joined, since a string that did not change starts nothing again.
    readonly property string airpodsKeys: Logic.airpodsKeys(Bluetooth.devices.values,
        device => BluetoothDeviceState.toString(device.state), facts, search.adapter).join("\n")

    readonly property var view: Logic.powerView({
        rfkillMissing: rfkillMissing,
        rfkill: rfkill,
        adapters: adapters.length,
        powered: powered,
        op: op,
        step: step
    })

    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.ipc.handle("power", arg => root.request(arg));
        shell.ipc.handle("discovery", arg => root.discoveryCall(arg));
        shell.ipc.handle("refresh", () => {
            root.readRfkill();
            return "ok";
        });
        shell.ipc.handle("listening", arg => root.listen(arg));
        readRfkill();
        publish();
    }
    onViewChanged: publish()
    // The reason is no input of `view`; a probe can change it alone.
    onStepEntryChanged: publish()
    onAdapterStatesChanged: readRfkill()
    onScansChanged: readRfkill()
    onPoweredChanged: runPower(Logic.powerEvent(op, { type: "observed" }, seen()))
    onRfkillChanged: runPower(Logic.powerEvent(op, { type: "observed" }, seen()))
    onAdapterPoweredChanged: applyDiscovery(Logic.discoveryTick(discovery, discoveryContext()))
    onAdapterChanged: {
        applyDiscovery(Logic.discoveryReplaced(discovery));
        applyDiscovery(Logic.discoveryTick(discovery, discoveryContext()));
    }
    onAirpodsKeysChanged: link.follow(Logic.airpodsTarget(airpodsKeys.split("\n"), link.target))
    // The search's end clears the facts, which ends the link too.
    Component.onDestruction: applyDiscovery(Logic.discoveryTeardown(discovery))

    function publish() {
        if (shell === null) return;
        const reply = shell.status.set("power", { tone: view.tone, text: view.text });
        if (!shell.status.isOk(reply)) console.error("bluetooth: status power " + reply);
        // `adapters` is an input of `view` too, so onViewChanged publishes
        // again whenever it changes, and onStepEntryChanged whenever the
        // step's report does.
        const service = shell.status.set("service", Logic.serviceRow(stepEntry, adapters.length));
        if (!shell.status.isOk(service)) console.error("bluetooth: status service " + service);
        publishBluetooth();
    }

    function publishBluetooth() {
        if (shell === null) return;
        const data = shell.status.set("bluetooth", { power: view, facts: facts, searchFailed: searchFailed, airpods: airpods });
        if (!shell.status.isOk(data)) console.error("bluetooth: status bluetooth " + data);
    }

    // What is observed now, for the power operation. Read from the source
    // properties, since a change handler can run before the bindings that
    // read them.
    function seen() { return { powered: adapters.some(a => a.enabled), rfkill: rfkill }; }

    // A press of a power switch; answers `ok` or the refusal, which the log
    // keeps.
    function request(want) {
        const result = Logic.powerRequest(op, want, view);
        runPower(result);
        if (result.reply !== "ok") console.warn("bluetooth: " + result.reply);
        return result.reply;
    }

    // Run one power step: its new state, then each effect in order.
    function runPower(result) {
        op = result.op;
        for (const effect of result.effects) {
            switch (effect.type) {
            case "run":
                startRfkill(effect.verb);
                break;
            case "arm":
                deadline.interval = effect.ms;
                deadline.restart();
                break;
            case "disarm":
                deadline.stop();
                break;
            case "enable":
                // Quickshell refuses Powered on a blocked adapter
                // (BluetoothAdapter::setEnabled), so those are left.
                for (const a of adapters)
                    if (!a.enabled && a.state !== BluetoothAdapterState.Blocked) a.enabled = true;
                break;
            case "read":
                readRfkill();
                break;
            default:
                throw new Error("bluetooth: power effect " + JSON.stringify(effect) + " is not one of run, arm, disarm, enable, read");
            }
        }
        if (op.phase === "failed" && result.effects.length > 0) console.warn("bluetooth: power failed reason=" + op.reason);
    }

    function startRfkill(verb) {
        if (writer.running) throw new Error("bluetooth: rfkill " + verb + " while rfkill " + writer.verb + " runs");
        writer.verb = verb;
        writer.completion = null;
        writer.command = ["rfkill", verb, "bluetooth"];
        writer.running = true;
    }

    function readRfkill() {
        if (shell === null || rfkillMissing) return;
        if (reader.running) {
            reader.again = true;
            return;
        }
        reader.completion = null;
        reader.running = true;
    }

    function discoveryContext() { return { powered: adapter !== null && adapter.enabled, running: search.wanted }; }

    function applyDiscovery(result) {
        discovery = result.state;
        if (result.effects[0] === "start") return search.launch();
        if (result.effects[0] !== "stop") return;
        search.wanted = false;
        search.stopping = search.running;
        search.running = false;
        facts = {};
        searchFailed = false;
        // Power.power can release the last lease while reading this status.
        // Clear the published facts after that binding finishes.
        Qt.callLater(root.publishBluetooth);
    }

    function dropAirpods() {
        airpods = null;
        // It can run while a view releases the last lease, as above.
        Qt.callLater(root.publishBluetooth);
    }

    // `begin`, or `end <id>`.
    function discoveryCall(arg) {
        if (arg === "begin") {
            const begun = Logic.discoveryBegin(discovery, discoveryContext());
            applyDiscovery(begun);
            return "lease=" + begun.id;
        }
        const match = /^end ([1-9][0-9]*)$/.exec(arg);
        if (match === null) return "refused: discovery=" + JSON.stringify(arg) + " want=begin|end <id>";
        const ended = Logic.discoveryEnd(discovery, Number(match[1]), discoveryContext());
        if (!ended.known) return "refused: lease=" + match[1] + " reason=unknown";
        applyDiscovery(ended);
        return "ok";
    }

    function listen(mode) {
        const reply = Logic.listeningReply(airpods, mode);
        if (reply === "ok") link.write(mode + "\n");
        else console.warn("bluetooth: " + reply);
        return reply;
    }

    // The command that runs the plugin's Python file NAME with bin/lib.
    function helper(name) {
        const file = decodeURIComponent(String(Qt.resolvedUrl(name)).replace(/^file:\/\//, ""));
        return ["python3", "-I", "-B", file, Quickshell.shellDir + "/../bin/lib"];
    }

    Timer {
        id: deadline
        repeat: false
        onTriggered: root.runPower(Logic.powerEvent(root.op, { type: "deadline" }, root.seen()))
    }

    // Quickshell 0.3.1 src/io/process.cpp drains the parser before
    // runningChanged. Wait for that signal before replacing the sender.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    Process {
        id: search
        property bool wanted: false
        property bool stopping: false
        // The adapter the facts belong to.
        property var adapter: null
        stdinEnabled: true
        function launch() {
            wanted = true;
            if (running) return;
            adapter = root.adapter;
            command = root.helper("search.py").concat(adapter.adapterId);
            running = true;
        }
        stdout: SplitParser {
            onRead: line => {
                // streamEnded can deliver a partial final line.
                if (!search.running || !search.wanted || search.stopping) return;
                root.facts = JSON.parse(line);
                root.publishBluetooth();
            }
        }
        onRunningChanged: {
            if (running) return;
            const restart = stopping && wanted;
            stopping = false;
            if (restart) return launch();
            if (!wanted) return;
            root.facts = {};
            root.searchFailed = true;
            root.publishBluetooth();
        }
    }

    // The link to the AirPods of `target`, "" for none. It starts once for
    // a target: a link that ended by itself lost the AirPods, or found the
    // channel refused or taken, and one more connect would call them back.
    // As with `search`, the next one waits for the end of the last one.
    Process {
        id: link
        property string target: ""
        property bool stopping: false
        stdinEnabled: true
        function follow(next) {
            if (next === target) return;
            target = next;
            root.dropAirpods();
            if (!running) return launch();
            stopping = true;
            running = false;
        }
        function launch() {
            if (target === "") return;
            const pair = Logic.airpodsPair(target);
            command = root.helper("airpods.py").concat(pair.adapter, pair.local, pair.address);
            running = true;
        }
        stdout: SplitParser {
            onRead: line => {
                if (!link.running || link.stopping) return;
                root.airpods = Logic.airpodsState(link.target, JSON.parse(line));
                root.publishBluetooth();
            }
        }
        stderr: StdioCollector { id: linkErrors }
        onRunningChanged: {
            if (running) return;
            if (stopping) {
                stopping = false;
                return launch();
            }
            console.info("bluetooth: AirPods link ended " + linkErrors.text.trim());
            root.dropAirpods();
        }
    }

    // A command that fails to start emits only runningChanged, so each end
    // is read there: no exit recorded is a failed start.
    Process {
        id: reader
        property var completion: null
        property bool again: false
        command: ["rfkill", "-J"]
        stdout: StdioCollector { id: readOutput }
        onExited: (code, status) => { reader.completion = { code: code }; }
        onRunningChanged: {
            if (running) return;
            const code = reader.completion === null ? -1 : reader.completion.code;
            const reading = Logic.rfkillReading(code, readOutput.text);
            if (reading.state === "failed") console.warn("bluetooth: rfkill read " + reading.reason);
            root.rfkill = reading;
            if (reader.again) {
                reader.again = false;
                root.readRfkill();
            }
        }
    }

    Process {
        id: writer
        property string verb: ""
        property var completion: null
        stderr: StdioCollector { id: writeErrors }
        onExited: (code, status) => { writer.completion = { code: code }; }
        onRunningChanged: {
            if (running) return;
            const code = writer.completion === null ? -1 : writer.completion.code;
            if (code !== 0) console.warn("bluetooth: rfkill " + writer.verb + " exit=" + code + " " + writeErrors.text.trim());
            root.runPower(Logic.powerEvent(root.op, { type: "rfkill-exit", code: code }, root.seen()));
        }
    }
}
