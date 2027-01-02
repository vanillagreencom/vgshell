import QtQuick
import "TrafficLogic.js" as Logic

// Planted only in the screenshot sandbox; no network or capture reads.
Item {
    id: root
    property var shell: null
    property bool registered: false
    property string scene: ""
    function publish(state) {
        scene = state;
        const active = !["measuring", "idle", "failed-reading"].includes(state);
        const needed = state === "capture-needed";
        const outside = state === "capture-outside";
        const apps = active ? [
            { name: "chromium", down: 838861, up: 14336, connections: 18 },
            { name: "Slack", down: 251658, up: 16384, connections: 9 },
            { name: "spotify", down: 104858, up: 4096, connections: 3 }
        ] : [];
        const reply = shell.status.set("traffic", {
            state: state === "failed-reading" ? "unknown" : state === "measuring" ? "measuring" : state === "idle" ? "idle" : "ready",
            down: state === "idle" ? 0 : 1258291, up: state === "idle" ? 0 : 34816,
            apps: apps, other: { down: 62914, up: 0 }, bandwhich: state !== "no-bandwhich",
            ending: state === "close-failed" ? { name: "chromium", state: "failed" } : null,
            interfaces: [{ name: "enp5s0", down: 1258291, up: 34816 }]
        });
        if (!shell.status.isOk(reply)) return reply;
        const capture = Logic.capture({ state: needed ? "needed" : outside || state === "no-bandwhich" ? "absent"
            : state === "capture-untrusted" ? "denied" : state === "capture-unknown" ? "unknown" : "ready" }, outside);
        if (capture.available === false) return shell.status.set("capture", capture);
        return shell.status.set("capture", Object.assign(capture, {
            hint: "See all shows every app and protocol. Allowing it lets every account on this computer see network traffic through bandwhich."
        }));
    }
    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.ipc.handle("scene", state => root.publish(state));
        shell.ipc.handle("lease", arg => "ok");
        // Close app's confirmation reads a synthetic process. No process runs.
        shell.ipc.handle("inspect", arg => JSON.stringify({ name: JSON.parse(arg).name, pids: [410001], connections: [], connectionCount: 0 }));
        shell.ipc.handle("kill", arg => "refused: kill=" + root.scene.slice("close-".length));
        publish("apps");
    }
}
