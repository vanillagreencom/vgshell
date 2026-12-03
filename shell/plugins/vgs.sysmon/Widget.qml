import QtQuick
import qs.Commons
import qs.Ui
import "SysmonLogic.js" as Logic

BarWidget {
    id: root
    readonly property var readings: shell === null ? ({}) : shell.status.values.readings || ({})
    readonly property var cpu: readings.cpu || ({})
    readonly property var memory: readings.memory || ({})
    readonly property var gpu: readings.gpu || null
    property var leaseShell: null
    property string leaseId: ""
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    readonly property bool captions: setting("labelStyle") === "text"
    readonly property bool stacked: setting("layout") === "Stacked"
    readonly property var gpuTemperature: gpu && gpu.state !== "asleep" ? gpu.temperature : null
    // Read the switches together so a live settings change can swap one
    // requested readout for another without dropping demand in between.
    readonly property var requestedReadouts: ({
        cpu: setting("showCpu") === true,
        memory: setting("showMemory") === true,
        gpu: setting("showGpu") === true
    })
    visible: requestedReadouts.cpu || requestedReadouts.memory || (requestedReadouts.gpu && gpu !== null)
    // A frame arrives after the core assigns placement. A GPU-only widget
    // needs to start sampling before it has any GPU reading to draw.
    readonly property bool samplingRequested: shell !== null && !unplaced && frame !== null
        && (requestedReadouts.cpu || requestedReadouts.memory || requestedReadouts.gpu)

    function percent(value) { return typeof value === "number" ? Math.round(value) + "%" : "--"; }
    function degrees(value) { return Logic.degrees(value, setting("temperatureUnit")); }
    // The widest form of each reading, which its BarItem holds.
    readonly property string percentSample: percent(100)
    readonly property string degreesSample: degrees(100)
    function gb(value) { return typeof value === "number" ? (value / 1073741824).toFixed(1) + " GB" : "--"; }
    function syncLease() {
        if (!samplingRequested) {
            releaseLease();
            return;
        }
        // Settings can replace the facade while this widget still needs readings.
        if (leaseShell !== null) return;
        if (leaseId === "") leaseId = String(root);
        const holder = shell;
        if (holder.ipc.call("lease", JSON.stringify({ id: leaseId, open: true })) === "ok") leaseShell = holder;
    }
    function releaseLease() {
        const holder = leaseShell;
        if (holder === null) return;
        leaseShell = null;
        holder.ipc.call("lease", JSON.stringify({ id: leaseId, open: false }));
    }
    onSamplingRequestedChanged: syncLease()
    // The service starts after the first bar frame. Its initial status
    // publish retries the widget's lease without a widget poller.
    onReadingsChanged: syncLease()
    Component.onDestruction: releaseLease()
    function toggle() {
        const reply = shell.surfaces.toggle("panel", "{}", root);
        if (reply !== "ok") console.warn("sysmon widget: panel " + reply);
        return reply;
    }

    Row {
        id: row
        spacing: Theme.bar.gap
        BarItem {
            visible: root.setting("showCpu") === true
            label: "CPU"
            iconName: root.captions ? "" : "cpu"
            detailIconName: root.captions ? "" : "thermometer"
            caption: root.captions ? "CPU" : ""
            detailCaption: root.captions ? "TMP" : ""
            text: root.percent(root.cpu.use)
            detail: root.setting("cpuTemperature") ? root.degrees(root.cpu.temperature) : ""
            textSample: root.percentSample
            detailSample: root.degreesSample
            separator: "/"
            stacked: root.stacked
            textLevel: Logic.tone(root.cpu.use, 60, 80)
            detailLevel: Logic.tone(root.cpu.temperature, 70, 85)
            tooltip: "CPU " + root.percent(root.cpu.use) + " · " + root.degrees(root.cpu.temperature)
            onClicked: root.toggle()
        }
        BarItem {
            visible: root.setting("showMemory") === true
            label: "Memory"
            iconName: root.captions ? "" : "memory-stick"
            detailIconName: root.captions ? "" : "hard-drive"
            caption: root.captions ? "RAM" : ""
            detailCaption: root.captions ? "SWP" : ""
            text: root.setting("memoryUnit") === "used" ? root.gb(root.memory.used) : root.percent(root.memory.use)
            detail: root.setting("showSwap") ? root.percent(root.memory.swapUse) : ""
            // Used memory never exceeds the total.
            textSample: root.setting("memoryUnit") === "used" ? root.gb(root.memory.total) : root.percentSample
            detailSample: root.percentSample
            separator: "/"
            stacked: root.stacked
            textLevel: Logic.tone(root.memory.use, 75, 90)
            tooltip: "Memory " + root.gb(root.memory.used) + " of " + root.gb(root.memory.total)
            onClicked: root.toggle()
        }
        BarItem {
            visible: root.setting("showGpu") === true && root.gpu !== null
            label: "GPU"
            iconName: root.captions ? "" : "gpu"
            detailIconName: root.captions ? "" : "thermometer"
            caption: root.captions ? "GPU" : ""
            detailCaption: root.captions ? "TMP" : ""
            text: root.percent(root.gpu && root.gpu.state === "asleep" ? null : root.gpu ? root.gpu.use : null)
            detail: root.setting("gpuTemperature") ? root.degrees(root.gpuTemperature) : ""
            textSample: root.percentSample
            detailSample: root.degreesSample
            separator: "/"
            stacked: root.stacked
            detailLevel: Logic.tone(root.gpuTemperature, 65, 80)
            tooltip: root.gpu ? root.gpu.name + " · " + (root.gpu.state === "asleep" ? "Asleep" : root.percent(root.gpu.use) + " · " + root.degrees(root.gpu.temperature)) : "GPU"
            onClicked: root.toggle()
        }
    }
}
