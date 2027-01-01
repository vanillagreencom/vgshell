import QtQuick
import QtTest
import Quickshell.Io
import qs.Core
import qs.Unit
import qs.Ui as Ui
import "../../shell/plugins/vgs.mouse" as Mouse
import "../../shell/plugins/vgs.displays" as Displays

// inputs: shell/plugins/vgs.displays/* shell/plugins/vgs.mouse/* shell/Ui/* shell/Ui/**/* shell/Commons/* shell/Core/PluginLogic.js shell/Core/ConfigLogic.js shell/Core/MonitorLogic.js shell/Core/MonitorState.qml shell/Core/HyprctlReader.qml shell/Core/Pads.js
// Arrangement.moved reaches the shipped Pane, its trial request, and Keep's
// configuration write. The capability stand-ins record calls, and the real
// manager judge and writer produce the settings every instance receives.
Item {
    id: root
    width: 900
    height: 1200

    readonly property var manifest: readJson("../../shell/plugins/vgs.displays/manifest.json")
    property var user: ({})
    property var trialRules: null
    property string refusal: ""
    readonly property var outputs: [{
        id: 0, name: "DP-1", identifier: "fixture", description: "Fixture display", make: "Fixture", model: "Display", serial: "1",
        width: 1920, height: 1080, refreshRate: 60, x: 0, y: 0, scale: 1, transform: 0,
        disabled: false, mirrorOf: null, availableModes: [{ width: 1920, height: 1080, refresh: 60 }],
        bitdepth: 8, colorManagementPreset: "srgb", sdrBrightness: 1, sdrSaturation: 1
    }]

    readonly property var mouseManifest: readJson("../../shell/plugins/vgs.mouse/manifest.json")
    property var reportedOutputs: outputs
    property var support: null
    property bool supportFailed: false
    property bool outputsFailed: false
    property string hdrDisplay: "absent"

    function readJson(path) {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl(path), false);
        request.send();
        return JSON.parse(request.responseText);
    }

    QtObject {
        id: fakeShell
        readonly property var manifest: root.manifest
        readonly property var settings: PluginLogic.settingsFor(root.user, root.manifest)
        readonly property var status: ({ values: { hdrDisplay: root.hdrDisplay }, rows: [] })
        readonly property var monitors: ({
            outputs: root.reportedOutputs, support: root.support,
            outputsFailed: root.outputsFailed, supportFailed: root.supportFailed,
            trialState: { phase: "idle", token: "", deadline: 0, failure: "" },
            wantSupport: () => () => {},
            overridden: rules => ({}),
            trial: (rules, saved) => { root.trialRules = rules; return "ok"; },
            keep: (token, done) => { done({ ok: true, rules: root.trialRules }); return "pending"; }
        })
        readonly property var configure: ({ set: (key, value) => {
            root.refusal = PluginLogic.settingRefusal(root.manifest, key, value);
            if (root.refusal !== "") return root.refusal;
            root.user = PluginLogic.withSetting(root.user, root.manifest, key, value, {});
            return "ok";
        } })
    }

    Component { id: paneComponent; Displays.Pane { width: 850; shell: fakeShell } }
    Component { id: stateComponent; MonitorState {} }

    Component { id: mouseComponent; Mouse.MouseControls { width: 850 } }

    TestCase {
        name: "display_signal_values"
        when: windowShown

        function init() {
            root.user = {};
            root.trialRules = null;
            root.refusal = "";
            root.reportedOutputs = root.outputs;
            root.support = null;
            root.supportFailed = false;
            root.outputsFailed = false;
            root.hdrDisplay = "absent";
        }
        function cleanup() { UnitTheme.reset(); }

        function findItem(parent, matches) {
            if (matches(parent)) return parent;
            for (const child of parent.children) {
                const found = findItem(child, matches);
                if (found !== null) return found;
            }
            return null;
        }

        function test_hardware_editors_data() {
            const one = root.outputs;
            const two = one.concat([Object.assign({}, one[0], { id: 1, name: "DP-2", identifier: "second", x: 1920, hdrCandidate: true })]);
            const ordinary = { vrr: false, colourModes: ["srgb"] };
            const capable = { vrr: true, colourModes: ["srgb"] };
            const absent = { mice: [] };
            const present = { mice: [{ name: "touchpad", touchpad: true }] };
            // Expected visibility in order: Primary display, Use this display,
            // Variable refresh rate, Touchpad, Automatic HDR.
            return [
                { tag: "pending outputs", outputs: null, support: null, devices: null, shown: [false, false, false, true, false] },
                { tag: "failed outputs", outputs: null, outputsFailed: true, support: null, devices: null, shown: [true, true, true, true, true] },
                { tag: "one", outputs: one, support: { "DP-1": ordinary }, devices: absent, shown: [false, false, false, false, false] },
                { tag: "saved off", outputs: one, support: { "DP-1": ordinary }, devices: absent, off: true, shown: [false, true, false, false, false] },
                { tag: "pending support", outputs: one, support: null, devices: present, shown: [false, false, false, true, false] },
                { tag: "failed support", outputs: one, support: null, supportFailed: true, devices: present, shown: [false, false, true, true, false] },
                { tag: "partial support", outputs: two, support: { "DP-1": ordinary }, devices: null, hdr: true, shown: [true, true, true, true, true] },
                { tag: "capable", outputs: two, support: { "DP-1": ordinary, "DP-2": capable }, devices: present, hdr: true, shown: [true, true, true, true, true] }
            ];
        }

        function test_hardware_editors(data) {
            root.reportedOutputs = data.outputs;
            root.support = data.support;
            root.supportFailed = data.supportFailed === true;
            root.outputsFailed = data.outputsFailed === true;
            if (data.hdr) root.hdrDisplay = "present";
            if (data.off) root.user = { plugins: [{ id: "vgs.displays", outputs: { "DP-1": { disabled: true } } }] };
            const pane = createTemporaryObject(paneComponent, root);
            const mouse = createTemporaryObject(mouseComponent, root);
            verify(pane !== null && mouse !== null);
            // Assign the shell as the host does, keeping mice a JS array
            // across the QtTest data table's QVariant conversion.
            mouse.shell = {
                manifest: root.mouseManifest,
                settings: root.mouseManifest.settings,
                hyprland: { devices: JSON.parse(JSON.stringify(data.devices)), values: null, userValues: null, overridden: null }
            };
            const row = (page, label) => findItem(page, item => item instanceof Ui.FormRow && item.label === label);
            const use = row(pane, "Use this display");
            const primary = row(pane, "Primary display");
            const vrr = row(pane, "Variable refresh rate");
            const hdr = findItem(pane, item => item instanceof Ui.SettingField && item.key === "automaticHdr");
            compare([primary.visible, use.visible, vrr.visible, row(mouse, "Touchpad").visible, hdr.visible], data.shown);
            compare(primary.warning !== "", root.outputsFailed);
            compare(vrr.warning !== "", vrr.visible);
            compare(hdr.problem !== "", root.outputsFailed);
            const toggle = findItem(use, item => item instanceof Ui.Switch);
            if (data.outputs === null) verify(!toggle.enabled);
            if (data.off) {
                verify(toggle.enabled && !toggle.checked);
                toggle.forceActiveFocus();
                keyClick(Qt.Key_Space);
                verify(pane.selectedOn);
                compare(fakeShell.settings.outputs["DP-1"].disabled, true);
            }
        }

        // expected-log: monitors: outputs=failed -- failed output read
        // expected-log: monitors: support=failed -- failed panel read
        function test_monitor_read_outcomes() {
            const state = createTemporaryObject(stateComponent, root);
            const monitors = state.provider({ id: "vgs.displays", onDispose: () => {} });
            const failed = () => [monitors.outputsFailed, monitors.supportFailed];
            state.active = true;
            compare(failed(), [false, false]);
            const outputs = ProcessRegistry.processes.find(p => p.command[2] === "monitors");
            outputs.finish(1, 0, "");
            compare(failed(), [true, false]);
            state.readOutputs();
            outputs.finish(0, 0, "[]");
            compare(failed(), [false, false]);
            state.readSupport();
            const support = ProcessRegistry.processes.find(p => p.command[1] === "systeminfo");
            support.finish(1, 0, "");
            compare(failed(), [false, true]);
            state.readSupport();
            support.finish(0, 0, "Monitor info:\nState:\n");
            compare(failed(), [false, false]);
            state.readSupport();
            support.finish(1, 0, "");
            state.active = false;
            compare(failed(), [false, false]);
        }

        function test_moved_object_reaches_trial_and_published_settings() {
            const pane = createTemporaryObject(paneComponent, root);
            verify(pane !== null);
            const canvas = pane.initialFocus;
            canvas.forceActiveFocus();
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            compare(pane.outputDraft["DP-1"].position.x, 96);
            compare(pane.outputDraft["DP-1"].position.y, 0);
            compare(pane.outputDirty, true);
            pane.applyOutputDraft();
            compare(root.trialRules["DP-1"].position, { x: 96, y: 0 });
            pane.keepTrial();
            compare(root.refusal, "");
            compare(fakeShell.settings.outputs["DP-1"].position, { x: 96, y: 0 });
            compare(fakeShell.settings.outputs["DP-1"].mode, { width: 1920, height: 1080, refresh: 60 });
            compare(root.user.plugins[0].outputs["DP-1"].position, { x: 96, y: 0 });
            compare(pane.outputDirty, false);
            keyClick(Qt.Key_Down, Qt.ShiftModifier);
            compare(pane.outputDraft["DP-1"].position.x, 96);
            compare(pane.outputDraft["DP-1"].position.y, 96);
        }

        function test_primary_is_an_explicit_saved_preference() {
            const pane = createTemporaryObject(paneComponent, root);
            verify(pane !== null);
            compare(fakeShell.settings.primaryOutput, "", "no primary is invented");
            compare(pane.setPrimaryOutput("DP-1"), "ok");
            compare(fakeShell.settings.primaryOutput, "DP-1");
            compare(root.user.plugins[0].primaryOutput, "DP-1");
            compare(pane.setPrimaryOutput(""), "ok");
            compare(fakeShell.settings.primaryOutput, "");
        }
    }
}
