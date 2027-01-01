pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Ui
import "Dispatch.js" as Dispatch

// The one place the shell dispatches to Hyprland. Dispatch.js builds every
// request in the session's syntax and refuses an argument that could break
// out of it; the request runs through hyprctl and its reply is judged by
// text: Hyprland answers a refused dispatcher with exit 0 and an error
// sentence, so exit status alone says nothing. One process drains a bounded
// queue of hyprctl argument lists, preserving each request until all of its
// completion signals land: a dispatch is `hyprctl dispatch <request>`, a
// window's place two dispatches in one `hyprctl --batch` from
// Dispatch.placeWindowRequest, and a keyboard layout switch, which is no
// dispatcher, its own argv from Dispatch.switchLayoutRequest.
// `reveal` brings an application's window into view; its decisions, and
// the Hyprland facts they rest on, are Dispatch.js's.
Singleton {
    id: root

    signal keyboardLayoutSwitched()

    // The argv running, or null, and the callback that takes its answer;
    // each waiting request as { argv, done }, in order.
    property var pending: null
    property var pendingDone: null
    // Whether the running request's caller judges a reply other than `ok`
    // itself, so it is not logged here.
    property bool pendingJudged: false
    property string reply: ""
    property var queue: []
    property var completion: null
    // One queue slot owns all phases of a panel-power request.
    property var pendingPower: null
    property var powerOffRecord: null
    readonly property bool displaysOff: powerOffRecord !== null && powerOffRecord.phase === "confirmed"
    property var inputSurfaces: []
    property var inputObservation: null
    // Quickshell 0.3.1 builds its desktop entry index on the first read of
    // DesktopEntries and hands the scan over by a queued call, so that read
    // returns an empty list (src/core/desktopentry.cpp). Read when the
    // singleton is built, the index is filled before an observation's reply.
    readonly property var desktopApplications: DesktopEntries.applications

    // v0.3.1 DesktopEntry.command is parsed argv; heuristicLookup searches the
    // complete index, including NoDisplay StartupWMClass (upstream
    // src/core/desktopentry.hpp:71 and desktopentry.cpp:447–463,582).
    function inputEntry(entry) {
        return entry === null ? null : { id: entry.id.replace(/\.desktop$/, "").toLowerCase(),
            startupClass: entry.startupClass.toLowerCase(), terminal: entry.categories.indexOf("TerminalEmulator") !== -1,
            command: Array.from(entry.command) };
    }

    property var inputExecutables: []
    property int inputExecutableEpoch: 0
    property var terminalObserver: null
    property var terminalWindows: new Map()
    property var terminalSharedOwners: new Set()
    property bool terminalReading: false

    // The registry and the startup clients reply can arrive in either order.
    // Keep only the one bit needed before the executable index is truncated.
    property var startupAway: null
    property var minimizeEnabled: null
    property bool minimizeStarted: false
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Hyprland/Hyprland/#usingLua
    readonly property bool canMinimize: Hyprland.usingLua
    onCanMinimizeChanged: checkStartupAway()
    onMinimizeEnabledChanged: checkStartupAway()

    function checkStartupAway() {
        if (!canMinimize || minimizeEnabled === null || startupAway === null) return;
        if (!minimizeEnabled && (minimizeStarted || startupAway))
            enqueueRequest(Dispatch.restoreAllRequest(), null);
        minimizeStarted = true;
    }

    function minimize(address) {
        return enqueueRequest(Dispatch.minimizeRequest(address, canMinimize), null);
    }

    function refreshInputExecutables() {
        ++inputExecutableEpoch;
        inputExecutables = [];
        executableClients.read(["hyprctl", "-j", "clients"], inputExecutableEpoch);
    }

    function watchTerminalPrograms(done, keptIds) {
        if (terminalObserver !== null) return null;
        terminalObserver = { done: done, keptIds: keptIds };
        trackTerminalWindows(inputExecutables);
        return () => {
            terminalObserver = null;
            terminalSettle.stop();
            terminalReading = false;
            terminalWindows.clear();
            terminalSharedOwners.clear();
        };
    }

    function trackTerminalWindows(clients) {
        if (terminalObserver === null) return;
        const seen = new Set();
        const shared = new Set();
        let changed = false;
        for (const client of clients) {
            if (seen.has(client.pid)) shared.add(client.pid);
            seen.add(client.pid);
            const prior = terminalWindows.get(client.address);
            if (prior && prior.pid === client.pid && prior.class === client.class) continue;
            if (!prior && terminalWindows.size >= Dispatch.INPUT_EXECUTABLE_LIMIT) continue;
            // The same lifecycle batch already read the executable for
            // input targeting. Lend only its basename to the dock, once per
            // window. A custom class can hide a terminal's desktop entry.
            const program = client.executable.split("/").pop();
            const entry = DesktopEntries.heuristicLookup(client.class);
            const terminal = entry !== null ? entry.categories.indexOf("TerminalEmulator") !== -1
                : desktopApplications.values.some(app => app.categories.indexOf("TerminalEmulator") !== -1
                    && app.command.length > 0 && app.command[0].split("/").pop() === program);
            terminalWindows.set(client.address, {
                address: client.address, pid: client.pid, class: client.class, program: program,
                sampled: !terminal, entry: terminal ? undefined : ""
            });
            if (terminal && !terminalSettle.running) terminalSettle.start();
            if (!terminal || prior) changed = true;
        }
        terminalSharedOwners = shared;
        if (changed) publishTerminalPrograms();
    }

    // One fixed settling interval groups opens without postponing an older
    // window whenever a new one appears. The observer owns the timer and
    // process. REVISIT(D172): terminal windows that share one owner PID.
    Timer { id: terminalSettle; interval: 1000; onTriggered: root.readTerminalPrograms() }
    Loader {
        id: terminalReader
        active: root.terminalObserver !== null
        sourceComponent: HyprctlReader {
            label: "terminal-children"
            onReadDone: (request, text, failure) => root.finishTerminalPrograms(request, failure === "" ? text : "")
        }
    }

    function readTerminalPrograms() {
        if (terminalObserver === null || terminalReading) return;
        const batch = Array.from(terminalWindows.values()).filter(window => !window.sampled);
        if (batch.length === 0) return;
        for (const window of batch) window.sampled = true;
        const candidates = batch.filter(window => !terminalSharedOwners.has(window.pid));
        terminalReading = true;
        const request = { batch: batch, candidates: candidates, observer: terminalObserver };
        if (candidates.length === 0) finishTerminalPrograms(request, "");
        else terminalReader.item.read(["ps", "-ww", "--ppid", candidates.map(window => window.pid).join(","), "-o", "ppid=,exe="], request);
    }

    function finishTerminalPrograms(request, text) {
        if (terminalObserver !== request.observer) return;
        // ps also exits 1 for an empty selection. Any failed read, including
        // that one, completes the batch without a program for its windows.
        const paths = text === "" ? new Map() : Dispatch.terminalChildPaths(request.candidates, text);
        const apps = paths.size === 0 ? [] : terminalProgramEntries();
        for (const window of request.batch) {
            if (terminalWindows.get(window.address) !== window) continue;
            window.entry = terminalSharedOwners.has(window.pid) ? "" : Dispatch.terminalProgram(paths.get(window.pid), apps);
        }
        terminalReading = false;
        publishTerminalPrograms();
        if (!terminalSettle.running) readTerminalPrograms();
    }

    // applications excludes NoDisplay. A kept ID is explicitly known.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/DesktopEntries/
    function terminalProgramEntries() {
        const apps = desktopApplications.values.filter(entry => entry.runInTerminal);
        for (const id of new Set(terminalObserver.keptIds())) {
            const entry = DesktopEntries.byId(id);
            if (entry !== null && entry.noDisplay && entry.runInTerminal) apps.push(entry);
        }
        return apps;
    }

    function forgetTerminalWindow(address) {
        const terminal = terminalWindows.get(address);
        if (terminalWindows.delete(address) && terminal.entry !== undefined) publishTerminalPrograms();
    }

    function publishTerminalPrograms() {
        if (terminalObserver === null) return;
        const windows = Array.from(terminalWindows.values()).filter(window => window.entry !== undefined);
        deliver(terminalObserver.done, windows.map(window => ({
            address: window.address, pid: window.pid, class: window.class, program: window.program, entry: window.entry
        })), "terminal-programs");
    }

    Component.onCompleted: Qt.callLater(root.refreshInputExecutables)

    // On startup or teardown, give a surviving screen client ScreenTask.BOUNDS.hard to leave.
    // Qt 6 Timer.restart resets the interval, stop cancels it.
    Timer {
        id: captureReset
        interval: 2500
        onTriggered: if (Hyprland.usingLua) root.captureRules([], null, () => {})
    }

    function cancelCaptureSets() {
        const canceled = queue.filter(item => item.capture === "set");
        queue = queue.filter(item => item.capture !== "set");
        for (const item of canceled) deliver(item.done, "refused: capture-rules=canceled", "capture-rules");
    }

    // Only a confirmed unset clears the state. A newer set owns the rules
    // even if the old cleanup's answer is still in flight.
    property var captureState: null
    function captureAnswer(request, answer) {
        if (captureState !== request || request.kind !== "unset") return;
        if (answer === "ok") captureState = null;
        else {
            if (!request.warned) console.warn("compositor: capture-rules=unset-failed");
            captureState = { kind: "retry", warned: true };
        }
    }

    // Only the core passes null to defer cleanup. A later explicit unset supersedes it.
    function captureRules(patterns, identity, done) {
        if (done === null) { cancelCaptureSets(); captureReset.restart(); return; }
        const r = Dispatch.captureRulesRequest(patterns, identity, Hyprland.usingLua);
        if (!r.ok) return r.error;
        if (identity === null) { captureReset.stop(); cancelCaptureSets(); }
        else if (captureReset.running) return "refused: capture-rules=resetting";
        const previous = captureState;
        const request = { kind: identity === null ? "unset" : "set", warned: previous?.warned === true };
        captureState = request;
        const queued = enqueue(r.argv, answer => {
            captureAnswer(request, answer);
            done(answer === "ok" ? answer : "refused: capture-rules=failed");
        }, true, null, null, request.kind);
        if (queued !== "ok" && request.kind === "set") captureState = previous;
        else if (queued !== "ok") captureAnswer(request, queued);
        return queued;
    }

    HyprctlReader {
        id: executableClients
        label: "input-clients"
        onReadDone: (epoch, text, failure) => {
            if (epoch !== root.inputExecutableEpoch || failure !== "") return;
            const read = Dispatch.inputExecutableClients(text);
            if (!read.ok) return;
            if (!root.minimizeStarted) {
                root.startupAway = read.away;
                root.checkStartupAway();
            }
            if (read.clients.length === 0) return;
            // GNU readlink -m emits a path for every argument, even after a
            // client exits. One process resolves the set; unresolved /proc
            // paths are removed before publication below (readlink --help).
            executablePaths.read(["readlink", "-m", "--"].concat(read.clients.map(client => "/proc/" + client.pid + "/exe")),
                { epoch: epoch, clients: read.clients });
        }
    }

    HyprctlReader {
        id: executablePaths
        label: "input-executables"
        onReadDone: (request, text, failure) => {
            if (request.epoch !== root.inputExecutableEpoch || failure !== "") return;
            const read = Dispatch.inputExecutableReply(request.clients, text);
            if (read.ok) {
                root.inputExecutables = read.clients.filter(client => client.executable !== "/proc/" + client.pid + "/exe");
                root.trackTerminalWindows(root.inputExecutables);
            }
        }
    }

    // Host-owned raw QQuickWindows supply activation, including layer focus
    // absent from Hyprland's activewindow reply. Each host releases its record.
    function inputSurface(window, readMask) {
        if (window === null) return () => {};
        const record = { window: window, readMask: readMask };
        inputSurfaces = inputSurfaces.concat([record]);
        return () => { inputSurfaces = inputSurfaces.filter(r => r !== record); };
    }

    // A typed reference clears when its window is destroyed. A newer close
    // invalidates both an in-flight read and an activation still queued.
    property QtObject activationWindow: null
    property int activationEpoch: 0
    property bool activationWaiting: false
    onActivationWindowChanged: if (activationWindow === null) activationWaiting = false

    // QsWindow exposes no native client id in Quickshell 0.3.1. AppWindow,
    // the shell's normal-window producer, records known host addresses
    // before showing and binds its new address once. Titles alone cannot
    // distinguish two kinds of the same plugin. An unknown same-title host
    // prevents association, but never mapping: IPC must not hide a tool.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
    property var appWindows: []
    Component {
        id: appWindowRecord
        QtObject {
            property QtObject window: null
            property string title
            property var state: ({ phase: "mapping", before: [] })
            onWindowChanged: if (window === null) root.forgetAppWindow(this)
        }
    }

    function windowRecord(window) {
        return appWindows.find(record => record.window === window) || null;
    }

    function showWindow(window) {
        if (windowRecord(window) !== null) return;
        const record = appWindowRecord.createObject(root, { window: window, title: window.title });
        if (record === null) { console.error("compositor: refused: window-map=record"); return; }
        const overlapping = appWindows.filter(other => other.title === record.title && other.state.phase !== "bound");
        // Every native host registers before it maps. Bound hosts provide
        // the exclusion set synchronously, so an unanswered client read
        // cannot keep this host invisible.
        record.state = { phase: "mapping", before: appWindows.filter(other => other.state.phase === "bound")
            .map(other => ({ address: other.state.address })) };
        appWindows = appWindows.concat([record]);
        if (overlapping.length > 0) {
            for (const other of overlapping.concat([record]))
                other.state = { phase: "failed", error: "refused: window-map=overlapping" };
            window.visible = true;
            return;
        }
        window.visible = true;
        readWindowAddress(record);
    }

    function readWindowAddress(record) {
        if (record.state.phase !== "mapping" || record.window === null) return;
        const pending = record.state;
        readWindows(state => {
            if (root.appWindows.indexOf(record) === -1 || record.window === null || record.state !== pending) return;
            const mapped = state.ok ? Dispatch.windowMapAddress(state.clients, pending.before, Quickshell.processId, record.title)
                : { ok: false, error: "refused: window-map=read " + state.error };
            if (!mapped.ok && mapped.pending === true) return;
            record.state = mapped.ok ? { phase: "bound", address: mapped.address } : { phase: "failed", error: mapped.error };
            root.readActivation();
        });
    }

    function forgetAppWindow(record) {
        if (appWindows.indexOf(record) === -1) return;
        appWindows = appWindows.filter(other => other !== record);
        record.state = { phase: "failed", error: "refused: window-map=unmapped" };
        if (record.window !== null && activationWindow === record.window) dropActivation();
        record.destroy();
    }

    function forgetWindow(window) {
        const record = windowRecord(window);
        if (record !== null) forgetAppWindow(record);
    }

    // The new epoch makes an in-flight read and a queued dispatch inert.
    function dropActivation() {
        ++activationEpoch;
        activationWindow = null;
    }

    function activateWindow(window) {
        ++activationEpoch;
        activationWindow = window;
        activationWaiting = false;
        // Layer openers have no toplevel title. Their host owns layer focus.
        if (window === null || !window.visible || window.title === undefined) return;
        activationWaiting = true;
        readActivation();
    }

    // SummonPopup keeps its grab through close motion and releases its
    // OverlayState count only after the native window hides. The existing
    // typed target and epoch own this wait too: a newer target replaces it,
    // and destruction or hide makes both the read and queued dispatch inert.
    function readActivation() {
        if (!activationWaiting || !activationLive(activationEpoch)) return;
        const record = windowRecord(activationWindow);
        if (record === null || record.state.phase === "failed") {
            activationWaiting = false;
            console.error("compositor: " + (record === null ? "refused: activation=unknown-window" : record.state.error));
            return;
        }
        if (record.state.phase !== "bound") return;
        activationReader.read(["hyprctl", "--batch", Dispatch.ACTIVATION_STATE_REQUEST], activationEpoch);
    }

    function activationLive(epoch) {
        return epoch === activationEpoch && activationWindow !== null && activationWindow.visible && OverlayState.grabs === 0;
    }

    Connections {
        target: OverlayState
        function onGrabsChanged() { if (OverlayState.grabs === 0) root.readActivation(); }
    }

    HyprctlReader {
        id: activationReader
        label: "activation"
        onReadDone: (epoch, text, failure) => {
            if (!root.activationLive(epoch)) return;
            const record = root.windowRecord(root.activationWindow);
            if (record === null || record.state.phase !== "bound") return;
            const r = failure === "" ? Dispatch.activationRequest(text, Quickshell.processId, record.state.address, Hyprland.usingLua)
                : { ok: false, error: failure };
            if (!r.ok && r.pending === true) return;
            root.activationWaiting = false;
            if (!r.ok) { console.error("compositor: " + r.error); return; }
            const lua = Hyprland.usingLua;
            root.enqueue(r.argv, answer => {
                const judged = Dispatch.activationAnswer(answer, lua);
                if (judged !== "ok") console.error("compositor: " + judged);
            }, true, null, epoch);
        }
    }

    function observeInput(point, done) {
        if (typeof done !== "function") throw new Error("refused: input=callback");
        if (inputObservation !== null) { done({ ok: false, error: "refused: input=busy" }); return; }
        inputObservation = { point: point, done: done };
        inputReader.read(["hyprctl", "--batch", Dispatch.INPUT_STATE_REQUEST], null);
        inputDeadline.start();
    }

    function finishInput(value) {
        const pending = inputObservation;
        inputObservation = null;
        inputDeadline.stop();
        if (pending !== null) pending.done(value);
    }

    HyprctlReader {
        id: inputReader
        label: "input"
        onReadDone: (request, text, failure) => {
            if (root.inputObservation === null) return;
            const protectedKeyboard = root.inputSurfaces.some(record => record.window !== null && record.window.visible && record.window.active);
            const entries = root.desktopApplications.values.map(root.inputEntry);
            root.finishInput(failure === "" ? Dispatch.inputTarget(text, root.inputObservation.point, protectedKeyboard, entries,
                name => root.inputEntry(DesktopEntries.heuristicLookup(name)), root.inputExecutables, root.inputSurfaces)
                : { ok: false, error: "refused: input=read-failed " + failure });
        }
    }
    Timer { id: inputDeadline; interval: 2000; onTriggered: root.finishInput({ ok: false, error: "refused: input=timeout" }) }

    // The windows and the monitors Hyprland has now: DONE takes
    // Dispatch.windowState's answer, or { ok: false, error } when the read
    // fails. Every caller waiting when a read ends takes that read, which
    // started after each of them asked: HyprctlReader drops a running reply
    // when a newer request comes.
    property var windowsWaiting: []

    function readWindows(done) {
        if (typeof done !== "function") throw new Error("refused: windows=callback");
        if (captureState?.kind === "retry" && !captureReset.running) captureRules([], null, () => {});
        windowsWaiting = windowsWaiting.concat([done]);
        windowsReader.read(["hyprctl", "--batch", Dispatch.WINDOW_STATE_REQUEST], null);
    }

    HyprctlReader {
        id: windowsReader
        label: "windows"
        onReadDone: (request, text, failure) => {
            const waiting = root.windowsWaiting;
            root.windowsWaiting = [];
            const state = failure === "" ? Dispatch.windowState(text) : { ok: false, error: "refused: windows=read-failed " + failure };
            for (const done of waiting) root.deliver(done, state, "windows");
        }
    }

    // The screen a surface lands on when nothing chose one: the focused
    // monitor, or the first screen when Hyprland names none Quickshell
    // knows, or null with no screen at all.
    function focusedScreen() {
        const monitor = Hyprland.focusedMonitor;
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++)
            if (monitor !== null && screens[i].name === monitor.name) return screens[i];
        return screens.length > 0 ? screens[0] : null;
    }

    // Send one dispatcher Dispatch.js knows. Returns `ok` once the request
    // is accepted, or the keyed refusal; the reply is judged when it lands.
    function send(name, args) {
        const r = Dispatch.request(name, args, Hyprland.usingLua);
        if (name !== "displayPower" || !r.ok) return enqueueRequest(r, null);
        const power = { state: args[0], request: r.request, phase: args[0] === "on" ? "before" : "dispatch" };
        return enqueue(power.phase === "before" ? ["hyprctl", "-j", "monitors"] : ["hyprctl", "dispatch", r.request], null, true, power);
    }

    function clearDisplaysOff() {
        const record = powerOffRecord;
        powerOffRecord = null;
        if (record !== null) {
            record.enabled = false;
            record.destroy();
        }
    }

    function acquirePowerObserver() {
        if (powerOffRecord !== null) return true;
        powerOffRecord = powerWakeComponent.createObject(root);
        if (powerOffRecord !== null) return true;
        console.error("compositor: display-power=wake-monitor-failed");
        return false;
    }

    function powerInput(monitor) {
        if (powerOffRecord !== monitor) return;
        // Input invalidates every off already asked for, including those
        // waiting behind another request. New requests get a new observer.
        if (pendingPower !== null && pendingPower.state === "off") pendingPower.canceled = true;
        for (const item of queue)
            if (item.power !== null && item.power.state === "off") item.power.canceled = true;
        clearDisplaysOff();
    }

    function powerArmed(monitor) {
        if (powerOffRecord !== monitor || pendingPower === null || pendingPower.observer !== monitor || pendingPower.phase !== "arming") return;
        startPowerPhase(pending, "dispatch");
    }

    function abandonPowerObserver(power) {
        if (power.state === "off" && powerOffRecord !== null && powerOffRecord === power.observer && powerOffRecord.phase !== "confirmed") clearDisplaysOff();
    }

    Component {
        id: powerWakeComponent
        IdleMonitor {
            property string phase: "arming"
            // Quickshell 0.3.1 converts seconds to integer milliseconds
            // (src/wayland/idle_notify/monitor.cpp). Hyprland 0.56.2 needs
            // a positive timeout to emit resumed on activity (IdleNotify.cpp
            // update/reset). Wait for its first idle before dispatching off.
            // Cancellation begins at that first idle event. Input during
            // the initial 1 ms arming gap is not observed, so panels may
            // turn off just after it; the next input wakes and clears the
            // fact. Every input after arming invalidates the request, even
            // while readback is in flight. The record lives from the queued
            // off through confirmation until the fact clears.
            // It starts no idle stage, so inhibitors cannot hide wake input.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Wayland/IdleMonitor
            timeout: 0.001
            respectInhibitors: false
            onIsIdleChanged: {
                if (isIdle && phase === "arming") {
                    phase = "pending";
                    root.powerArmed(this);
                } else if (!isIdle && phase !== "arming") root.powerInput(this);
            }
        }
    }

    function startPowerPhase(argv, phase) {
        pendingPower.phase = phase;
        pending = argv;
        reply = "";
        completion = null;
        proc.command = argv;
        proc.running = true;
    }

    // Keep prerequisite and confirmation reads inside the request's queue
    // slot. A redundant DPMS on makes a panel modeset again, so only the
    // queue-owned j/monitors read may decide to skip it.
    function powerAnswered(answer, transportOk) {
        const power = pendingPower;
        if (!transportOk) {
            console.error("compositor: display-power=transport " + answer);
            abandonPowerObserver(power);
            return false;
        }
        if (power.phase === "dispatch") {
            if (answer !== "ok") {
                console.error("compositor: display-power=dispatch " + JSON.stringify(answer));
                abandonPowerObserver(power);
                return false;
            }
            if (power.state === "on") { clearDisplaysOff(); return false; }
            if (power.canceled || power.observer !== powerOffRecord) return false;
            startPowerPhase(["hyprctl", "-j", "monitors"], "after");
            return true;
        }
        const read = Dispatch.displayPowerState(answer);
        if (!read.ok) {
            console.error("compositor: " + read.error);
            abandonPowerObserver(power);
            return false;
        }
        if (power.phase === "before") {
            if (read.on) { clearDisplaysOff(); return false; }
            startPowerPhase(["hyprctl", "dispatch", power.request], "dispatch");
            return true;
        }
        // The observer predates the dispatch and the snapshot. A key
        // invalidates this generation, so a late reply cannot publish it.
        if (power.canceled || power.observer !== powerOffRecord) return false;
        if (read.off) powerOffRecord.phase = "confirmed";
        else clearDisplaysOff();
        return false;
    }

    // Enter or leave the key capture pass-through submap, `enter`,
    // `enterAnyWindow` or `leave` (Dispatch.passthroughRequest);
    // KeyCapture.qml is the one caller. Answers as `send` does, and an
    // accepted request hands DONE its answer once it ran: `ok`, Hyprland's
    // reply text otherwise, or a
    // keyed `dispatch-start=failed` or `exit=<code>` line, with
    // ` reply=<JSON text>` after it when hyprctl, which exits non-zero on a
    // refused request, printed the refusal.
    function passthrough(verb, done) {
        return enqueueRequest(Dispatch.passthroughRequest(verb, Hyprland.usingLua), done);
    }

    // Show or hide a pad of the Hyprland layer (Dispatch.padRequest);
    // answers as `passthrough` does, and DONE takes the answer once the
    // request ran. A DONE judges the answer, as the layer's `vgs-pad=<key>`
    // refusals are answers a plugin acts on, so only a toggle without one
    // logs a refusal.
    // An accepted toggle drops the window activation that still waits. A
    // window that just opened is activated only after hyprctl reads, and
    // focus on a regular window closes a shown pad, so that late focus would
    // close the pad the user just asked for. The queue runs in order: an
    // activation already sent lands before the toggle, and one asked for
    // later stands, since the user then went to that window.
    function togglePad(name, screen, done) {
        const r = Dispatch.padRequest(name, screen, Hyprland.usingLua);
        if (!r.ok) {
            console.error("compositor: " + r.error);
            return r.error;
        }
        const queued = enqueue(r.argv, done, typeof done === "function");
        if (queued === "ok") dropActivation();
        return queued;
    }

    // Size and place a floating window in one request
    // (Dispatch.placeWindowRequest). Returns `ok` once the request is
    // accepted, or the keyed refusal. AppWindow supplies DONE to read the
    // resulting window state from that same batch after both dispatches.
    function placeWindow(address, x, y, width, height, done) {
        const readBack = typeof done === "function";
        const r = Dispatch.placeWindowRequest(address, x, y, width, height, Hyprland.usingLua, readBack);
        if (!r.ok) {
            console.error("compositor: " + r.error);
            return r.error;
        }
        return enqueue(r.argv, answer => {
            if (readBack) {
                const state = Dispatch.placeWindowState(answer);
                if (!state.ok) console.error("compositor: " + state.error);
                done(state);
                return;
            }
            const judged = Dispatch.placeWindowAnswer(answer);
            if (judged !== "ok") console.error("compositor: " + judged);
        }, true);
    }

    function enqueueRequest(r, done, judged) {
        if (!r.ok) {
            console.error("compositor: " + r.error);
            return r.error;
        }
        return enqueue(["hyprctl", "dispatch", r.request], done, judged === true);
    }

    // The SSH request retains this snapshot through its async launcher and
    // process/window reads, so a local hide cannot erase an observed grab.
    function focusBoundary() {
        return { unobservableGrab: OverlayState.grabs > 0, namespaces: keyboardLayers.map(layer => layer.namespace) };
    }

    // Preserve the request's release boundary before normal hide disposes it.
    // OverlayState's native-hide count cannot prove an xdg_popup absent
    // from j/layers; Dispatch keeps that outcome explicitly unconfirmed.
    // DONE takes { ok } or { ok: false, reason, error } after one attempt.
    function focusWindow(address, boundary, done) {
        if (typeof done !== "function") throw new Error("refused: focus=callback");
        const request = Dispatch.request("focusWindow", [address], Hyprland.usingLua);
        if (!request.ok) return request.error;
        let unobservableGrab = boundary.unobservableGrab || OverlayState.grabs > 0;
        const namespaces = boundary.namespaces.concat(keyboardLayers.map(layer => layer.namespace));
        // The target can live on another output. Read its current monitor
        // through the existing windows owner before asking hosts to hide.
        readWindows(state => {
            if (!state.ok) { done({ ok: false, reason: "focus-unread", error: state.error }); return; }
            const target = state.clients.find(client => client.mapped && client.address === address);
            const monitor = target && state.monitors.find(output => output.id === target.monitor);
            const away = Hyprland.usingLua && Dispatch.minimized(target);
            const screen = away ? root.focusedScreen()
                : monitor && Array.from(Quickshell.screens).find(output => output.name === monitor.name);
            if (!screen) { done({ ok: false, reason: "focus-unread", error: "refused: focus=target-screen" }); return; }
            unobservableGrab = unobservableGrab || OverlayState.grabs > 0;
            Plugins.yieldToWindow(screen);
            const focused = root.enqueueRequest(away ? Dispatch.revealFocusRequest(address, true) : request, answer => {
                if (answer !== "ok") { done({ ok: false, reason: "focus-failed", error: answer }); return; }
                const queued = root.enqueue(["hyprctl", "--batch", Dispatch.FOCUS_STATE_REQUEST], text => {
                    done(Dispatch.focusWindowState(text, address, namespaces.concat(root.keyboardLayers.map(layer => layer.namespace)),
                        Quickshell.processId, unobservableGrab || OverlayState.grabs > 0));
                }, true);
                if (queued !== "ok") done({ ok: false, reason: "focus-failed", error: queued });
            }, true);
            if (focused !== "ok") done({ ok: false, reason: "focus-failed", error: focused });
        });
        return "ok";
    }

    // Switch every keyboard's layout: `next`, `prev` or an index. Returns
    // `ok` once the request is accepted, or the keyed refusal; the reply is
    // judged when it lands, as a dispatch's is.
    function switchLayout(target) {
        const r = Dispatch.switchLayoutRequest(target);
        if (!r.ok) {
            console.error("compositor: " + r.error);
            return r.error;
        }
        return enqueue(r.argv, answer => { if (answer === "ok") root.keyboardLayoutSwitched(); });
    }

    function monitorEval(lua, done) {
        const r = Dispatch.monitorEvalRequest(lua, Hyprland.usingLua);
        if (!r.ok) {
            console.error("compositor: " + r.error);
            return r.error;
        }
        return enqueue(r.argv, done, typeof done === "function");
    }

    // Read the focused window's group lock (Dispatch.groupLockReadRequest).
    // Returns `ok` once the read is queued, or the keyed refusal; after an
    // `ok` alone, DONE takes Dispatch.groupLockState's answer once the read
    // ran. The read waits in the dispatch queue, the one serial owner of
    // hyprctl requests, so a read asked after `lockActiveGroup` runs after
    // that dispatch's reply and reads its effect.
    function readGroupLock(done) {
        if (typeof done !== "function") throw new Error("refused: group-lock=callback");
        const r = Dispatch.groupLockReadRequest(Hyprland.usingLua);
        if (!r.ok) {
            console.error("compositor: " + r.error);
            return r.error;
        }
        return enqueue(r.argv, answer => done(Dispatch.groupLockState(answer)), true);
    }

    // Hand a caller's callback its answer. A callback that throws, a
    // plugin's among them, is logged here and stops nothing else, so the
    // owner that runs it goes on serving the requests after it.
    function deliver(done, value, what) {
        try {
            done(value);
        } catch (e) {
            console.error("compositor: callback=threw for=" + what + " error=" + e);
        }
    }

    // Never include private patterns in a queue refusal or a process diagnostic.
    function describe(argv) { return argv[1] === "eval" ? "eval" : JSON.stringify(argv); }

    function enqueue(argv, done, judged, power, activation, capture) {
        // Reserve one extra slot for cleanup even during a burst of dispatches.
        if (queue.length >= Dispatch.QUEUE_LIMIT + (capture === "unset" ? 1 : 0)) {
            const error = "refused: dispatch-queue=full limit=" + Dispatch.QUEUE_LIMIT + " request=" + describe(argv);
            console.error("compositor: " + error);
            return error;
        }
        if (power && power.state === "off" && !acquirePowerObserver()) return "refused: display-power=wake-monitor-failed";
        queue = queue.concat([{ argv: argv, done: typeof done === "function" ? done : null, judged: judged === true, power: power || null,
            activation: activation === undefined ? null : activation, capture: capture }]);
        drain();
        return "ok";
    }

    function drain() {
        if (pending !== null) return;
        while (queue.length > 0) {
            const item = queue[0];
            queue = queue.slice(1);
            if (item.activation !== null && !activationLive(item.activation)) continue;
            const power = item.power;
            if (power !== null && power.state === "off") {
                if (power.canceled || !acquirePowerObserver()) continue;
                power.observer = powerOffRecord;
            }
            pending = item.argv;
            pendingDone = item.done;
            pendingJudged = item.judged;
            pendingPower = power;
            completion = null;
            reply = "";
            if (power !== null && power.state === "off" && power.observer.phase === "arming") {
                power.phase = "arming";
                return;
            }
            proc.command = pending;
            proc.running = true;
            return;
        }
    }

    // ------------------------------------------------------------ reveal

    // The reveal in progress: { addresses, named, reading, layerWait }, or
    // null; `reading` once it waits for the state read, `layerWait` while
    // it waits for the shell's keyboard layers to go. A newer reveal replaces
    // it, since the user asked for the newer place.
    property var revealing: null
    // A state read was asked for while one ran, so the answer follows
    // the state after the newer request.
    property bool rereadState: false
    // The shell's layer surfaces that hold the keyboard exclusively, each
    // a record its host releases when the surface goes. Hyprland refuses a
    // window the keyboard while such a layer holds it, and gives the
    // keyboard back to the window focused before once the layer goes, so a
    // reveal reads the state and focuses only once none is left.
    property var keyboardLayers: []

    // Bring one of `addresses`, one application's windows, into view: the
    // workspace, a hidden special workspace, a background group tab or
    // another monitor, as Hyprland's focus dispatcher does for the window
    // it focuses. The window is the one the application asked for, else
    // the one the user focused last, and nothing moves when it is already
    // the active window on the screen (Dispatch.revealTarget, from one
    // batched read of the clients, the active window and the monitors).
    // With `awaitSender`, after the caller delivered an action to the
    // application, the shell first waits up to Dispatch.SENDER_WAIT_MS for
    // Hyprland to report that the application focused one of those windows
    // itself. Read its place even then, since focusing a minimized window
    // opens the whole special workspace and it still needs bringing back.
    // While a shell layer holds the keyboard exclusively, the read and the
    // focus wait until the last such layer goes, which its host reports;
    // a layer that never goes keeps the reveal waiting until a newer one
    // replaces it. Returns `ok` once accepted, or the keyed refusal; each
    // outcome logs one line, `compositor: reveal=<shell|sender|shown|none>`.
    function reveal(addresses, awaitSender) {
        const judged = Dispatch.revealRequest(addresses);
        if (!judged.ok) {
            console.error("compositor: " + judged.error);
            return judged.error;
        }
        if (revealing !== null) endReveal("superseded", "");
        revealing = { addresses: judged.addresses, named: "", sender: false, reading: false };
        if (awaitSender === true) revealWait.restart();
        else readState();
        return "ok";
    }

    function endReveal(by, address) {
        revealWait.stop();
        revealing = null;
        console.info("compositor: reveal=" + by + " address=" + (address === "" ? "none" : address));
    }

    Timer {
        id: revealWait
        interval: Dispatch.SENDER_WAIT_MS
        onTriggered: root.readState()
    }

    // A layer surface's map or unmap changes the area Hyprland reserves for
    // exclusive layers, the bar's above all (BarHost's exclusiveZone; the
    // bar unmaps while hidden), which OverlayState.room reads from
    // Quickshell's monitor objects. Quickshell 0.3.1 re-reads j/monitors on
    // connect, `configreloaded`, `monitoraddedv2` and a
    // `destroyworkspacev2` that leaves a monitor no active workspace, never
    // on a layer event (src/wayland/hyprland/ipc/connection.cpp,
    // HyprlandIpc::onEvent), so the core asks for that read here, on
    // Quickshell's own request socket. Quickshell drops the ask while a
    // read is in flight (HyprlandIpc::refreshMonitors), and that read may
    // have been answered before the layer changed, so the first monitor
    // update after a layer event asks once more: the focused monitor's
    // lastIpcObjectChanged, or the focused monitor's change, since on
    // Quickshell's first read the monitors update before it sets the
    // focused one (HyprlandMonitor::updateFromObject). A `focusedmon`
    // event's focus change asks too, where Quickshell may drop the ask as
    // it may the first; the next layer event asks again. Quickshell clears
    // its in-flight mark before it updates the monitors, so that ask is
    // sent, and the mark clears before it, so each layer event costs at
    // most two reads. A failed read updates nothing and leaves the mark
    // for the next update. A bar height change with no map or unmap is
    // read at the next layer event or `configreloaded`; a theme's bar
    // height is in the Hyprland layer's TUI margins (HyprlandLayer.qml
    // tuiMargins), so its change rewrites the layer, whose reload posts
    // `configreloaded`.
    property bool layersMoved: false

    function askAgain() {
        if (!layersMoved) return;
        layersMoved = false;
        Hyprland.refreshMonitors();
    }

    Connections {
        target: Hyprland.focusedMonitor
        function onLastIpcObjectChanged() { root.askAgain(); }
    }

    Connections {
        target: Hyprland
        function onFocusedMonitorChanged() { root.askAgain(); }
        function onRawEvent(event) {
            // A QsWindow can be shown before Hyprland lists its mapped
            // client (VGS-2246 Gallery/Capture nested probe, 2026-11-04).
            // openwindow announces the map; HyprctlReader coalesces it
            // with an in-flight pre-map read, dropping that older reply.
            // https://wiki.hypr.land/ipc/#events-list
            if (event.name === "openwindow") {
                for (const record of root.appWindows) root.readWindowAddress(record);
                root.readActivation();
            }
            if (event.name === "closewindow") {
                const address = "0x" + event.data.toLowerCase();
                root.forgetTerminalWindow(address);
                for (const record of root.appWindows.slice()) {
                    if (record.state.phase === "bound" && record.state.address === address) root.forgetAppWindow(record);
                    else if (record.state.phase === "mapping") {
                        record.state = { phase: "mapping", before: record.state.before.filter(client => client && client.address !== address) };
                        root.readWindowAddress(record);
                    }
                }
            }
            // Invalidate before any asynchronous read: a closed client's pid
            // or address may be reused while an older read is still running.
            if (event.name === "openwindow" || event.name === "closewindow" || event.name === "configreloaded")
                root.refreshInputExecutables();
            if (event.name === "openlayer" || event.name === "closelayer") {
                root.layersMoved = true;
                Hyprland.refreshMonitors();
            }
            // REVISIT(D171): Hyprland opens the special workspace before
            // focusing the requested window. Resolve focus when the queued
            // move runs, after the transient focus of a sibling has passed.
            if (root.minimizeEnabled !== null && root.canMinimize && Dispatch.awayOpened(event.name, event.data))
                root.enqueueRequest(Dispatch.recoverAwayRequest(), null);
            if (root.revealing === null || !revealWait.running) return;
            const seen = Dispatch.revealEvent(root.revealing.addresses, event.name, event.data);
            if (seen.by === "sender" || seen.by === "named") {
                revealWait.stop();
                root.revealing.named = seen.address;
                root.revealing.sender = seen.by === "sender";
                root.readState();
            }
        }
    }

    // A layer surface that holds the keyboard exclusively, from its host:
    // returns the release its host calls as the surface goes.
    function keyboardLayer(namespace) {
        const record = { namespace: namespace };
        keyboardLayers = keyboardLayers.concat([record]);
        return () => {
            keyboardLayers = keyboardLayers.filter(r => r !== record);
            // On the next turn, once the surface's own teardown has run.
            if (keyboardLayers.length === 0) Qt.callLater(root.layersGone);
        };
    }

    function layersGone() {
        if (keyboardLayers.length === 0 && revealing !== null && revealing.layerWait === true) {
            revealing.layerWait = false;
            readState();
        }
    }

    function readState() {
        if (keyboardLayers.length > 0) {
            revealing.layerWait = true;
            return;
        }
        revealing.reading = true;
        if (stateProc.running) {
            rereadState = true;
            return;
        }
        stateProc.completion = null;
        stateProc.running = true;
    }

    function stateRead(completion, text) {
        if (rereadState) {
            rereadState = false;
            if (revealing !== null && revealing.reading) {
                stateProc.completion = null;
                stateProc.running = true;
            }
            return;
        }
        if (revealing === null || !revealing.reading) return;
        if (completion === null || completion.code !== 0) {
            console.error("compositor: reveal state=unread exit=" + (completion === null ? "start-failed" : completion.code));
            endReveal("none", "");
            return;
        }
        const state = Dispatch.revealState(text);
        if (!state.ok) {
            console.error("compositor: " + state.error);
            endReveal("none", "");
            return;
        }
        if (revealing.sender && (!Dispatch.minimized(state.active) || state.active.address !== revealing.named)) {
            endReveal("sender", revealing.named);
            return;
        }
        const target = Dispatch.revealTarget(state, revealing.addresses, revealing.named);
        switch (target.state) {
        case "reveal":
            enqueueRequest(Dispatch.revealFocusRequest(target.address, Hyprland.usingLua), null);
            endReveal("shell", target.address);
            break;
        case "shown":
            endReveal("shown", target.address);
            break;
        case "none":
            endReveal("none", "");
            break;
        default:
            throw new Error("compositor: reveal state " + JSON.stringify(target.state) + " is not one of reveal, shown, none");
        }
    }

    Process {
        id: stateProc
        property var completion: null
        command: ["hyprctl", "--batch", Dispatch.REVEAL_STATE_REQUEST]
        stdout: StdioCollector { id: stateOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            root.stateRead(completion, stateOut.text);
        }
    }

    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                root.reply = text.trim();
                if (root.reply !== "ok" && !root.pendingJudged)
                    console.error("compositor: request " + JSON.stringify(root.pending) + " answered " + JSON.stringify(root.reply));
            }
        }
        onExited: (code, status) => {
            root.completion = { code: code, status: status };
            if (code !== 0)
                console.error("compositor: hyprctl exited " + code + " for " + root.describe(root.pending));
        }
        onRunningChanged: {
            if (running || root.pending === null) return;
            if (root.completion === null)
                console.error("compositor: dispatch-start=failed request=" + root.describe(root.pending));
            const done = root.pendingDone;
            const argv = root.pending;
            const transportOk = root.completion !== null && root.completion.code === 0 && root.completion.status === 0;
            const answer = root.completion === null ? "dispatch-start=failed" : !transportOk ? "exit=" + root.completion.code + " status=" + root.completion.status + (root.reply === "" ? "" : " reply=" + JSON.stringify(root.reply)) : root.reply;
            if (root.pendingPower !== null && root.powerAnswered(answer, transportOk)) return;
            root.pending = null;
            root.pendingDone = null;
            root.pendingJudged = false;
            root.pendingPower = null;
            if (done !== null) root.deliver(done, answer, root.describe(argv));
            root.drain();
        }
    }
}
