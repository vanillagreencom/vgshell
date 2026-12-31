import QtQuick
import QtTest
import Quickshell.Io
import qs.Commons
import qs.Unit

// The life of the helper that follows connected AirPods, through the shipped
// Bluetooth service, and the control of the shipped view that its reports
// move. scripts/test-bluetooth-logic.js holds which AirPods get a helper, their
// modes and the refusals; scripts/test-airpods.py holds the helper itself.
// inputs: shell/plugins/vgs.bluetooth/Service.qml shell/plugins/vgs.bluetooth/DeviceSections.qml shell/plugins/vgs.bluetooth/BluetoothLogic.js scripts/qml-tests/stand-ins/Process.qml scripts/qml-tests/stand-ins/SplitParser.qml
Item {
    id: root
    width: 360
    height: 500

    property var published: ({})
    property var handlers: ({})

    // Quickshell.Bluetooth's plugin does not load outside the shell, so the
    // mounted sources read this in its place. The states are in the order of
    // BluetoothDeviceState in Quickshell 0.3.1's quickshell-bluetooth.qmltypes.
    QtObject {
        id: bluez
        property var defaultAdapter: hci0
        property var adapters: ({ values: [hci0] })
        property var devices: ({ values: [first, second] })
        function stateName(state) { return ["Disconnected", "Connected", "Disconnecting", "Connecting"][state]; }
    }
    // What the service asked of its helper. It outlives the service.
    QtObject {
        id: ledger
        property var starts: []
        property int stops: 0
    }

    QtObject {
        id: hci0
        property string adapterId: "hci0"
        property bool enabled: true
        property int state: 1
    }
    component Device: QtObject {
        property string address
        property string name
        property string deviceName: name
        property var adapter
        property int state: 0
        property bool connected: state === 1
        property bool paired: true
        property bool bonded: true
        property bool trusted: true
        property bool pairing: false
        property string icon: "audio-headphones"
        property bool batteryAvailable: false
        property real battery: 0
    }
    Device { id: first; address: "02:00:00:00:00:02"; name: "First AirPods"; adapter: hci0 }
    Device { id: second; address: "02:00:00:00:00:03"; name: "Second AirPods"; adapter: hci0 }

    // Put in the mounted service for the link alone. The shared Process ends
    // at once when `running` is set to false. The real one asks its child to
    // end and stays running until the child ended, and the link must wait for
    // that: https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    // This handler runs before the link's own, which so never sees the stop.
    readonly property string heldProcess: `
    component HeldProcess: Process {
        property bool alive: false
        function end() { alive = false; finish(0, 0, "", ""); }
        onRunningChanged: {
            if (running === alive) return;
            if (running) {
                alive = true;
                ledger.starts = ledger.starts.concat([command[command.length - 1]]);
            } else {
                ledger.stops += 1;
                running = true;
            }
        }
    }
`

    UnitCase {
        name: "airpods"
        when: windowShown
        property var service: null
        property string lease: ""

        // The shipped FILE over `bluez`, with each [from, to] of SWAPS made.
        function mount(file, swaps) {
            const url = Qt.resolvedUrl("../../shell/plugins/vgs.bluetooth/" + file);
            const request = new XMLHttpRequest();
            request.open("GET", url, false);
            request.send();
            let source = request.responseText;
            for (const [from, to] of [["import Quickshell.Bluetooth\n", ""]].concat(swaps)) {
                compare(source.split(from).length, 2, file + " holds once: " + from);
                source = source.replace(from, to);
            }
            return Qt.createQmlObject(source.replace(/\bBluetoothDeviceState\.toString\b/g, "bluez.stateName")
                .replace(/\bBluetooth\./g, "bluez."), root, url);
        }

        function init() {
            ProcessRegistry.clear();
            root.published = {};
            root.handlers = {};
            ledger.starts = [];
            ledger.stops = 0;
            first.state = 1;
            second.state = 0;
            hci0.enabled = true;
            service = mount("Service.qml", [["    id: root\n", "    id: root\n" + root.heldProcess],
                ["    Process {\n        id: link\n", "    HeldProcess {\n        id: link\n"]]);
            service.shell = {
                requirements: { missing: [], revision: 0 },
                system: { state: {} },
                ipc: { handle: (name, run) => { root.handlers[name] = run; } },
                status: {
                    isOk: reply => reply === "ok",
                    set: (key, value) => {
                        root.published = Object.assign({}, root.published, { [key]: value });
                        return "ok";
                    }
                }
            };
        }
        function cleanup() {
            if (service !== null) service.destroy();
            service = null;
            wait(0);
        }

        function running(name) {
            const found = ProcessRegistry.processes.filter(row => row.running && row.command.some(word => String(word).endsWith(name)));
            compare(found.length, 1, name + " runs once");
            return found[0];
        }
        function helper() { return running("/airpods.py"); }
        function open() { lease = root.handlers.discovery("begin").replace("lease=", ""); }
        function close() { compare(root.handlers.discovery("end " + lease), "ok"); }
        function find() {
            const facts = {};
            for (const device of [first, second])
                facts[device.address] = { Modalias: "bluetooth:v004Cp2027dB087", Local: "02:00:00:00:00:01" };
            running("/search.py").stdout.read(JSON.stringify(facts));
        }
        function report(mode) { helper().stdout.read(JSON.stringify({ mode: mode })); }
        // A view opened over the first AirPods, whose helper reported MODE.
        function follow(mode) {
            open();
            find();
            report(mode);
            compare(shown(), [first.address, mode]);
        }
        // What the views read, once a late publication is out.
        function shown() {
            wait(0);
            const airpods = root.published.bluetooth.airpods;
            return airpods === null ? null : [airpods.address, airpods.mode];
        }

        function test_a_target_starts_one_helper() {
            open();
            compare(ledger.starts, [], "no helper before the search's facts");
            find();
            compare(ledger.starts, [first.address]);
            find();
            find();
            compare([ledger.starts, ledger.stops], [[first.address], 0], "the same facts again start and stop nothing");
        }

        function test_reopening_waits_for_the_old_helper() {
            follow("anc");
            const old = helper();
            close();
            compare([shown(), ledger.stops], [null, 1], "closing stops the helper and shows nothing");
            open();
            find();
            compare(ledger.starts, [first.address], "the old helper still holds the link");
            old.stdout.read(JSON.stringify({ mode: "off" }));
            compare(shown(), null, "a late line of the old helper is dropped");
            old.end();
            compare(ledger.starts, [first.address, first.address], "its end starts the next one");
            report("transparency");
            compare(shown(), [first.address, "transparency"]);
        }

        function test_closing_again_starts_no_helper() {
            follow("anc");
            const old = helper();
            close();
            open();
            find();
            close();
            old.end();
            compare([ledger.starts, shown()], [[first.address], null]);
        }

        function test_another_pair_gets_the_next_helper() {
            follow("anc");
            second.state = 1;
            compare([shown(), ledger.stops], [[first.address, "anc"], 0], "a second pair takes nothing from the first");
            const old = helper();
            first.state = 0;
            compare([shown(), ledger.stops], [null, 1]);
            old.end();
            compare(ledger.starts, [first.address, second.address]);
            report("off");
            compare(shown(), [second.address, "off"], "a report belongs to the new pair");
        }

        function test_an_ended_helper_waits_for_the_next_connection() {
            follow("anc");
            helper().end();
            compare(shown(), null);
            find();
            second.state = 1;
            second.state = 0;
            compare(ledger.starts, [first.address], "neither facts nor another pair start it again");
            first.state = 0;
            first.state = 3;
            compare(ledger.starts, [first.address], "nor AirPods that only connect");
            first.state = 1;
            compare(ledger.starts, [first.address, first.address]);
        }

        function test_what_ends_the_search_stops_the_helper_data() {
            return [
                { tag: "a failed search", end: () => running("/search.py").finish(1, 0, "", "") },
                { tag: "power off", end: () => { hci0.enabled = false; } }
            ];
        }
        function test_what_ends_the_search_stops_the_helper(data) {
            follow("anc");
            data.end();
            compare([shown(), ledger.stops], [null, 1]);
        }

        function test_teardown_stops_the_helper() {
            follow("anc");
            service.destroy();
            service = null;
            wait(0);
            compare(ledger.stops, 1);
        }

        // The shipped view over the service's own status and calls.
        function openView() {
            const view = mount("DeviceSections.qml", []);
            view.width = root.width;
            view.shell = Qt.binding(() => ({ status: { values: root.published },
                ipc: { call: (name, arg) => root.handlers[name](arg) } }));
            view.powerOn = true;
            view.opened = true;
            activate();
            return view;
        }
        // The offscreen platform gives no window the keyboard back when the
        // list's own window hides.
        function activate() {
            root.Window.window.requestActivate();
            tryVerify(() => root.Window.window.active);
        }

        function test_a_refused_mode_goes_back() {
            const view = openView();
            try {
                follow("anc");
                const select = findChild(view, "listeningMode");
                const drawn = () => select.model[select.currentIndex].value;
                select.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Down);
                compare(helper().written, ["transparency\n"], "the choice reaches the helper");
                report("transparency");
                compare(drawn(), "transparency");
                report("anc");
                compare(drawn(), "anc", "the control follows the AirPods after a choice");
            } finally {
                view.destroy();
            }
        }

        // Beside its label in the flyout, the control has too little room
        // for the longer modes.
        function test_each_mode_shows_whole_data() {
            return [
                { tag: "flyout", width: Theme.size.panel.md - 2 * Theme.surface.padding },
                { tag: "page", width: Theme.field.labelWidth + Theme.field.labelGap + Theme.field.maxWidth }
            ];
        }
        function test_each_mode_shows_whole(data) {
            const view = openView();
            try {
                view.width = data.width;
                follow("anc");
                const select = findChild(view, "listeningMode");
                for (const mode of select.model) {
                    report(mode.value);
                    compare(select.currentText, mode.label);
                    waitForPolish(select);
                    verify(!select.contentItem.truncated, mode.label + " shows whole");
                }
            } finally {
                view.destroy();
            }
        }

        function test_a_leaving_block_returns_the_keyboard_data() {
            return [{ tag: "focused", list: false }, { tag: "open list", list: true }];
        }
        function test_a_leaving_block_returns_the_keyboard(data) {
            const view = openView();
            try {
                follow("anc");
                const select = findChild(view, "listeningMode");
                select.forceActiveFocus(Qt.TabFocusReason);
                if (data.list) keyClick(Qt.Key_Space);
                compare([select.visible, select.listOpen], [true, data.list]);
                helper().end();
                wait(0);
                compare([select.visible, select.listOpen], [false, false]);
                activate();
                tryVerify(() => view.mine.rowAt(0).activeFocus, 5000, "My devices has the keyboard");
            } finally {
                view.destroy();
            }
        }
    }
}
