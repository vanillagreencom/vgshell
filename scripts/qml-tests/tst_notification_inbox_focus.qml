import QtQuick
import QtTest
import qs.Unit
import Quickshell.Hyprland
import "../../shell/plugins/vgs.notifications" as Notifications

// The inbox closes when a window takes the keyboard from it, and stays when
// a window took it before the inbox had it, as when an open bar panel's grab
// ends. Hyprland's events and the focus come over two connections in no
// fixed order, so the cases run in each order a client can read them in.
Item {
    id: scene
    width: 600
    height: 640

    property int closes: 0

    // Takes the focus as another surface does.
    Item { id: elsewhere }

    Component {
        id: panelComponent
        Notifications.Panel {
            width: 500
            height: 300
            shell: ({ status: { revision: 0 }, settings: {}, ipc: { call: name => {
                if (name === "close") scene.closes += 1;
                return name === "panel-state" ? JSON.stringify({ mode: "inbox", rows: [] }) : "ok";
            } } })
        }
    }

    UnitCase {
        name: "notification_inbox_focus"
        when: windowShown

        property var panel: null

        function init() {
            scene.closes = 0;
            elsewhere.forceActiveFocus();
            panel = createTemporaryObject(panelComponent, scene);
            verify(panel !== null);
        }

        function step(name) {
            if (name === "open") panel.open("{}");
            else if (name === "closed") panel.close();
            else if (name === "layer") Hyprland.rawEvent({ name: "openlayer", data: "vgs:panel" });
            else if (name === "glass layer") Hyprland.rawEvent({ name: "openlayer", data: "vgs:panel-glass" });
            else if (name === "outside layer") Hyprland.rawEvent({ name: "openlayer", data: "vgs:panel-outside" });
            else if (name === "window") {
                Hyprland.rawEvent({ name: "activewindow", data: "app,Title" });
                Hyprland.rawEvent({ name: "activewindowv2", data: "55d0c0de" });
            } else if (name === "gains") {
                panel.initialFocus.forceActiveFocus();
                verify(panel.activeFocus);
            } else if (name === "loses") {
                elsewhere.forceActiveFocus();
                verify(!panel.activeFocus);
            } else fail("unknown step " + name);
        }

        function test_only_a_window_that_takes_the_inbox_keyboard_closes_it_data() {
            return [
                { tag: "a window takes it: the event first", steps: ["open", "layer", "gains", "window", "loses"], closes: true },
                { tag: "a window takes it: the focus loss first", steps: ["open", "layer", "gains", "loses", "window"], closes: true },
                { tag: "a window takes it at once: the event before the first focus", steps: ["open", "layer", "window", "gains", "loses"], closes: true },
                { tag: "a window takes it from the glass inbox", steps: ["open", "glass layer", "gains", "window", "loses"], closes: true },
                { tag: "a grab ends first: the event before the focus", steps: ["open", "window", "layer", "gains"], closes: false },
                { tag: "a grab ends first: the event after the outside layer", steps: ["open", "outside layer", "window", "layer", "gains"], closes: false },
                { tag: "a grab ends first, then a layer takes it: the focus before the event", steps: ["open", "gains", "window", "layer", "loses"], closes: false },
                { tag: "a grab ends first, then a window takes it", steps: ["open", "window", "layer", "gains", "window", "loses"], closes: true },
                { tag: "opened again while focused, then a window takes it", steps: ["open", "window", "layer", "gains", "open", "window", "loses"], closes: true },
                { tag: "closed and opened again while focused, then a window takes it", steps: ["open", "layer", "gains", "closed", "open", "window", "loses"], closes: true },
                { tag: "closed and opened again while focused, then a layer takes it", steps: ["open", "layer", "gains", "closed", "open", "loses"], closes: false }
            ];
        }
        function test_only_a_window_that_takes_the_inbox_keyboard_closes_it(data) {
            for (const name of data.steps) step(name);
            compare(scene.closes > 0, data.closes);
        }
    }
}
