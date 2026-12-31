import QtQuick
import QtTest
import qs.Core

// PluginStatus notifies per plugin: a status write re-runs the bindings
// that read the writing plugin's status and no other plugin's. A record
// holds the values as the plugin wrote them.
Item {
    id: root
    readonly property var aValues: PluginStatus.valuesOf("acme.a")
    readonly property var bValues: PluginStatus.valuesOf("acme.b")
    readonly property int bRevision: PluginStatus.revisionOf("acme.b")
    readonly property string aTab: PluginStatus.viewedTabOf("acme.a")
    // Each value aTab took, in order.
    property var aTabs: []
    onATabChanged: aTabs = aTabs.concat([aTab])

    function manifest(revision) {
        return { __revision: revision, status: { pending: { type: "count" }, detail: { type: "data" }, note: { type: "text" } } };
    }

    // The UTF-8 bytes of TEXT, counted apart from the core's counter.
    function utf8(text) {
        return encodeURIComponent(text).replace(/%[0-9A-F]{2}/g, "x").length;
    }

    function context(id) {
        return { id: id, manifest: Registry.manifests[id] };
    }

    // valuesOf hands each evaluation a new copy, so each re-run of a reader
    // emits its change signal once.
    SignalSpy { id: aReads; target: root; signalName: "aValuesChanged" }
    SignalSpy { id: bReads; target: root; signalName: "bValuesChanged" }

    TestCase {
        name: "plugin-status"

        function init() {
            Registry.manifests = { "acme.a": root.manifest("a1"), "acme.b": root.manifest("b1") };
            compare(PluginStatus.set(root.context("acme.a"), "pending", 1), "ok");
            compare(PluginStatus.set(root.context("acme.b"), "pending", 1), "ok");
            compare(root.aValues.pending, 1);
            compare(root.bValues.pending, 1);
            aReads.clear();
            bReads.clear();
        }

        function cleanup() {
            PluginStatus.view("", "");
            Registry.manifests = {};
            Registry.changed();
            wait(0); // QObject.destroy() completes after the current event turn.
        }

        function test_a_write_reruns_only_its_own_plugins_readers() {
            const serial = PluginStatus.serial;
            const bRevision = root.bRevision;
            compare(PluginStatus.set(root.context("acme.a"), "pending", 2), "ok");
            compare(PluginStatus.serial, serial + 1);
            compare(aReads.count, 1);
            compare(root.aValues.pending, 2);
            compare(bReads.count, 0);
            compare(root.bRevision, bRevision);
        }

        // A daemon's state message repeats most of its keys: a write that
        // changes nothing keeps the serial and re-runs no reader.
        function test_an_unchanged_write_reruns_no_reader() {
            compare(PluginStatus.set(root.context("acme.a"), "detail", { rows: [{ id: "x" }] }), "ok");
            aReads.clear();
            const serial = PluginStatus.serial;
            for (const [name, key, value] of [
                ["the same count", "pending", 1],
                ["an equal value built again", "detail", { rows: [{ id: "x" }] }],
                ["a clear of a key never written", "note", null]
            ]) {
                compare(PluginStatus.set(root.context("acme.a"), key, value), "ok", name);
                compare(PluginStatus.serial, serial, name);
                compare(aReads.count, 0, name);
            }
            compare(JSON.stringify(root.aValues), '{"pending":1,"detail":{"rows":[{"id":"x"}]}}');
        }

        // A write costs its own key: the record keeps every other key's
        // held value, and its size follows each change to the byte, up to
        // the ceiling and not one byte past it.
        function test_a_write_costs_only_its_own_key() {
            const ctx = root.context("acme.a");
            compare(PluginStatus.set(ctx, "detail", { rows: [{ id: "x", label: "Één" }] }), "ok");
            const detail = PluginStatus.recordOf("acme.a").values.detail;
            const sized = name => compare(PluginStatus.recordOf("acme.a").bytes, root.utf8(JSON.stringify(PluginStatus.valuesOf("acme.a"))), name);
            for (const [name, key, value] of [
                ["a replaced count", "pending", 22],
                ["an added key", "note", "Ready 😀"],
                ["a replaced key in the middle", "pending", 3],
                ["a cleared last key", "note", null],
                ["a cleared first key", "pending", null],
                ["a key added again", "pending", 4]
            ]) {
                compare(PluginStatus.set(ctx, key, value), "ok", name);
                verify(PluginStatus.recordOf("acme.a").values.detail === detail, name);
                sized(name);
            }
            const frame = root.utf8(JSON.stringify({ detail: "", pending: 4, note: "" }));
            compare(PluginStatus.set(ctx, "note", "é"), "ok");
            compare(PluginStatus.set(ctx, "detail", "x".repeat(65536 - frame - 2)), "ok");
            compare(PluginStatus.recordOf("acme.a").bytes, 65536);
            sized("at the ceiling");
            compare(PluginStatus.set(ctx, "note", "éa"), "refused: status=note reason=size");
            compare(PluginStatus.set(ctx, "note", "ab"), "ok");
            sized("a same-size replacement at the ceiling");
        }

        // The engine lets a frozen array be changed in place, so a reader
        // that changes what it read changes neither the record nor another
        // reader's values. A read held across a write keeps what it read.
        function test_a_reader_cannot_change_another_readers_values() {
            const ctx = root.context("acme.a");
            compare(PluginStatus.set(ctx, "detail", { list: [3, 1, 2], nested: [{ n: 1 }] }), "ok");
            const mine = PluginStatus.valuesOf("acme.a");
            for (const change of [
                v => { v.detail.list[0] = 9; },
                v => { v.detail.list.push(4); },
                v => { v.detail.list.sort(); },
                v => { v.detail.nested[0].n = 5; },
                v => { v.detail.nested = []; },
                v => { v.pending = 7; }
            ]) {
                try { change(mine); } catch (error) { /* a frozen object may throw */ }
            }
            const held = '{"pending":1,"detail":{"list":[3,1,2],"nested":[{"n":1}]}}';
            compare(JSON.stringify(PluginStatus.valuesOf("acme.a")), held);
            compare(JSON.stringify(PluginStatus.recordOf("acme.a").values), held);
            compare(PluginStatus.set(ctx, "pending", 2), "ok");
            compare(mine.pending, 1);
            compare(root.aValues.pending, 2);
        }

        function test_a_first_write_keeps_the_value_as_written() {
            Registry.manifests = Object.assign({ "acme.c": root.manifest("c1") }, Registry.manifests);
            compare(PluginStatus.set(root.context("acme.c"), "detail", { zeta: 1, alpha: [1, 2] }), "ok");
            compare(JSON.stringify(PluginStatus.valuesOf("acme.c")), '{"detail":{"zeta":1,"alpha":[1,2]}}');
        }

        // The tab the Settings window shows reaches the plugin whose page it
        // is alone, and a bound reader follows each report.
        function test_a_viewed_tab_reaches_only_its_plugin() {
            PluginStatus.view("acme.a", "Settings");
            compare([root.aTab, PluginStatus.viewedTabOf("acme.b")], ["Settings", ""]);
            PluginStatus.view("acme.a", "Details");
            compare(root.aTab, "Details");
            PluginStatus.view("acme.b", "Settings");
            compare([root.aTab, PluginStatus.viewedTabOf("acme.b")], ["", "Settings"]);
            PluginStatus.view("", "");
            compare([root.aTab, PluginStatus.viewedTabOf("acme.b"), PluginStatus.viewed], ["", "", ""]);
        }

        // A report names its page and tab together: a plugin's bound reader
        // never reads its page beside the tab the page before it showed, as
        // Jarvis's Settings tab reader would start a package check on it.
        function test_a_page_change_never_shows_the_last_pages_tab() {
            PluginStatus.view("acme.b", "Settings");
            root.aTabs = [];
            PluginStatus.view("acme.a", "Settings");
            compare(root.aTabs, ["Settings"]);
        }

        function test_a_dropped_record_reruns_its_readers_and_keeps_the_others() {
            Registry.manifests = { "acme.b": root.manifest("b1") };
            Registry.changed();
            compare(aReads.count, 1);
            compare(JSON.stringify(root.aValues), "{}");
            compare(PluginStatus.revisionOf("acme.a"), 0);
            compare(root.bValues.pending, 1);
            compare(PluginStatus.set(root.context("acme.b"), "pending", 3), "ok");
            compare(root.bValues.pending, 3);
            compare(aReads.count, 1);
        }
    }
}
