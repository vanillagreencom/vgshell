import QtQuick
import QtTest
import Quickshell.Io
import qs.Core
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/SetupGate.js" as Gate

// A setup reader's publication of a finished check, over a stand-in of the
// core's status write that answers each write with the next queued reply.
// The core refuses every write of an instance a disable or a rescan
// retired (PluginStatus.set), and a probe that ends after that retirement
// still publishes. Each case calls `publish`, the function the probe's end
// calls, so a thrown error reaches the case instead of the shell log, and
// counts `refreshed`, whose handlers in Service.qml write status again.
Item {
    id: top

    Component {
        id: world

        LocalRuntime {
            id: runtime

            property var replies: []
            property var writes: []
            property int refreshes: 0

            statusKey: "setupFleet"
            tuiName: "setup-home"
            shell: ({ manifest: { status: { setupFleet: entry } }, requirements: { missing: [], revision: 0 },
                tui: { state: {} }, status: { isOk: PluginLogic.statusReplyOk, set: (key, value) => runtime.write(key, value) } })

            // The Other agents row: the key whose retired write reached the
            // shell log.
            readonly property var entry: ({ type: "state", label: "Other agents", actions: { setup: { label: "Set up", tui: "setup-home" } } })

            function write(key, value) {
                writes = writes.concat([{ key: key, value: value }]);
                const reply = replies[0];
                replies = replies.slice(1);
                return reply;
            }

            onRefreshed: refreshes += 1
        }
    }

    Component {
        id: fleetWorld

        FleetRuntime {
            id: fleet
            property var published: null
            property QtObject page: QtObject {
                property string viewedTab: "Settings"
                readonly property var isOk: PluginLogic.statusReplyOk
                readonly property var set: (key, value) => { fleet.published = value; return "ok"; }
            }
            command: ["fixture", "fleet-status"]
            shell: ({
                manifest: { status: { setupFleet: { type: "state" } } },
                requirements: { missing: [], revision: 0 },
                tui: { state: {} },
                status: page
            })
        }
    }

    TestCase {
        name: "jarvisLocalRuntime"

        // The repeated read lasts while a satellite's Settings tab shows, and
        // each opening starts one read of its own.
        function test_reads_follow_the_open_settings_tab() {
            const fleet = createTemporaryObject(fleetWorld, top);
            const probe = ProcessRegistry.processes.find(process => process.command[1] === "fleet-status");
            const poll = Array.from(fleet.data).find(item => item.interval === 5000);
            const settle = () => { while (probe.running) { probe.finish(0, 0, "{}"); wait(0); } };
            settle();
            verify(!poll.running, "a main computer is read on opening alone");
            fleet.satellite = true;
            verify(poll.running);
            for (const tab of ["Details", ""]) {
                fleet.page.viewedTab = tab;
                verify(!poll.running, "nothing repeats on " + JSON.stringify(tab));
                verify(!probe.running);
                fleet.page.viewedTab = "Settings";
                verify(poll.running && probe.running, "an opening after " + JSON.stringify(tab) + " reads");
                settle();
                verify(!probe.running, "one opening reads once");
            }
        }

        function test_open_settings_reads_a_stopped_watch() {
            const fleet = createTemporaryObject(fleetWorld, top);
            verify(fleet !== null);
            if ("satellite" in fleet) fleet.satellite = true;
            const probes = ProcessRegistry.processes.filter(process => process.command[1] === "fleet-status");
            compare(probes.length, 1);
            const probe = probes[0];
            function answer(watch) {
                verify(probe.running);
                probe.stdout.text = JSON.stringify(Gate.fleetStep("/fixture/satellite", null, watch));
                probe.stdout.streamFinished();
                probe.finish(0, 0, probe.stdout.text);
                wait(0);
            }
            do { answer("running"); } while (probe.running);
            compare(fleet.published.tone, "ok");
            // The manager stops the watch while the same Settings tab stays open.
            tryCompare(probe, "running", true, 12000);
            answer("stopped");
            compare(fleet.published.tone, "warning");
            compare(fleet.published.action, "repairWatch");
        }

        // Each row: the replies the core gives in order, the check
        // failure kind of each value the reader writes, the key of the
        // error it throws, or "" for none, and whether it emits
        // `refreshed`. The probe stand-in runs nothing, so every check
        // reads as `failed`.
        function test_publish_data() {
            const retired = PluginLogic.statusRefusal("setupFleet", "retired");
            const typeRefused = PluginLogic.statusRefusal("setupFleet", "type");
            return [
                { tag: "accepted", replies: ["ok"], written: ["failed"], thrown: "", refreshes: 1 },
                { tag: "retired instance", replies: [retired], written: ["failed"], thrown: "", refreshes: 0 },
                { tag: "refused value falls back", replies: [typeRefused, "ok"], written: ["failed", "unreadable"], thrown: "", refreshes: 1 },
                { tag: "refused fallback", replies: [typeRefused, typeRefused], written: ["failed", "unreadable"], thrown: "jarvis-setup: " + typeRefused, refreshes: 0 }
            ];
        }

        function test_publish(data) {
            const runtime = createTemporaryObject(world, top, { replies: data.replies });
            verify(runtime !== null, "the reader is built");
            let thrown = "";
            try {
                runtime.publish();
            } catch (error) {
                thrown = error.message;
            }
            compare(thrown, data.thrown);
            compare(runtime.writes.map(row => row.key), data.written.map(() => "setupFleet"));
            compare(runtime.writes.map(row => row.value), data.written.map(kind => Gate.checkFailure(kind, runtime.entry)));
            compare(runtime.replies.length, 0, "every queued reply was read");
            compare(runtime.refreshes, data.refreshes, "refreshed emitted");
        }
    }
}
