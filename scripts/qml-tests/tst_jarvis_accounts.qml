import QtQuick
import QtTest
import Quickshell.Io
import qs.Core
import "../../shell/plugins/vgs.jarvis"

// The account reader's model and effort writes, over a stand-in of the
// core's write path. That path is synchronous to its end, as
// Config.writeUser, the Config.effective binding and Plugins.refreshRow
// are: a write sets `user`, the `effective` binding derives the settings,
// and its change handler replaces `shell` before the write returns. A write
// made from the change handler of a binding that reads `shell` updates that
// binding inside its own update: Qt logs a binding loop and keeps the old
// value, and the runner fails a file on any warning. The Process stand-in
// runs nothing: a test ends the list read and the account read by hand.
Item {
    id: top

    Component {
        id: refreshNotification
        SignalSpy { signalName: "refreshed" }
    }

    readonly property var levels: ["low", "medium", "high", "xhigh", "max"]
    // A Claude Code list as its adapter narrows it: the program's own
    // default first, and Haiku 4.5 takes no effort.
    readonly property var listed: ({ kind: "read", offers: [
        { value: "claude-opus-5-5[1m]", label: "Opus 5.5", efforts: levels, effort: "" },
        { value: "claude-fable-5-1", label: "Fable 5.1", efforts: levels, effort: "" },
        { value: "claude-haiku-4-5", label: "Haiku 4.5", efforts: [], effort: "" }] })

    Component {
        id: keyReader
        Keys {}
    }

    Component {
        id: modelReader
        ModelRuntime {
            shell: parent.shell
            accounts: parent.reader
            viewed: parent.viewed
            command: ["fixture", "local-model"]
        }
    }

    Component {
        id: world

        Item {
            id: host

            // The plugin's row of the user file, and each key written to it.
            property var user: ({ brain: "claude-a", model: "", effort: "" })
            property var writes: []
            property string refuse: ""
            // The core's TUI records and the status values the reader set.
            property var tuiState: ({})
            onTuiStateChanged: shell = build()
            property var published: ({})
            // The manifest's voice defaults under the user's row, as the
            // core merges them.
            readonly property var effective: Object.assign({ voiceProvider: "local", voiceAccount: "", holdToTalk: true, fallbacks: [] }, user)
            onEffectiveChanged: shell = build()
            // Whether the Settings window shows the Jarvis page.
            property bool viewed: false
            property var shell: null
            onShellChanged: if (replaceOnStatus) runtime.shell = shell
            readonly property alias reader: accounts
            property var runtime: null
            property bool replaceOnStatus: false
            property int modelWrites: 0
            // What the reader's own `shell` holds, beside what the file holds.
            readonly property string held: accounts.shell.settings.brain + " " + accounts.shell.settings.model + " " + accounts.shell.settings.effort
            readonly property string stored: user.brain + " " + user.model + " " + user.effort

            function build() {
                return { settings: effective, tui: { state: tuiState }, requirements: { missing: [], revision: 0 },
                    manifest: { status: { localModel: { type: "state", label: "Local model" } } },
                    status: { get viewed() { return host.viewed; }, isOk: PluginLogic.statusReplyOk, set: (key, value) => host.publish(key, value) },
                    configure: { set: (key, value) => host.write(key, value) } };
            }
            function publish(key, value) {
                published[key] = value;
                // Stress the model reader with a fresh facade even on a
                // repeated publication. Bound recursion before it can
                // exhaust the stack and let the write count fail the test.
                if (replaceOnStatus && key === "localModel" && ++modelWrites <= 12)
                    runtime.shell = build();
                return "ok";
            }
            function write(key, value) {
                if (key === refuse) return "refused";
                writes.push(key + "=" + value);
                user = Object.assign({}, user, { [key]: value });
                return "ok";
            }

            Component.onCompleted: shell = build()
            Accounts { id: accounts; shell: host.shell }
        }
    }

    TestCase {
        name: "jarvisAccounts"

        // The page is open over SAVED, and the reader has seen its sign-in.
        function open(saved) {
            const host = createTemporaryObject(world, top, { user: Object.assign({ brain: "claude-a", model: "", effort: "" }, saved) });
            host.viewed = true;
            wait(0);
            return host;
        }

        function lister() {
            const found = ProcessRegistry.processes.filter(process => process.command.length === 6 && process.command[4] === "models");
            compare(found.length, 1, "one list read process");
            return found[0];
        }

        // The running list read ends with ANSWER on its stdout.
        function end(answer) {
            const process = lister();
            verify(process.running, "a list read runs");
            process.stdout.text = JSON.stringify(answer);
            process.stdout.streamFinished();
            process.running = false;
        }

        // Each account read that runs, a queued one included, ends with
        // VOICE as the stored cloud voice keys.
        function read(host, voice, accounts = []) {
            const found = ProcessRegistry.processes.filter(process => process.command.length === 6 && process.command[4] === "presence");
            compare(found.length, 1, "one account read process");
            verify(found[0].running, "an account read runs");
            while (found[0].running) {
                answer(found[0], { accounts, brains: [], providers: {}, ollama: local, voiceAccounts: voice, keys: [], apps: [], search: { partial: "" } });
                wait(0);
            }
            return host.published.voiceAccounts.map(choice => choice.value);
        }

        function answer(process, value) {
            verify(process.running, "the metadata read runs");
            process.stdout.text = JSON.stringify(value);
            process.stdout.streamFinished();
            process.exited(0, 0);
            process.running = false;
        }

        readonly property var work: ({ value: "key-work", label: "OpenAI / work", provider: "openai" })
        readonly property var home: ({ value: "key-home", label: "OpenAI / home", provider: "openai" })

        function test_keyring_changes_republish_keys_accounts_and_voice_choices() {
            const host = open({ brain: "", voiceProvider: "realtime", voiceAccount: work.value });
            const keys = createTemporaryObject(keyReader, host, { shell: host.shell });
            // Service sends hello from these signals. A passive update must
            // stay on the two presence readers: hello can start a catalog
            // read that looks up the key and prompts to unlock it.
            const notifications = [keys, host.reader].map(reader => createTemporaryObject(refreshNotification, host, { target: reader }));
            const readers = ProcessRegistry.processes.filter(process => process.command[process.command.length - 1] === "presence");
            compare(readers.length, 1, "one key read process");
            const readStatus = locked => {
                const value = locked ? "locked" : "present";
                answer(readers[0], [{ label: work.label, value }]);
                compare(read(host, locked ? [] : [work], [{ label: work.label, value, source: "keyring",
                    state: locked ? "locked" : "found" }]), locked ? [] : [work.value]);
                compare(host.published.keys[0].value, value);
                compare(host.published.accounts[0].value, value);
            };
            readStatus(true);
            for (const spy of notifications) {
                verify(spy.valid);
                verify(spy.count > 0, "normal startup can reconfigure the daemon");
                spy.clear();
            }

            const monitors = ProcessRegistry.processes.filter(process => process.command[0] === "busctl" && process.command.includes("monitor"));
            compare(monitors.length, 1, "one Secret Service subscription");
            const monitor = monitors[0];
            verify(monitor.running);
            host.reader.keyring = keys;
            const nextStatus = locked => {
                tryCompare(readers[0], "running", true);
                readStatus(locked);
            };
            // No signal is delivered for an unlock before BecomeMonitor.
            // The busctl acknowledgement has to trigger a fresh read.
            monitor.stderr.read("Monitoring bus message stream.");
            nextStatus(false);

            // busctl's PropertiesChanged dump nests a changed dictionary
            // key at depth three, an invalidated name at depth two and a
            // variant value at depth four. See systemd v263's bus-dump.c.
            monitor.stdout.read(" ".repeat(26) + 'STRING "Locked";');
            nextStatus(true);
            for (const spy of notifications) compare(spy.count, 0, "passive presence refresh sends no daemon hello");
            compare(ProcessRegistry.processes.filter(process => process.running), [monitor],
                "the lock event leaves only the monitor running after the presence reads");
            monitor.stdout.read(" ".repeat(26) + 'STRING "Label";');
            monitor.stdout.read(" ".repeat(34) + 'STRING "Locked";');
            wait(0);
            verify(!readers[0].running, "an unrelated property does not reread key presence");

            monitor.stdout.read("  Sender=:1.9  Path=/org/freedesktop/secrets  Interface=org.freedesktop.Secret.Service  Member=CollectionChanged");
            nextStatus(false);

            monitor.stdout.read(" ".repeat(18) + 'STRING "Locked";');
            nextStatus(true);
            compare(host.writes, [], "lock and unlock keep the selected voice key");
        }

        // A removal cleared the Voice key (KeyEditor.removed): the read it
        // starts no longer offers it, and the sole key left waits for the
        // user's own choice (Jarvis decision, VGS-2335).
        function test_removed_voice_key_waits_for_the_users_choice() {
            const host = open({ voiceProvider: "realtime", voiceAccount: "key-work" });
            compare(read(host, [work, home]), ["key-work", "key-home"]);
            compare(host.writes, [], "a stored Voice key is kept");
            host.write("voiceAccount", "");
            host.reader.voiceCleared = true;
            host.reader.keysChanged();
            compare(read(host, [home]), ["key-home"], "the Voice key choices");
            compare(host.writes, ["voiceAccount="], "no key is chosen for the user");
            compare(host.user.voiceAccount, "");
        }

        // The control: a key change that cleared no Voice key still
        // chooses the sole key of the voice, as Jarvis does after a change
        // of the Voice provider.
        function test_sole_key_is_chosen_without_a_removal() {
            const host = open({ voiceProvider: "realtime", voiceAccount: "" });
            compare(read(host, [home]), ["key-home"]);
            compare(host.writes, ["voiceAccount=key-home"]);
        }

        readonly property string local: "local:fixture"
        readonly property string copy: "VGS-Jarvis:bonsai-2-27b-f3c4f4208659"
        readonly property var prior: ({ brain: "claude-a", model: "claude-fable-5-1", effort: "high" })
        readonly property var other: ({ name: "1", brain: local, model: "vgs-jarvis:mine" })

        function test_setup_keeps_the_previous_choice_once_even_with_a_late_list() {
            const host = open(Object.assign({ fallbacks: [other] }, prior));
            read(host, []);
            verify(host.reader.applyLocalModel(copy));
            end(top.listed);
            wait(0);
            compare(host.stored, local + " " + copy + " ");
            const backups = host.user.fallbacks;
            compare(backups.length, 2);
            compare(backups[0].brain, prior.brain);
            compare(backups[0].model, prior.model);
            verify(backups[0].name !== other.name);
            compare(backups[1], other);
            host.writes = [];
            verify(host.reader.applyLocalModel(copy));
            wait(0);
            compare(host.writes, []);
        }

        function test_no_cloud_backups_keeps_local_choices() {
            const remote = { name: "2", brain: "other", model: "remote" };
            const host = open(Object.assign({ fallbacks: [other, remote] }, prior));
            read(host, []);
            host.reader.localIds = [local, "local:offline"];
            const offline = { name: "3", brain: "local:offline", model: "other" };
            host.user = Object.assign({ fallbacks: [other, remote, offline] }, prior);
            verify(host.reader.applyLocalModel(copy, true));
            compare(host.user.fallbacks, [other, offline]);
            compare(host.stored, local + " " + copy + " ");
        }

        function test_remove_only_the_deleted_copies_and_promote_once() {
            const saved = { name: "2", brain: prior.brain, model: prior.model };
            const removed = { name: "3", brain: local, model: copy };
            const remote = { name: "4", brain: "other", model: copy };
            const host = open({ brain: local, model: copy, fallbacks: [removed, saved, other, remote] });
            read(host, []);
            verify(host.reader.removeLocalModels([copy]));
            wait(0);
            compare(host.stored, prior.brain + " " + prior.model + " ");
            compare(host.user.fallbacks, [other, remote]);
            host.writes = [];
            verify(host.reader.removeLocalModels([copy]));
            compare(host.writes, []);
        }

        function test_setup_moves_an_existing_backup_and_removal_keeps_a_different_primary() {
            const saved = { name: "2", brain: prior.brain, model: prior.model };
            const host = open(Object.assign({ fallbacks: [other, saved] }, prior));
            read(host, []);
            verify(host.reader.applyLocalModel(copy));
            compare(host.user.fallbacks, [saved, other]);
            const remaining = { name: "3", brain: local, model: copy };
            host.viewed = false;
            host.user = Object.assign({ fallbacks: [other, remaining] }, prior);
            wait(0);
            host.writes = [];
            verify(host.reader.removeLocalModels([copy]));
            wait(0);
            compare(host.user.fallbacks, [other]);
            compare(host.stored, prior.brain + " " + prior.model + " " + prior.effort);
            compare(host.writes.length, 1);
        }

        function test_closed_page_and_empty_backup() {
            const host = open({ brain: "" });
            host.viewed = false;
            read(host, []);
            verify(host.reader.applyLocalModel(copy));
            wait(0);
            compare(host.stored, local + " " + copy + " ");
            compare(host.effective.fallbacks, []);
            verify(host.reader.removeLocalModels([copy]));
            wait(0);
            compare(host.stored, "  ");
            compare(ProcessRegistry.processes.filter(process => process.command[4] === "models"), []);
        }

        function test_refused_writes_restore_the_saved_choice() {
            const host = open(Object.assign({ fallbacks: [other] }, prior));
            read(host, []);
            for (const key of ["fallbacks", "brain", "model", "effort"]) {
                host.refuse = key;
                verify(!host.reader.applyLocalModel(copy));
                wait(0);
                compare(host.stored, prior.brain + " " + prior.model + " " + prior.effort);
                compare(host.user.fallbacks, [other]);
            }
        }

        function localProbe(host) {
            host.runtime = createTemporaryObject(modelReader, host);
            verify(host.runtime !== null);
            wait(0);
            const probe = ProcessRegistry.processes.find(process => process.command[1] === "local-model");
            verify(probe !== undefined);
            return probe;
        }

        function finishLocal(probe, value) {
            verify(probe.running, "expected local status for " + JSON.stringify(value));
            answer(probe, value);
            wait(0);
        }

        function test_status_publication_settles_with_a_fresh_shell_on_every_write() {
            const host = open({ brain: local, model: copy });
            read(host, []);
            host.viewed = false;
            const probe = localProbe(host);
            host.replaceOnStatus = true;
            let starts = 0;
            probe.runningChanged.connect(() => { if (probe.running) starts++; });
            host.viewed = true;
            wait(0);
            compare(starts, 1);
            finishLocal(probe, { tone: "info", text: "Available", action: "setup" });
            compare(host.published.localModel.action, "setup");
            compare(host.modelWrites, 2, "one checking state and one result");
            verify(!probe.running);
            host.shell = host.build();
            wait(0);
            compare(host.modelWrites, 2, "unrelated facade replacement");
            host.viewed = false;
            host.viewed = true;
            wait(0);
            finishLocal(probe, { tone: "ok", text: "Ready", action: "remove", model: copy });
            compare(host.published.localModel.action, "setup");
            compare(host.modelWrites, 4);
            host.write("model", other.model);
            wait(0);
            compare(host.published.localModel.action, "setup");
            compare(host.published.localModel.aside, true);
            host.write("model", copy);
            wait(0);
            compare(host.published.localModel.action, "setup");
            host.write("brain", prior.brain);
            wait(0);
            compare(host.published.localModel.action, "setup");
            compare(host.modelWrites, 4);
            // Let the event loop run without polling or answering a second
            // probe. The counts, not elapsed time, judge the idle state.
            wait(3000);
            compare(host.modelWrites, 4);
            compare(starts, 2);
            verify(!probe.running);
        }

        function test_model_setup_is_driven_by_a_new_success_even_when_closed() {
            const host = createTemporaryObject(world, top, { user: prior, tuiState: {
                "setup-model": { running: false, code: 0, endedAt: "2026-01-01T00:00:00Z" }
            } });
            read(host, []);
            const probe = localProbe(host);
            verify(!probe.running);
            host.viewed = true;
            wait(0);
            verify(probe.running, "opening Settings starts a check");
            const ready = { tone: "ok", text: "Ready", action: "remove", model: copy };
            finishLocal(probe, ready);
            compare(host.writes, []);
            host.tuiState = { "setup-model": { running: true, code: null, endedAt: null } };
            host.viewed = false;
            wait(0);
            host.tuiState = { "setup-model": { running: false, code: 0, endedAt: "2099-01-01T00:00:00Z" } };
            wait(0);
            verify(probe.running, "the hidden setup completion starts a check");
            finishLocal(probe, ready);
            compare(host.stored, local + " " + copy + " ");
            verify(!probe.running);
            host.writes = [];
            host.tuiState = Object.assign({}, host.tuiState);
            wait(0);
            verify(!probe.running);
            compare(host.writes, []);
            host.tuiState = { "remove-model": { running: false, code: 0, endedAt: "2099-01-01T00:00:01Z" } };
            wait(0);
            finishLocal(probe, { tone: "info", text: "Available", action: "setup", removed: [copy] });
            compare(host.stored, prior.brain + " " + prior.model + " ");
            compare(host.user.fallbacks, []);
            verify(!probe.running);

            // A user replacement took the old name. The next removal
            // deleted only a library name from an interrupted setup.
            const replacement = { name: "2", brain: local, model: copy };
            host.user = { brain: local, model: copy, effort: "", fallbacks: [replacement] };
            wait(0);
            host.writes = [];
            host.viewed = true;
            wait(0);
            finishLocal(probe, { tone: "info", text: "Available", action: "setup", removed: [copy] });
            compare(host.published.localModel.action, "setup");
            compare(host.writes, []);
            host.viewed = false;
            host.tuiState = { "remove-model": { running: false, code: 0, endedAt: "2099-01-01T00:00:02Z" } };
            wait(0);
            finishLocal(probe, { tone: "info", text: "Available", action: "setup", removed: [] });
            compare(host.stored, local + " " + copy + " ");
            compare(host.user.fallbacks, [replacement]);
            compare(host.writes, []);
        }

        function test_model_check_after_close_and_failed_run_write_nothing() {
            const host = open(prior);
            read(host, []);
            const probe = localProbe(host);
            verify(probe.running);
            const before = host.published.localModel;
            host.viewed = false;
            wait(0);
            const ready = { tone: "ok", text: "Ready", action: "remove", model: copy };
            if (probe.running) finishLocal(probe, ready);
            verify(!probe.running);
            compare(host.published.localModel, before);
            host.tuiState = { "setup-model": { running: false, code: 130, endedAt: "2099-01-01T00:00:00Z" } };
            wait(0);
            verify(!probe.running);
            compare(host.writes, []);
        }

        function test_a_check_already_running_cannot_finish_a_later_removal() {
            const host = open({ brain: local, model: copy });
            read(host, []);
            const probe = localProbe(host);
            host.tuiState = { "remove-model": { running: true, code: null, endedAt: null } };
            wait(0);
            verify(!host.published.localModel.action && !host.published.localModel.aside);
            host.tuiState = { "remove-model": { running: false, code: 0, endedAt: "2099-01-01T00:00:00Z" } };
            wait(0);
            finishLocal(probe, { tone: "ok", text: "Ready", action: "remove", model: copy });
            compare(host.writes, []);
            finishLocal(probe, { tone: "info", text: "Available", action: "setup", removed: [copy] });
            compare(host.stored, "  ");
            verify(!probe.running);
        }

        function test_refused_removal_retries_only_settings_with_the_current_backup() {
            for (const closed of [false, true]) {
                const saved = { name: "2", brain: prior.brain, model: prior.model };
                const host = open({ brain: local, model: copy, fallbacks: [saved] });
                read(host, []);
                const probe = localProbe(host);
                host.replaceOnStatus = true;
                finishLocal(probe, { tone: "ok", text: "Ready", action: "remove", model: copy });
                host.viewed = !closed;
                host.refuse = "fallbacks";
                host.tuiState = { "remove-model": { running: false, code: 0, endedAt: "2099-01-01T00:00:00Z" } };
                wait(0);
                const result = { tone: "info", text: "Available", action: "setup", removed: [copy] };
                finishLocal(probe, result);
                compare(host.stored, local + " " + copy + " ");
                compare(host.user.fallbacks, [saved]);
                host.refuse = "";
                host.write("fallbacks", [other, saved]);
                host.viewed = true;
                wait(0);
                if (probe.running) finishLocal(probe, result);
                compare(host.published.localModel.action, "retry");
                compare(host.published.localModel.tone, "warning");
                compare(host.stored, local + " " + copy + " ");
                host.runtime.retryRemoval();
                wait(0);
                verify(!probe.running);
                compare(host.stored, local + " " + other.model + " ");
                compare(host.user.fallbacks, [saved]);
                compare(host.published.localModel.action, "setup");
                verify(host.modelWrites <= 12);
                host.destroy();
                wait(0);
            }
        }

        function test_missing_ollama_identity_shows_a_retry_without_a_late_write() {
            const host = open(prior);
            const probe = localProbe(host);
            const ready = { tone: "ok", text: "Ready", action: "remove", model: copy };
            finishLocal(probe, ready);
            host.tuiState = { "setup-model": { running: false, code: 0, endedAt: "2099-01-01T00:00:00Z" } };
            wait(0);
            finishLocal(probe, ready);
            compare(host.published.localModel.action, "setup");
            compare(host.published.localModel.aside, true);
            compare(host.published.localModel.tone, "warning");
            read(host, []);
            wait(0);
            compare(host.writes, []);
        }

        function test_list_read_saves_its_default() {
            const host = open({});
            compare(lister().command[5], "claude-a");
            end(top.listed);
            tryCompare(host, "stored", "claude-a claude-fable-5-1 high");
            compare(host.held, host.stored, "the reader's shell holds what the file holds");
            compare(host.writes, ["model=claude-fable-5-1", "effort=high"]);
            wait(0);
            compare(host.writes.length, 2, "a saved choice is not written again");
        }

        function test_changed_sign_in_drops_the_saved_choice() {
            const host = open({ model: "claude-fable-5-1", effort: "high" });
            // The page writes the sign-in while the first sign-in's read runs.
            host.write("brain", "codex-a");
            tryCompare(host, "stored", "codex-a  ");
            compare(host.held, host.stored, "the reader's shell holds what the file holds");
            compare(host.writes, ["brain=codex-a", "model=", "effort="]);
            // The running read is not ended: its helper removes its
            // program's folder at its end. That end keeps its answer for its
            // own sign-in and starts the read of the chosen one.
            verify(lister().running, "the first sign-in's read runs to its end");
            compare(lister().command[5], "claude-a");
            end(top.listed);
            compare([lister().running, lister().command[5]], [true, "codex-a"]);
            wait(0);
            compare(host.stored, "codex-a  ", "an answer for an earlier sign-in saves nothing");
        }

        function test_model_without_the_saved_effort() {
            const host = open({ model: "claude-fable-5-1", effort: "high" });
            end(top.listed);
            wait(0);
            compare(host.writes, [], "a saved choice its list offers is kept");
            host.write("model", "claude-haiku-4-5");
            tryCompare(host, "stored", "claude-a claude-haiku-4-5 ");
            compare(host.held, host.stored, "the reader's shell holds what the file holds");
            compare(host.writes, ["model=claude-haiku-4-5", "effort="]);
        }

        function test_first_entry_choice_saves_its_model() {
            const host = open({ model: "claude-opus-5-5[1m]", effort: "max" });
            end(top.listed);
            wait(0);
            // The page writes "" for the first entry of the Model field.
            host.write("model", "");
            tryCompare(host, "stored", "claude-a claude-fable-5-1 max");
            compare(host.held, host.stored, "the reader's shell holds what the file holds");
            compare(host.writes, ["model=", "model=claude-fable-5-1"]);
        }
    }
}
