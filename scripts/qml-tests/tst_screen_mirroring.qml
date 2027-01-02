import QtQuick
import QtTest
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.screen-mirroring" as Mirror
import "../../shell/plugins/vgs.screen-mirroring/MirroringLogic.js" as Logic

// Run the flyout over a local service double, and the service over a local
// shell double. The sandbox rows own process and portal evidence. No helper
// runs here.
Item {
    id: root
    width: 800
    height: 800
    property var settings: ({ bestFor: "film", sound: "tv" })
    property var status: ({})
    property int leases: 0
    property int submissions: 0
    property string selected: ""
    property string selectedMode: ""
    property bool refusal: false
    property string code: ""
    property string block: ""
    property var action: null
    readonly property var api: ({
        status: { values: status, act: key => { root.action = key; } },
        settings: settings,
        requirements: { missing: missing, offer: names => { root.action = names; } },
        configure: { set: (key, value) => {
            if (root.refusal) return "refused";
            root.settings = Object.assign({}, root.settings, { [key]: value });
            return "ok";
        } }
    })

    function show(phase) {
        status = {
            mirror: { phase: phase, key: "test", name: "Hotel Roku", since: Date.now(), noCast: "", problem: "", warning: "", ready: true },
            devices: [{ id: "airplay:tv", name: "Hotel Roku", model: "Roku", protocol: "airplay" }]
        };
    }

    // Both kinds of TV, with everything Extend needs unless EXTRA says less.
    function showTvs(extra) {
        status = {
            mirror: Object.assign({ phase: "idle", name: "", since: 0, noCast: "", problem: "", warning: "", ready: true,
                extending: false, canExtend: true, pickerOffered: true, canFill: true }, extra),
            devices: [
                { id: "chromecast:tv", name: "Living Room TV", model: "Sony BRAVIA", protocol: "chromecast" },
                { id: "airplay:tv", name: "Hotel Roku", model: "Roku", protocol: "airplay" }
            ]
        };
    }

    // The members the service reads. A test sets `offered`, `locked` and
    // `restoring`, which holds as long as Core has a display lease, and holds
    // the functions the service hands to the picker's owner.
    property bool offered: true
    property bool locked: false
    property bool restoring: false
    property var observation: null
    property var published: ({})
    property var receiverSummons: []
    property var missing: []
    property string receiverFirewall: "ready"
    readonly property var serviceApi: ({
        settings: { mode: "extend", bestFor: "film", extendBestFor: "desktop", fill: false, sound: "tv" },
        status: { set: (key, value) => { root.published[key] = value; return "ok"; }, isOk: reply => reply === "ok" },
        shortcut: { register: () => {} },
        ipc: { handle: () => {} },
        requirements: { missing: root.missing, offer: () => {} },
        session: { get locked() { return root.locked; } },
        monitors: { get temporaryMode() { return root.restoring; }, canFill: false },
        system: { state: { "service-avahi": { state: "ready" }, "airplay-send-ports": { state: "ready" },
            "airplay-ports": { state: root.receiverFirewall } } },
        surfaces: { summon: (kind, payload) => {
            root.receiverSummons.push([kind, payload]);
            return "ok";
        } },
        layers: { barIndicators: root.serviceKey === "" ? [] : [{ key: root.serviceKey }] },
        shareSource: {
            get offered() { return root.offered; },
            observe: (ready, report, mode, ended) => {
                if (!root.offered) return null;
                root.observation = { ready: ready, report: report, mode: mode, ended: ended };
                return () => { root.observation = null; };
            }
        }
    })
    property string serviceKey: ""
    Component { id: serviceComponent; Mirror.Service {} }

    Component {
        id: panelComponent
        Mirror.Panel { width: implicitWidth; height: implicitHeight; shell: root.api }
    }
    Component { id: paneComponent; Mirror.Pane { shell: root.api } }
    Component { id: widgetComponent; Mirror.Widget { shell: root.api } }
    UnitCase {
        name: "screen_mirroring"
        when: windowShown
        property Item panel: null
        property var service: ({
            openView: () => root.leases++,
            closeView: () => root.leases--,
            get receiverPin() { return root.code; },
            get receiverBlock() { return root.block; },
            setReceiver: on => {
                root.status = Object.assign({}, root.status, { receiver: { phase: on ? "on" : "off", name: on ? "Office-PC" : "" } });
                return "";
            },
            choose: (id, mode) => { root.selected = id; root.selectedMode = mode; return true; },
            sendPin: pin => { root.submissions++; return pin.length === 4; }
        })

        function init() {
            // The panel creates Theme's stand-in on first use. This suite
            // always uses the default theme and never overrides its tokens.
            root.settings = { bestFor: "film", sound: "tv" };
            root.refusal = false;
            root.code = "";
            root.block = "";
            root.action = null;
            root.missing = [];
            root.selected = "";
            root.selectedMode = "";
            root.submissions = 0;
            root.show("idle");
            Logic.attach(service);
            panel = createTemporaryObject(panelComponent, root);
            verify(panel !== null);
            panel.open("{}");
            tryVerify(() => panel.initialFocus !== null && panel.initialFocus.visible);
            verify(renderedFrame(panel));
        }
        function cleanup() {
            if (panel !== null) panel.close();
            compare(root.leases, 0);
            Logic.release(service);
            panel = null;
        }

        function test_the_pane_saves_the_next_connection_during_sharing() {
            root.settings = { mode: "mirror", bestFor: "film", extendBestFor: "desktop", fill: false, sound: "tv" };
            root.show("mirroring");
            const pane = createTemporaryObject(paneComponent, root);
            pane.open("{}");
            const mode = findChild(pane, "mirror-mode");
            const best = findChild(pane, "mirror-bestFor");
            const sound = findChild(pane, "mirror-sound");
            verify(mode.visible && mode.enabled);
            findChild(pane, "mirror-options").expanded = true;
            tryVerify(() => best.visible && best.enabled && sound.visible && sound.enabled);
            best.choose(1);
            mode.choose(1);
            best.choose(0);
            sound.choose(1);
            compare([root.settings.bestFor, root.settings.extendBestFor, root.settings.sound], ["desktop", "film", "local"]);
            compare(root.status.mirror.phase, "mirroring");
            pane.close();
        }

        function test_choices_fit() {
            panel.toggleOptions();
            verify(renderedFrame(panel));
            for (const name of ["mirror-bestFor", "mirror-sound"]) {
                const control = findChild(panel, name);
                tryVerify(() => control.visible && control.width > 0);
                const left = control.mapToItem(panel, 0, 0).x;
                verify(left >= 0 && left + control.width <= panel.width, name + " stays inside the panel");
                for (let i = 0; i < control.model.length; ++i) {
                    control.choose(i);
                    compare(control.currentIndex, i);
                    compare(control.currentText, control.model[i]);
                    verify(control.contentItem.implicitWidth <= control.contentItem.width, name + " fits its full value");
                }
            }
        }
        function test_first_screen_stops_the_spinner_while_search_continues() {
            function findSpinner(item) {
                if (item instanceof Spinner) return item;
                for (const child of item.children) {
                    const found = findSpinner(child);
                    if (found !== null) return found;
                }
                return null;
            }
            const spinner = findSpinner(panel);
            verify(spinner !== null);
            const first = root.status.devices[0];
            const mirror = Object.assign({}, root.status.mirror, { searching: true });
            root.status = { mirror: mirror, devices: [] };
            tryVerify(() => spinner.visible && spinner.running);
            compare(spinner.description, "Searching for screens");
            const tip = spinner.children.find(child => child instanceof Tooltip);
            verify(tip !== undefined);
            mouseMove(spinner, spinner.width / 2, spinner.height / 2);
            tryCompare(tip, "opened", true);
            compare(tip.text, "Searching for screens");

            root.status = { mirror: mirror, devices: [first] };
            tryVerify(() => !spinner.visible && !spinner.running, 1000, "the first screen stops the spinner");
            tryCompare(tip, "opened", false);
            verify(tv(first.name).visible);
            root.showTvs({ searching: true });
            verify(renderedFrame(panel));
            verify(tv("Living Room TV").visible && tv(first.name).visible);
            verify(!spinner.visible && !spinner.running);
        }

        function test_choices() {
            compare(panel.optionsOpen, false);
            compare(panel.devices.length, 1);
            panel.initialFocus.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(root.selected, "airplay:tv");
            panel.toggleOptions();
            const best = findChild(panel, "mirror-bestFor");
            const sound = findChild(panel, "mirror-sound");
            verify(best.visible && sound.visible);
            best.choose(1);
            sound.choose(1);
            compare(root.settings.bestFor, "desktop");
            compare(root.settings.sound, "local");
            panel.open("{}");
            compare(root.leases, 1);
            compare(panel.optionsOpen, false);
            panel.toggleOptions();
            root.refusal = true;
            best.choose(0);
            compare(best.currentIndex, 1);
            compare(sound.currentIndex, 1);
        }
        function tv(name) {
            let found = null;
            function visit(item) {
                if (item instanceof DeviceRow && item.visible && item.text === name) found = item;
                for (const child of item.children) visit(child);
            }
            visit(panel);
            verify(found !== null, name + " is in the menu");
            return found;
        }
        function press(name) {
            root.selected = "";
            root.selectedMode = "";
            verify(renderedFrame(panel));
            mouseClick(tv(name));
            return [root.selected, root.selectedMode];
        }
        function test_extend_saves_its_own_choices() {
            root.settings = { mode: "mirror", bestFor: "film", extendBestFor: "desktop", fill: false, sound: "tv" };
            root.showTvs({});
            const mode = findChild(panel, "mirror-mode");
            const best = findChild(panel, "mirror-bestFor");
            compare([mode.currentIndex, best.currentIndex, panel.fillVisible], [0, 0, true]);
            compare(press("Hotel Roku"), ["airplay:tv", "mirror"]);
            mode.choose(1);
            compare(root.settings.mode, "extend");
            compare([mode.currentIndex, best.currentIndex, panel.fillVisible], [1, 1, false]);
            best.choose(0);
            compare([root.settings.bestFor, root.settings.extendBestFor], ["film", "film"]);
            mode.choose(0);
            best.choose(1);
            compare([root.settings.bestFor, root.settings.extendBestFor], ["desktop", "film"]);
            root.refusal = true;
            mode.choose(1);
            compare([root.settings.mode, panel.extend, mode.currentIndex], ["mirror", false, 0]);
        }
        function test_extend_locks_the_tvs_it_cannot_use() {
            root.settings = { mode: "extend", bestFor: "film", extendBestFor: "desktop", fill: false, sound: "tv" };
            root.showTvs({});
            compare(press("Hotel Roku"), ["", ""]);
            compare(press("Living Room TV"), ["chromecast:tv", "extend"]);
            root.showTvs({ pickerOffered: false });
            compare(press("Living Room TV"), ["", ""]);
            root.showTvs({});
            compare(press("Living Room TV"), ["chromecast:tv", "extend"]);
        }
        function test_code() {
            root.show("code");
            tryVerify(() => panel.initialFocus !== null && panel.initialFocus.activeFocus);
            keyClick("1");
            keyClick("2");
            keyClick(Qt.Key_Backspace);
            keyClick("2");
            keyClick("3");
            compare(root.submissions, 0);
            keyClick("4");
            compare(root.submissions, 1);
            root.show("mirroring");
            tryVerify(() => panel.initialFocus !== null && panel.initialFocus.activeFocus);
            verify(!panel.initialFocus.visible || panel.initialFocus.variant === "danger");
        }
        function test_receiver_switch_and_indicator() {
            root.missing = ["cast-helper", "doubletake"];
            const toggle = findChild(panel, "airplay-receiver");
            const widget = createTemporaryObject(widgetComponent, root);
            const icon = widget.presentationItem;
            compare([toggle.checked, icon.stateDot], [false, ""]);
            toggle.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Space);
            compare([toggle.checked, icon.stateDot], [true, "success"]);
            verify(icon.tooltip !== icon.label);
            compare(root.settings, { bestFor: "film", sound: "tv" });
            keyClick(Qt.Key_Space);
            compare([toggle.checked, icon.stateDot], [false, ""]);
            root.status = Object.assign({}, root.status, { receiver: { phase: "ended", name: "" } });
            verify(toggle.enabled && !toggle.checked);
        }
        function test_receiver_setup_is_separate() {
            const toggle = findChild(panel, "airplay-receiver");
            const row = findChild(panel, "airplay-receiver-field");
            root.missing = ["cast-helper", "uxplay"];
            root.block = "tools";
            verify(!toggle.enabled && row.hintLink !== "");
            row.hintLinkActivated();
            compare(root.action, ["uxplay"]);
            root.missing = [];
            root.status = Object.assign({}, root.status, { receiverFirewall: { action: true } });
            root.block = "firewall";
            verify(!toggle.enabled && row.hintLink !== "");
            row.hintLinkActivated();
            compare(root.action, "receiverFirewall");
            root.block = "";
            verify(toggle.enabled);
        }
        function test_receiver_code_stays_in_the_panel() {
            root.show("code");
            tryVerify(() => panel.initialFocus.activeFocus);
            keyClick("1");
            root.code = "0123";
            const code = findChild(panel, "airplay-code");
            verify(renderedFrame(panel));
            verify(code.visible);
            compare(code.text, "0123");
            verify(code.mapToItem(panel, 0, code.height).y < panel.height);
            keyClick("2");
            keyClick("3");
            keyClick("4");
            compare(root.submissions, 1);
            // The real pane has its own window and focus chain. Mount it
            // after the panel's keystrokes in this shared test window.
            root.show("idle");
            const pane = createTemporaryObject(paneComponent, root);
            pane.open("{}");
            compare(findChild(pane, "airplay-code"), null);
            pane.close();
            root.code = "";
            verify(!code.visible);
        }
    }

    UnitCase {
        name: "screen_mirroring_service"
        property var service: null
        property var finder: null
        property var connection: null
        property var receiver: null

        function init() {
            root.offered = true;
            root.locked = false;
            root.restoring = false;
            root.observation = null;
            root.published = {};
            root.receiverSummons = [];
            root.missing = [];
            root.receiverFirewall = "ready";
            Networking.wifiEnabled = true;
            Networking.devices = { values: [{ type: DeviceType.Wifi, connected: true }] };
            root.serviceKey = "";
            ProcessRegistry.clear();
            service = createTemporaryObject(serviceComponent, root);
            finder = ProcessRegistry.processes.find(process => process.discovering !== undefined);
            connection = ProcessRegistry.processes.find(process => process.options !== undefined);
            receiver = ProcessRegistry.processes.find(process => process.command[2]?.endsWith("/bin/airplay-target"));
            service.shell = root.serviceApi;
            // The bar can draw the service's widget only once it has a key.
            root.serviceKey = service.key;
            service.shell = root.serviceApi;
            verify(service.barPresented);
            service.openView();
            finder.started();
            finder.stdout.read('{"event":"check","protocol":9,"version":"0.5.0"}');
            finder.stdout.read(JSON.stringify({ event: "state", session: null, noCast: [],
                devices: [{ id: "chromecast:tv", name: "Living Room TV", model: "Sony BRAVIA", protocols: ["chromecast"] }] }));
            verify(service.ready);
        }
        function cleanup() {
            service.closeView();
            Logic.release(service);
        }

        function startReceiver() {
            compare(root.published.receiver, { phase: "off", name: "" });
            verify(!receiver.running);
            compare(Logic.setReceiver(true), "");
            verify(receiver.running);
            compare(Logic.setReceiver(true), "busy");
            compare(receiver.command.slice(0, 2), ["python3", "-I"]);
            receiver.started();
            compare(root.published.receiver.phase, "starting");
            receiver.stdout.read("ready Office-PC 02:10:20:30:40:50");
            compare(root.published.receiver, { phase: "on", name: "Office-PC" });
        }
        function test_receiver_needs_a_bound_listener() {
            compare(Logic.setReceiver(true), "");
            receiver.started();
            for (const line of ["ready Office-PC", "ready Office-PC 02:10:20:30:40", "pin 0123"]) {
                receiver.stdout.read(line);
                compare(root.published.receiver.phase, "starting");
            }
            receiver.finish(1, 0);
            compare(root.published.receiver, { phase: "ended", name: "" });
            compare(root.receiverSummons, []);
        }
        function test_receiver_excludes_only_itself_data() {
            return [{ tag: "cast-helper", cast: true }, { tag: "avahi", cast: false }];
        }
        function test_receiver_excludes_only_itself(row) {
            if (!row.cast) {
                root.missing = ["cast-helper"];
                service.shell = root.serviceApi;
                finder.finish(0, 0);
                tryVerify(() => finder.running && !finder.cast);
                finder.started();
            }
            const local = { id: "airplay:02:10:20:30:40:50", name: "Living Room TV", protocols: ["airplay"] };
            const remote = { id: "airplay:aa:bb:cc:dd:ee:ff", name: local.name, protocols: ["airplay"] };
            const report = devices => finder.stdout.read(JSON.stringify({ event: "state", session: null, devices: devices }));
            compare(Logic.setReceiver(true), "");
            receiver.started();
            report([local, remote]);
            compare(root.published.devices, []);
            receiver.stdout.read("ready Office-PC 02:10:20:30:40:50");
            compare(root.published.devices.map(tv => tv.id), [remote.id]);
            verify(!JSON.stringify(root.published).includes(local.id));
            verify(!service.choose(local.id, "mirror"));
            report([local]);
            compare(root.published.devices, []);
            report([local, remote]);
            compare(root.published.devices.map(tv => tv.id), [remote.id]);
            Logic.setReceiver(false);
            verify(!service.choose(local.id, "mirror"));
            verify(service.choose(remote.id, "mirror"));
        }
        function test_receiver_code_is_private_and_expires() {
            startReceiver();
            for (const line of ["pin 123", "pin 12345", "pin 1234 raw", "ready other"]) receiver.stdout.read(line);
            compare(root.receiverSummons, []);
            receiver.stdout.read("pin 0123");
            compare(root.receiverSummons, [["panel", "{}"]]);
            compare(Logic.receiverPin(), "0123");
            verify(!JSON.stringify(root.published).includes("0123"));
            verify(!JSON.stringify(receiver.command).includes("0123"));
            receiver.stdout.read("clear");
            compare(Logic.receiverPin(), "");
            receiver.stdout.read("pin 9123");
            const expiry = Array.from(service.resources).find(item => item.interval === 60000);
            verify(expiry.running);
            expiry.triggered();
            compare(Logic.receiverPin(), "");
            receiver.stdout.read("pin 9123");
            root.locked = true;
            compare(Logic.receiverPin(), "");
            receiver.stdout.read("pin 3456");
            root.locked = false;
            compare(Logic.receiverPin(), "");
            compare(root.receiverSummons.length, 3);
            verify(receiver.running);
        }
        function test_receiver_needs_tools_and_local_link() {
            root.missing = ["uxplay"];
            service.shell = root.serviceApi;
            compare(Logic.setReceiver(true), "tools");
            root.missing = [];
            root.receiverFirewall = "needed";
            service.shell = root.serviceApi;
            compare(Logic.setReceiver(true), "firewall");
            verify(root.published.receiverFirewall.action);
            root.receiverFirewall = "ready";
            service.shell = root.serviceApi;
            Networking.wifiEnabled = false;
            compare(Logic.setReceiver(true), "offline");
            verify(!receiver.running);
            Networking.devices = { values: [{ type: DeviceType.Wired, connected: true }] };
            startReceiver();
            Networking.devices = { values: [] };
            verify(!receiver.running);
            compare(root.published.receiver.phase, "ended");
        }
        function test_receiver_does_not_reopen_a_panel() {
            startReceiver();
            service.openView(true);
            receiver.stdout.read("pin 0123");
            compare(Logic.receiverPin(), "0123");
            compare(root.receiverSummons, []);
            service.closeView(true);
            receiver.stdout.read("pin 3456");
            compare(root.receiverSummons, [["panel", "{}"]]);
        }
        function test_receiver_stops_without_restart_data() {
            return [
                { tag: "switch", end: () => Logic.setReceiver(false), phase: "off" },
                { tag: "disable", end: () => service.turnedOff(), phase: "off" },
                { tag: "lost network", end: () => { Networking.devices = { values: [{ type: DeviceType.Wifi, connected: false }] }; }, phase: "ended" },
                { tag: "exit", end: () => receiver.finish(1, 0), phase: "ended" }
            ];
        }
        function test_receiver_stops_without_restart(row) {
            startReceiver();
            service.closeView();
            verify(receiver.running);
            receiver.stdout.read("pin 0123");
            row.end();
            verify(!receiver.running);
            compare(root.published.receiver, { phase: row.phase, name: "" });
            receiver.stdout.read("pin 4567");
            compare(Logic.receiverPin(), "");
            compare(root.receiverSummons.length, 1);
            Networking.devices = { values: [{ type: DeviceType.Wifi, connected: true }] };
            verify(!receiver.running);
        }
        function begin(mode) {
            verify(service.choose("chromecast:tv", mode));
            verify(connection.running);
        }

        function test_no_picker_refuses_extend_alone() {
            root.offered = false;
            compare(root.published.mirror.pickerOffered, false);
            verify(!service.choose("chromecast:tv", "extend"));
            compare(service.phase, "idle");
            begin("mirror");
            connection.finish(0, 0);
            verify(service.castSent, "Mirror starts without the picker");
        }
        readonly property string output: "VGS-EXTEND-1-2-3"
        // Extend with its display up and its TV casting the proved screen.
        function extend() {
            begin("extend");
            root.restoring = true;
            connection.finish(0, 0);
            root.observation.ready(output);
            verify(service.castSent);
            finder.stdout.read(JSON.stringify({ event: "state", devices: [], noCast: [],
                session: { device: "chromecast:tv", kind: "mirror", phase: "casting" } }));
            root.observation.report({ type: "screen", output: output }, false);
            compare([service.phase, service.survivesLock], ["mirroring", true]);
        }

        function test_an_end_before_cast_starts_data() {
            return [
                { tag: "cancel", end: () => service.stop(""), problem: "" },
                { tag: "lock", end: () => { root.locked = true; }, problem: "locked" },
                { tag: "added screen", end: () => root.observation.ended("displays"), problem: "displays" },
                { tag: "Capture off", end: () => root.observation.ended("picker"), problem: "picker" },
                { tag: "failed probe or undone display", end: () => root.observation.ended(""), problem: "failed" }
            ];
        }
        // The finder still searches then, so only the displays hold the end.
        function test_an_end_before_cast_starts(row) {
            begin("extend");
            root.restoring = true;
            connection.finish(0, 0);
            verify(!service.castSent && finder.running);
            row.end();
            compare([service.phase, service.problem, root.observation], ["stopping", row.problem, null]);
            root.restoring = false;
            compare([service.phase, service.target, service.problem], ["idle", null, row.problem]);
            root.locked = false;
            extend();
        }
        function test_picker_offer_lost_before_it_is_asked() {
            begin("extend");
            root.offered = false;
            connection.finish(0, 0);
            compare([service.phase, service.problem], ["idle", "picker"]);
        }

        function test_an_end_while_extending_data() {
            return [
                { tag: "Capture off", cause: "picker", problem: "picker" },
                { tag: "added screen", cause: "displays", problem: "displays" },
                { tag: "deadline", cause: "timeout", problem: "timeout" },
                { tag: "closed picker", cause: "cancelled", problem: "" },
                { tag: "no word for it", cause: "", problem: "failed" }
            ];
        }
        function test_an_end_while_extending(row) {
            extend();
            root.observation.ended(row.cause);
            compare([service.phase, service.problem, root.observation], ["stopping", row.problem, null]);
            root.restoring = false;
            compare(service.phase, "stopping");
            finder.finish(0, 0);
            compare([service.phase, service.problem], ["idle", row.problem]);
        }

        function test_a_lost_proof_ends_extend_only_at_lock() {
            extend();
            root.observation.report(null, false);
            compare([service.phase, service.survivesLock], ["mirroring", false]);
            root.observation.report({ type: "screen", output: output }, false);
            root.locked = true;
            compare(service.phase, "mirroring");
            root.observation.report(null, false);
            compare([service.phase, service.problem], ["stopping", "locked"]);
        }
        function test_another_proved_source_ends_extend() {
            extend();
            root.observation.report({ type: "screen", output: "DP-1" }, false);
            compare([service.phase, service.problem], ["stopping", "failed"]);
        }
    }
}
