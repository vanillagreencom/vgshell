import QtQuick
import QtTest
import Quickshell.Io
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
    readonly property var api: ({
        status: { values: status },
        settings: settings,
        requirements: { missing: [] },
        configure: { set: (key, value) => {
            if (root.refusal) return "refused";
            root.settings = Object.assign({}, root.settings, { [key]: value });
            return "ok";
        } }
    })

    function show(phase) {
        status = {
            mirror: { phase: phase, name: "Hotel Roku", since: Date.now(), noCast: "", problem: "", warning: "", ready: true },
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
    readonly property var serviceApi: ({
        settings: { mode: "extend", bestFor: "film", extendBestFor: "desktop", fill: false, sound: "tv" },
        status: { set: (key, value) => { root.published[key] = value; return "ok"; }, isOk: reply => reply === "ok" },
        shortcut: { register: () => {} },
        ipc: { handle: () => {} },
        requirements: { missing: [], offer: () => {} },
        session: { get locked() { return root.locked; } },
        monitors: { get temporaryMode() { return root.restoring; }, canFill: false },
        system: { state: { "service-avahi": { state: "ready" }, "airplay-send-ports": { state: "ready" } } },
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
    UnitCase {
        name: "screen_mirroring"
        when: windowShown
        property Item panel: null
        property var service: ({
            openView: () => root.leases++,
            closeView: () => root.leases--,
            choose: (id, mode) => { root.selected = id; root.selectedMode = mode; return true; },
            sendPin: pin => { root.submissions++; return pin.length === 4; }
        })

        function init() {
            // The panel creates Theme's stand-in on first use. This suite
            // always uses the default theme and never overrides its tokens.
            root.settings = { bestFor: "film", sound: "tv" };
            root.refusal = false;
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

        function test_choices_fit() {
            panel.toggleOptions();
            verify(renderedFrame(panel));
            for (const name of ["mirror-bestFor", "mirror-sound"]) {
                const control = findChild(panel, name);
                tryVerify(() => control.visible && control.widestSegment > 0 && control.width > 0);
                const left = control.mapToItem(panel, 0, 0).x;
                verify(left >= 0 && left + control.width <= panel.width, name + " stays inside the panel");
                for (let i = 0; i < control.model.length; ++i) {
                    const segment = control.contentItem.children[i];
                    const label = segment.contentItem;
                    verify(label.width >= label.implicitWidth, name + " fits the full label");
                    verify(segment.mapToItem(control, segment.width, 0).x <= control.width, name + " fits both segments");
                }
            }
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
    }

    UnitCase {
        name: "screen_mirroring_service"
        property var service: null
        property var finder: null
        property var connection: null

        function init() {
            root.offered = true;
            root.locked = false;
            root.restoring = false;
            root.observation = null;
            root.published = {};
            root.serviceKey = "";
            ProcessRegistry.clear();
            service = createTemporaryObject(serviceComponent, root);
            finder = ProcessRegistry.processes.find(process => process.discovering !== undefined);
            connection = ProcessRegistry.processes.find(process => process.options !== undefined);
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
        function cleanup() { service.closeView(); }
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
