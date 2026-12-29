import QtQuick
import QtTest
import qs.Commons
import qs.Unit
import "../../shell/plugins/vgs.screen-mirroring" as Mirror
import "../../shell/plugins/vgs.screen-mirroring/MirroringLogic.js" as Logic

// Run the flyout over a local service double. The sandbox row owns process
// and portal evidence. No helper runs in this keyboard test.
Item {
    id: root
    width: 800
    height: 800
    property var settings: ({ bestFor: "film", sound: "tv" })
    property var status: ({})
    property int leases: 0
    property int submissions: 0
    property string selected: ""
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
            choose: id => { root.selected = id; return true; },
            sendPin: pin => { root.submissions++; return pin.length === 4; }
        })

        function init() {
            // The panel creates Theme's stand-in on first use. This suite
            // always uses the default theme and never overrides its tokens.
            root.settings = { bestFor: "film", sound: "tv" };
            root.refusal = false;
            root.selected = "";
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
}
