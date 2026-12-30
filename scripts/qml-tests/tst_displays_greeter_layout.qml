import QtQuick
import QtTest
import Quickshell.Io
import Quickshell.Hyprland
import qs.Core
import qs.Unit
import "../../shell/Core/MonitorLogic.js" as Monitors
import "../../shell/plugins/vgs.displays" as Displays

// inputs: shell/plugins/vgs.displays/Service.qml shell/plugins/vgs.displays/DisplaysLogic.js shell/plugins/vgs.displays/manifest.json shell/Core/MonitorLogic.js shell/Core/MonitorState.qml shell/Core/HyprctlReader.qml shell/Core/PluginLogic.js
// The production service and confirmed configuration judge, and the
// production monitors capability where a row lends it, with Process
// completions supplied by the existing QML test boundary. No helper runs.
Item {
    id: root
    property var user: ({})
    property var steps: ({})
    property var trial: ({ phase: "idle", token: "", deadline: 0, failure: "" })
    // What Hyprland lists, null while MonitorState has no settled reading.
    property var outputs: []
    // A MonitorState's capability a row lends the service, else the stand-in.
    property var lent: null
    property var published: ({})
    readonly property var manifest: {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.displays/manifest.json"), false);
        request.send();
        return JSON.parse(request.responseText);
    }
    QtObject {
        id: facade
        readonly property var settings: PluginLogic.settingsFor(root.user, root.manifest)
        readonly property var system: ({ state: root.steps, revision: 0 })
        readonly property var monitors: root.lent !== null ? root.lent : ({
            outputs: root.outputs, trialState: root.trial,
            primaryOutputs: rules => Monitors.primaryOutputs(root.outputs || [], rules),
            layoutRules: saved => root.outputs === null ? null : Monitors.layoutRules(root.outputs, saved)
        })
        readonly property var requirements: ({ missing: [], revision: 0 })
        readonly property var status: ({
            set: (key, value) => {
                const write = PluginLogic.statusWrite(root.manifest, root.published, key, value);
                if (!write.ok) return write.error;
                root.published = write.values;
                return "ok";
            },
            isOk: reply => reply === "ok"
        })
        readonly property var shortcut: ({ register: () => {} })
        readonly property var ipc: ({ handle: () => {} })
        readonly property var layers: ({ show: () => {} })
        readonly property var idle: ({ watch: () => () => {} })
        readonly property var configure: ({ set: (key, value) => {
            const refusal = PluginLogic.settingRefusal(root.manifest, key, value);
            if (refusal !== "") return refusal;
            root.user = PluginLogic.withSetting(root.user, root.manifest, key, value, {});
            return "ok";
        } })
    }
    Component { id: serviceComponent; Displays.Service { shell: facade } }
    Component { id: stateComponent; MonitorState { ownerId: "vgs.displays" } }

    TestCase {
        name: "displays_greeter_layout"
        when: windowShown

        function init() { root.user = {}; root.steps = {}; root.published = {}; root.outputs = []; root.lent = null; }
        function copier() {
            const found = ProcessRegistry.processes.filter(process => process.command[0] === "/stand-in/shell/../bin/vgshell-greeter-layout");
            compare(found.length, 1, "one copier owner");
            return found[0];
        }
        function service() {
            const result = createTemporaryObject(serviceComponent, root);
            verify(result !== null);
            // End the unrelated startup brightness restore so destruction
            // owes no detached hardware work.
            const brightness = ProcessRegistry.processes.find(process => process.command[2] === "restore");
            verify(brightness !== undefined);
            brightness.finish(0, 0, '{"restored":[],"failed":[]}');
            return result;
        }
        function startCopy(process, instance) {
            tryCompare(process, "running", true);
            // The nested displays-modes row exercises real stdin and EOF.
            // This fixture reads the immutable payload owned by this run.
            return JSON.parse(instance.layoutActive);
        }
        function test_ready_saved_changes_and_coalescing() {
            const instance = service();
            const process = copier();
            compare(process.running, false, "no copy before the system step is ready");
            root.steps = { greeter: { state: "ready", reason: "" } };
            compare(startCopy(process, instance), { outputs: {}, primaryOutput: "" });
            compare(facade.configure.set("outputs", { "DP-2": { transform: 1, scale: 2, position: { x: 0, y: 0 } } }), "ok");
            compare(facade.configure.set("primaryOutput", "DP-1"), "ok");
            compare(facade.configure.set("primaryOutput", "DP-2"), "ok");
            compare(JSON.parse(instance.layoutPending).primaryOutput, "DP-2");
            process.finish(0, 0, "layout=copied\n");
            const saved = startCopy(process, instance);
            compare(saved.primaryOutput, "DP-2");
            compare(saved.outputs["DP-2"], { transform: 1, scale: 2, position: { x: 0, y: 0 } });
            process.finish(0, 0, "layout=unchanged\n");
            tryCompare(instance, "layoutActive", "");
            compare(process.running, false);
            compare(instance.layoutCopied, true);
        }
        // Home with nothing saved, as `hyprctl -j monitors all` prints it:
        // the Studio Display on DP-2 at STUDIO_TRANSFORM, then the Pro
        // Display XDR on DP-1.
        function homeReply(studioTransform) {
            const base = { description: "", make: "Apple Computer Inc", refreshRate: 60, vrr: false, disabled: false, currentFormat: "XRGB8888",
                mirrorOf: "none", colorManagementPreset: "srgb", sdrBrightness: 1, sdrSaturation: 1 };
            return JSON.stringify([
                Object.assign({ id: 0, name: "DP-2", model: "StudioDisplay", serial: "0x00001234", width: 5120, height: 2880, x: 0, y: 0, scale: 2,
                    transform: studioTransform, availableModes: ["5120x2880@60.00Hz"] }, base),
                Object.assign({ id: 1, name: "DP-1", model: "ProDisplayXDR", serial: "0x00005678", width: 6016, height: 3384, x: 1440, y: 620, scale: 2, transform: 0,
                    availableModes: ["6016x3384@60.00Hz"] }, base)
            ]);
        }
        function homeOutputs() {
            const read = Monitors.parseOutputs(homeReply(1));
            verify(read.ok);
            return read.outputs;
        }
        // An active MonitorState, its outputs read and trial directory
        // listing in flight, as a shell starts or reloads.
        function activeState(leaveRecoveryOpen) {
            const state = createTemporaryObject(stateComponent, root);
            verify(state !== null);
            state.active = true;
            const lister = ProcessRegistry.processes.find(process => process.command[3] === "vgs-display-guards");
            const reader = ProcessRegistry.processes.find(process => process.command[0] === "hyprctl" && process.command[2] === "monitors");
            const recovery = ProcessRegistry.processes.find(process => process.command[1] === "--lease-recover");
            verify(recovery !== undefined && recovery.running);
            verify(lister !== undefined && reader !== undefined);
            if (!leaveRecoveryOpen) {
                recovery.finish(0, 0, '{"state":"idle"}');
                // A read begun before recovery may still show the old mode.
                reader.finish(0, 0, homeReply(0));
            }
            compare([lister.running, reader.running], [true, true]);
            return { state: state, monitors: state.provider({ id: "vgs.displays", onDispose: () => {} }), lister: lister, reader: reader, recovery: recovery };
        }
        // expected-log: monitors: display-lease recovery=unconfirmed -- the stalled guard must explain the refusal
        function test_unanswered_recovery_refuses_copy_and_trial() {
            const started = activeState(true);
            started.reader.finish(0, 0, homeReply(1));
            started.lister.finish(0, 0, "");
            started.reader.finish(0, 0, homeReply(1));
            const deadline = Array.prototype.find.call(started.state.data, child => child.running === true && typeof child.restart === "function");
            verify(deadline !== undefined);
            deadline.stop();
            deadline.triggered();
            compare(started.recovery.running, false);
            compare(started.monitors.layoutRules({}), null);
            compare(started.monitors.trial({ "DP-2": { transform: 1 } }, {}), "refused: monitors-lease=recovery-unconfirmed");
            Hyprland.rawEvent({ name: "monitoradded", data: "DP-2" });
            verify(started.recovery.running);
            started.reader.finish(0, 0, homeReply(1));
            started.recovery.finish(0, 0, '{"state":"idle"}');
            compare(started.monitors.layoutRules({}), null);
            started.reader.finish(0, 0, homeReply(1));
            verify(started.monitors.layoutRules({}) !== null);
        }
        function test_missing_connector_releases_survivors_and_retries_on_return() {
            const started = activeState(true);
            const survivors = JSON.stringify(JSON.parse(homeReply(1)).slice(1));
            started.reader.finish(0, 0, survivors);
            started.lister.finish(0, 0, "");
            started.reader.finish(0, 0, survivors);
            started.recovery.finish(0, 0, '{"state":"absent","output":"DP-2"}');
            compare(started.monitors.layoutRules({}), null);
            started.reader.finish(0, 0, survivors);
            verify(started.monitors.layoutRules({}) !== null);
            compare(started.state.layerHeld, false);
            compare(started.monitors.canFill, false);
            Hyprland.rawEvent({ name: "monitoradded", data: "DP-2" });
            verify(started.recovery.running);
            started.reader.finish(0, 0, homeReply(1));
            compare(started.monitors.layoutRules({}), null);
            started.recovery.finish(0, 0, '{"state":"absent","output":"DP-2"}');
            started.reader.finish(0, 0, homeReply(1));
            verify(started.recovery.running);
            compare(started.monitors.layoutRules({}), null);
            started.recovery.finish(0, 0, '{"state":"idle"}');
            started.reader.finish(0, 0, homeReply(1));
            verify(started.monitors.layoutRules({}) !== null);
        }
        function test_unplug_releases_sender_after_survivor_readback() {
            const started = activeState();
            const outputs = JSON.parse(homeReply(1));
            Object.assign(outputs[0], { width: 1600, height: 1000, scale: 1, transform: 0,
                availableModes: ["1600x1000@60.00Hz", "1600x900@60.00Hz"] });
            Object.assign(outputs[1], { x: 1600, y: 0 });
            const before = JSON.stringify(outputs);
            started.reader.finish(0, 0, before);
            started.lister.finish(0, 0, "");
            started.reader.finish(0, 0, before);
            const events = [];
            const ctx = { active: true, onDispose: () => () => {} };
            const release = started.state.fill(ctx, "DP-2", value => events.push(value));
            verify(release !== null);
            started.reader.finish(0, 0, before);
            const id = started.state.lease.id;
            started.state.checkLease();
            started.recovery.finish(0, 0, JSON.stringify({ id: id, state: "active" }));
            compare(events, ["active"]);
            outputs[0].height = 900;
            started.reader.finish(0, 0, JSON.stringify(outputs));
            Hyprland.rawEvent({ name: "monitorremoved", data: "DP-2" });
            const survivors = JSON.stringify(outputs.slice(1));
            started.reader.finish(0, 0, survivors);
            started.recovery.finish(0, 0, JSON.stringify({ id: id, state: "absent", output: "DP-2" }));
            compare(started.monitors.temporaryMode, true);
            compare(started.monitors.layoutRules({}), null);
            started.reader.finish(0, 0, survivors);
            compare(events, ["active", "released"]);
            compare(started.monitors.temporaryMode, false);
            verify(started.monitors.layoutRules({}) !== null);
            compare(started.state.fill(ctx, "DP-1", () => {}), null);
        }
        // An Extend lease taken to PHASE, with every call its consumer got.
        function extendState(phase) {
            const started = activeState();
            const before = homeReply(1);
            started.reader.finish(0, 0, before);
            started.lister.finish(0, 0, "");
            started.reader.finish(0, 0, before);
            const events = [];
            const ctx = { active: true, onDispose: () => () => {} };
            const release = started.state.extend(ctx, (state, value) => events.push([state, value || ""]));
            verify(release !== null);
            const lease = started.state.lease;
            const output = lease.output;
            const rows = JSON.parse(before);
            rows.push(Object.assign({}, rows[0], { id: 2, name: output, width: 1920, height: 1080,
                x: 4448, y: 0, scale: 1, transform: 0, availableModes: ["1920x1080@60.00Hz"] }));
            const extended = JSON.stringify(rows);
            const result = Object.assign({ before: before, extended: extended, events: events, release: release,
                output: output, id: lease.id }, started);
            compare(started.monitors.layoutRules({}), null);
            compare(started.monitors.trial({ "DP-2": { transform: 1 } }, {}), "refused: monitors-lease=active");
            if (phase !== "reserving") {
                started.reader.finish(0, 0, before);
                compare(started.state.lease.phase, "arming");
            }
            if (phase === "confirming" || phase === "active") {
                Hyprland.rawEvent({ name: "monitoradded", data: output });
                Hyprland.rawEvent({ name: "monitoraddedv2", data: "2," + output + "," });
                started.reader.finish(0, 0, extended);
                started.reader.finish(0, 0, extended);
                compare(started.state.lease.phase, "arming");
                started.state.checkLease();
                started.recovery.finish(0, 0, JSON.stringify({ id: lease.id, state: "active", output: output }));
                compare(events, []);
            }
            if (phase === "active") {
                started.reader.finish(0, 0, extended);
                compare(events, [["active", output]]);
                events.length = 0;
            }
            compare(started.state.lease.phase, phase);
            return result;
        }
        // The sender must stop before the guard has put the displays back,
        // and hear one end: neither the event's v2 form nor the finished
        // release may add a second or replace its cause.
        function test_extend_consumer_hears_one_end_at_once_data() {
            const added = [{ name: "monitoradded", data: "DP-3" }, { name: "monitoraddedv2", data: "3,DP-3,Dell" }];
            return ["reserving", "arming", "confirming", "active"].map(phase =>
                ({ tag: phase, phase: phase, posted: added, cause: "displays" })).concat([
                { tag: "unplug", phase: "active", cause: "displays",
                    posted: [{ name: "monitorremoved", data: "DP-1" }, { name: "monitorremovedv2", data: "1,DP-1,Apple" }] },
                { tag: "own output gone", phase: "active", cause: "",
                    posted: [{ name: "monitorremoved", data: "leased" }, { name: "monitorremovedv2", data: "2,leased," }] },
                { tag: "reload", phase: "active", cause: "", posted: [{ name: "configreloaded", data: "" }] }
            ]);
        }
        function test_extend_consumer_hears_one_end_at_once(data) {
            const started = extendState(data.phase);
            for (const event of data.posted) {
                Hyprland.rawEvent({ name: event.name, data: event.data.replace("leased", started.output) });
                compare(started.events, [["revoked", data.cause]]);
            }
            // A lease with no guard yet has nothing to restore.
            compare(started.monitors.temporaryMode, data.phase !== "reserving");
            if (data.phase !== "reserving") {
                compare(started.state.lease.phase, "releasing");
                compare(started.monitors.trial({ "DP-2": { transform: 1 } }, {}), "refused: monitors-lease=active");
                started.recovery.finish(0, 0, JSON.stringify({ id: started.id, state: "released" }));
                compare(started.monitors.temporaryMode, true);
                compare(started.monitors.layoutRules({}), null);
            }
            // A read asked for while another runs follows it.
            while (started.reader.running) started.reader.finish(0, 0, started.before);
            compare(started.monitors.temporaryMode, false);
            compare(started.events, [["revoked", data.cause]]);
            verify(started.monitors.layoutRules({}) !== null);
        }
        function test_guard_token_at_activation_holds_the_copy() {
            const started = activeState();
            started.reader.finish(0, 0, homeReply(0));
            // An earlier shell's trial, its guard waking in ten seconds.
            started.lister.finish(0, 0, (Math.floor(Date.now() / 1000) - Monitors.TRIAL_SECONDS + 10) + "-3.token\n");
            compare(started.monitors.layoutRules({}), null, "a pending guard holds the copy");
            compare(started.monitors.trial({ "DP-2": { transform: 1 } }, {}), "refused: monitors-trial=settling");
        }
        function test_read_after_the_guard_is_the_copy() {
            const studio = "desc:Apple Computer Inc StudioDisplay 0x00001234";
            const xdr = "desc:Apple Computer Inc ProDisplayXDR 0x00005678";
            const started = activeState();
            root.lent = started.monitors;
            root.steps = { greeter: { state: "ready", reason: "" } };
            const instance = service();
            const process = copier();
            // The trial still shows, and its guard's claim stands.
            started.reader.finish(0, 0, homeReply(0));
            const made = Math.floor(Date.now() / 1000) - Monitors.TRIAL_SECONDS;
            started.lister.finish(0, 0, made + "-7.token.revert\n" + made + "-7.token.log\n");
            compare(started.monitors.layoutRules({}), null);
            compare([process.running, instance.layoutPending], [false, ""], "no copy while the guard restores");
            // The guard ends. The read after it is the copy, though it shows
            // neither the trial nor its restore.
            tryCompare(started.lister, "running", true, 5000);
            started.lister.finish(0, 0, made + "-7.token.log\n");
            tryCompare(started.reader, "running", true);
            started.reader.finish(0, 0, homeReply(3));
            compare(startCopy(process, instance), { outputs: {
                [studio]: { mode: { width: 5120, height: 2880, refresh: 60 }, position: { x: 0, y: 0 }, scale: 2, transform: 3 },
                [xdr]: { mode: { width: 6016, height: 3384, refresh: 60 }, position: { x: 1440, y: 620 }, scale: 2, transform: 0 }
            }, primaryOutput: "" });
            process.finish(0, 0, "layout=copied\n");
        }
        function test_running_layout_and_saved_rules() {
            const studio = "desc:Apple Computer Inc StudioDisplay 0x00001234";
            const xdr = "desc:Apple Computer Inc ProDisplayXDR 0x00005678";
            const studioRule = { mode: { width: 5120, height: 2880, refresh: 60 }, position: { x: 0, y: 0 }, scale: 2, transform: 1 };
            const xdrRule = { mode: { width: 6016, height: 3384, refresh: 60 }, position: { x: 1440, y: 620 }, scale: 2, transform: 0 };
            root.outputs = homeOutputs();
            root.steps = { greeter: { state: "ready", reason: "" } };
            const instance = service();
            const process = copier();
            compare(startCopy(process, instance), { outputs: { [studio]: studioRule, [xdr]: xdrRule }, primaryOutput: "" }, "nothing saved copies the running layout");
            process.finish(0, 0, "layout=copied\n");
            compare(facade.configure.set("outputs", { "DP-2": { transform: 3 } }), "ok");
            compare(startCopy(process, instance), { outputs: { "DP-2": { transform: 3 }, [xdr]: xdrRule }, primaryOutput: "" }, "a saved rule wins");
            process.finish(0, 0, "layout=copied\n");
            tryCompare(instance, "layoutActive", "");
            // No settled reading, during or after a trial: no copy, and the
            // last one stands.
            root.outputs = null;
            compare(facade.configure.set("primaryOutput", "DP-1"), "ok");
            compare(instance.layoutPending, "");
            compare(process.running, false);
            root.outputs = homeOutputs();
            compare(startCopy(process, instance), { outputs: { "DP-2": { transform: 3 }, [xdr]: xdrRule }, primaryOutput: "DP-1" });
            process.finish(0, 0, "layout=copied\n");
            compare(instance.layoutCopied, true);
        }
        // A trial that runs to its deadline with the greeter ready: from its
        // arming, no copy starts until the read after its guard.
        function test_trial_deadline_copies_nothing_until_the_settled_read() {
            const studio = "desc:Apple Computer Inc StudioDisplay 0x00001234";
            const xdr = "desc:Apple Computer Inc ProDisplayXDR 0x00005678";
            const started = activeState();
            root.lent = started.monitors;
            root.steps = { greeter: { state: "ready", reason: "" } };
            const instance = service();
            const process = copier();
            started.reader.finish(0, 0, homeReply(1));
            started.lister.finish(0, 0, "");
            tryCompare(started.reader, "running", true);
            started.reader.finish(0, 0, homeReply(1));
            startCopy(process, instance);
            process.finish(0, 0, "layout=copied\n");
            tryCompare(instance, "layoutActive", "");

            compare(started.monitors.trial({ "DP-2": { transform: 3 } }, {}), "ok");
            const arming = ProcessRegistry.processes.find(process => process.command[3] === "vgs-display-token");
            verify(arming !== undefined);
            arming.finish(0, 0);
            const token = started.monitors.trialState.token;
            compare(started.monitors.trialState.phase, "holding");
            Compositor.evals[Compositor.evals.length - 1].done("ok");
            tryCompare(started.reader, "running", true);
            started.reader.finish(0, 0, homeReply(3));
            // The deadline, as its Timer signals it when the interval ends.
            const deadline = Array.prototype.find.call(started.state.data, child => child.running === true && typeof child.restart === "function" && child.interval >= 1000);
            verify(deadline !== undefined);
            deadline.stop();
            deadline.triggered();
            compare(started.monitors.trialState.phase, "idle");
            compare([process.running, instance.layoutPending], [false, ""], "the ended trial opens no copy");
            // The guard holds its claim while it restores; the read beside it
            // still shows the trial.
            started.lister.finish(0, 0, token.split("/").pop() + ".revert\n");
            started.reader.finish(0, 0, homeReply(3));
            compare([process.running, instance.layoutPending], [false, ""], "no copy while the guard restores");
            tryCompare(started.lister, "running", true, 5000);
            started.lister.finish(0, 0, "");
            tryCompare(started.reader, "running", true);
            started.reader.finish(0, 0, homeReply(1));
            compare(startCopy(process, instance), { outputs: {
                [studio]: { mode: { width: 5120, height: 2880, refresh: 60 }, position: { x: 0, y: 0 }, scale: 2, transform: 1 },
                [xdr]: { mode: { width: 6016, height: 3384, refresh: 60 }, position: { x: 1440, y: 620 }, scale: 2, transform: 0 }
            }, primaryOutput: "" });
            process.finish(0, 0, "layout=copied\n");
        }
        function test_initial_ready_setup() {
            root.steps = { greeter: { state: "ready", reason: "" } };
            const instance = service();
            const process = copier();
            compare(startCopy(process, instance), { outputs: {}, primaryOutput: "" });
            process.finish(0, 0, "layout=unchanged\n");
            compare(instance.layoutCopied, true);
        }
        // expected-log: displays: greeter-layout start=failed -- a missing helper must not be reported as saved
        // expected-log: displays: greeter-layout exit=1 -- the helper's refusal is explicit
        function test_copy_failures_are_not_success() {
            const instance = service();
            const process = copier();
            root.steps = { greeter: { state: "ready", reason: "" } };
            tryCompare(process, "running", true);
            process.failStart();
            compare(instance.layoutCopied, false);
            compare(root.published.greeterLayout.tone, "danger");
            compare(facade.configure.set("primaryOutput", "DP-1"), "ok");
            startCopy(process, instance);
            process.finish(1, 0, "layout=copied\n", "greeter-layout: refused: io=EACCES");
            compare(instance.layoutCopied, false);
            compare(root.published.greeterLayout.tone, "danger");
        }
    }
}
