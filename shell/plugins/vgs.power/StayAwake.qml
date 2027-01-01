import QtQuick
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
        disabledReason: root.shell === null ? "Wait for Power to start." : ""
        onToggled: {
            const reply = root.shell.ipc.call("stay-awake", checked ? "on" : "off");
            checked = Qt.binding(() => root.active);
            root.error = reply === "ok" ? "" : reply === "refused: stay-awake=battery-critical"
                ? "Stay awake does not turn on while the battery is critically low." : "VGS could not change Stay awake.";
            if (reply !== "ok") console.warn("power: stay-awake " + reply);
        }
    }
}
