import QtQuick
import qs.Commons
import qs.Ui

Field {
    id: root

    property var shell: null
    property alias switchSize: toggle.size
    readonly property bool active: shell?.status.values.power?.stayAwake?.active === true
    label: "Stay awake"
    inline: true

    Switch {
        id: toggle
        objectName: "power-stay-awake"
        Accessible.name: root.label
        checked: root.active
        disabledReason: root.shell === null ? "Power is still starting." : ""
        onToggled: {
            const reply = root.shell.ipc.call("stay-awake", checked ? "on" : "off");
            checked = Qt.binding(() => root.active);
            root.error = reply === "ok" ? "" : reply === "refused: stay-awake=battery-critical"
                ? "The battery is too low for Stay awake. Charge it and try again." : Reply.line(reply);
            if (reply !== "ok") console.warn("power: stay-awake " + reply);
        }
    }
}
