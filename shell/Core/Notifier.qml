pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "PluginLogic.js" as Logic

// A plugin's message to the user, the `notify` capability: one system
// notification per send, through one notify-send run this singleton owns,
// with the plugin's manifest name as the sender. Until this shell first
// builds its own notification server the message goes to whatever program
// holds org.freedesktop.Notifications; with none, notify-send fails. Once
// built, this shell holds that name for good (NotificationHub.holdsName),
// so while no plugin holds the `notifications` role nothing would draw the
// message and the core does not send it. Either way the message is
// dropped and one `notify: unsent` line names the plugin; the core draws
// nothing in its place and no plugin carries a fallback. notify-send
// without --action or --wait exits once the server answers; libnotify's
// Notify call passes timeout -1, the GDBus proxy default of 25 seconds, so
// a server that never answers ends the run then.
Singleton {
    id: root

    // The runs in flight, oldest first.
    property var runs: []

    // A busy sender leaves the check with Notices, which can read the
    // current failure rows when a slot opens.
    function setupFailure(id, notice, hub, done) {
        if (runs.length >= Logic.NOTIFY_RUNS_MAX) return false;
        const name = Registry.manifests[id].name;
        const title = name.length <= Logic.NOTIFY_TITLE_MAX ? name : name.slice(0, Logic.NOTIFY_TITLE_MAX - 1) + "…";
        const sender = { id: "core", active: true, origin: id + " (" + name + ")" };
        const sent = send(sender, "VGS", Object.assign({ title: title, wait: false }, notice), hub, done);
        if (sent !== "ok") {
            console.warn("notify: unsent plugin=" + sender.origin + " " + sent);
            done("", "failed");
        }
        return true;
    }

    // Send OPTIONS for the instance CTX belongs to, as APP_NAME, past HUB,
    // the core's NotificationHub. Answers "ok" once the run is handed to
    // Quickshell or the message is dropped. DONE receives the chosen id
    // (empty on dismissal or failure), then "delivered" or "failed".
    // With no actions, wait:false completes after delivery instead of dismissal.
    function send(ctx, appName, options, hub, done) {
        if (done !== undefined && typeof done !== "function") return "refused: notify=done want=function";
        const judged = Logic.notifyOptions(options);
        if (!judged.ok) return "refused: notify=" + judged.error;
        if (hub.holdsName && !hub.active) {
            console.warn("notify: unsent plugin=" + (ctx.origin || ctx.id) + " reason=no-drawer");
            if (done !== undefined) complete(ctx.id, done, "", "failed");
            return "ok";
        }
        if (runs.length >= Logic.NOTIFY_RUNS_MAX) return "refused: notify=busy limit=" + Logic.NOTIFY_RUNS_MAX;
        // A list crosses createObject's initial properties as something
        // else, so the run takes its command after creation.
        const run = runComponent.createObject(root, { pluginId: ctx.origin || ctx.id, setupNotice: ctx.origin !== undefined });
        if (run === null) {
            console.warn("notify: unsent plugin=" + (ctx.origin || ctx.id) + " exit=null process");
            if (done !== undefined) complete(ctx.id, done, "", "failed");
            return "ok";
        }
        const wait = done !== undefined && judged.value.wait;
        run.command = Logic.notifyArgv(ctx.id, appName, judged.value, wait);
        run.actions = judged.value.actions;
        run.done = done === undefined ? null : (action, delivery) => { if (ctx.active) done(action, delivery); };
        // Only a waiting send borrows an instance lifetime. Core messages
        // and fire-and-forget sends retain the singleton's short run.
        // notify-send --help states that --action implies --wait.
        // Without actions wait:false
        // observes delivery without holding a run until History is cleared.
        if (judged.value.actions.length > 0 || wait) {
            run.release = ctx.onDispose(() => {
                run.done = null;
                run.cancelled = true;
                if (run.running) run.running = false;
            });
        }
        runs = runs.concat([run]);
        run.running = true;
        return "ok";
    }

    // A run ended: COMPLETION is its exit, null when it did not start.
    function ended(run, completion, stdout, complaint) {
        runs = runs.filter(item => item !== run);
        const failed = completion === null || completion.code !== 0 || completion.status !== 0;
        if (failed && !run.cancelled) {
            const reason = complaint.trim().split("\n")[0].trim().slice(0, 200);
            const line = "notify: unsent plugin=" + run.pluginId + " exit=" + JSON.stringify(completion) + " " + reason;
            // With no VGS subscriber an external server may answer. Its
            // absence is an expected reading for a deferred setup notice.
            if (run.setupNotice && reason.includes("org.freedesktop.DBus.Error.ServiceUnknown")) console.info(line);
            else console.warn(line);
        }
        const done = run.done;
        if (run.release !== null) run.release();
        Qt.callLater(() => run.destroy());
        if (done !== null) complete(run.pluginId, done, failed ? "" : Logic.notifyAction(run.actions, stdout), failed ? "failed" : "delivered");
    }

    function complete(pluginId, done, action, delivery) {
        try { done(action, delivery); }
        catch (error) { console.warn("notify: callback plugin=" + pluginId + " " + error); }
    }

    // A command that fails to start emits only runningChanged, so the end
    // is read there: no exit recorded is a failed start.
    Component {
        id: runComponent
        Process {
            id: run
            property string pluginId: ""
            property bool setupNotice: false
            property var completion: null
            property var actions: []
            property var done: null
            property var release: null
            property bool cancelled: false
            // notify-send needs the program path and the session bus alone.
            // Under clearEnvironment a null value passes the shell's own
            // value through (Quickshell 0.3.1, Process.clearEnvironment).
            clearEnvironment: true
            environment: ({ PATH: null, DBUS_SESSION_BUS_ADDRESS: null, XDG_RUNTIME_DIR: null, LANG: "C.UTF-8" })
            // StdioCollector holds the chosen action until the process's
            // stream ends (Quickshell 0.3.1, StdioCollector.text).
            stdout: StdioCollector { id: chosen }
            stderr: StdioCollector { id: complaint }
            onExited: (code, status) => { completion = { code: code, status: status }; }
            onRunningChanged: if (!running) root.ended(run, completion, chosen.text, complaint.text)
        }
    }
}
