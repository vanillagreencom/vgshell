import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// The service owns one pending portal request. A closed surface cancels it.
// The caller consumes a completed answer once and cancels on its own timeout.
// It also sets xdph up to call the VGS picker, with no step from the user
// (D075): a probe reads whether the portal runs with the picker, and a
// configure writes it and restarts the portal while no share runs.
Item {
    id: root
    property var shell: null
    property bool registered: false
    // null, or the request in its phase: pending while the user picks;
    // filling until the display guard answers, selected with the choice
    // the picker reads next, handed while a
    // Picker recording records the chosen screen itself, the picker kept
    // waiting until the service cancels it.
    property var session: null
    // Set by the service: handOff(id, output) takes a screen choice of
    // request ID for its waiting Picker recording, true when it took it.
    property var handOff: null
    // A request opened: the service binds it to a Picker recording that
    // waits for its own.
    signal begun(string requestId)
    // Whether the probe that runs, and the one queued behind it, may go on
    // to a configure: a share-begin's probe only reads.
    property bool setUpAfterProbe: false
    property bool probeAgain: false
    property bool setUpAgain: false
    // The one Cast attempt observed. Its phase: preparing until the portal,
    // and for Extend the display, are ready; watching for the picker's
    // choice and its stream; verifying the portal behind the open stream;
    // verified; withdrawn once nothing can prove the source again.
    // An Extend attempt owns the display lease until it ends. Before its
    // stream opens, a doubt ends it. After that, a doubt only takes the
    // proof: the consumer hears a null source, which stops at lock, and the
    // attempt keeps the lease. It then ends when the stream or PipeWire is
    // gone, when Core ends the lease, or when the observation is released.
    // The consumer releases it at each stop, and Core when either plugin
    // leaves. A Mirror or Fill attempt ends with its proof.
    property var sourceAttempt: null
    property var queuedSourceProbe: null
    property var sourceCandidates: []
    property var boundSourceNodes: []
    readonly property bool sourceObserving: sourceAttempt !== null
    readonly property bool locked: shell?.session.locked === true
    onLockedChanged: if (locked) recheckSource()
    // xdph v1.4.1, Screencopy.cpp passes "xdph-streaming-" to
    // pw_stream_new. PipeWire 1.4.0, stream.c exposes it as media.name.
    // PwNode only exposes properties after binding. Keep registry order
    // separate from the later reads of those properties.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.Pipewire/PwNode/
    readonly property var sourceReadings: sourceCandidates.map(candidate => {
        const node = candidate.node;
        const ready = node?.ready === true;
        const name = ready ? node.properties?.["media.name"] : undefined;
        return { candidate: candidate, ready: ready,
            share: typeof name === "string" && name.startsWith("xdph-streaming-") };
    })
    PwObjectTracker { objects: root.boundSourceNodes }
    Connections {
        target: root.sourceObserving ? Pipewire.nodes : null
        function onValuesChanged() { root.readSourceRegistry(); }
    }
    Connections {
        target: root.sourceObserving ? Pipewire : null
        function onReadyChanged() {
            if (!Pipewire.ready) root.endSourceAttempt(root.sourceAttempt, true);
        }
    }
    onSourceReadingsChanged: inspectSourceReadings()
    // An app waits on the picker's answer.
    readonly property bool pending: session !== null && session.phase === "pending"
    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property var toolsMissing: ["systemctl", "busctl"].filter(tool => missing.indexOf(tool) >= 0)
    readonly property bool pageViewed: shell !== null && shell.status.viewed
    // shellDir is the root configuration, independent of plugin snapshots.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/Quickshell
    readonly property string pickerPath: Quickshell.shellDir + "/../bin/vgshell-share-picker"
    // Quickshell 0.3.1 clearEnvironment passes only the named values, and a
    // null one as the shell has it. PipeWire's pair reaches pw-dump, which
    // the configure reads for a running share.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
    readonly property var pickerEnvironment: ({ HOME: null, XDG_CONFIG_HOME: null, XDG_RUNTIME_DIR: null, DBUS_SESSION_BUS_ADDRESS: null,
        PIPEWIRE_RUNTIME_DIR: null, PIPEWIRE_REMOTE: null, PATH: null, VGS_TEST_RUN: null })
    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.ipc.handle("share-begin", arg => root.begin(arg));
        shell.ipc.handle("share-result", arg => root.result(JSON.parse(arg).id));
        shell.ipc.handle("share-cancel", arg => root.cancel(JSON.parse(arg).id));
        shell.ipc.handle("share-close", arg => root.pending ? root.cancel(JSON.parse(arg).id, false, "cancelled") : "ok");
        shell.ipc.handle("share-choice", arg => root.choose(arg));
        shell.shareSource.register((ready, report, fill, extend, ended) => root.observeSource(ready, report, fill, extend, ended));
        check(true);
    }
    onMissingChanged: if (registered) check(true)
    // Opening Capture's Settings page tries a setup that did not finish again.
    onPageViewedChanged: if (registered && pageViewed) check(true)

    // Probes, then sets up when SETUP is true and the probe reads Needed. A
    // request during a probe queues one more; a configure in flight reads
    // everything afresh and publishes its own result, so it takes none.
    function check(setUp) {
        if (configurer.running) return;
        if (setup.running) {
            probeAgain = true;
            setUpAgain = setUpAgain || setUp;
            return;
        }
        setUpAfterProbe = setUp;
        setup.sourceProbe = queuedSourceProbe;
        queuedSourceProbe = null;
        setup.running = true;
    }

    function publish(value) { root.shell.status.set("sharing", value); }

    // Extend alone passes ENDED. It hears its end there, once, with a cause
    // or "", and in READY and REPORT only a start and a source.
    function observeSource(ready, report, fill, extend, ended) {
        // Pipewire.ready means the initial registry sync completed.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.Pipewire/Pipewire/
        if (sourceAttempt !== null || session !== null || configurer.running
                || toolsMissing.length > 0 || !Pipewire.ready) return null;
        const attempt = { phase: "preparing", ready: ready, report: report, ended: ended, baseline: [],
            epoch: "", request: null, choice: null, stream: null, published: null,
            fill: fill, releaseMode: null, filled: false, extendOutput: "" };
        sourceCandidates = [];
        sourceAttempt = attempt;
        // Two picker probe commands, each with the picker executable's
        // three-second deadline. A failed spawn also releases the start.
        sourceDeadline.interval = extend ? 120000 : 6000;
        sourceDeadline.restart();
        if (extend) {
            // Create the display before Cast asks for the picker. A failed
            // reservation cannot fall through to a physical screen.
            attempt.releaseMode = extend((state, value) => {
                if (sourceAttempt !== attempt) return;
                if (state !== "active") return endSourceAttempt(attempt, true, state === "revoked" ? value : "");
                attempt.extendOutput = value;
                sourceDeadline.interval = 6000;
                sourceDeadline.restart();
                probeSource(attempt);
            });
            if (attempt.releaseMode === null) {
                endSourceAttempt(attempt, false);
                return null;
            }
        } else probeSource(attempt);
        return () => {
            root.endSourceAttempt(attempt, false);
            // A competing picker can revoke proof before Stop. The first
            // request still belongs to this attempt until it ends or is
            // handed to a recording. A reused id cannot cancel a later one.
            if (root.session?.request === attempt.request && root.session.phase !== "handed")
                root.cancel(attempt.request.id);
        };
    }

    function endSourceAttempt(attempt, notify, cause) {
        if (attempt === null || sourceAttempt !== attempt) return;
        sourceAttempt = null;
        sourceDeadline.stop();
        epochCheck.stop();
        if (queuedSourceProbe === attempt) queuedSourceProbe = null;
        // A stream change can end the attempt inside sourceReadingsChanged.
        // Clear its inputs after that binding has returned.
        Qt.callLater(root.bindSourceNodes);
        if (attempt.releaseMode !== null) {
            if (session?.request === attempt.request && session.phase === "selected")
                session = { phase: "filling", request: session.request, choice: session.choice };
            attempt.releaseMode();
        }
        if (!notify) return;
        if (attempt.ended !== null) return attempt.ended(cause || "");
        if (attempt.phase === "preparing") attempt.ready("");
        attempt.report(null, false);
    }

    // The proof is gone: `verifying` while a later probe can restore it,
    // else `withdrawn`. The rule at sourceAttempt says who ends with it.
    function loseProof(attempt, phase, cause) {
        const opened = attempt.phase !== "preparing" && attempt.phase !== "watching";
        if (attempt.ended === null || !opened) return endSourceAttempt(attempt, true, cause);
        if (attempt.phase === "withdrawn") return;
        attempt.phase = phase;
        sourceDeadline.stop();
        if (phase === "verifying") epochCheck.restart();
        else {
            epochCheck.stop();
            if (queuedSourceProbe === attempt) queuedSourceProbe = null;
            Qt.callLater(root.bindSourceNodes);
        }
        publishSource(attempt, null);
    }

    // The consumer can end the attempt inside its report, so this comes last.
    function publishSource(attempt, choice) {
        if (attempt.published === choice) return;
        attempt.published = choice;
        attempt.report(choice, attempt.filled);
    }

    function probeSource(attempt) {
        queuedSourceProbe = attempt;
        check(false);
    }

    function recheckSource() {
        const attempt = sourceAttempt;
        if ((attempt?.phase !== "verified" && attempt?.phase !== "verifying") || setup.sourceProbe === attempt || queuedSourceProbe === attempt) return;
        epochCheck.stop();
        sourceDeadline.interval = 6000;
        sourceDeadline.restart();
        probeSource(attempt);
    }

    function receiveSourceProbe(attempt, report) {
        if (attempt === null || sourceAttempt !== attempt) return;
        const epoch = report?.state === "ready" && typeof report.epoch === "string" ? report.epoch : "";
        if (epoch === "" || !Pipewire.ready) return loseProof(attempt, "verifying");
        if (attempt.phase === "preparing") {
            if (session !== null) return endSourceAttempt(attempt, true);
            attempt.epoch = epoch;
            attempt.baseline = Array.from(Pipewire.nodes.values);
            attempt.phase = "watching";
            // bin/vgshell-share-picker PICKER_TIMEOUT bounds a fresh choice.
            sourceDeadline.interval = 120000;
            sourceDeadline.restart();
            attempt.ready(attempt.extendOutput);
        } else if (attempt.phase === "verifying" || attempt.phase === "verified") {
            if (epoch !== attempt.epoch) return loseProof(attempt, "withdrawn");
            attempt.phase = "verified";
            sourceDeadline.stop();
            epochCheck.restart();
            inspectSourceReadings();
        }
    }

    function readSourceRegistry() {
        const attempt = sourceAttempt;
        if (attempt === null || attempt.phase === "preparing") return;
        const nodes = Pipewire.nodes.values;
        if (attempt.stream !== null && !nodes.includes(attempt.stream)) return endSourceAttempt(attempt, true);
        if (attempt.phase === "withdrawn") return;
        // A node that left unread could have been a second stream.
        const gone = sourceReadings.some(row => !nodes.includes(row.candidate.node)
            && (!row.ready || row.share));
        if (gone) return loseProof(attempt, "withdrawn");
        const remaining = sourceCandidates.filter(candidate => nodes.includes(candidate.node));
        for (const node of nodes) {
            if (node !== null && node.audio === null && !attempt.baseline.includes(node)
                    && !remaining.some(candidate => candidate.node === node))
                remaining.push({ node: node, choice: attempt.choice });
        }
        if (remaining.length === sourceCandidates.length
                && remaining.every((candidate, index) => candidate === sourceCandidates[index])) return;
        sourceCandidates = remaining;
        // Rebinding inside the PipeWire removal dispatch can invalidate its registry.
        Qt.callLater(root.bindSourceNodes);
    }

    function bindSourceNodes() {
        if (sourceAttempt === null || sourceAttempt.phase === "withdrawn") sourceCandidates = [];
        boundSourceNodes = sourceCandidates.map(candidate => candidate.node);
    }

    function inspectSourceReadings() {
        const attempt = sourceAttempt;
        if (attempt === null || attempt.phase === "preparing" || attempt.phase === "withdrawn") return;
        const streams = sourceReadings.filter(row => row.share);
        if (streams.length > 1) return loseProof(attempt, "withdrawn");
        const stream = streams.length === 1 ? streams[0].candidate : null;
        if (attempt.stream !== null && (stream === null || stream.node !== attempt.stream))
            return loseProof(attempt, "withdrawn");
        if (stream === null) return;
        if (stream.choice === null) return endSourceAttempt(attempt, true);
        if (attempt.phase === "watching") {
            attempt.stream = stream.node;
            attempt.phase = "verifying";
            probeSource(attempt);
        }
        publishSource(attempt, attempt.phase === "verified" && sourceReadings.every(row => row.ready)
            ? stream.choice : null);
    }

    Timer { id: sourceDeadline; onTriggered: root.loseProof(root.sourceAttempt, "verifying", "timeout") }
    // A restarted portal can leave the original node visible. Check the
    // owner again at lock and at most once per ten seconds while sharing.
    Timer { id: epochCheck; interval: 10000; onTriggered: root.recheckSource() }

    // The user's Off: xdph goes back to its own picker, since no capture
    // service answers the VGS one. Detached, as the service ends now
    // (turnedOff, .agents/skills/vgs-plugin/references/api.md § Kinds); a
    // reload, a rescan or a shell exit keeps the picker. The release owns
    // its outcome from here: it waits out a share and tells the user itself
    // when the portal cannot let the picker go (bin/vgshell-share-picker).
    function turnedOff() {
        if (shell === null) return;
        const reply = shell.run.detached([pickerPath, "--release"]);
        if (reply !== "ok") console.error("capture: share-release " + reply);
    }

    function begin(arg) {
        const request = JSON.parse(arg);
        if (typeof request.id !== "string" || request.id === "" || !Array.isArray(request.windows) || typeof request.remember !== "boolean") return "refused: share=request";
        const attempt = sourceAttempt;
        const busy = session !== null;
        if (attempt !== null) {
            if (attempt.phase === "preparing" || attempt.request !== null || session !== null)
                loseProof(attempt, "withdrawn");
            else attempt.request = request;
        }
        if (busy) return "refused: share=busy";
        // A later portal start can activate a previously needed setup. This
        // probe only reads: a restart now would end the request.
        check(false);
        session = { phase: "pending", request: request };
        deadline.restart();
        // The window keeps the size it mapped at (AppWindow), so the
        // picker never takes over the open Capture options' window: it
        // goes, and the picker maps a window of its own size.
        shell.surfaces.hide("window");
        const preferred = sourceAttempt?.request === request ? sourceAttempt.extendOutput : "";
        const reply = shell.surfaces.summon("window", JSON.stringify(Object.assign({}, request, { preferred: preferred })));
        if (reply !== "ok") { deadline.stop(); session = null; return reply; }
        begun(request.id);
        return "ok";
    }

    function result(id) {
        if (session === null || session.request.id !== id) return "cancelled";
        if (session.phase === "pending" || session.phase === "handed" || session.phase === "filling") return "pending";
        const answer = session.phase === "selected" ? JSON.stringify({ choice: session.choice }) : "cancelled";
        const attempt = sourceAttempt;
        if (attempt?.request === session.request && session.phase === "selected") {
            const choice = session.choice;
            if (choice?.type === "screen" && typeof choice.output === "string" && choice.output !== "")
                attempt.choice = { type: "screen", output: choice.output };
            else if (choice?.type === "window" || choice?.type === "region")
                attempt.choice = { type: choice.type };
            else endSourceAttempt(attempt, true);
            if (attempt.choice !== null && attempt.fill) attempt.report(null, attempt.filled);
        }
        session = null;
        deadline.stop();
        return answer;
    }

    // CAUSE is "cancelled" when the user closed the picker.
    function cancel(id, hideSurface, cause) {
        if (session === null || session.request.id !== id) return "ok";
        const request = session.request;
        session = null;
        deadline.stop();
        if (sourceAttempt?.request === request) endSourceAttempt(sourceAttempt, true, cause);
        // A close or replacement already owns the window's visibility.
        if (hideSurface !== false) shell.surfaces.hide("window");
        return "ok";
    }

    Timer { id: deadline; interval: 300000; onTriggered: if (root.session !== null) root.cancel(root.session.request.id) }

    // xdph opens its stream only after this answer. A second picker, a
    // timeout or a lost node can revoke the attempt while the mode changes.
    // Keep that answer pending until the guard confirms rollback too.
    function fillScreen(attempt, answer) {
        session = { phase: "filling", request: session.request, choice: answer.choice };
        attempt.releaseMode = attempt.fill(answer.choice.output, state => {
            if (state === "active" && sourceAttempt !== attempt) return;
            if (state !== "active") {
                attempt.releaseMode = null;
                if (attempt.choice !== null && attempt.filled) return endSourceAttempt(attempt, true);
            }
            if (session?.request !== attempt.request) return;
            attempt.filled = state === "active";
            session = { phase: "selected", request: session.request, choice: answer.choice };
        });
        if (attempt.releaseMode === null)
            session = { phase: "selected", request: session.request, choice: answer.choice };
    }

    function choose(arg) {
        const answer = JSON.parse(arg);
        if (session === null || session.phase !== "pending" || session.request.id !== answer.id) return "refused: share=request-ended";
        const attempt = sourceAttempt;
        const extending = attempt?.request === session.request && attempt.extendOutput !== "";
        if (extending
                && (answer.choice?.type !== "screen" || answer.choice.output !== attempt.extendOutput)) {
            cancel(answer.id);
            return "refused: share=wrong-output";
        }
        // The executable owns the xdph grammar and validates this typed choice.
        const handed = !extending && answer.choice !== null && typeof answer.choice === "object"
            && answer.choice.type === "screen" && handOff(answer.id, answer.choice.output);
        if (handed) session = { phase: "handed", request: session.request };
        else if (attempt?.request === session.request && attempt.fill && answer.choice?.type === "screen")
            fillScreen(attempt, answer);
        else session = { phase: "selected", request: session.request, choice: answer.choice };
        shell.surfaces.hide("window");
        return "ok";
    }

    // The service calls it once its Picker recording no longer needs
    // request ID: the picker answers cancelled, so xdph starts no stream.
    // The window was hidden at the choice and may show the options since.
    function cancelHandOff(id) {
        if (session !== null && session.request.id === id && session.phase === "handed") cancel(id, false);
    }

    Process {
        id: setup
        property var sourceProbe: null
        command: [root.pickerPath, sourceProbe === null ? "--probe" : "--probe-epoch"]
        clearEnvironment: true
        environment: root.pickerEnvironment
        stderr: StdioCollector { id: setupError }
        stdout: StdioCollector { id: setupResult }
        onExited: (code, status) => {
            let report = null;
            if (code === 0 && status === 0) {
                try { report = JSON.parse(setupResult.text); }
                catch (error) { console.error("capture: share-probe invalid-result"); }
            }
            const attempt = sourceProbe;
            sourceProbe = null;
            const ready = report?.state === "ready";
            if (code !== 0 || status !== 0) console.error("capture: share-probe " + setupError.text.trim());
            if (ready) {
                retry.stop();
                root.publish({ tone: "ok", text: "Ready" });
            } else if (root.setUpAfterProbe && root.toolsMissing.length > 0) {
                // Without them the configure cannot tell when the portal
                // took the picker, and would restart it at each check.
                root.publish({ tone: "warning", text: "Not set up", hint: "Setup needs " + root.toolsMissing.join(" and ") + " from systemd." });
            } else if (root.setUpAfterProbe && root.session === null && root.sourceAttempt === null) {
                // The configure reads everything afresh, so it answers a
                // request queued behind this probe too.
                root.probeAgain = false;
                root.setUpAgain = false;
                configurer.running = true;
                return;
            } else if (root.setUpAfterProbe) {
                // A request of VGS's own is open: try once it can end.
                retry.restart();
            }
            root.receiveSourceProbe(attempt, report);
            if (root.probeAgain) {
                const setUp = root.setUpAgain;
                root.probeAgain = false;
                root.setUpAgain = false;
                root.check(setUp);
            }
        }
    }

    // Exit statuses are bin/vgshell-share-picker's: 73 a config folder VGS
    // cannot use, its sentence and step on stdout; 75 the picker written
    // but the portal not restarted; 76 the restart waiting on a share.
    Process {
        id: configurer
        command: [root.pickerPath, "--configure"]
        clearEnvironment: true
        environment: root.pickerEnvironment
        stderr: StdioCollector { id: configureError }
        stdout: StdioCollector { id: configureSaid }
        onExited: (code, status) => {
            // The status shows each outcome the picker names; only another
            // end is an error, which the log keeps with its keyed cause.
            const named = status === 0 && [0, 73, 75, 76].indexOf(code) >= 0;
            if (!named) console.error("capture: share-setup code=" + code + " " + configureError.text.trim());
            else if (code !== 0) console.info("capture: share-setup code=" + code + " " + configureError.text.trim());
            const again = "VGS tries again when you open this page.";
            if (status !== 0) root.publish({ tone: "danger", text: "Setup failed", hint: again });
            else if (code === 0) root.publish({ tone: "ok", text: "Ready" });
            else if (code === 76) root.publish({ tone: "info", text: "Waiting for the screen share to end", hint: "VGS sets up the picker once no app shares your screen." });
            else if (code === 75) root.publish({ tone: "warning", text: "Ready after you log in again", hint: "The screen sharing service did not restart. " + again });
            else if (code === 73) {
                const said = configureSaid.text.trim().split("\n");
                root.publish({ tone: "danger", text: said[0].slice(0, 200), hint: (said[1] || again).slice(0, 200) });
            } else root.publish({ tone: "danger", text: "Setup failed", hint: again });
            if (status === 0 && code === 76) retry.restart();
            else retry.stop();
        }
    }

    // While a share holds the restart, ask again each minute; each try is
    // one probe and one pw-dump, and ends with the setup.
    Timer { id: retry; interval: 60000; onTriggered: root.check(true) }
}
