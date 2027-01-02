import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons

// One service owns the worker, every IPC and shortcut, and all status writes.
// The worker's stdin carries recording stop; its lifetime owns every tool.
// A probe worker reads the offered devices and missing languages for status.
// A finished capture keeps one sender alive for its notification's actions.
Item {
    id: root
    property var shell: null
    ShareSession {
        id: shareSession
        shell: root.shell
        handOff: (id, output) => root.handOff(id, output)
        onBegun: requestId => root.claimShare(requestId)
    }
    property bool registered: false
    property string phase: "idle"
    property string action: ""
    property string lastPath: ""
    property var jobs: []
    property var activeJob: null
    // The job whose selection holds the screen freeze, null while none does.
    property var freezeJob: null
    property int remaining: 0
    // The windows read a selection waits for, counted so a reply to a
    // cancelled or replaced read is dropped.
    property int windowsAsked: 0
    // The notification senders, oldest first. A run waits for
    // its notification to close, and vgs.notifications keeps an expired
    // toast's notification open for its History row
    // (NotificationLogic.heldAfterLeave), so a run can wait for good: past
    // noticesMax the oldest run's notification closes.
    property var notices: []
    readonly property int noticesMax: 8
    readonly property var settings: shell === null ? ({}) : shell.settings
    readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("helper/capture.py")).replace(/^file:\/\//, ""))
    readonly property var outputs: shell === null ? null : shell.monitors.outputs
    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property string ocrLanguages: shell === null ? "" : shell.settings.ocrLanguages
    readonly property var languagesInstalled: shell === null || shell.tui.state["install-languages"] === undefined ? null : shell.tui.state["install-languages"].endedAt
    readonly property var tools: ({
        "screenshot": ["grim"],
        "screenshot-area": ["slurp"],
        "screenshot-window": ["slurp"],
        "screenshot-display": ["slurp"],
        "screenshot-all": ["grim"],
        "record": ["grim", "slurp", "gpu-screen-recorder", "ffmpeg", "wl-copy"],
        "record-window": ["grim", "slurp", "gpu-screen-recorder", "ffmpeg", "wl-copy"],
        "record-display": ["grim", "slurp", "gpu-screen-recorder", "ffmpeg", "wl-copy"],
        "record-output": ["gpu-screen-recorder", "ffmpeg", "wl-copy"],
        "record-portal": ["gpu-screen-recorder", "ffmpeg", "wl-copy"],
        "text": ["slurp", "tesseract", "wl-copy"]
    })
    // The actions whose selector holds the keyboard, which it gives back.
    readonly property var selections: ["screenshot-area", "screenshot-window", "screenshot-display", "record", "record-window", "record-display"]
    readonly property var descriptions: ({
        "screenshot": "Screenshot of this display",
        "screenshot-area": "Capture an area",
        "screenshot-window": "Capture a window",
        "screenshot-display": "Choose a display to capture",
        "screenshot-all": "Capture all displays",
        "record": "Record an area",
        "record-window": "Start or stop recording a window",
        "record-display": "Start or stop recording a chosen display",
        "record-output": "Record this display",
        "record-portal": "Start or stop recording what you choose in the share window",
        "text": "Copy text from an area",
        "toggle": "Open or close Capture"
    })

    onShellChanged: { start(); publish(); }
    onMissingChanged: { publish(); probe(); }
    onOcrLanguagesChanged: probe()
    onLanguagesInstalledChanged: probe()

    function start() {
        if (shell === null || registered) return;
        registered = true;
        for (const name of Object.keys(descriptions)) {
            shell.ipc.handle(name, () => root.invoke(name));
            // The Capture window keeps its timer choice for the next shot.
            // The direct screenshot keys start when pressed.
            const skipDelay = name === "screenshot" || name === "screenshot-area";
            shell.shortcut.register(name, descriptions[name], () => root.invoke(name, skipDelay));
        }
        shell.ipc.handle("setting", arg => root.setFromRequest(arg));
        // The options ask again each time they open, which also refreshes the
        // audio sources and cameras the Settings page offers.
        shell.ipc.handle("probe", () => { root.probe(); return "ok"; });
        publish();
        probe();
    }

    function isRecord(name) { return name.indexOf("record") === 0; }

    // The core calls it once when the user turns Capture off.
    function turnedOff() { shareSession.turnedOff(); }

    // The worker answers one probe line; a request during a run reruns it.
    function probe() {
        if (shell === null) return;
        if (prober.running) {
            prober.again = true;
            return;
        }
        prober.command = ["python3", helperPath, JSON.stringify({ action: "probe", ocrLanguages: shell.settings.ocrLanguages })];
        prober.running = true;
    }

    function probed(line) {
        let event;
        try { event = JSON.parse(line); } catch (error) { return; }
        if (event.event !== "probe") return;
        if (event.devices.error === undefined) {
            shell.status.set("audioSources", event.devices.audioSources);
            shell.status.set("cameras", event.devices.cameras);
        }
        const report = event.languages;
        // A list the user cannot mend here offers nothing, its hint naming
        // what changes it (PluginLogic.statusDeclarationFits): a change of
        // the languages probes again. An extra takes no danger tone, which
        // would count as a problem of the plugin.
        shell.status.set("languages", report.missing === undefined
            ? { tone: "warning", text: report.invalid ? "The language list is not valid" : "Installed languages could not be read", available: false,
                hint: report.invalid ? "Set [Text languages](page:vgs.capture/Settings/ocrLanguages) again" : "VGS checks again when you change the [languages](page:vgs.capture/Settings/ocrLanguages)" }
            : report.missing.length > 0
            ? { tone: "warning", text: ("Missing: " + report.missing.join(", ")).slice(0, 200), action: true }
            : { tone: "ok", text: "Ready" });
    }

    // Widgets and the options window use this state rather than probing
    // tools or processes.
    function publish() {
        if (shell === null) return;
        const available = {};
        for (const name of Object.keys(tools)) available[name] = requiredTools(name).every(tool => missing.indexOf(tool) < 0);
        shell.status.set("capture", { phase: phase, action: action, path: lastPath, remaining: remaining, available: available });
        const recording = phase === "recording" || phase === "stopping";
        const needed = requiredTools("record").filter(tool => missing.indexOf(tool) >= 0);
        shell.status.set("recording", { tone: recording || !available.record ? "warning" : "ok", text: phase === "stopping" ? "Saving recording" : recording ? "Recording" : available.record ? "Ready" : "Unavailable: recording needs " + needed.join(", ") });
    }

    function requiredTools(name) {
        const required = tools[name];
        if (name.indexOf("screenshot") === 0 && shell.settings.processing !== "save") return required.concat(["wl-copy"]);
        // The worker asks PipeWire for the camera, and for the first offered
        // source of an empty audio source.
        if (isRecord(name) && (shell.settings.webcam || shell.settings.audioSources.some(item => item.source === ""))) return required.concat(["pw-dump"]);
        return required;
    }

    function setFromRequest(arg) {
        let request;
        try { request = JSON.parse(arg); } catch (error) { return "refused: setting=unparsed"; }
        if (request === null || typeof request !== "object" || !Object.prototype.hasOwnProperty.call(request, "key") || !Object.prototype.hasOwnProperty.call(request, "value")) return "refused: setting=malformed";
        // `delay` has no schema entry, so the core judges its JSON type
        // alone; the range the worker accepts is held here.
        if (request.key === "delay" && !(Number.isInteger(request.value) && request.value >= 0 && request.value <= 60)) return "refused: setting=delay want=0..60";
        return shell.configure.set(request.key, request.value);
    }

    function invoke(name, skipDelay) {
        // The options and the share picker are the one window. While an app
        // waits on the picker, the toggle leaves it alone: a hide or the
        // options' payload would cancel the app's request.
        if (name === "toggle") return shareSession.pending ? "refused: capture=sharing" : shell.surfaces.toggle("window", "{}");
        if (isRecord(name) && tools[name] !== undefined && phase === "recording") {
            phase = "stopping";
            activeJob.write("stop\n");
            publish();
            return "ok";
        }
        if ((phase === "capturing" || phase === "delaying") && action === name) {
            thaw(activeJob);
            activeJob.write("cancel\n");
            return "ok";
        }
        if (phase !== "idle") return "refused: capture=busy";
        if (tools[name] === undefined) return "refused: capture=action";
        const needed = requiredTools(name).filter(tool => missing.indexOf(tool) >= 0);
        if (needed.length > 0) {
            shell.requirements.offer(needed);
            return "refused: capture=missing " + needed.join(",");
        }
        let output = "";
        if (name === "screenshot" || name === "record-output") {
            const focused = Hyprland.focusedMonitor;
            const found = focused === null || outputs === null ? null : outputs.find(item => item.name === focused.name && !item.disabled);
            if (found === null || found === undefined) return "refused: capture=output-unavailable";
            output = found.name;
        }
        phase = "capturing";
        action = name;
        return launch(name, output, skipDelay);
    }

    function windowsRead(asked, job, state) {
        if (asked !== windowsAsked || !windowDeadline.running || activeJob !== job) return;
        windowDeadline.stop();
        if (!state.ok) {
            console.error("capture: " + state.error);
            windowsUnread();
            return;
        }
        job.focusAddress = restoreTarget(state.clients, state.monitors);
        holdFreeze(job, job.freezeCursor, {
            windows: offersWindows(job.actionName) ? windowRectangles(state.clients, state.monitors) : [],
            outputs: outputRectangles(state.monitors)
        });
    }

    // Whether the selection NAME offers window boxes, which need Hyprland's
    // reply.
    function offersWindows(name) { return name === "screenshot-window" || name === "record-window" || ((name === "screenshot-area" || name === "record") && shell.settings.smart); }

    // The Capture options window, which a press in it closes, so no
    // selection offers it or gives it the keyboard back. It is the shell's
    // app-id, `org.vgs.shell`, titled with this plugin's name, as the window
    // host titles it.
    function optionsWindow(client) { return client.class === "org.vgs.shell" && client.title === shell.manifest.name; }

    // The window a selection gives the keyboard back to, from one reply: the
    // one Hyprland focused last among the windows the focused monitor draws,
    // the options window left out. Hyprland's focus history spans every
    // workspace, so a monitor that draws no other window, such as an empty
    // workspace, gets none, and a restore never moves to another workspace.
    // A client's address carries the `0x` a restore drops.
    function restoreTarget(clients, monitors) {
        const focused = monitors.filter(monitor => monitor.focused === true);
        const shown = clients.filter(client => client.mapped && !client.hidden && !optionsWindow(client) && client.focusHistoryID >= 0 && shell.compositor.onScreen(client, focused)).sort((a, b) => a.focusHistoryID - b.focusHistoryID);
        return shown.length === 0 ? "" : shown[0].address.replace(/^0x/, "");
    }

    // A selection that offers window boxes cannot start without Hyprland's
    // reply; any other starts with no window to give the keyboard back to.
    function windowsUnread() {
        windowsAsked += 1;
        const job = activeJob;
        if (job === null) return;
        if (!offersWindows(job.actionName)) {
            holdFreeze(job, job.freezeCursor, { windows: [], outputs: outputRectangles(outputs) });
            return;
        }
        job.write("freeze-refused Window information could not be read\n");
    }

    function windowRectangles(clients, monitors) {
        return clients.filter(window => window.mapped && !window.hidden && !optionsWindow(window) && shell.compositor.onScreen(window, monitors) && window.size[0] > 0 && window.size[1] > 0).map(window => ({ x: window.at[0], y: window.at[1], width: window.size[0], height: window.size[1], address: window.address, focus: window.focusHistoryID }));
    }

    function outputRectangles(monitors) {
        return monitors === null ? [] : monitors.filter(output => !output.disabled).map(output => ({ name: output.name, x: output.x, y: output.y, width: output.width, height: output.height, scale: output.scale, transform: output.transform }));
    }

    function launch(name, output, skipDelay) {
        const s = shell.settings;
        const request = { action: name, output: output, folder: s.folder, recordFolder: s.recordFolder, audio: s.audio, smart: s.smart, delay: s.delay, cursor: s.cursor, processing: s.processing,
            quality: s.quality, frameRate: s.frameRate, codec: s.codec, constantFrameRate: s.constantFrameRate, recordCursor: s.recordCursor, audioSources: s.audioSources, webcam: s.webcam, webcamDevice: s.webcamDevice,
            postProcess: s.postProcess, ocrLanguages: s.ocrLanguages, editor: s.editor, viewer: s.viewer, player: s.player, stateDir: Paths.stateDir, outputs: outputRectangles(outputs) };
        if (skipDelay) request.delay = 0;
        const job = workerComponent.createObject(root, { actionName: name, command: ["python3", helperPath, JSON.stringify(request)] });
        if (job === null) {
            phase = "idle";
            action = "";
            notice("Capture failed", "VGS could not start the capture tool. Try again.");
            publish();
            return "refused: capture=worker-unavailable";
        }
        // A list crosses createObject's initial properties as something
        // else, so the job takes it after creation.
        job.outputNames = request.outputs.map(item => item.name);
        jobs = jobs.concat([job]);
        activeJob = job;
        job.armed = true;
        job.running = true;
        publish();
        return "ok";
    }

    // The first share request that opens while a Picker recording waits is
    // its recorder's own; one that opened before the job is another app's.
    // A job claims one request, so it takes at most one hand-off.
    function claimShare(id) {
        const job = activeJob;
        if (job !== null && job.actionName === "record-portal" && phase === "capturing" && job.shareId === "") job.shareId = id;
    }

    // A Picker recording whose recorder has not started takes a screen the
    // user picks in its own request, and records that output with
    // gpu-screen-recorder's own capture, as Display mode does: the portal
    // tags a 90 or 270 degree output's upright frame as turned (VGS-2242).
    // The name is judged against the outputs the worker launched with, the
    // ones it accepts, so a newer monitor goes through the portal as
    // before, and only a known name reaches the line-framed stdin.
    function handOff(id, output) {
        const job = activeJob;
        if (job === null || job.shareId !== id || phase !== "capturing" || job.outputNames.indexOf(output) < 0) return false;
        job.write("picked-output " + output + "\n");
        return true;
    }

    function finishAction(job) {
        thaw(job);
        if (activeJob !== job) return;
        // Every end of the job, before or without portal-released, cancels
        // the request it holds.
        if (job.shareId !== "") shareSession.cancelHandOff(job.shareId);
        activeJob = null;
        clearCountdown();
        phase = "idle";
        action = "";
    }

    function restoreFocus(job) {
        const address = job.focusAddress;
        job.focusAddress = "";
        if (address !== "" && Hyprland.toplevels.values.some(t => t.address === address) && (Hyprland.activeToplevel === null || Hyprland.activeToplevel.address !== address)) shell.compositor.focusWindow("0x" + address);
    }

    // `frozen` carries the target snapshot and is the worker's only
    // selection-ready signal. The sole held view per output includes the
    // cursor when requested. The worker keeps the hold until its selected
    // PNG has been written, or it cancels.
    function freeze(job, cursor) {
        if (activeJob !== job) return;
        if (selections.indexOf(job.actionName) < 0) {
            holdFreeze(job, cursor, { windows: [], outputs: outputRectangles(outputs) });
            return;
        }
        // The worker asks only after its countdown leaves the screen.
        // One fresh compositor reply supplies boxes, outputs and focus
        // immediately before capture, not before the worker's delay.
        // Hyprland.toplevels can retain closed windows; readWindows owns
        // the j/clients and j/monitors batch (hyprland.md, Dispatch).
        job.freezeCursor = cursor;
        const asked = windowsAsked + 1;
        windowsAsked = asked;
        windowDeadline.restart();
        shell.compositor.readWindows(state => root.windowsRead(asked, job, state));
    }

    function holdFreeze(job, cursor, snapshot) {
        if (activeJob !== job) return;
        thaw(freezeJob);
        freezeJob = job;
        const done = answer => { if (root.freezeJob === job && answer === "ok") job.write("frozen " + JSON.stringify(snapshot) + "\n"); };
        const reply = shell.screencopy.freeze(done, { cursor: cursor });
        if (reply === "ok") return;
        freezeJob = null;
        job.write("freeze-refused " + reply + "\n");
    }

    // The worker owns this already-acquired PNG path and delegates the
    // write through its trusted capability holder (D010), not a sandbox.
    function crop(job, geometry, path) {
        if (activeJob !== job || freezeJob !== job) {
            job.write("crop-failed unheld\n");
            return;
        }
        const reply = shell.screencopy.crop(geometry, path, answer => {
            if (root.freezeJob !== job) return;
            job.write(answer === "ok" ? "cropped\n" : "crop-failed " + answer.slice("failed: crop=".length) + "\n");
        });
        if (reply !== "ok") job.write("crop-failed " + reply.slice("refused: crop=".length) + "\n");
    }

    function thaw(job) {
        if (job === null) return;
        if (activeJob === job) {
            windowDeadline.stop();
            windowsAsked += 1;
        }
        if (freezeJob !== job) return;
        freezeJob = null;
        const reply = shell.screencopy.thaw();
        if (reply !== "ok") console.error("capture: thaw " + reply);
    }

    function clearCountdown() {
        remaining = 0;
    }

    function accept(job, line) {
        let event;
        try { event = JSON.parse(line); } catch (error) { notice("Capture failed", "The capture tool returned an invalid answer. Try again."); return; }
        switch (event.event) {
        case "selection-ended":
            restoreFocus(job);
            break;
        case "freeze":
            freeze(job, event.cursor === true);
            break;
        case "crop":
            crop(job, event.geometry, event.path);
            break;
        case "thaw":
            thaw(job);
            break;
        case "portal-released":
            if (job.shareId !== "") shareSession.cancelHandOff(job.shareId);
            break;
        case "countdown":
            clearCountdown();
            remaining = event.remaining;
            if (remaining > 0) {
                phase = "delaying";
            } else {
                phase = "capturing";
                // The widget's "Capture in Ns" leaves the bar before the
                // worker takes the frame.
                Qt.callLater(() => Qt.callLater(() => { if (root.activeJob === job) job.write("countdown-hidden\n"); }));
            }
            break;
        case "recording":
            phase = "recording";
            lastPath = event.path;
            break;
        case "stopped":
            // Keep this action until its clipboard delivery, so an older
            // recording cannot replace the next capture's clipboard.
            lastPath = event.path;
            phase = "stopping";
            break;
        case "saved":
            job.terminalEvent = event.event;
            lastPath = event.path;
            notify(noticeRequest(job, event), event.actions);
            finishAction(job);
            break;
        case "copied":
            job.terminalEvent = event.event;
            notify(noticeRequest(job, event), []);
            finishAction(job);
            break;
        case "cancelled":
            job.terminalEvent = event.event;
            finishAction(job);
            break;
        case "error":
            job.terminalEvent = event.event;
            errorNotice(event);
            finishAction(job);
            break;
        default:
            notice("Capture failed", "The capture tool returned an unknown answer. Try again.");
        }
        publish();
    }

    function notice(title, message, log) {
        const body = String(message).slice(0, 200) + (log ? "\n" + PageReference.fileReference("Log of the recording", log) : "");
        const reply = shell.notify.send({ title: title, message: body, tone: "danger", icon: "camera" });
        if (reply !== "ok") console.error("capture: notice " + reply);
    }

    function errorNotice(event) {
        // Only the helper's classified, user-facing messages are suitable
        // for the notification. Raw tool output may contain captured text.
        const known = ["timeout", "no-targets", "invalid-delay", "invalid-processing", "invalid-languages",
            "language-data-unavailable", "camera-unavailable", "audio-unavailable", "invalid-frame-rate",
            "freeze", "selection", "crop", "clipboard", "text", "recording", "display", "folder", "screenshot", "tool"];
        notice(event.reason === "language-data-unavailable" ? "Text capture unavailable" : "Capture failed",
            known.includes(event.reason) ? event.message : "VGS could not finish the capture. It could not tell why. Try again.", event.log);
    }

    // The sender gets labels and hints. Only this run retains the worker's
    // action arguments. A failed post-process keeps the recording as recorded.
    function noticeRequest(job, event) {
        const recording = isRecord(job.actionName);
        const text = job.actionName === "text";
        let title = text ? "Text copied" : "Screenshot copied";
        let message = "";
        let image = "";
        if (event.event === "saved") {
            title = recording ? "Recording saved" : "Screenshot saved";
            message = event.path;
            message = message.slice(0, 200);
            image = recording ? event.thumbnail : event.path;
            if (recording && event.processing === "failed") {
                message = "Recording cleanup failed. The original recording is saved. Open it to check the result."
                    + (event.log ? "\n" + PageReference.fileReference("Log of the recording", event.log) : "");
            }
        }
        const hints = { "x-vgs-icon": "camera", "x-vgs-tone": "success" };
        if (image !== "") hints["image-path"] = image;
        const reference = PageReference.parse(message);
        if (reference.page !== "") hints["x-vgs-page"] = reference.reference;
        return { title: title, message: reference.text, hints: hints,
            actions: (event.actions || []).map(action => ({ id: action.id, label: action.label })) };
    }

    // Every persistent sender counts toward the same limit, including a
    // copied capture with no actions. The oldest sender closes first.
    function notify(request, actions) {
        // A list crosses createObject's initial properties as something
        // else, so the run takes its lists after creation.
        const run = noticeComponent.createObject(root);
        if (run === null) {
            console.error("capture: notice=unsent cause=process");
            return;
        }
        run.actions = actions;
        run.request = request;
        run.command = ["python3", helperPath, "--owned", "15", String(Quickshell.processId), "python3", helperPath, "--notify"];
        if (notices.length >= noticesMax) {
            closeNotice(notices[0]);
            notices = notices.slice(1);
        }
        notices = notices.concat([run]);
        run.running = true;
    }

    function closeNotice(run) {
        run.closing = true;
        if (run.running && run.requestSent) run.write("close\n");
    }

    // Cleanup addresses the server that accepted this id. A replacement
    // server may reuse the same numeric id for an unrelated notification.
    function closeKnownNotice(run) {
        if (run.noticeId === 0 || run.serverOwner === "") return;
        Quickshell.execDetached(["gdbus", "call", "--session", "--dest", run.serverOwner, "--object-path", "/org/freedesktop/Notifications",
            "--method", "org.freedesktop.Notifications.CloseNotification", String(run.noticeId)]);
        run.noticeId = 0;
        run.serverOwner = "";
    }

    // Only the live sender can invoke one of this run's saved actions.
    function noticeLine(run, line) {
        let event;
        try { event = JSON.parse(line); } catch (error) {
            console.warn("capture: notice=invalid-answer");
            closeNotice(run);
            return;
        }
        if (event === null || typeof event !== "object" || Array.isArray(event)) {
            console.warn("capture: notice=invalid-answer");
            closeNotice(run);
            return;
        }
        if (event.event === "ready" && typeof event.owner === "string" && event.owner.length > 0
                && Number.isInteger(event.id) && event.id > 0 && event.id <= 4294967295 && run.noticeId === 0) {
            run.serverOwner = event.owner;
            run.noticeId = event.id;
            if (run.closing) run.write("close\n");
        } else if (event.event === "action" && typeof event.id === "string" && run.noticeId !== 0 && !run.closing) {
            const action = run.actions.find(item => item.id === event.id);
            if (action === undefined) return;
            const reply = action.id === "show" ? shell.tui.showInFolder(action.file) : shell.run.detached(action.argv);
            if (reply !== "ok") console.error("capture: action=" + action.id + " " + reply);
        } else if (event.event === "closed" && Number.isInteger(event.reason) && event.reason >= 0 && event.reason <= 4294967295) {
            run.closing = true;
            run.noticeId = 0;
            run.serverOwner = "";
        } else if (event.event === "error" && typeof event.operation === "string" && typeof event.message === "string") {
            console.info("capture: notice=unsent operation=" + event.operation + " " + event.message.replace(/\s+/g, " ").slice(0, 200));
            closeNotice(run);
        } else {
            console.warn("capture: notice=invalid-answer");
            closeNotice(run);
        }
    }

    // A run ended: COMPLETION is its exit, null when it did not start. With
    // no notification server on the bus the sender fails, and the capture
    // stands without its notification.
    function noticeEnded(run, completion, complaint) {
        run.closing = true;
        closeKnownNotice(run);
        notices = notices.filter(item => item !== run);
        if (completion === null || completion.code !== 0 || completion.status !== 0)
            console.info("capture: notice=unsent exit=" + JSON.stringify(completion) + " " + complaint.trim().replace(/\s+/g, " ").slice(0, 200));
        Qt.callLater(() => run.destroy());
    }

    // Quickshell kills a destroyed service's runs with SIGKILL, which
    // closes no notification, so its buttons would stay and do nothing:
    // each waiting notification closes on the server first.
    Component.onDestruction: {
        for (const run of notices) closeKnownNotice(run);
    }

    // SplitParser delivers newline-delimited stderr as it arrives, before
    // a foreground clipboard provider releases this job.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/SplitParser/
    function workerError(line) {
        if (line.startsWith("capture: recorder-log-move-failed ")) console.error(line);
    }

    function finished(job, completion) {
        thaw(job);
        restoreFocus(job);
        if (job.terminalEvent === "") notice("Capture failed", completion === null
            ? "VGS could not start the capture tool. Try again."
            : "The capture tool stopped without explaining why. Try again.");
        else if ((job.terminalEvent === "saved" || job.terminalEvent === "copied")
                && (completion === null || completion.code !== 0 || completion.status !== 0)) {
            console.error("capture: clipboard exit=" + JSON.stringify(completion));
            notice("Capture failed", job.terminalEvent === "saved"
                ? "The file is saved. VGS could not keep it on the clipboard. Open the file from its folder."
                : "VGS could not keep the capture on the clipboard. Try the capture again.");
        }
        finishAction(job);
        jobs = jobs.filter(item => item !== job);
        publish();
        job.destroy();
    }

    // The helper execs into the foreground clipboard provider after delivery.
    // The same Process owns it until replacement or service destruction.
    Component {
        id: workerComponent
        Process {
            id: worker
            property string actionName: ""
            property string focusAddress: ""
            property bool freezeCursor: false
            property bool armed: false
            property string terminalEvent: ""
            // The share request its recorder opened, "" before one opens.
            property string shareId: ""
            // The outputs the worker launched with.
            property var outputNames: []
            property var completion: null
            stdinEnabled: true
            stdout: SplitParser { onRead: line => root.accept(worker, line) }
            stderr: SplitParser { onRead: line => root.workerError(line) }
            onExited: (code, status) => { completion = { code: code, status: status }; }
            // The pinned engine's src/io/process.cpp ends both parser streams
            // before runningChanged; a failed start emits only runningChanged.
            onRunningChanged: if (!running && armed) root.finished(worker, completion)
        }
    }

    Component {
        id: noticeComponent
        Process {
            id: run
            property var actions: []
            property var request: null
            property double noticeId: 0
            property string serverOwner: ""
            property bool closing: false
            property bool requestSent: false
            property var completion: null
            stdinEnabled: true
            stdout: SplitParser { onRead: line => root.noticeLine(run, line) }
            stderr: StdioCollector { id: complaint }
            onStarted: {
                write(JSON.stringify(request) + "\n");
                requestSent = true;
                if (closing) write("close\n");
            }
            onExited: (code, status) => { completion = { code: code, status: status }; }
            onRunningChanged: if (!running) root.noticeEnded(run, completion, complaint.text)
            // An evicted sender can still be completing its bounded close
            // when the service is destroyed, after it left notices.
            Component.onDestruction: root.closeKnownNotice(run)
        }
    }

    Process {
        id: prober
        property bool again: false
        stdout: SplitParser { onRead: line => root.probed(line) }
        onRunningChanged: if (!running && again) { again = false; root.probe(); }
    }

    Timer {
        id: windowDeadline
        // Hyprland's reply gets as long as the worker's CAPTURE_TIMEOUT
        // gives one tool.
        interval: 10000
        onTriggered: root.windowsUnread()
    }
}
