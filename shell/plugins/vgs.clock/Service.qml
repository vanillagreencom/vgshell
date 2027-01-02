import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Commons

// The profiles are read once when the service starts and again each time
// the Settings page opens the Open with select, never on a poll: the
// `Local State` of each Chromium-family browser whose command the last
// requirement scan found, published as the `browserProfiles` choices once
// every read has ended (DesktopLaunch.openWithChoices).
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation.
    property var shell: null
    // The shell this service registered with, so a settings change that
    // hands over a new object registers nothing twice.
    property var registeredWith: null
    // A profile read is under way: browser id -> its `Local State` text
    // for each browser read so far, an unreadable one left out, and the ids
    // still being read. An open during a read reads again once it ends.
    property bool reading: false
    property bool readAgain: false
    property var texts: ({})
    property var pending: []
    // The choices last published, as JSON, so an unchanged read writes
    // nothing and an open list keeps its rows.
    property string published: ""

    onShellChanged: {
        if (shell === null || registeredWith !== null) return;
        registeredWith = shell;
        const reply = shell.status.handleRefresh("browserProfiles", () => root.readProfiles());
        if (!shell.status.isOk(reply)) console.warn("vgs.clock: profiles refresh " + reply);
        readProfiles();
        registerZones();
    }

    function registerZones() {
        const choice = shell.status.handleChoice("timeZone", value => root.chooseZone(value));
        if (!shell.status.isOk(choice)) console.warn("vgs.clock: time zone choice " + choice);
        const refresh = shell.status.handleRefresh("timeZones", () => root.readZone());
        if (!shell.status.isOk(refresh)) console.warn("vgs.clock: time zone refresh " + refresh);
        // A saved opt-in is honored once at service startup. Subsequent
        // configuration reads may stop Automatic, but only a deliberate
        // Settings choice may start it in this session.
        if (shell.settings.timeZone === "automatic") enableAutomatic();
        else if (shell.settings.timeZone !== "") clearManual();
        watchZone();
        readZone();
    }

    // Only a Settings choice can request a manual change. A saved request
    // left by a crash is cleared on startup, even if it names a valid zone.
    readonly property string selection: shell === null ? "" : shell.settings.timeZone
    property bool optedIn: false
    readonly property bool automatic: optedIn && selection === "automatic"
    readonly property bool pageViewed: shell !== null && shell.status.viewed
    readonly property int requirementsRevision: shell === null ? -1 : shell.requirements.revision
    onPageViewedChanged: if (pageViewed && registeredWith !== null) readZone()
    onRequirementsRevisionChanged: {
        if (registeredWith === null) return;
        watchZone();
        if (!authoritative) readZone();
    }
    property string confirmed: ""
    // Keep the last displayed zone through a failed read, but require a
    // new reading before treating it as the system's current zone.
    property bool authoritative: false
    property var zones: []
    property string problem: ""
    property string phase: ""
    property bool readPending: false
    property string pendingZone: ""
    property int generation: 0
    property int activeGeneration: 0
    property string targetZone: ""
    property string writeFailure: ""

    // Read only physical connections, and only after opt-in. Network.connected
    // also catches a switch between Wi-Fi networks on the same device.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/NetworkDevice/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Network/
    readonly property string networkKey: !automatic ? "" : JSON.stringify(Networking.devices.values
        .filter(device => device.type === DeviceType.Wifi || device.type === DeviceType.Wired)
        .map(device => [device.name, device.state, device.networks.values.filter(n => n.connected).map(n => n.name).sort()]))
    onNetworkKeyChanged: if (registeredWith !== null && automatic) scheduleLookup()
    onSelectionChanged: {
        if (registeredWith === null) return;
        generation++;
        pendingZone = "";
        if (selection !== "automatic") {
            lookupTimer.stop();
            optedIn = false;
        }
        Qt.callLater(root.clearUnclaimedSelection);
    }

    function clearUnclaimedSelection() {
        // The manager delivers a choice after the setting changes, in the
        // same turn. A restored setting has no such choice to claim it.
        if (!automatic && selection !== "" && pendingZone === "" && (activeGeneration !== generation || targetZone !== selection))
            clearManual();
    }

    function enableAutomatic() {
        optedIn = true;
        scheduleLookup();
    }

    // The first device list can arrive after opt-in, and one connection
    // passes through several states. Discard stale fixes immediately and
    // wait for a full second of stable input before looking up the zone.
    function scheduleLookup() {
        generation++;
        pendingZone = "";
        lookupTimer.restart();
    }

    Timer {
        id: lookupTimer
        interval: 1000
        onTriggered: if (root.automatic) root.requestZone("automatic")
    }

    function clearManual() {
        const reply = shell.configure.unset("timeZone");
        if (reply !== "ok") console.warn("vgs.clock: clear time zone " + reply);
    }

    function chooseZone(value) {
        reportProblem("");
        if (value === "automatic") enableAutomatic();
        else if (value !== "") requestZone(value);
    }

    function requestZone(value) {
        generation++;
        pendingZone = value;
        if (!authoritative) readPending = true;
        Qt.callLater(root.advance);
    }

    function readZone() {
        readPending = true;
        Qt.callLater(root.advance);
    }

    function report(key, value) {
        const reply = shell.status.set(key, value);
        if (!shell.status.isOk(reply)) console.warn("vgs.clock: " + key + " " + reply);
        return shell.status.isOk(reply);
    }

    function reportProblem(message) {
        problem = message;
        report("timeZoneProblem", message === "" ? null : message);
    }

    function publishZone(zone) {
        if (confirmed === zone) return;
        // Refresh the JS engine's local offset before either view reads
        // the new zone. https://doc.qt.io/qt-6/qml-qtqml-date.html#timeZoneUpdated
        Date.timeZoneUpdated();
        confirmed = zone;
        report("confirmedZone", zone);
        // The first offer stands for the unset manual setting. Automatic
        // remains selected while its lookup succeeds or fails.
        const choices = [{ value: zone, label: zone }, { value: "automatic", label: "Automatic" }];
        for (const name of zones)
            if (name !== zone) choices.push({ value: name, label: name });
        if (!report("timeZones", choices)) reportProblem("Clock could not show the time zones. Restart VGS to try again.");
    }

    // All commands share one child. A newer selection or link change can
    // invalidate a lookup, but an issued write always gets a readback.
    function advance() {
        if (phase !== "" || shell === null) return;
        if (readPending) {
            readPending = false;
            if (zones.length === 0) start("list", ["timedatectl", "list-timezones"]);
            else readSystemZone("read");
            return;
        }
        if (pendingZone === "" || pendingZone !== selection) return;
        targetZone = pendingZone;
        pendingZone = "";
        activeGeneration = generation;
        if (!authoritative) {
            finishReadFailure();
        } else if (automatic) {
            const lib = Quickshell.shellDir + "/../bin/lib";
            const helper = decodeURIComponent(String(Qt.resolvedUrl("locate.py")).replace(/^file:\/\//, ""));
            start("locate", ["python3", helper, lib, Quickshell.env("VGSHELL_VERSION") || ""]);
        } else {
            changeZone(targetZone);
        }
    }

    function readSystemZone(step) {
        start(step, ["timedatectl", "show", "--property=Timezone", "--value"]);
    }

    function changeZone(zone) {
        // Only an exact list member can reach argv, including a result from
        // the location helper. Never pass a saved or returned option flag.
        if (!authoritative) {
            finishReadFailure();
        } else if (zones.indexOf(zone) === -1) {
            finish("That time zone is unavailable." + zoneChoiceHint());
        } else if (zone === confirmed) {
            finish("");
        } else {
            targetZone = zone;
            start("set", ["timedatectl", "--no-ask-password", "set-timezone", zone]);
        }
    }

    function finish(message) {
        if (activeGeneration === generation) {
            reportProblem(message === "" || confirmed === "" ? message : message + " Keeping " + confirmed + ".");
            if (!automatic && selection === targetZone) clearManual();
        }
        targetZone = "";
    }

    function finishReadFailure() {
        if (activeGeneration === generation && !automatic && selection === targetZone) clearManual();
        targetZone = "";
    }

    function failedRead(message) {
        authoritative = false;
        reportProblem(message);
    }

    function zoneChoiceHint() {
        return zones.length > 0 && confirmed !== "" ? " Choose a city in Time zone." : " Reopen Clock settings to try again.";
    }

    function locateResult(code, text) {
        if (activeGeneration !== generation || !automatic) {
            targetZone = "";
            return;
        }
        if (code === 0) {
            changeZone(text);
            return;
        }
        const reasons = {
            scan: "Clock could not read nearby Wi-Fi access points from NetworkManager.",
            wifi: "Clock found too few Wi-Fi networks nearby, so it cannot find your location.",
            offline: "Clock could not reach BeaconDB.",
            unknown: "BeaconDB could not find your location from the Wi-Fi networks nearby.",
            ambiguous: "Clock could not determine the time zone precisely."
        };
        if (code === 1 && text === "map") {
            finish("[Install the time zone map](page:vgs.clock/Settings/tool:libKF6I18nLocaleData.so.6) to use Automatic.");
            return;
        }
        const message = code === 1 && Object.prototype.hasOwnProperty.call(reasons, text)
            ? reasons[text] : "Clock could not find your location. It could not tell why.";
        finish(message + zoneChoiceHint());
    }

    function result(step, code, text, errors) {
        if (step === "list") {
            const names = text.split("\n");
            if (code === 0 && names.every(name => /^[A-Za-z0-9_+.-]+(\/[A-Za-z0-9_+.-]+)*$/.test(name) && !name.startsWith("-") && name !== "automatic")) {
                zones = names;
                readPending = true;
            } else failedRead("Clock could not list the system time zones. Reopen Clock settings to try again.");
        } else if (step === "locate") {
            locateResult(code, text);
        } else if (step === "set") {
            writeFailure = code === 0 ? "" : /permission denied|access denied|authentication|not authorized|operation not permitted/i.test(errors)
                ? "The system denied permission to change the time zone. Check your account’s permission to change the system time zone."
                : "Clock could not change the time zone. It could not tell why. Try again.";
            readSystemZone("verify");
        } else if (step === "read" || step === "verify") {
            if (code !== 0 || zones.indexOf(text) === -1) {
                failedRead(step === "verify" ? "Clock could not confirm the change. Reopen Clock settings to check the current time zone."
                    : "Clock could not read the system time zone. Reopen Clock settings to try again.");
                if (step === "verify") finishReadFailure();
                return;
            }
            if (!authoritative) reportProblem("");
            authoritative = true;
            publishZone(text);
            if (step === "verify") {
                finish(writeFailure !== "" ? writeFailure : text === targetZone ? "" : "The system kept a different time zone. Try again.");
            }
        }
    }

    function start(step, argv) {
        phase = step;
        runner.code = -1;
        runner.command = argv;
        deadline.restart();
        runner.running = true;
    }

    function watchZone() {
        if (shell !== null && !zoneMonitor.running && !shell.requirements.missing.includes("dbus-monitor")) zoneMonitor.running = true;
    }

    // timedated replaces /etc/localtime atomically, leaving a file watcher
    // on the old symlink target. Listen only for timedated's property signal
    // and read the zone ourselves. No call activates timedated to subscribe.
    // https://github.com/systemd/systemd/blob/main/src/timedate/timedated.c
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/SplitParser/
    Process {
        id: zoneMonitor
        command: ["dbus-monitor", "--system", "type='signal',sender='org.freedesktop.timedate1',path='/org/freedesktop/timedate1',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',arg0='org.freedesktop.timedate1'"]
        stdout: SplitParser {
            onRead: line => { if (line.trim() === 'string "Timezone"') root.readZone(); }
        }
        onRunningChanged: if (!running) console.warn("vgs.clock: time zone subscription ended")
    }

    // The helper has an eight-second deadline. Bound an unresponsive child
    // as well, and wait for the collectors to finish before reusing it.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    Timer {
        id: deadline
        interval: 10000
        onTriggered: runner.signal(9)
    }
    Process {
        id: runner
        // Process::onFinished emits exited before runningChanged. A failed
        // start emits runningChanged alone (Quickshell 0.3.1 src/io/process.cpp).
        property int code: -1
        environment: ({ LC_ALL: "C", SYSTEMD_COLORS: "0", SYSTEMD_PAGER: "cat" })
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (exitCode, status) => { code = status === 0 ? exitCode : -1; }
        onRunningChanged: {
            if (running) return;
            deadline.stop();
            const step = root.phase;
            root.phase = "";
            root.result(step, code, output.text.trim(), errors.text.trim());
            Qt.callLater(root.advance);
        }
    }

    function readProfiles() {
        if (reading) {
            readAgain = true;
            return;
        }
        const missing = shell.requirements.missing;
        reading = true;
        texts = {};
        pending = DesktopLaunch.BROWSERS.filter(b => missing.indexOf(b.command) === -1).map(b => b.id);
        if (pending.length === 0) {
            publishProfiles();
            return;
        }
        for (const view of profileViews.instances)
            if (pending.indexOf(view.modelData.id) !== -1) Qt.callLater(() => view.read());
    }

    function profileRead(id, text) {
        if (!reading || pending.indexOf(id) === -1) return;
        const next = Object.assign({}, texts);
        if (text !== null) next[id] = text;
        texts = next;
        pending = pending.filter(p => p !== id);
        if (pending.length === 0) publishProfiles();
    }

    function publishProfiles() {
        const choices = DesktopLaunch.openWithChoices(texts);
        reading = false;
        const json = JSON.stringify(choices);
        if (json !== published) {
            const reply = shell.status.set("browserProfiles", choices);
            if (shell.status.isOk(reply)) published = json;
            else console.warn("vgs.clock: profiles publish " + reply);
        }
        if (readAgain) {
            readAgain = false;
            readProfiles();
        }
    }

    // With preload off, reload unloads and text starts the asynchronous
    // read; a reload from inside a view's own handler starts nothing, so
    // each read starts from Qt.callLater. 0.3.1:
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/FileView
    Variants {
        id: profileViews
        model: DesktopLaunch.BROWSERS
        FileView {
            required property var modelData
            function read() {
                reload();
                text();
            }
            path: Paths.configHome + "/" + modelData.config + "/Local State"
            preload: false
            blockLoading: false
            watchChanges: false
            printErrors: false
            onLoaded: root.profileRead(modelData.id, text())
            onLoadFailed: error => {
                if (error !== FileViewError.FileNotFound) console.warn("vgs.clock: profiles unreadable path=" + path + " error=" + FileViewError.toString(error));
                root.profileRead(modelData.id, null);
            }
        }
    }
}
