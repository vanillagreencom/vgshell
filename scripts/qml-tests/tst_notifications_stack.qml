import QtQuick
import QtTest
import qs.Unit
import "../../shell/plugins/vgs.notifications"

// LayerHost moves the stack's origin to clear an edge window. BarHost
// reports covers in the bar's coordinates, even while that window is out.
Item {
    width: 1200
    height: 800

    QtObject {
        id: source
        property bool panelOpen: false
        property string placement: "top-left"
        property var rows: []
        property string refusalCaption: "Toast"
        property bool glassOn: false
        function workspaceOf() { return ""; }
        function emojiFor() { return null; }
        property var barCovers: [
            { output: "one", x: 40, width: 32, top: 0, bottom: 120 },
            { output: "one", x: 470, width: 32, top: 0, bottom: 90 },
            { output: "two", x: 470, width: 32, top: 0, bottom: 180 }
        ]
    }

    Stack {
        id: stack
        service: source
        screen: ({ name: "one" })
        width: parent.width - x
        height: parent.height - y
    }

    UnitCase {
        name: "notificationsStack"
        when: windowShown

        function test_cover_data() {
            return [
                { tag: "clear", x: 0, y: 0, placement: "top-left", depth: 120 },
                { tag: "left", x: 120, y: 0, placement: "top-left", depth: 90 },
                { tag: "top", x: 0, y: 80, placement: "top-left", depth: 40 },
                { tag: "below", x: 0, y: 140, placement: "top-left", depth: 0 },
                { tag: "bottom", x: 0, y: 0, placement: "bottom-left", depth: 0 }
            ];
        }

        function test_cover(data) {
            source.placement = data.placement;
            stack.x = data.x;
            stack.y = data.y;
            verify(waitForPolish(stack));
            compare(stack.coverBottom, data.depth);
        }
    }
}
