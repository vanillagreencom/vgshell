import QtQuick
import Quickshell.Io
import Quickshell.Networking
import "MirroringLogic.js" as Logic

// The service owns discovery, both sending routes and the AirPlay receiver.
// Process drains its parsers before runningChanged on exit (Quickshell 0.3.1,
// src/io/process.cpp, Process::onFinished). Only then may a new run start.
Item {
    id: root
    property var shell: null
    property bool registered: false
    property int views: 0
    property bool panelOpen: false
    property string phase: "idle"
    property var target: null
    property var discovered: []
    // A finder can report the local advertisement before the helper's
    // ready line. Keep that list private until the identity is known.
    readonly property var devices: airplay.phase === "starting" ? [] : Logic.remoteDevices(discovered, airplay.localId)
    property string noCast: ""
    property string problem: ""
    property string lastName: ""
    property string warning: ""
    property double since: 0
    property string key: ""
    property bool checked: false
    property bool castFreshPicker: false
    property var castSource: null
    property var castSourceRelease: null
    property bool castSent: false
    property bool castSeen: false
    property string fill: ""
    // Like lastName, this keeps the ended session's mode for its message.
    property bool extending: false
    property string extendOutput: ""
    property bool authorized: false
    property string prefix: ""
    property double retryStart: 0
    property int attempts: 0
    property bool retryLost: false
    readonly property string helper: decodeURIComponent(String(Qt.resolvedUrl("bin/connect.py")).replace(/^file:\/\//, ""))
    readonly property bool helperRunning: finder.running || connection.running
    readonly property bool restoring: shell?.monitors.temporaryMode === true
    readonly property bool discovering: finder.discovering
    readonly property bool locked: shell === null || shell.session.locked !== false
    readonly property bool barPresented: shell !== null && key !== ""
        && shell.layers.barIndicators.some(row => row.key === key)
    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property bool canSearch: !missing.includes("python3") && !missing.includes("avahi-browse")
    readonly property bool castAvailable: !missing.includes("cast-helper")
    readonly property bool pickerOffered: shell?.shareSource.offered === true
    readonly property var avahi: shell === null ? undefined : shell.system.state["service-avahi"]
    readonly property var firewall: shell === null ? undefined : shell.system.state["airplay-send-ports"]
    readonly property var receiverFirewall: shell === null ? undefined : shell.system.state["airplay-ports"]
    readonly property var receiver: ({ phase: airplay.phase, name: airplay.name })
    // A local link can carry AirPlay without Internet access.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Networking/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Device/
    readonly property bool online: Networking.devices.values.some(device => device.connected &&
        (device.type === DeviceType.Wired || (device.type === DeviceType.Wifi && Networking.wifiEnabled)))
    readonly property string receiverBlock: !registered || shell === null ? "unavailable"
        : !canSearch || missing.includes("uxplay") ? "tools"
        : avahi?.state !== "ready" ? "discovery"
        : receiverFirewall?.state !== "ready" ? "firewall"
        : !online ? "offline" : ""
    property string receiverPin: ""
    readonly property bool ready: checked || (!castAvailable && devices.length > 0)
    // AirPlay may restore a saved window without opening its own picker.
    // Only a fresh Cast start can use Capture's live source reading.
    readonly property bool survivesLock: allowsLock()
    readonly property var mirror: ({
        phase: phase, name: target === null ? lastName : target.name, since: since, key: key,
        extending: extending, canExtend: castFreshPicker, pickerOffered: pickerOffered,
        survivesLock: survivesLock, fill: fill, canFill: castFreshPicker && shell?.monitors.canFill === true,
        problem: problem, warning: warning, ready: ready, searching: searchWait.running, noCast: noCast
    })

    function publish(name, value) {
        if (!registered || shell === null) return;
        const reply = shell.status.set(name, value);
        if (!shell.status.isOk(reply)) {
            console.error("screen mirroring: status refused");
            if (target !== null && phase !== "stopping") stop("failed");
            if (name === "receiver") stopReceiver(false);
        }
    }

    function setup(step, discovery) {
        if (step === undefined) return null;
        if (step.state === "ready") return { tone: "ok", text: "Ready" };
        if (step.reason === "firewalld-active")
            return { tone: "info", text: "Unavailable", available: false, hint: "AirPlay is unavailable while firewalld is running. Ask your administrator about using AirPlay on this network." };
        if (!discovery && step.reason === "nixos-unsupported")
            return { tone: "info", text: "Unavailable", available: false, hint: "NixOS manages the firewall. Ask your administrator to check the NixOS settings for AirPlay." };
        if (!discovery && step.reason === "other-account")
            return { tone: "info", text: "Unavailable", available: false, hint: "Another account owns the AirPlay firewall settings. Ask that account’s owner to check them." };
        if (step.state === "needed" || step.state === "nixos")
            return { tone: "warning", text: discovery ? "Off" : "Blocked", action: true };
        if (discovery && step.state === "absent")
            return { tone: "warning", text: "Not installed", action: "tools", hint: "The Avahi service is missing. Ask your administrator to check the Avahi installation." };
        if (discovery && step.reason === "unit-masked")
            return { tone: "info", text: "Unavailable", available: false, hint: "Avahi is blocked. Ask your administrator to check the Avahi service." };
        if (discovery && step.reason === "systemctl-missing")
            return { tone: "info", text: "Unavailable", available: false, hint: "VGS needs systemctl to check Avahi. Ask your administrator to check the installation." };
        return { tone: "info", text: "Unavailable", available: false,
            hint: discovery ? "VGS could not check Avahi. Open Settings again to retry the check."
                : "VGS could not check the firewall. Open Settings again to retry the check." };
    }

    onMirrorChanged: publish("mirror", mirror)
    onDevicesChanged: publish("devices", devices)
    onAvahiChanged: {
        publish("discovery", setup(avahi, true));
        if (registered) search();
    }
    onCanSearchChanged: if (registered && canSearch) search()
    onCastAvailableChanged: if (registered && target === null && views > 0) {
        closeFinder();
        search();
    }
    onFirewallChanged: publish("firewall", setup(firewall, false))
    onReceiverFirewallChanged: publish("receiverFirewall", setup(receiverFirewall, false))
    onReceiverChanged: publish("receiver", receiver)
    onReceiverBlockChanged: if (receiverBlock !== "") stopReceiver(false)
    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        key = String(Date.now());
        shell.shortcut.register("stop", "Stop mirroring or extending", () => stop(""));
        shell.ipc.handle("stop", () => stop(""));
        Logic.attach(root);
        publish("mirror", mirror);
        publish("devices", devices);
        publish("discovery", setup(avahi, true));
        publish("firewall", setup(firewall, false));
        publish("receiverFirewall", setup(receiverFirewall, false));
        publish("receiver", receiver);
    }
    function turnedOff() {
        stopReceiver(true);
        stop("");
    }
    Component.onDestruction: {
        Logic.release(root);
        stopReceiver(true);
        if (castSent && finder.running) send({ cmd: "stop" });
        stopDiscovery();
        if (connection.running) connection.signal(15);
    }

    onLockedChanged: {
        if (locked) clearReceiverPin();
        enforceLock();
        if (!locked && registered) search();
    }
    // Stop changes both inputs of survivesLock. Listen to the actual
    // transitions instead of writing them back inside the binding's signal.
    onCastSourceChanged: enforceLock()
    onPhaseChanged: enforceLock()
    function allowsLock() {
        return Logic.survivesLock(phase, castSource?.type);
    }
    function enforceLock() {
        if (locked && target !== null && phase !== "idle" && phase !== "stopping" && !allowsLock()) stop("locked");
    }
    onRestoringChanged: if (!restoring && phase === "stopping") finish()
    onBarPresentedChanged: {
        if (barPresented) hidden.stop();
        else if (target !== null && phase !== "stopping") hidden.start();
    }
    Timer { id: hidden; interval: 3000; onTriggered: if (!root.barPresented) root.stop("bar") }

    // Receiving outlives the menu. Only the switch starts a run, even after
    // the link returns. A previous run holds the slot through its exit.
    function setReceiver(on) {
        if (!on) {
            stopReceiver(true);
            return "";
        }
        if (airplay.running) return "busy";
        if (locked) return "locked";
        if (receiverBlock !== "") return receiverBlock;
        airplay.running = true;
        if (airplay.running) airplay.phase = "starting";
        return "";
    }

    function clearReceiverPin() {
        pinExpiry.stop();
        receiverPin = "";
    }

    function stopReceiver(requested) {
        if (!airplay.running || airplay.phase === "stopping") return;
        clearReceiverPin();
        airplay.requestedStop = requested;
        airplay.phase = "stopping";
        receiverDeadline.start();
        airplay.signal(15);
    }

    function readReceiver(line) {
        const event = Logic.receiverLine(line);
        if (event === null) return;
        if (airplay.phase === "starting" && event.kind === "ready") {
            airplay.localId = event.id;
            airplay.name = event.name;
            airplay.phase = "on";
        } else if (airplay.phase === "on" && event.kind === "clear") {
            clearReceiverPin();
        } else if (airplay.phase === "on" && !locked && event.kind === "pin") {
            receiverPin = event.pin;
            pinExpiry.restart();
            // Reopening an anchored panel as a layer would close the
            // sender's PIN field. Its header already follows this code.
            if (!panelOpen) shell.surfaces.summon("panel", "{}");
        }
    }

    Timer { id: pinExpiry; interval: 60000; onTriggered: root.clearReceiverPin() }
    Timer { id: receiverDeadline; interval: 2000; onTriggered: if (airplay.running) airplay.signal(9) }
    Process {
        id: airplay
        property string phase: "off"
        property string name: ""
        // Discovery can still have the last advertisement after UxPlay exits.
        property string localId: ""
        property bool requestedStop: false
        command: ["python3", "-I", decodeURIComponent(String(Qt.resolvedUrl("bin/airplay-target")).replace(/^file:\/\//, ""))]
        stdout: SplitParser { onRead: line => root.readReceiver(line) }
        stderr: SplitParser {}
        onStarted: if (phase === "stopping") signal(15)
        onRunningChanged: {
            if (running) return;
            receiverDeadline.stop();
            root.clearReceiverPin();
            name = "";
            phase = requestedStop ? "off" : "ended";
            requestedStop = false;
        }
    }

    function openView(panel) {
        if (panel) panelOpen = true;
        views++;
        if (views !== 1 || target !== null) return;
        searchWait.restart();
        search();
    }

    function closeView(panel) {
        if (panel) panelOpen = false;
        if (views === 0) return;
        views--;
        if (views > 0) return;
        searchWait.stop();
        rescan.stop();
        if (phase === "code") stop("");
        if (target === null || target.protocol === "airplay") closeFinder();
    }

    function search() {
        if (!registered || views === 0 || target !== null || finder.running || !canSearch || locked) return;
        if (avahi === undefined || avahi.state !== "ready") return;
        if (problem === "update" || problem === "discovery") problem = "";
        finder.closing = false;
        finder.cast = castAvailable;
        finder.stdinEnabled = finder.cast;
        finder.command = finder.cast ? ["cast-helper"] : ["python3", helper, "discover"];
        finder.running = true;
    }
    function closeFinder() {
        checked = false;
        castFreshPicker = false;
        discovered = [];
        noCast = "";
        if (!finder.running || finder.closing) return;
        finder.closing = true;
        if (finder.cast && finder.startedChild) {
            stopDiscovery();
            finder.stdinEnabled = false;
        } else finder.signal(15);
        finderDeadline.start();
    }
    function send(command) { finder.write(JSON.stringify(command) + "\n"); }
    function stopDiscovery() {
        if (!finder.discovering) return;
        finder.discovering = false;
        if (finder.running) send({ cmd: "discover", on: false });
    }
    function readFinder(line) {
        if (finder.closing || phase === "stopping") return;
        const event = Logic.castLine(line);
        if (event === null) return;
        if (event.kind === "check" && finder.cast && !checked) {
            if (!event.ok) {
                problem = "update";
                closeFinder();
            } else {
                castFreshPicker = event.freshPicker;
                checked = true;
                finder.discovering = true;
                send({ cmd: "discover", on: true });
            }
        } else if (event.kind === "state" && (checked || !finder.cast)) {
            if (!finder.cast || finder.discovering) {
                discovered = event.devices;
                noCast = event.noCast;
            }
            if (!castSent) return;
            const next = Logic.castPhase(event.session, target.id, castSeen, phase);
            if (next === "ended") stop("");
            else if (next !== "") {
                castSeen = true;
                if (next === "mirroring") startedMirror();
                else phase = next;
            }
        } else if (event.kind === "error") {
            if (castSent) stop(event.problem === "cancelled" ? "" : event.problem);
            else problem = event.problem;
        } else if (castSent && event.kind === "warning") warning = "soundOnBoth";
    }

    Timer { id: searchWait; interval: 8000 }
    Timer { id: rescan; interval: 8000; onTriggered: root.search() }
    Timer { id: finderDeadline; interval: 2000; onTriggered: if (finder.running) finder.signal(9) }
    // Quickshell 0.3.1 Quickshell.Io/Process and SplitParser. A missing
    // executable can finish with runningChanged alone, without exited.
    Process {
        id: finder
        property bool cast: false
        property bool closing: false
        property bool startedChild: false
        property bool discovering: false
        stdout: SplitParser { onRead: line => root.readFinder(line) }
        stderr: SplitParser {}
        onStarted: {
            startedChild = true;
            if (closing) signal(15);
            else if (cast) root.send({ cmd: "check" });
        }
        onRunningChanged: {
            if (running) return;
            startedChild = false;
            discovering = false;
            finderDeadline.stop();
            root.checked = false;
            if (root.phase === "stopping" && root.castSent) root.finish();
            else if (root.castSent) root.stop("failed");
            else if (closing && root.views > 0 && root.problem !== "update") Qt.callLater(root.search);
            else if (!cast && root.views > 0 && root.target === null) rescan.restart();
            else if (!closing) root.problem = "discovery";
        }
    }

    function choose(id, mode) {
        if (target !== null || views === 0 || locked || !ready || connection.running || !canSearch) return false;
        const device = devices.find(row => row.id === id);
        if (device === undefined) return false;
        if (mode !== "mirror" && mode !== "extend") return false;
        if (mode === "extend" && Logic.extendBlock(device.protocol, !castAvailable, pickerOffered, castFreshPicker) !== "") return false;
        extending = mode === "extend";
        problem = "";
        warning = "";
        if (device.protocol === "chromecast" && !castAvailable) {
            shell.requirements.offer(["cast-helper"]);
            return false;
        }
        if (!barPresented) problem = "bar";
        else if (device.protocol === "airplay" && missing.includes("doubletake")) problem = "doubletake";
        else if (device.protocol === "airplay" && (!firewall || firewall.state !== "ready")) problem = "firewall";
        if (problem !== "") return false;
        rescan.stop();
        target = device;
        lastName = device.name;
        phase = "connecting";
        attempts = 0;
        retryStart = 0;
        connection.options = shell.settings;
        fill = extending || !connection.options.fill ? "" : device.protocol === "chromecast" ? "pending" : "airplay";
        if (device.protocol === "airplay") closeFinder();
        launch();
        return true;
    }

    function launch() {
        if (locked || !barPresented) return stop(locked ? "locked" : "bar");
        const airplay = target.protocol === "airplay";
        authorized = false;
        prefix = "";
        retryLost = false;
        connection.command = ["python3", helper, target.id].concat(airplay ? Logic.airplayArgs(connection.options) : []);
        connection.stdinEnabled = airplay;
        connection.result = -1;
        connection.running = true;
    }

    function startedMirror() {
        if (phase !== "mirroring") since = Date.now();
        phase = "mirroring";
        retryDeadline.stop();
    }

    function readPrompt(chunk) {
        if (target === null || phase === "stopping" || target.protocol !== "airplay") return;
        prefix = Logic.prompt(prefix, chunk);
        if (prefix === "unsupported" || (prefix === "code" && views === 0)) stop("pairing");
        else if (prefix === "code") {
            authorized = false;
            phase = "code";
        }
    }

    function sendPin(pin) {
        if (phase !== "code" || locked || !barPresented || views === 0 || !connection.running) return false;
        phase = "connecting";
        authorized = true;
        // Process.write queues the bytes before stdinEnabled closes the pipe
        // (Quickshell 0.3.1, Quickshell.Io/Process).
        connection.write(pin + "\n");
        connection.stdinEnabled = false;
        return true;
    }

    function readConnection(line) {
        if (target === null || phase === "stopping") return;
        const event = Logic.airplayLine(line);
        if (event === "saved") authorized = true;
        else if (event === "unverified") authorized = false;
        else if (event === "mirroring") {
            if (authorized) startedMirror();
            else stop("pairing");
        } else if (event === "audio") warning = "audio";
        else if (event === "lost" && phase === "mirroring") retryLost = true;
        else if (event === "pairing" || event === "unavailable" || event === "unreachable") problem = event;
    }

    function connectedProcessEnded() {
        if (phase === "stopping") return finish();
        if (target === null) return;
        if (target.protocol === "chromecast") {
            if (connection.result !== 0 || !checked || !barPresented || locked)
                return stop(problem || "failed");
            const chosen = target;
            const start = output => {
                if (target !== chosen || phase === "stopping") return;
                if (locked || !barPresented || !checked || !finder.running)
                    return stop(locked ? "locked" : !barPresented ? "bar" : "failed");
                if (extending) extendOutput = output;
                castSent = true;
                send(Logic.castStart(chosen, connection.options, extending));
                // cast-helper reserves the target on start. Close discovery
                // as soon as the list gives way to the active session.
                stopDiscovery();
            };
            if (castFreshPicker) {
                castSourceRelease = shell.shareSource.observe(start, (source, filled) => {
                    if (target !== chosen || phase === "stopping") return;
                    // No source is only unproved: enforceLock judges it.
                    if (extending && source !== null && (source.type !== "screen" || source.output !== extendOutput))
                        return stop("failed");
                    if (fill === "applied" && !filled) return stop("fillLost");
                    if (fill === "pending") fill = filled ? "applied" : "skipped";
                    castSource = source;
                }, extending ? "extend" : fill === "pending" ? "fill" : "mirror", cause => {
                    if (target !== chosen || phase === "stopping") return;
                    stop(cause === "cancelled" ? "" : cause || "failed");
                });
                if (castSourceRelease !== null) return;
            }
            if (extending) return stop(pickerOffered ? "failed" : "picker");
            if (fill === "pending") fill = "skipped";
            start();
        } else if (retryLost || (phase === "reconnecting" && problem !== "pairing" && problem !== "unavailable")) {
            if (retryStart === 0 || (retryLost && Date.now() - retryStart >= 30000)) {
                retryStart = Date.now();
                attempts = 0;
            }
            retryDeadline.interval = Math.max(1, 30000 - (Date.now() - retryStart));
            retryDeadline.restart();
            problem = "";
            phase = "reconnecting";
            retry.start();
        } else stop(problem || (connection.result === 0 ? "" : "failed"));
    }

    Timer {
        id: retry
        interval: 3000
        onTriggered: {
            if (!Logic.mayRetry(root.attempts, Date.now() - root.retryStart, root.locked, root.barPresented))
                return root.stop("lost");
            root.attempts++;
            root.launch();
        }
    }
    Timer { id: retryDeadline; onTriggered: root.stop("lost") }
    Process {
        id: connection
        property int result: -1
        property var options: null
        stdout: SplitParser { splitMarker: ""; onRead: data => root.readPrompt(data) }
        stderr: SplitParser { onRead: line => root.readConnection(line) }
        onStarted: if (root.phase === "stopping") signal(15)
        onExited: (code, status) => { result = status === 0 ? code : -1; }
        onRunningChanged: if (!running) root.connectedProcessEnded()
    }

    function stop(reason) {
        if (target === null || phase === "stopping") return "ok";
        phase = "stopping";
        problem = reason;
        if (castSourceRelease !== null) {
            castSourceRelease();
            castSourceRelease = null;
        }
        castSource = null;
        hidden.stop();
        retry.stop();
        retryDeadline.stop();
        if (castSent && finder.running) {
            send({ cmd: "stop" });
            closeFinder();
        } else if (connection.running) {
            connection.stdinEnabled = false;
            connection.signal(15);
            stopDeadline.start();
        } else finish();
        return "ok";
    }

    Timer { id: stopDeadline; interval: 2000; onTriggered: if (connection.running) connection.signal(9) }
    // An end waits for the process this stop ends and for the displays. A
    // finder that only searches keeps running and holds nothing. Each of
    // these calls finish again as it leaves.
    function finish() {
        if (connection.running || (castSent && finder.running)) return;
        stopDeadline.stop();
        if (restoring && (extending || fill !== "")) return;
        castSent = false;
        castSeen = false;
        since = 0;
        warning = "";
        fill = "";
        extendOutput = "";
        phase = "idle";
        target = null;
        if (views > 0) search();
        else closeFinder();
    }
}
