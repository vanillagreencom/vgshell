import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.bluetooth"
import "../../shell/plugins/vgs.bluetooth/BluetoothLogic.js" as Logic

// The Bluetooth section's pairing line keeps its room once a line shows:
// a later line that wraps to more lines, or a narrower section that wraps
// the same line, grows the slot, and its inkBelow() is the settled height
// less the tallest line's last baseline, the gap a heading below spaces
// from. An emptied line keeps both, so the timed clear moves nothing below
// it.
Item {
    id: root
    width: 300
    height: 200

    PairLine { id: slot; width: 300 }
    PairLine { id: narrowed; width: 300; y: 100 }

    // The real agent lease reads its state from a shared model. Releasing
    // it changes that same model and invalidates the lease's state binding.
    property string agentState: "pending"
    property int releases: 0
    property int pairs: 0
    QtObject {
        id: device
        property string address: "AA"
        property string name: "Phone"
        property bool paired: false
        property bool pairing: false
        function pair() { root.pairs++; pairing = true; }
    }
    QtObject {
        id: bluez
        property var devices: ({ values: [device] })
    }

    TestCase {
        name: "bluetoothPairLine"
        when: windowShown

        function init() {
            UnitTheme.reset();
            root.agentState = "pending";
            root.releases = 0;
            root.pairs = 0;
            device.pairing = false;
        }

        function mountPairing() {
            const url = Qt.resolvedUrl("../../shell/plugins/vgs.bluetooth/Pairing.qml");
            const request = new XMLHttpRequest();
            request.open("GET", url, false);
            request.send();
            const source = request.responseText.replace("import Quickshell.Bluetooth\n", "").replace(/\bBluetooth\./g, "bluez.");
            const pair = Qt.createQmlObject(source, root, url);
            pair.shell = { bluetoothAgent: {
                requests: [],
                begin: () => ({
                    get state() { return root.agentState; },
                    refusal: "refused: agent=busy reason=register-failed error=none",
                    release: () => { root.releases++; root.agentState = "released"; }
                })
            } };
            pair.start(device.address);
            compare(pair.current.phase, "leasing");
            return pair;
        }

        // expected-log: bluetooth: pair reason=agent-register -- the fixture refuses registration
        function test_refusedLease() {
            const pair = mountPairing();
            root.agentState = "ready";
            root.agentState = "refused";
            tryCompare(pair, "leaseState", "");
            compare(pair.current.reason, "agent-register");
            compare(root.pairs, 0);
            compare(root.releases, 1);
            pair.destroy();
            wait(0);
            compare(root.releases, 1);
        }

        function test_supersededLease() {
            const pair = mountPairing();
            const stale = pair.lease;
            root.agentState = "ready";
            root.agentState = "refused";
            stale.release();
            root.agentState = "pending";
            pair.lease = pair.shell.bluetoothAgent.begin("replacement");
            pair.readLease(stale);
            wait(0);
            compare(root.pairs, 0);
            compare(root.releases, 1);
            root.agentState = "ready";
            tryCompare(root, "pairs", 1);
            compare(pair.current.phase, "pairing");
            pair.destroy();
            tryCompare(root, "releases", 2);
            compare(root.pairs, 1);
        }

        function test_slot() {
            const line = slot.children[0];
            slot.text = "Pairing with Sony WH-1000XM5";
            tryVerify(() => slot.visible && slot.height > 0);
            const oneLine = slot.height;
            compare(line.lineCount, 1, "the first line is one line");
            compare(slot.inkBelow, slot.height - line.lastBaseline(), "a one-line slot answers from its baseline");

            slot.text = Logic.pairText({ phase: "failed", name: "Sony WH-1000XM5", reason: "not-paired" });
            tryVerify(() => line.lineCount > 1);
            verify(slot.height > oneLine, "a line that wraps to more lines grows the slot");
            compare(slot.height, line.implicitHeight, "the slot takes the wrapped line's height");
            compare(slot.inkBelow, slot.height - line.lastBaseline(), "a grown slot answers from the wrapped line's last baseline");

            const grown = [slot.height, slot.inkBelow];
            slot.text = "";
            compare([slot.visible, slot.height, slot.inkBelow], [true, grown[0], grown[1]], "an emptied line keeps its room and its ink");
        }

        function test_rewrap() {
            const line = narrowed.children[0];
            narrowed.text = "Paired with Sony WH-1000XM5";
            tryVerify(() => narrowed.visible && line.lineCount === 1);
            narrowed.width = 90;
            tryVerify(() => line.lineCount > 1);
            compare(narrowed.height, line.implicitHeight, "a rewrap grows the slot");
            compare(narrowed.inkBelow, narrowed.height - line.lastBaseline(), "a rewrapped slot answers from its last baseline");
        }
    }
}
