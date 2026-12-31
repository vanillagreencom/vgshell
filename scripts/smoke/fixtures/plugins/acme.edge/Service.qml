import QtQuick

// Draws one window per screen at an edge through the `layers` capability.
//   invoke draw         registers the window; `ok`, `held` or the refusal
//   invoke undraw       runs the disposer; `ok` or `absent`
//   invoke edge <name>  sets the edge
//   invoke shown <0|1>  sets whether the window is out
//   invoke strip <0|1>  sets whether the strip stands while it is not
//   invoke follow <0|1> sets whether the pointer at the edge brings it out
//   invoke reserve <0|1> sets whether applications keep clear of it
// `atEdge` reads the screens whose content was told the pointer is there.
Item {
    id: root

    property var shell: null
    property var release: null
    property bool registered: false
    property string edge: "bottom"
    property bool shown: false
    property bool strip: false
    property bool follow: false
    property bool reserve: false
    property int atEdge: 0

    Component {
        id: content
        Rectangle {
            readonly property string edge: root.edge
            readonly property int thickness: 60
            readonly property int length: 400
            readonly property bool shown: root.shown || root.follow && atEdge
            readonly property bool strip: root.strip
            readonly property bool reserve: root.reserve
            property var screen: null
            property bool atEdge: false
            onAtEdgeChanged: root.atEdge += atEdge ? 1 : -1
            Component.onDestruction: if (atEdge && root !== null) root.atEdge -= 1
            color: "white"
        }
    }

    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.ipc.handle("draw", () => {
            if (root.release !== null) return "held";
            try {
                root.release = root.shell.layers.showEdge(content);
                return "ok";
            } catch (e) {
                return e.message;
            }
        });
        shell.ipc.handle("undraw", () => {
            if (root.release === null) return "absent";
            root.release();
            root.release = null;
            return "ok";
        });
        shell.ipc.handle("edge", arg => { root.edge = arg; return "ok"; });
        shell.ipc.handle("shown", arg => { root.shown = arg === "1"; return "ok"; });
        shell.ipc.handle("strip", arg => { root.strip = arg === "1"; return "ok"; });
        shell.ipc.handle("follow", arg => { root.follow = arg === "1"; return "ok"; });
        shell.ipc.handle("reserve", arg => { root.reserve = arg === "1"; return "ok"; });
    }
}
