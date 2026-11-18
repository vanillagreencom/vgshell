import QtQuick
import QtTest
import qs.Core
import Quickshell.Io

// Config's one writer against the stand-in FileView, whose reads the test
// finishes by hand: a user-file write made from a handler of a change that
// a write or a read of that file brings is on the file, and in `effective`,
// beside the change that ran the handler, the write that returns the file
// to its earlier bytes included. An object here reads a value of
// `Config.effective` as a plugin's settings do and writes from its change
// handler, building on `Config.user` as the core's edits do. A rename map
// the scan hands Config renames a former plugin id in the loaded file with
// one write, and in a file read after it before anything is published.
Item {
    id: root

    // In the writer's own form, so a write that returns the file to it
    // writes the bytes the file held before.
    readonly property string baseText: JSON.stringify({ version: Config.formatVersion }, null, 2) + "\n"

    // Adds `nested` once the outer write's `outer` arrives.
    Component {
        id: addsComponent
        QtObject {
            property var answers: []
            readonly property var outer: Config.effective.outer
            onOuterChanged: {
                if (outer === 1) answers.push(Config.writeUser(Object.assign({}, Config.user, { nested: 2 })));
            }
        }
    }

    // Takes `notice` out again as soon as a write sets it, as the Updates
    // service clears its Reboot notice request.
    Component {
        id: clearsComponent
        QtObject {
            property var answers: []
            readonly property var notice: Config.effective.notice
            onNoticeChanged: {
                if (notice === undefined) return;
                const user = Object.assign({}, Config.user);
                delete user.notice;
                answers.push(Config.writeUser(user));
            }
        }
    }

    // Adds `nested` once a read brings `read`.
    Component {
        id: readsComponent
        QtObject {
            property var answers: []
            readonly property var read: Config.effective.read
            onReadChanged: {
                if (read === 1) answers.push(Config.writeUser(Object.assign({}, Config.user, { nested: 2 })));
            }
        }
    }

    // Writes the next count on every change of `count`, a writer that
    // never settles, up to `cap`, far past publish()'s bound, so a publish
    // with no bound ends rather than hangs the run.
    Component {
        id: countsComponent
        QtObject {
            readonly property int cap: 200
            property int writes: 0
            readonly property var count: Config.effective.count
            onCountChanged: {
                if (count === undefined || writes === cap) return;
                writes += 1;
                Config.writeUser(Object.assign({}, Config.user, { count: writes }));
            }
        }
    }

    // Every value of `Config.effective.disabledPlugins` a reader is told.
    Component {
        id: disabledSeenComponent
        QtObject {
            property var seen: []
            readonly property var disabled: Config.effective.disabledPlugins
            onDisabledChanged: seen.push(disabled === undefined ? null : disabled.slice())
        }
    }

    // Records how far the writer got when the event loop next ran a timer.
    Timer {
        id: turn
        property int writesSeen: -1
        interval: 0
    }

    TestCase {
        name: "config-writes"

        // The WatchedFile of `path` among Config's children.
        function watched(path) {
            for (let i = 0; i < Config.data.length; i++) {
                if (Config.data[i].path === path) return Config.data[i];
            }
            fail("no watched file path=" + path);
        }

        // The view of `path` that reads and writes: the stand-in holds the
        // bytes a write left in `content`.
        function view(path) {
            return watched(path).data[1];
        }

        function finishNextRead(path, bytes, rawBytes) {
            const file = watched(path);
            if (!file.busy) file.read();
            tryCompare(view(path), "live", "read");
            view(path).finishRead(bytes, rawBytes);
            compare(file.busy, false);
        }

        function fileHolds(expected) {
            compare(JSON.parse(view(Config.userPath).content), expected);
        }

        function compareReader() {
            for (let i = 0; i < Config.data.length; i++) {
                const child = Config.data[i];
                if (child.path === Config.userPath && typeof child.waitForJob === "function") return child;
            }
            fail("no package review compare reader");
        }

        // expected-log: newer: version= -- an installed build refuses a newer build's file
        function test_newer_file_is_exposed_and_never_written() {
            Config.user = null;
            Config.userText = null;
            Config.publish();
            const newerVersion = Config.formatVersion + 1;
            const bytes = JSON.stringify({ version: newerVersion, plugins: "unknown format" }) + "\n";
            finishNextRead(Config.userPath, bytes);
            compare(Config.userState, "newer");
            compare(Config.newerVersion, newerVersion);
            compare(Config.user, null);
            compare(Config.effective, { version: Config.formatVersion });
            verify(Config.writeUser({ version: Config.formatVersion, lost: true }) !== "ok");
            compare(view(Config.userPath).content, bytes);
        }

        function bytesOf(text) {
            return Array.from(text, c => c.charCodeAt(0));
        }

        function test_format_conversion_retains_exact_bytes_replaces_copy_and_keeps_it_on_current_reads() {
            const copy = watched(Config.preConversionPath);
            // The source is valid JSON after UTF-8 decoding. A byte that
            // decodes to the replacement character must still be kept raw.
            const first = bytesOf(' \r\n{ "version":3, "note":"x"}\r\n');
            first[first.indexOf(120)] = 255;
            finishNextRead(Config.userPath, ' \r\n{ "version":3, "note":"\ufffd"}\r\n', new Uint8Array(first).buffer);
            compare(Config.userState, "loaded");
            compare(Config.user.version, Config.formatVersion);
            compare(Array.from(new Uint8Array(copy.diskData)), first);
            verify(Config.preConversionPresent);
            finishNextRead(Config.userPath, Config.userText);
            compare(Array.from(new Uint8Array(copy.diskData)), first);
            const second = '\t{"version":3,"note":"next"}\n';
            finishNextRead(Config.userPath, second);
            compare(Array.from(new Uint8Array(copy.diskData)), bytesOf(second));
            fileHolds({ version: Config.formatVersion, note: "next" });
        }

        function defaultBarV8() {
            return { id: "vgs.bar", layout: {
                left: ["vgs.launcher", "vgs.workspaces", "vgs.tray", "vgs.local-sync"],
                center: ["vgs.clock"],
                right: ["vgs.sudo", "vgs.tailscale", "vgs.vpn", "vgs.network", "vgs.bluetooth",
                    "vgs.sound", "vgs.displays", "vgs.keyboard", "vgs.settings"]
            } };
        }

        function test_saved_default_bar_conversion_data() {
            const predecessor = defaultBarV8();
            const rows = ids => ids.map(id => ({ id: id }));
            const layout = { left: rows(predecessor.layout.left), center: rows(predecessor.layout.center), right: rows(predecessor.layout.right) };
            const bar = { id: predecessor.id, layout: layout };
            return [
                { tag: "copied default", fields: { bar: bar }, replaceLayout: true, splitClaim: true },
                { tag: "copied default using implicit bar id", fields: { bar: { layout: layout } }, replaceLayout: true },
                { tag: "different bar id", fields: { bar: { id: "acme.bar", layout: layout } }, replaceLayout: false },
                { tag: "one different widget", fields: { bar: { id: bar.id, layout: Object.assign({}, layout, {
                    center: rows(["acme.widget"])
                }) } }, replaceLayout: false },
                { tag: "user-provided predecessor cannot overwrite the bar", fields: {
                    defaultBarV8: { id: "acme.bar", layout: predecessor.layout },
                    bar: { id: "acme.bar", layout: layout }
                }, replaceLayout: false },
                { tag: "other bar metadata", fields: { bar: Object.assign({}, bar, { keep: false }) }, replaceLayout: false },
                { tag: "no saved bar", fields: {}, replaceLayout: false },
                { tag: "skipped Clock extraction", fields: { version: 7, bar: { id: bar.id, layout: Object.assign({}, layout, {
                    center: rows(["vgs.bar/center-clock"])
                }) } }, replaceLayout: true },
                { tag: "version 9 keeps an explicitly chosen old layout during glass conversion", fields: { version: 9, bar: bar }, replaceLayout: false },
                { tag: "current file keeps an explicitly chosen old layout", fields: { version: Config.formatVersion, bar: bar }, replaceLayout: false }
            ];
        }

        function test_saved_default_bar_conversion(row) {
            const shippedBar = { id: "vgs.bar", layout: { left: [{ id: "vgs.capture" }], center: [{ id: "vgs.clock" }], right: [{ id: "vgs.tailscale" }] } };
            const shipped = { version: Config.formatVersion, bar: shippedBar, defaultBarV8: defaultBarV8(),
                builtinWidgetMigration: { formerId: "vgs.bar/center-clock", to: "vgs.clock", keys: ["clockFormat"] } };
            const saved = Object.assign({ version: 8, plugins: [{ id: "vgs.clock", clockFormat: "HH:mm" }, { id: "vgs.vpn", choice: false }],
                disabledPlugins: ["vgs.vpn"], unrelated: { keep: true } }, row.fields);
            const want = Object.assign({}, saved, { version: Config.formatVersion });
            if (row.replaceLayout) want.bar = Object.assign({}, saved.bar, { layout: shippedBar.layout });
            const writes = saved.version === Config.formatVersion ? 0 : 1;
            let saves = 0;
            const counted = () => { saves += 1; };
            try {
                finishNextRead(Config.shippedPath, JSON.stringify(shipped));
                if (row.splitClaim) Config.adoptRenames({}, [{ from: "vgs.vpn", to: "vgs.tailscale", keys: ["choice"] }]);
                watched(Config.userPath).saved.connect(counted);
                finishNextRead(Config.userPath, JSON.stringify(saved));
                compare(Config.userState, "loaded");
                compare(Config.user, want);
                fileHolds(want);
                compare(Config.effective.bar, want.bar === undefined ? shippedBar : want.bar);
                compare(saves, writes);
                finishNextRead(Config.userPath, Config.userText);
                compare(saves, writes);
            } finally {
                watched(Config.userPath).saved.disconnect(counted);
                finishNextRead(Config.shippedPath, root.baseText);
            }
        }

        // expected-log: config: pre-conversion copy not saved: -- both the reported and false-success failures
        function test_failed_conversion_copy_blocks_source_writes_and_retries_on_read() {
            const copy = watched(Config.preConversionPath);
            const cases = [
                ["reported", "retry"], ["lost", "retry"],
                ["reported", "restore"], ["lost", "restore"]
            ];
            const accepted = { version: Config.formatVersion, disabledPlugins: ["acme.off"], bar: { layout: { right: [{ id: "acme.kept" }] } } };
            const acceptedBytes = JSON.stringify(accepted) + "\n";
            for (const [kind, recovery] of cases) {
                finishNextRead(Config.userPath, acceptedBytes);
                const converted = { version: Config.formatVersion, disabledPlugins: [], bar: { layout: { right: [{ id: "acme.other-" + kind + "-" + recovery }] } } };
                const bytes = JSON.stringify(Object.assign({}, converted, { version: 3 })) + "\n";
                // A lost write must find stale bytes, never a prior row's
                // successful retry of the same source.
                copy.diskData = new Uint8Array(bytesOf(acceptedBytes)).buffer;
                if (kind === "reported") copy.failNextWrite = 28;
                else copy.loseNextWrite = true;
                finishNextRead(Config.userPath, bytes);
                compare(Config.userState, "migration-blocked");
                compare(Config.user, converted);
                compare(Config.effective, converted);
                compare(view(Config.userPath).content, bytes);
                verify(Config.writeUser({ version: Config.formatVersion, lost: true }) !== "ok");
                compare(view(Config.userPath).content, bytes);
                finishNextRead(Config.userPath, recovery === "retry" ? bytes : acceptedBytes);
                compare(Config.userState, "loaded");
                const recovered = recovery === "retry" ? converted : accepted;
                compare(Config.user, recovered);
                compare(Config.effective, recovered);
                fileHolds(recovered);
                if (recovery === "retry") compare(Array.from(new Uint8Array(copy.diskData)), bytesOf(bytes));
                else {
                    // Settings clones Config.user through this edit before
                    // calling the writer; restored unrelated values must survive.
                    const manifest = { id: "acme.edit", schema: { choice: { type: "string" } } };
                    compare(Config.writeUser(PluginLogic.withSetting(Config.user, manifest, "choice", "next", Config.effective)), "ok");
                    const written = Object.assign({}, accepted, { plugins: [{ id: "acme.edit", choice: "next" }] });
                    compare(Config.user, written);
                    compare(Config.effective, written);
                    fileHolds(written);
                }
            }
        }

        function test_package_review_write_preserves_absence_and_other_settings() {
            const user = { version: Config.formatVersion, packages: { elevate: "doas", review: { agent: "codex", command: "" } }, unrelated: { keep: true } };
            const bytes = JSON.stringify(user);
            finishNextRead(Config.userPath, bytes);
            const reader = compareReader();
            reader.blockingError = 0;
            reader.blockingContent = bytes;
            compare(Config.packageReviewWrite(JSON.stringify({ expectedText: bytes, settings: { agent: "codex", command: "codex custom" } })), "ok");
            compare(Config.user.packages, { elevate: "doas", review: { agent: "codex", command: "codex custom" } });
            compare(Config.user.unrelated, { keep: true });
            verify(!Object.prototype.hasOwnProperty.call(Config.user.packages.review, "enabled"));
        }

        function test_setting_admission_preserves_saved_choices_and_unrelated_keys() {
            const manifest = { id: "vgs.google-drive", settings: { twoWaySync: true }, schema: { twoWaySync: { type: "boolean" } } };
            const reader = compareReader();
            for (const saved of [undefined, false, true]) {
                const row = { id: manifest.id };
                if (saved !== undefined) row.twoWaySync = saved;
                const user = { version: Config.formatVersion, plugins: [row, { id: "acme.other", keep: true }], unrelated: 7 };
                const bytes = JSON.stringify(user);
                finishNextRead(Config.userPath, bytes);
                reader.blockingError = 0;
                reader.blockingContent = bytes;
                compare(Config.writeSettingIfAbsent(manifest, "twoWaySync", false), "ok");
                const wanted = saved === undefined ? false : saved;
                compare(Config.user.plugins[0].twoWaySync, wanted);
                compare(Config.user.plugins[1], { id: "acme.other", keep: true });
                compare(Config.user.unrelated, 7);
                fileHolds(Object.assign({}, user, { plugins: [{ id: manifest.id, twoWaySync: wanted }, user.plugins[1]] }));
            }
        }

        function test_setting_admission_refuses_a_new_disk_choice_before_the_watcher_reads_it() {
            const manifest = { id: "vgs.google-drive", settings: { twoWaySync: true } };
            const reader = compareReader();
            const bytes = Config.userText;
            reader.blockingError = 0;
            reader.blockingContent = JSON.stringify({ version: Config.formatVersion, plugins: [{ id: manifest.id, twoWaySync: true }] });
            verify(Config.writeSettingIfAbsent(manifest, "twoWaySync", false) !== "ok");
            compare(Config.userText, bytes);
            reader.blockingError = FileViewError.PermissionDenied;
            verify(Config.writeSettingIfAbsent(manifest, "twoWaySync", false) !== "ok");
            compare(Config.userText, bytes);
            reader.blockingError = 0;
            finishNextRead(Config.userPath, reader.blockingContent);
            compare(Config.writeSettingIfAbsent(manifest, "twoWaySync", false), "ok");
            compare(Config.user.plugins[0].twoWaySync, true);
        }

        // expected-log: config: user file not written at -- admission never proceeds after a refused save
        function test_setting_admission_writes_absent_file_and_retries_only_after_a_read() {
            const manifest = { id: "vgs.google-drive", settings: { twoWaySync: true } };
            const reader = compareReader();
            watched(Config.userPath).read();
            view(Config.userPath).failRead(FileViewError.FileNotFound);
            reader.blockingError = FileViewError.FileNotFound;
            compare(Config.writeSettingIfAbsent(manifest, "twoWaySync", false), "ok");
            fileHolds({ version: Config.formatVersion, plugins: [{ id: manifest.id, twoWaySync: false }] });
            watched(Config.userPath).read();
            view(Config.userPath).failRead(FileViewError.FileNotFound);
            view(Config.userPath).failNextWrite = 28;
            verify(Config.writeSettingIfAbsent(manifest, "twoWaySync", false) !== "ok");
            compare(Config.user, null);
            verify(Config.writeSettingIfAbsent(manifest, "twoWaySync", false) !== "ok");
            finishNextRead(Config.userPath, root.baseText);
            reader.blockingError = 0;
            reader.blockingContent = root.baseText;
            compare(Config.writeSettingIfAbsent(manifest, "twoWaySync", false), "ok");
            fileHolds({ version: Config.formatVersion, plugins: [{ id: manifest.id, twoWaySync: false }] });
        }

        function test_retired_shortcuts_use_shipped_migration_data_and_write_current_values() {
            const replacements = [{ id: "acme.keys", shortcut: "talk", from: "SUPER+code:108", to: "SUPER+code:30" }];
            try {
                finishNextRead(Config.shippedPath, JSON.stringify({ version: Config.formatVersion, shortcutKeyMigrations: replacements }));
                finishNextRead(Config.userPath, JSON.stringify({ version: 3, plugins: [{ id: "acme.keys", keys: { talk: "super+CODE:00108", mute: null }, keep: true }] }));
                const want = { version: Config.formatVersion, plugins: [{ id: "acme.keys", keys: { talk: "SUPER+code:30", mute: null }, keep: true }] };
                compare(Config.user, want);
                fileHolds(want);
                finishNextRead(Config.userPath, JSON.stringify(want));
                compare(Config.user, want);
            } finally {
                finishNextRead(Config.shippedPath, root.baseText);
            }
        }

        function test_version_4_keys_migrate_once_without_replaying_historical_defaults() {
            const replacements = [
                { id: "acme.keys", shortcut: "talk", from: "SUPER+code:108", to: "SUPER+code:44" },
                { id: "acme.keys", shortcut: "toggle", from: "SUPER+CTRL+X", to: null, targetVersion: 5 }
            ];
            let saves = 0;
            const counted = () => { saves += 1; };
            try {
                finishNextRead(Config.shippedPath, JSON.stringify({ version: Config.formatVersion, shortcutKeyMigrations: replacements }));
                watched(Config.userPath).saved.connect(counted);
                finishNextRead(Config.userPath, JSON.stringify({ version: 4, plugins: [
                    { id: "acme.keys", keys: { talk: "SUPER+code:108", toggle: "super+ctrl+x", custom: null }, keep: false }
                ] }));
                const want = { version: Config.formatVersion, plugins: [
                    { id: "acme.keys", keys: { talk: "SUPER+code:108", toggle: null, custom: null }, keep: false }
                ] };
                compare(Config.user, want);
                fileHolds(want);
                compare(saves, 1);
                finishNextRead(Config.userPath, JSON.stringify(want));
                compare(saves, 1);
            } finally {
                watched(Config.userPath).saved.disconnect(counted);
                finishNextRead(Config.shippedPath, root.baseText);
            }
        }

        function test_package_review_write_refuses_concurrent_unreadable_and_invalid_changes() {
            const reader = compareReader();
            const bytes = Config.userText;
            const request = JSON.stringify({ expectedText: bytes, settings: { enabled: false, agent: "missing", command: "" } });
            reader.blockingError = 0;
            reader.blockingContent = bytes + " ";
            verify(Config.packageReviewWrite(request) !== "ok");
            compare(Config.userText, bytes);
            reader.blockingError = FileViewError.PermissionDenied;
            verify(Config.packageReviewWrite(request) !== "ok");
            compare(Config.userText, bytes);
            reader.blockingError = 0;
            reader.blockingContent = bytes;
            verify(Config.packageReviewWrite(JSON.stringify({ expectedText: bytes, settings: { enabled: "false" } })) !== "ok");
            compare(Config.userText, bytes);
        }

        function test_conversation_conversion_is_written_once_from_shipped_authority() {
            const migration = { id: "acme.talk", mode: "mode", holdToTalk: "holdToTalk", modeValues: { hold: true, toggle: false, always: false }, voiceProvider: "voiceProvider", voiceAccount: "voiceAccount", retiredKey: "mute" };
            const old = { version: 5, plugins: [{ id: "acme.talk", mode: "always", voiceProvider: "auto", voiceAccount: "saved", keys: { talk: "ALT+F8", mute: ["SUPER+J", "ALT+F7"], custom: null }, keep: false }], disabledPlugins: ["acme.talk"], unrelated: 7 };
            const want = { version: Config.formatVersion, plugins: [{ id: "acme.talk", voiceProvider: "local", voiceAccount: "saved", keys: { talk: "ALT+F8", custom: null }, keep: false, holdToTalk: false }], disabledPlugins: ["acme.talk"], unrelated: 7 };
            let saves = 0;
            const counted = () => { saves += 1; };
            try {
                finishNextRead(Config.shippedPath, JSON.stringify({ version: Config.formatVersion, conversationSettingsMigration: migration }));
                watched(Config.userPath).saved.connect(counted);
                finishNextRead(Config.userPath, JSON.stringify(old));
                compare(Config.user, want);
                fileHolds(want);
                compare(saves, 1);
                finishNextRead(Config.userPath, JSON.stringify(want));
                compare(Config.user, want);
                compare(saves, 1);
            } finally {
                watched(Config.userPath).saved.disconnect(counted);
                finishNextRead(Config.shippedPath, root.baseText);
            }
        }

        function initTestCase() {
            finishNextRead(Config.shippedPath, root.baseText);
            finishNextRead(Config.userPath, root.baseText);
            compare(Config.ready, true);
        }

        // Every case starts from a read of the file holding the version
        // alone, whatever an earlier case wrote.
        function init() {
            finishNextRead(Config.userPath, "{\"version\": 6, \"reset\": true}\n");
            finishNextRead(Config.userPath, root.baseText);
            compare(Config.user, { version: Config.formatVersion });
            compare(Config.effective, { version: Config.formatVersion });
        }

        // No case's rename map reaches the next case's reads.
        function cleanup() {
            Config.adoptRenames({});
        }

        function test_a_rename_after_load_writes_once() {
            finishNextRead(Config.userPath, "{\"version\": 6, \"disabledPlugins\": [\"acme.old\"], \"bar\": {\"layout\": {\"right\": [{\"id\": \"acme.old\"}]}}}\n");
            compare(Config.effective.disabledPlugins, ["acme.old"]);
            let saves = 0;
            const counted = () => { saves += 1; };
            watched(Config.userPath).saved.connect(counted);
            Config.adoptRenames({ "acme.old": "acme.new" });
            Config.adoptRenames({ "acme.old": "acme.new" });
            watched(Config.userPath).saved.disconnect(counted);
            compare(saves, 1);
            const renamed = { version: Config.formatVersion, disabledPlugins: ["acme.new"], bar: { layout: { right: [{ id: "acme.new" }] } } };
            fileHolds(renamed);
            compare(Config.user, renamed);
            compare(Config.effective, renamed);
        }

        function test_a_load_after_adopt_renames_publishes_the_new_id_first() {
            const disabled = createTemporaryObject(disabledSeenComponent, root);
            Config.adoptRenames({ "acme.old": "acme.new" });
            finishNextRead(Config.userPath, "{\"version\": 6, \"disabledPlugins\": [\"acme.old\"]}\n");
            compare(disabled.seen, [["acme.new"]]);
            fileHolds({ version: Config.formatVersion, disabledPlugins: ["acme.new"] });
            compare(Config.effective, { version: Config.formatVersion, disabledPlugins: ["acme.new"] });
        }

        // expected-log: config: user file not written at -- the planted write failure
        // expected-log: config: user file plugins renamed in memory, not written -- the rename the disk refused
        function test_a_rename_the_disk_refuses_is_renamed_in_memory() {
            finishNextRead(Config.userPath, "{\"version\": 6, \"disabledPlugins\": [\"acme.old\"]}\n");
            view(Config.userPath).failNextWrite = 28;
            Config.adoptRenames({ "acme.old": "acme.new" });
            verify(Config.saveError !== "", "saveError=" + Config.saveError);
            compare(Config.user, { version: Config.formatVersion, disabledPlugins: ["acme.new"] });
            compare(Config.effective, { version: Config.formatVersion, disabledPlugins: ["acme.new"] });
        }

        readonly property var splitClaims: [{ from: "acme.source", to: "acme.split", keys: ["keep"] }]

        function test_split_after_rename_writes_once_and_repeated_reads_do_nothing() {
            finishNextRead(Config.userPath, JSON.stringify({ version: Config.formatVersion, disabledPlugins: ["acme.old"], plugins: [{ id: "acme.old", keep: false, retired: 1 }] }));
            let saves = 0;
            const counted = () => { saves += 1; };
            watched(Config.userPath).saved.connect(counted);
            Config.adoptRenames({ "acme.old": "acme.source" }, splitClaims);
            const want = { version: Config.formatVersion, disabledPlugins: ["acme.source", "acme.split"], plugins: [{ id: "acme.source", keep: false, retired: 1 }, { id: "acme.split", keep: false }] };
            fileHolds(want);
            Config.adoptRenames({ "acme.old": "acme.source" }, splitClaims);
            finishNextRead(Config.userPath, JSON.stringify(want));
            compare(saves, 1);
            watched(Config.userPath).saved.disconnect(counted);
            compare(Config.effective, want);
        }

        function test_every_user_read_splits_before_publishing_once() {
            Config.adoptRenames({}, splitClaims);
            const disabled = createTemporaryObject(disabledSeenComponent, root);
            let saves = 0;
            const counted = () => { saves += 1; };
            watched(Config.userPath).saved.connect(counted);
            const bytes = JSON.stringify({ version: Config.formatVersion, disabledPlugins: ["acme.source"] });
            finishNextRead(Config.userPath, bytes);
            const want = { version: Config.formatVersion, disabledPlugins: ["acme.source", "acme.split"], plugins: [{ id: "acme.split" }] };
            compare(disabled.seen, [["acme.source", "acme.split"]]);
            fileHolds(want);
            // A later external edit can again predate this declaration.
            finishNextRead(Config.userPath, bytes + "\n");
            compare(saves, 2);
            watched(Config.userPath).saved.disconnect(counted);
            compare(Config.effective, want);
        }

        function test_missing_file_marks_every_split_without_copying_new_disables() {
            Config.adoptRenames({}, splitClaims.concat([{ from: "acme.other", to: "acme.another", keys: [] }]));
            watched(Config.userPath).read();
            view(Config.userPath).failRead(FileViewError.FileNotFound);
            compare(Config.userState, "absent");
            compare(Config.writeUser({ version: Config.formatVersion, disabledPlugins: ["acme.source"] }), "ok");
            const want = { version: Config.formatVersion, disabledPlugins: ["acme.source"], plugins: [{ id: "acme.split" }, { id: "acme.another" }] };
            fileHolds(want);
            finishNextRead(Config.userPath, JSON.stringify(want));
            compare(Config.effective, want);
        }

        function test_write_from_a_write_handler_keeps_both() {
            const adds = createTemporaryObject(addsComponent, root);
            compare(Config.writeUser({ version: Config.formatVersion, outer: 1 }), "ok");
            compare(adds.answers, ["ok"]);
            fileHolds({ version: Config.formatVersion, outer: 1, nested: 2 });
            compare(Config.user, { version: Config.formatVersion, outer: 1, nested: 2 });
            compare(Config.effective, { version: Config.formatVersion, outer: 1, nested: 2 });
        }

        function test_write_back_to_the_earlier_bytes_is_written() {
            const clears = createTemporaryObject(clearsComponent, root);
            for (const round of [1, 2]) {
                compare(Config.writeUser({ version: Config.formatVersion, notice: "round-" + round }), "ok");
                compare(clears.answers.length, round);
                compare(clears.answers[round - 1], "ok");
                fileHolds({ version: Config.formatVersion });
                compare(Config.user, { version: Config.formatVersion });
                compare(Config.effective, { version: Config.formatVersion });
            }
        }

        function test_write_from_a_read_handler_keeps_both() {
            const reads = createTemporaryObject(readsComponent, root);
            finishNextRead(Config.userPath, "{\"version\": 6, \"read\": 1}\n");
            compare(reads.answers, ["ok"]);
            fileHolds({ version: Config.formatVersion, read: 1, nested: 2 });
            compare(Config.user, { version: Config.formatVersion, read: 1, nested: 2 });
            compare(Config.effective, { version: Config.formatVersion, read: 1, nested: 2 });
        }

        // The warning is taken by ignoreWarning, which fails the case when
        // it is not logged; a second one is a line no declaration covers.
        function test_writer_that_never_settles_yields_to_the_event_loop() {
            const counts = createTemporaryObject(countsComponent, root);
            const seen = () => { turn.writesSeen = counts.writes; };
            turn.triggered.connect(seen);
            ignoreWarning(/^config: publish did not settle: repeats=16 file=.* writer=expression for onCountChanged@.*tst_config_writes\.qml:/);
            turn.start();
            compare(Config.writeUser({ version: Config.formatVersion, count: 0 }), "ok");
            verify(counts.writes > 1 && counts.writes < counts.cap, "writes=" + counts.writes);
            tryVerify(() => turn.writesSeen >= 0, 5000);
            verify(turn.writesSeen < counts.cap, "writes=" + turn.writesSeen);
            tryCompare(counts, "writes", counts.cap, 5000);
            fileHolds({ version: Config.formatVersion, count: counts.cap });
            compare(Config.user, { version: Config.formatVersion, count: counts.cap });
            compare(Config.effective, { version: Config.formatVersion, count: counts.cap });
            turn.triggered.disconnect(seen);
        }
    }
}
