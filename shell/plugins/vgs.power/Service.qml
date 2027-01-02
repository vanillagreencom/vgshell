import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import qs.Commons
import "PowerLogic.js" as Logic

// The Power service is the only reader of Quickshell's UPower service and
// of the power profiles daemon, the only writer of the power profile, and
// the only sender of low-battery notices. Widgets and panels read the
// status value and ask this service through IPC. Quickshell 0.3.1 documents
// UPower.displayDevice and UPower.onBattery.
//
// The profiles come from the daemon through gdbus, never from Quickshell's
// PowerProfiles singleton: in Quickshell 0.3.1 its constructor
// (src/services/upower/powerprofiles.cpp) connects its properties only when
// the daemon answers then or starts on its one launch request, so it never
// reads a daemon that appears later. One `gdbus monitor` child stays up and
// prints a line when the daemon's name gains or loses its owner and on each
// of its signals; every line starts one Properties.GetAll read, which is
// also the first read. gdbus's --system takes its address from
// DBUS_SYSTEM_BUS_ADDRESS when that is set and the standard socket when it
// is not, and monitor writes each line to a pipe as it happens (runs on
// GLib 2.88.3 against a mock daemon on a private bus), so the argv names no
// address.
//
// Installing the daemon's package adds only its D-Bus activation file,
// which makes the name activatable and changes no owner, so the watch
// prints nothing, while bin/vgshell-scan counts an activatable name as
// present. When a scan stops listing the service as missing, one more read
// runs: its GetAll, a method call to an activatable name, starts the
// daemon, and the watch then reports the new owner (dbus-daemon 1.16.2, a
// private bus with a service directory and python-dbusmock 0.38.1 as the
// activated daemon, 2026-10-19).
//
// It is also the power menu's owner: it reads which actions the system
// offers, publishes them as `actions`, registers the `power-menu`
// shortcut that toggles the overlay, and runs each action the overlay
// asks for through `vgshell power <verb>`, the shared power route, keeping
// the request when the overlay closes.
//
// It reads three things of the one system battery. The health is in
// Quickshell's device list. The charge history is UPower's own, asked for
// once each time the flyout opens; its hours are published while the
// flyout is open and the service keeps and logs none of it. What the last
// sleep on battery used is the step in energy between the last reading
// before logind's sleep signal and UPower's own reading after the wake,
// kept in one file with one record that the next such sleep replaces.
//
// It holds Stay awake, the core's idle pause lent through `idle`, which
// the flyout and Power's section start and end through the `stay-awake`
// IPC handler, and it ends the hold when a discharging battery reaches
// the critical threshold.
Item {
    id: root

    property var shell: null
    property bool registered: false
    property var sourceState: ({ ready: false, onBattery: false })
    property var noticeLatch: Logic.latchInitial()
    readonly property int displayOffSeconds: shell === null ? 0 : shell.settings.displayOffSeconds
    readonly property bool locked: shell !== null && shell.session.locked
    readonly property bool covered: shell !== null && shell.session.covered
    property var displayOffDisposer: null
    property var lockedDisplayOffDisposer: null
    readonly property int sleepAfterSeconds: shell === null ? 0 : shell.settings.sleepAfterSeconds
    readonly property string sleepAction: shell === null ? "suspend" : shell.settings.sleepAction
    property var sleepDisposer: null
    property bool sleepAttempted: false
    // What the system allows, by POWER_ACTIONS id and sleep action, from
    // the last availability pass; the pass under way fills `reading`.
    property var allowed: ({})
    property var reading: ({})
    property var reads: []
    property int sleepReadIndex: -1
    property bool sleepReadStale: false
    property int passes: 0
    property bool answered: false
    property bool passAnswered: false
    readonly property var logindBus: Logic.LOGIND
    // Longer than a password check, which this plugin cannot read.
    readonly property int lockedDisplayOffSeconds: 10

    property var profile: Logic.profileView("")
    property var chargeDevice: null
    property var chargeCandidate: null
    property var chargeQueue: []
    property string chargeReadingPath: ""
    property bool chargeReadStale: false
    property bool chargePending: false
    // A refused user action keeps its feedback through automatic readback.
    property string chargeFailure: "none"
    readonly property var chargeLimit: Logic.chargeLimitView(chargeDevice, chargePending, Logic.chargeProblemText(chargeFailure))
    readonly property string chargeInterface: "org.freedesktop.UPower.Device"
    readonly property var chargeBus: ["--system", "--dest", "org.freedesktop.UPower"]
    readonly property var systemBattery: Logic.soleBattery(UPower.devices.values)
    // The system battery the last whole pass over the devices read, and
    // the one the pass under way has found.
    property var batteryRead: null
    property var batteryCandidate: null
    // The battery whose history the open flyout shows, "" for none.
    property bool historyWanted: false
    readonly property string historyPath: historyWanted && systemBattery !== null && batteryRead !== null ? batteryRead.path : ""
    property var historyReader: null
    // A sleep that UPower's reading after the wake has yet to settle.
    property var sleep: null
    property var lastSleep: null
    readonly property string lastSleepPath: Paths.stateDir + "/plugins/vgs.power/last-sleep.json"
    // A daemon line that arrived while a read ran: one more read follows.
    property bool profileReadStale: false
    // The newest profile asked for while a write ran: it is written next.
    property string profileWanted: ""
    // Track the writer's own choice separately from the optimistic mark.
    property string profileWriting: ""
    property string failedProfile: ""
    property var bluetoothWake: ({ state: "checking" })
    property var bluetoothWakeQueue: []
    property var wakeRun: null
    property int wakeGeneration: 0
    readonly property var wakeStep: shell === null ? null : shell.system.state["wake-sources"]
    // Quickshell 0.3.1: Bluetooth.devices is an ObjectModel; values and
    // each device's paired/dbusPath/icon/wakeAllowed are bindable. Reading
    // them here reconciles on device/property changes, without a poll.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Bluetooth/BluetoothDevice
    readonly property string bluetoothKey: JSON.stringify(Bluetooth.devices.values.map(device => ({
        path: device.dbusPath, paired: device.paired, icon: device.icon, wakeAllowed: device.wakeAllowed
    })))
    readonly property bool upowerReady: UPower.displayDevice !== null && UPower.displayDevice.ready === true
    readonly property var battery: Logic.batteryView(UPower.displayDevice, UPower.onBattery)
    // Instance disposal releases the core hold; deliberate disable clears
    // the saved choice too, so turning Power back on does not take a hold.
    property var stayAwakeHold: null
    readonly property bool batteryCritical: shell !== null && Logic.batteryCritical(battery.level, Logic.batteryDischarging(battery), shell.settings.criticalThreshold)
    readonly property bool stayAwakeOn: stayAwakeHold !== null
    readonly property var view: ({ battery: battery, profile: profile, chargeLimit: chargeLimit, stayAwake: { active: stayAwakeOn },
        profileProblem: Logic.profileWriteProblem(failedProfile),
        wakeAbsent: Logic.wakeAbsent(wakeStep),
        soleBattery: systemBattery !== null, health: Logic.batteryHealth(systemBattery), lastSleep: systemBattery === null ? null : lastSleep })
    readonly property string viewKey: JSON.stringify(view)
    readonly property string noticeKey: JSON.stringify({
        battery: battery,
        onBattery: UPower.onBattery,
        low: shell === null ? 20 : shell.settings.lowThreshold,
        critical: shell === null ? 10 : shell.settings.criticalThreshold
    })
    readonly property string sourceKey: JSON.stringify({ ready: upowerReady, onBattery: UPower.onBattery })
    readonly property string profilesInterface: "org.freedesktop.UPower.PowerProfiles"
    readonly property var profilesBus: ["--system", "--dest", profilesInterface, "--object-path", "/org/freedesktop/UPower/PowerProfiles"]
    readonly property bool profilesMissing: shell !== null && shell.requirements.missing.indexOf(profilesInterface) !== -1
    readonly property var diskSleepStep: shell === null ? undefined : shell.system.state["disk-sleep"]
    readonly property string buttonsKey: JSON.stringify(shell === null ? null : {
        key: shell.system.state["power-key"], lid: shell.system.state["lid-switch"],
        powerKeyAction: shell.settings.powerKeyAction, lidAction: shell.settings.lidAction
    })
    // Wake on LAN is a setting of each wired NetworkManager connection,
    // which NetworkManager hands the device when it activates the
    // connection (act_stage2_config in src/core/devices/nm-device-ethernet.c,
    // NetworkManager 1.58.1), so a connection already up takes a new value
    // at its next activation. The wired devices come from
    // Quickshell.Networking (Quickshell 0.3.1 NetworkDevice.type,
    // .connected and .nmManaged, as vgs.network reads them); a device
    // NetworkManager does not manage activates none of its connections, so
    // it does not count. Quickshell lists no connections, so a pass lists
    // them with one nmcli run, then reads each wired one and writes it only
    // when it holds another value. Logic.wakeObserved decides when a pass
    // runs.
    readonly property bool nmcliPresent: shell !== null && shell.requirements.missing.indexOf("nmcli") === -1
    readonly property var wiredDevices: Networking.devices.values.filter(d => d.type === DeviceType.Wired && d.nmManaged)
    readonly property bool ethernetPresent: nmcliPresent && wiredDevices.length > 0
    readonly property bool wakeOn: shell !== null && shell.settings.wakeOnLan === true
    readonly property string wakeWired: wiredDevices.map(d => d.name + ":" + d.connected).sort().join(",")
    readonly property string wakeKey: JSON.stringify({ present: ethernetPresent, on: wakeOn, wired: wakeWired })
    property var wakeState: Logic.wakeInitial()
    // One pass: its flag value, the wired connections still to read, the
    // one read or written now, the first step that failed, and whether a
    // reading asked for a pass while this one ran: one more pass follows.
    property string wakeTarget: ""
    property var wakeQueue: []
    property string wakeConnection: ""
    property string wakeFailure: ""
    property bool wakeStale: false

    onShellChanged: {
        if (shell !== null && stayAwakeHold !== null) stayAwakeHold.update(stayAwakeOptions());
        if (shell === null || registered) return;
        wakeState = Logic.wakeInitial(shell.settings.wakeOnLanChosen);
        registered = true;
        shell.ipc.handle("profile", arg => root.profileRequest(arg));
        shell.ipc.handle("charge-limit", arg => root.chargeLimitRequest(String(arg)));
        shell.ipc.handle("stay-awake", arg => root.stayAwakeRequest(String(arg)));
        shell.ipc.handle("history", arg => { root.historyWanted = arg === "open"; return "ok"; });
        // The step resolves hdparm in safe system directories; the scan
        // can miss an installed command outside the session's PATH.
        shell.ipc.handle("disk-sleep", () => root.diskSleepNeedsInstall()
            ? root.shell.requirements.offer(["hdparm"]) : root.shell.status.act("diskSleep"));
        shell.shortcut.register("power-saver", "Use the power saver profile", () => root.setProfile("power-saver", true));
        shell.shortcut.register("balanced", "Use the balanced profile", () => root.setProfile("balanced", true));
        shell.shortcut.register("performance", "Use the performance profile", () => root.setProfile("performance", true));
        shell.shortcut.register("sleep", "Put the computer to sleep", action => root.requestSleep(action));
        shell.shortcut.register("power-menu", "Open the power menu", () => root.toggleMenu());
        shell.ipc.handle("read-actions", () => { root.readSleepActions(); return "ok"; });
        shell.ipc.handle("action", arg => root.requestAction(String(arg || "")));
        restoreStayAwake();
        profileWatch.running = true;
        chargeWatch.running = true;
        lastSleepFile.path = lastSleepPath;
        readChargeLimits();
        prepareForSleepWatch.running = true;
        shell.status.handleRefresh("sleepActions", () => { root.readSleepActions(); return "ok"; });
        for (const key of ["keyActions", "lidActions"]) shell.status.handleRefresh(key, () => {
            root.readSleepActions();
            return root.shell.system.refresh();
        });
        readSleepActions();
        syncWake();
        publish();
        observeWake();
        checkNotices();
    }
    onViewKeyChanged: publish()
    onHistoryPathChanged: {
        if (historyPath === "") report("batteryHistory", null);
        else if (historyReader === null) readHistory();
    }
    onDiskSleepStepChanged: publish()
    onButtonsKeyChanged: publishButtons()
    onWakeStepChanged: syncWake()
    onBluetoothKeyChanged: syncWake()
    onBluetoothWakeChanged: publish()
    onNoticeKeyChanged: checkNotices()
    onSourceKeyChanged: observeSource()
    onEthernetPresentChanged: publish()
    onWakeKeyChanged: observeWake()
    onProfilesMissingChanged: {
        if (registered && !profilesMissing) readProfiles();
    }
    Component.onCompleted: observeSource()

    onDisplayOffSecondsChanged: {
        watchDisplayOff();
        watchLockedDisplayOff();
    }
    onLockedChanged: watchLockedDisplayOff()
    onCoveredChanged: watchLockedDisplayOff()
    onSleepAfterSecondsChanged: watchSleep()
    onSleepActionChanged: publishSleepActions()
    onBatteryCriticalChanged: {
        if (batteryCritical) {
            releaseStayAwake();
            // A configure write here re-enters the batteryCritical binding.
            // Qt.callLater defers this named method and drops it on deletion:
            // https://doc.qt.io/qt-6.11/qml-qtqml-qt.html#callLater-method
            // https://github.com/qt/qtdeclarative/blob/v6.11.2/src/qml/qml/qqmldelayedcallqueue.cpp
            Qt.callLater(clearInactiveStayAwake);
        }
    }

    // REVISIT(D152): a switch sets a state without a duration.
    function stayAwakeRequest(arg) {
        if (arg === "off") return endStayAwake();
        if (arg !== "on") return "refused: stay-awake=" + JSON.stringify(arg) + " want=on|off";
        if (batteryCritical) return "refused: stay-awake=battery-critical";
        if (stayAwakeHold !== null) return "ok";
        const savedHold = saveStayAwake(true);
        if (savedHold !== "ok") return savedHold;
        takeStayAwake();
        return "ok";
    }

    function stayAwakeOptions() {
        return { keepDisplaysAwake: shell.settings.stayAwakeKeepDisplaysAwake, keepLockingOn: shell.settings.stayAwakeKeepLockingOn };
    }

    function saveStayAwake(wanted) {
        if (shell.settings.stayAwakeOn === wanted) return "ok";
        const reply = shell.configure.set("stayAwakeOn", wanted);
        if (reply !== "ok") console.warn("power: Stay awake persistence " + reply);
        return reply;
    }

    function restoreStayAwake() {
        if (shell.settings.stayAwakeOn !== true) return;
        if (batteryCritical) {
            // The host's key/model bindings are still creating this service.
            Qt.callLater(clearInactiveStayAwake);
            return;
        }
        takeStayAwake();
    }

    function clearInactiveStayAwake() {
        // A newer request may already have taken a hold.
        if (shell !== null && stayAwakeHold === null) saveStayAwake(false);
    }

    function takeStayAwake() {
        stayAwakeHold = shell.idle.stayAwake(stayAwakeOptions());
    }

    function releaseStayAwake() {
        const hold = stayAwakeHold;
        stayAwakeHold = null;
        if (hold !== null) hold.end();
    }

    function endStayAwake() {
        releaseStayAwake();
        return saveStayAwake(false);
    }

    function turnedOff() {
        endStayAwake();
    }

    // As vgs.lock's watchIdle: dispose before replacing. The core owns
    // each watch through this instance's lifetime. Hyprland starts its
    // count at creation, so a new locked watch counts from the lock.
    // Its IdleMonitor observes input and inhibitors (Quickshell 0.3.1):
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Wayland/IdleMonitor
    function watchDisplayOff() {
        if (displayOffDisposer !== null) displayOffDisposer();
        displayOffDisposer = null;
        if (shell === null || displayOffSeconds <= 0) return;
        displayOffDisposer = shell.idle.watch(displayOffSeconds, idle => { if (idle) root.turnDisplaysOff(); }, "displayOff");
    }

    function watchLockedDisplayOff() {
        if (lockedDisplayOffDisposer !== null) lockedDisplayOffDisposer();
        lockedDisplayOffDisposer = null;
        if (shell === null || displayOffSeconds <= 0 || !locked || covered) return;
        lockedDisplayOffDisposer = shell.idle.watch(lockedDisplayOffSeconds, idle => { if (idle) root.turnDisplaysOff(); }, "displayOff");
    }

    function turnDisplaysOff() {
        const reply = shell.compositor.displayPower("off");
        if (reply !== "ok") console.warn("power: display off " + reply);
    }

    function watchSleep() {
        if (sleepDisposer !== null) sleepDisposer();
        sleepDisposer = null;
        sleepAttempted = false;
        if (shell === null || sleepAfterSeconds <= 0) return;
        sleepDisposer = shell.idle.watch(sleepAfterSeconds, idle => {
            if (!idle) root.sleepAttempted = false;
            else if (!root.sleepAttempted) {
                root.sleepAttempted = true;
                root.requestSleep(root.sleepAction);
            }
        }, "sleep");
    }

    function requestSleep(action) {
        const method = Logic.sleepMethod(action, allowed);
        if (method === "") {
            report("sleepProblem", Logic.sleepProblemText("unavailable", Logic.sleepChoices(allowed)));
            return;
        }
        if (sleepRequest.running) return;
        report("sleepProblem", null);
        // logind honors block and delay inhibitors. false prevents an
        // authorization prompt during an unattended idle action.
        // https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html
        sleepRequest.command = ["gdbus", "call"].concat(logindBus, ["--method", "org.freedesktop.login1.Manager." + method, "false"]);
        sleepRequest.completion = null;
        sleepRequest.running = true;
    }

    function toggleMenu() {
        const reply = shell.surfaces.toggle("overlay", "{}");
        if (reply !== "ok") console.warn("power: menu toggle " + reply);
    }

    // The overlay's request for one offered action. `ok` once the run
    // started, which this service then owns; a refusal starts nothing and
    // sends the same notice a failed run sends.
    function requestAction(id) {
        const offered = Logic.actionsView(passes, answered, allowed).offered;
        if (offered.indexOf(id) === -1) return actionFailed(id, "unavailable", "refused: action=" + id + " reason=unavailable");
        if (actionRequest.running) return actionFailed(id, "busy", "refused: action=" + id + " reason=busy");
        actionRequest.completion = null;
        actionRequest.command = ["vgshell", "power", id];
        actionRequest.running = true;
        return "ok";
    }

    // KIND picks the notice; LINE, the keyed reason, goes to the log alone.
    function actionFailed(id, kind, line) {
        console.error("power: action " + line);
        const sent = shell.notify.send(Logic.actionFailurePayload(id, kind));
        if (sent !== "ok") console.warn("power: notify " + sent);
        return line;
    }

    function readSleepActions() {
        if (shell === null) return;
        if (sleepReader.running) {
            sleepReadStale = true;
            return;
        }
        sleepReadStale = false;
        reading = ({});
        // LightDM sets XDG_SEAT_PATH in the session it starts; Quickshell
        // 0.3.1's env() answers null for an unset name.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/Quickshell
        reads = Logic.availabilityReads(Quickshell.env("XDG_SEAT_PATH") || "");
        passAnswered = false;
        sleepReadIndex = 0;
        readNextSleepAction();
    }

    function readNextSleepAction() {
        if (sleepReadIndex === reads.length) {
            allowed = reading;
            passes++;
            answered = passAnswered;
            publishSleepActions();
            if (sleepReadStale) readSleepActions();
            return;
        }
        sleepReader.command = ["gdbus", "call"].concat(reads[sleepReadIndex].args);
        sleepReader.completion = null;
        sleepReader.running = true;
    }

    function publishSleepActions() {
        if (shell === null) return;
        report("actions", Logic.actionsView(passes, answered, allowed));
        report("sleepActions", Logic.sleepChoices(allowed));
        // Explicit launcher actions do not inherit the saved idle method.
        report("sleepRows", [
            { id: "suspend", label: "Sleep", icon: "moon" },
            { id: "hibernate", label: "Hibernate", icon: "snowflake" }
        ].filter(action => Logic.sleepMethod(action.id, allowed) !== ""));
        // This presence gates the same chooser in Power and Settings.
        // Keep an unsupported saved action editable without replacing it.
        const shown = allowed.hibernate === true || allowed["suspend-then-hibernate"] === true
            || Logic.sleepMethod(sleepAction, allowed) === "";
        report("hibernate", shown ? "present" : "absent");
        publishButtons();
    }

    function buttonLabel(value) {
        const labels = { poweroff: "Shut down", suspend: "Sleep", hibernate: "Hibernate", ignore: "Do nothing" };
        return labels[value] || "An action set outside VGS";
    }

    function publishButtons() {
        if (shell === null) return;
        const key = shell.system.state["power-key"];
        const lid = shell.system.state["lid-switch"];
        report("lid", lid && lid.present === true ? "present" : "absent");
        for (const item of [
            { step: key, choices: "keyActions", applied: "powerKeyApplied", setup: "powerKey", saved: shell.settings.powerKeyAction },
            { step: lid, choices: "lidActions", applied: "lidApplied", setup: "lidSwitch", saved: shell.settings.lidAction }
        ]) {
            const step = item.step;
            report(item.choices, step && step.values ? step.values.filter(value => value !== "hibernate" || allowed.hibernate === true)
                .map(value => ({ value: value, label: buttonLabel(value) })) : []);
            report(item.applied, step && step.present === false ? "No lid detected"
                : !step || step.value === null || step.value === undefined ? "Could not check" : buttonLabel(step.value));
            if (!step) continue;
            if (step.present === false) {
                report(item.setup, { hidden: true });
                continue;
            }
            const supported = step.values && step.values.indexOf(item.saved) !== -1 && (item.saved !== "hibernate" || allowed.hibernate === true);
            if (!supported || ["unknown", "denied", "absent"].indexOf(step.state) !== -1) {
                report(item.setup, { tone: "warning", text: "Not available", available: false, action: false,
                    hint: step.state === "unknown" ? "VGS could not check what this computer can do. Open the list to check again."
                        : step.state === "denied"
                        ? "Another settings file on this computer decides this, so VGS does not change it."
                        : "Choose what it does first." });
                continue;
            }
            const matches = step.reason !== "reconcile" && step.value === item.saved;
            report(item.setup, matches ? { tone: "ok", text: "Applied", action: false }
                : { tone: "warning", text: step.state === "nixos" ? "Needs a change in your NixOS configuration" : "Saved, but not in use yet",
                    action: true, actionValue: item.saved });
        }
    }

    function resumeFromSleep(line) {
        if (!Logic.isPrepareForSleepResume(line) || shell === null) return;
        const reply = shell.compositor.displayPower("on");
        if (reply !== "ok") console.warn("power: display on after resume " + reply);
        watchDisplayOff();
        watchLockedDisplayOff();
        watchSleep();
        sleepEnded(Math.floor(Date.now() / 1000));
    }

    // SECONDS is the epoch second of the signal.
    function sleepStarted(seconds) {
        sleep = systemBattery === null || !Logic.energyKnown(batteryRead) ? null : { started: seconds, ended: 0, before: batteryRead };
    }

    function sleepEnded(seconds) {
        if (sleep === null || sleep.ended !== 0) return;
        sleep = Object.assign({}, sleep, { ended: seconds });
        settleSleep();
    }

    function settleSleep() {
        const settled = Logic.sleepSettled(sleep, batteryRead);
        sleep = settled.sleep;
        if (settled.record === null) return;
        lastSleep = settled.record;
        lastSleepWriter.environment = { VGS_LAST_SLEEP: JSON.stringify(lastSleep) };
        lastSleepWriter.exitCode = null;
        lastSleepWriter.running = true;
    }

    function readHistory() {
        historyReader = historyRead.createObject(root, { path: historyPath, command: ["gdbus", "call"].concat(chargeBus,
            ["--object-path", historyPath, "--method", chargeInterface + ".GetHistory"], Logic.HISTORY_ARGUMENTS) });
        historyReader.running = true;
    }

    // A flyout that closed during the read gets nothing, and one that
    // opened again during it takes its answer.
    function finishHistory(path, code, text) {
        historyReader = null;
        if (historyPath === "") return;
        if (path !== historyPath) {
            readHistory();
            return;
        }
        const history = Logic.historyView(code === 0 ? Logic.historyPoints(text) : null, battery.level, Math.floor(Date.now() / 1000));
        if (history.state === "failed") console.warn("power: battery history read exit=" + code);
        report("batteryHistory", history);
    }

    Connections {
        target: UPower
        function onOnBatteryChanged() {
            root.observeSource();
        }
    }

    // `battery` is the presence the Settings page shows the battery fields
    // by (their shownWhen), and `profiles` the one it shows the
    // per-source profile fields and barProfile by: a battery to switch on
    // and a profiles service to switch, since the service is optional,
    // and with no battery the bar shows the profile whatever barProfile
    // says. `profileRule` is
    // the Details line that says how the profile is set on this machine.
    // The status capability keeps a value it already holds, so a repeat
    // write changes nothing.
    function publish() {
        if (shell === null) return;
        publishButtons();
        report("power", root.view);
        report("battery", battery.present ? "present" : "absent");
        report("profiles", battery.present && profile.available ? "present" : "absent");
        report("profileRule", Logic.profileRuleText(battery.present));
        report("ethernet", ethernetPresent ? "present" : "absent");
        if (diskSleepStep !== undefined) {
            const install = diskSleepNeedsInstall();
            report("diskSleepInstall", install ? "present" : "absent");
            report("diskSleep", diskSleepValue(install));
        }
        report("wakeSources", Logic.wakeSourcesValue(wakeStep, bluetoothWake));
    }

    // Read the probe synchronously: its changed handler can run before
    // a binding derived from it updates. Details' direct system action
    // cannot open the missing tool's install as the pane's IPC route can.
    function diskSleepNeedsInstall() {
        return diskSleepStep !== undefined && diskSleepStep.state === "needed" && diskSleepStep.reason === "hdparm-missing";
    }

    // The core probes the step once for all holders. Publish nothing until
    // that reading arrives, so the page keeps its standard Checking state. A
    // state the user cannot act on here offers no action, its hint
    // saying why and what changes that (PluginLogic.statusDeclarationFits).
    // Power's pane draws the same hint beside its own Allow, which raises
    // the hdparm install, so no hint names a Settings step.
    function diskSleepValue(install) {
        switch (diskSleepStep.state) {
        case "absent": return { hidden: true };
        case "ready": return { tone: "ok", text: "Allowed", action: false };
        case "needed": return install ? { tone: "warning", text: "Not allowed", action: false, available: false, hint: "Install hdparm first" }
            : { tone: "warning", text: "Not allowed", action: true };
        case "nixos": return { tone: "warning", text: "Needs a change in your NixOS configuration", action: true };
        case "denied": return { tone: "warning", text: "Set by another program", action: false, available: false, hint: "Another rule on this computer already decides when disks stop. VGS does not change it." };
        case "unknown": return { tone: "warning", text: "Could not check", action: false, available: false, hint: "VGS could not check your hard disks. It checks again each time you open Settings." };
        }
        throw new Error("power: disk-sleep state=" + diskSleepStep.state);
    }

    // Only the ready system step authorizes Bluetooth changes. Each
    // source change replaces the remaining work; an old GetAll result can
    // never start a Set after the step or the paired device list changes.
    function syncWake() {
        wakeGeneration++;
        bluetoothWakeQueue = JSON.parse(bluetoothKey).filter(device => device.paired).map(device => device.path);
        bluetoothWake = { state: "checking" };
        if (!wakeStep || wakeStep.state !== "ready") {
            bluetoothWakeQueue = [];
            wakeDevice.running = false;
        }
        publish();
        Qt.callLater(root.pumpWake);
    }

    function pumpWake() {
        if (!registered || !wakeStep || wakeStep.state !== "ready" || wakeDevice.running) return;
        if (wakeRun !== null && wakeRun.generation !== wakeGeneration) wakeRun = null;
        if (wakeRun === null) {
            if (bluetoothWakeQueue.length === 0) {
                if (bluetoothWake.state !== "failed") bluetoothWake = { state: "ready" };
                return;
            }
            const path = bluetoothWakeQueue[0];
            bluetoothWakeQueue = bluetoothWakeQueue.slice(1);
            wakeRun = { path: path, phase: "read", generation: wakeGeneration };
        }
        const run = wakeRun;
        const args = run.phase === "read" ? ["--method", "org.freedesktop.DBus.Properties.GetAll", "org.bluez.Device1"]
            : ["--method", "org.freedesktop.DBus.Properties.Set", "org.bluez.Device1", "WakeAllowed", run.allowed ? "<true>" : "<false>"];
        wakeDevice.command = ["gdbus", "call", "--system", "--dest", "org.bluez", "--object-path", run.path].concat(args);
        wakeDevice.exitCode = null;
        wakeDevice.running = true;
    }

    function finishWake(code) {
        const run = wakeRun;
        wakeRun = null;
        if (run === null) return;
        if (run.generation === wakeGeneration && wakeStep && wakeStep.state === "ready") {
            const reading = run.phase === "read" ? Logic.bluetoothWakeReading(code, wakeOutput.text)
                : { state: code === 0 ? "written" : "failed", reason: "write-failed" };
            if (reading.state === "failed") {
                bluetoothWake = Logic.bluetoothWakeFailure(reading.reason, wakeErrors.text);
            } else if (reading.state === "supported" && reading.current !== reading.allowed) {
                wakeRun = { path: run.path, phase: "write", allowed: reading.allowed, generation: wakeGeneration };
            }
        }
        Qt.callLater(root.pumpWake);
    }

    function report(key, value) {
        const reply = shell.status.set(key, value);
        if (!shell.status.isOk(reply)) console.error("power: status " + key + " " + reply);
    }

    function profileRequest(arg) {
        const profile = String(arg || "");
        if (!Logic.validProfile(profile)) return "refused: profile=" + profile + " want=power-saver|balanced|performance";
        return setProfile(profile, true);
    }

    function setProfile(name, remember) {
        if (!profile.available) return "refused: profile=unavailable";
        if (!Logic.validProfile(name)) return "refused: profile=" + name + " want=power-saver|balanced|performance";
        if (profile.choices.indexOf(name) === -1) return "refused: profile=" + name + " reason=unavailable";
        writeProfile(name);
        const key = remember === true && shell !== null ? Logic.rememberedSetting(battery.present, UPower.onBattery) : "";
        if (key !== "") {
            const saved = shell.configure.set(key, name);
            if (saved !== "ok") console.warn("power: configure " + saved);
        }
        return name;
    }

    // The mark moves at once; the daemon's signal, or the read after a
    // refused write, then states what the daemon holds.
    function writeProfile(name) {
        failedProfile = "";
        profile = Logic.profileMarked(profile, name);
        if (profileWriter.running) {
            profileWanted = name;
            return;
        }
        profileWanted = "";
        profileWriting = name;
        profileWriter.command = ["gdbus", "call"].concat(profilesBus, ["--method", "org.freedesktop.DBus.Properties.Set", profilesInterface, "ActiveProfile", "<'" + name + "'>"]);
        profileWriter.running = true;
    }

    function readProfiles() {
        if (profileReader.running) {
            profileReadStale = true;
            return;
        }
        profileReadStale = false;
        profileReader.running = true;
    }

    // Quickshell 0.3.1's UPowerDevice has no D-Bus object path or charge
    // threshold API, so enumerate real devices and read their properties.
    // One monitor owns discovery, removal and external threshold changes.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.UPower/UPowerDevice
    // https://upower.freedesktop.org/docs/UPower.html
    function readChargeLimits() {
        if (chargeReader.running) {
            chargeReadStale = true;
            return;
        }
        chargeReadStale = false;
        chargeReadingPath = "";
        chargeCandidate = null;
        batteryCandidate = null;
        chargeReader.command = ["gdbus", "call"].concat(chargeBus, ["--object-path", "/org/freedesktop/UPower", "--method", "org.freedesktop.UPower.EnumerateDevices"]);
        chargeReader.exitCode = null;
        chargeReader.running = true;
    }

    function finishChargeRead(code) {
        if (code !== 0) {
            // UPower is optional. Its name disappearing removes the
            // control; a failed read from an existing service is an error.
            if (Logic.chargeServiceAbsent(chargeErrors.text)) {
                chargeDevice = null;
                batteryRead = null;
                chargePending = false;
                if (chargeReadStale) readChargeLimits();
                return;
            }
            console.warn("power: charge limit read path=" + chargeReadingPath + " exit=" + code);
            chargePending = chargeWriter.running;
            if (chargeDevice !== null && chargeFailure !== "write") chargeFailure = "read";
            if (chargeReadStale) readChargeLimits();
            return;
        }
        if (chargeReadingPath === "") chargeQueue = Logic.chargeDevicePaths(chargeOutput.text);
        else {
            chargeCandidate = Logic.chargeDevice(chargeOutput.text, chargeReadingPath);
            batteryCandidate = Logic.batteryReading(chargeOutput.text, chargeReadingPath) || batteryCandidate;
        }
        if (chargeQueue.length > 0 && chargeCandidate === null) {
            chargeReadingPath = chargeQueue[0];
            chargeQueue = chargeQueue.slice(1);
            chargeReader.command = ["gdbus", "call"].concat(chargeBus, ["--object-path", chargeReadingPath, "--method", "org.freedesktop.DBus.Properties.GetAll", chargeInterface]);
            chargeReader.exitCode = null;
            chargeReader.running = true;
            return;
        }
        chargeDevice = chargeCandidate;
        batteryRead = batteryCandidate;
        settleSleep();
        if (chargeFailure === "read") chargeFailure = "none";
        if (chargeReadStale) readChargeLimits();
        else chargePending = chargeWriter.running;
    }

    function chargeLimitRequest(arg) {
        if (arg !== "on" && arg !== "off") return "refused: charge-limit=invalid";
        if (chargeDevice === null) return "refused: charge-limit=unsupported";
        if (chargePending) return "refused: charge-limit=busy";
        chargeFailure = "none";
        chargePending = true;
        chargeWriter.command = ["gdbus", "call"].concat(chargeBus, ["--object-path", chargeDevice.path, "--method", chargeInterface + ".EnableChargeThreshold", arg === "on" ? "true" : "false"]);
        chargeWriter.exitCode = null;
        chargeWriter.running = true;
        return "ok";
    }

    function finishChargeWrite(code) {
        if (code !== 0) {
            console.warn("power: charge limit write exit=" + code);
            chargeFailure = "write";
        }
        // Never mark the requested state: success and refusal both read
        // the system back. Nothing is stored in VGS settings.
        readChargeLimits();
    }

    function applySourceProfile() {
        if (shell === null || !profile.available) return;
        setProfile(Logic.profileForSource(UPower.onBattery, shell.settings, profile.choices), false);
    }

    function observeSource() {
        const result = Logic.sourceObserved(sourceState, upowerReady, UPower.onBattery, battery.present);
        sourceState = result.state;
        if (result.apply) applySourceProfile();
    }

    function checkNotices() {
        if (shell === null || !battery.present) return;
        const result = Logic.notices(noticeLatch, battery.level, Logic.batteryDischarging(battery), shell.settings.lowThreshold, shell.settings.criticalThreshold);
        noticeLatch = result.latch;
        for (const notice of result.notices) sendNotice(notice);
    }

    function sendNotice(notice) {
        const reply = shell.notify.send(Logic.noticePayload(notice));
        if (reply !== "ok") console.warn("power: notify " + reply);
    }

    function observeWake() {
        if (!registered) return;
        const result = Logic.wakeObserved(wakeState, ethernetPresent, wakeOn, wakeWired);
        wakeState = result.state;
        if (result.write) {
            if (shell.settings.wakeOnLanChosen !== true) {
                const saved = shell.configure.set("wakeOnLanChosen", true);
                if (saved !== "ok") console.warn("power: configure " + saved);
            }
            writeWakeOnLan();
        }
    }

    function writeWakeOnLan() {
        if (wakeLister.running || wakeReader.running || wakeWriter.running) {
            wakeStale = true;
            return;
        }
        wakeStale = false;
        wakeTarget = Logic.wakeTarget(wakeOn);
        wakeFailure = "";
        wakeLister.completion = null;
        wakeLister.running = true;
    }

    // A failed step ends that connection's part of the pass; the others
    // still run, and the field shows the first failure until a pass ends
    // with none.
    function wakeFailed(step, code) {
        console.warn("power: wake-on-lan step=" + step + " connection=" + (wakeConnection || "-") + " code=" + code);
        if (wakeFailure === "") wakeFailure = step;
    }

    function readNextConnection() {
        if (wakeQueue.length === 0) {
            wakeConnection = "";
            const text = Logic.wakeProblemText(wakeFailure, wakeOn);
            report("wakeOnLanProblem", text === "" ? null : text);
            if (wakeStale) writeWakeOnLan();
            return;
        }
        wakeConnection = wakeQueue[0];
        wakeQueue = wakeQueue.slice(1);
        wakeReader.completion = null;
        wakeReader.command = ["nmcli", "-g", "802-3-ethernet.wake-on-lan", "connection", "show", wakeConnection];
        wakeReader.running = true;
    }

    // The exit code of a run that ended on its own, -1 for one a signal
    // ended or that never started, which leaves `completion` null.
    function codeOf(completion) {
        return completion === null || completion.status !== 0 ? -1 : completion.code;
    }

    // Each run ends on runningChanged: a command that fails to start emits
    // only that (shell/Core/SystemSteps.qml), so no exit recorded is a
    // failed start, and the pass goes on.
    Process {
        id: wakeLister
        property var completion: null
        command: ["nmcli", "-t", "-f", "UUID,TYPE", "connection", "show"]
        stdout: StdioCollector { id: wakeListerOut; waitForEnd: true }
        onExited: (code, status) => { wakeLister.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            if (code !== 0) root.wakeFailed("list", code);
            root.wakeQueue = code === 0 ? Logic.wiredConnections(wakeListerOut.text) : [];
            root.readNextConnection();
        }
    }

    Process {
        id: wakeReader
        property var completion: null
        stdout: StdioCollector { id: wakeReaderOut; waitForEnd: true }
        onExited: (code, status) => { wakeReader.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            if (code !== 0) {
                root.wakeFailed("read", code);
                root.readNextConnection();
            } else if (wakeReaderOut.text.trim() === root.wakeTarget) {
                root.readNextConnection();
            } else {
                wakeWriter.completion = null;
                wakeWriter.command = ["nmcli", "connection", "modify", root.wakeConnection, "802-3-ethernet.wake-on-lan", root.wakeTarget];
                wakeWriter.running = true;
            }
        }
    }

    Process {
        id: wakeWriter
        property var completion: null
        onExited: (code, status) => { wakeWriter.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            if (code !== 0) root.wakeFailed("write", code);
            root.readNextConnection();
        }
    }

    // The engine ends the watch with the shell. It ends early when gdbus
    // cannot connect to the system bus or that bus closes; neither leaves
    // a daemon to read, so it is not started again.
    Process {
        id: profileWatch
        command: ["gdbus", "monitor"].concat(root.profilesBus)
        stdout: SplitParser { onRead: () => root.readProfiles() }
        onExited: code => {
            console.warn("power: profile watch ended exit=" + code);
            root.profile = Logic.profileView("");
        }
    }

    // One system-bus monitor owns logind's sleep and wake signals here.
    // The SplitParser is installed before running is set on shell activation.
    Process {
        id: prepareForSleepWatch
        command: ["gdbus", "monitor",
            "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
        stdout: SplitParser { onRead: line => {
            if (Logic.isPrepareForSleepStart(line)) root.sleepStarted(Math.floor(Date.now() / 1000));
            root.resumeFromSleep(line);
            root.readSleepActions();
        } }
        onExited: code => {
            console.warn("power: logind watch ended exit=" + code);
            root.allowed = ({});
            root.publishSleepActions();
        }
    }

    // In Quickshell 0.3.1 clearEnvironment with null passes only the
    // named inherited values. runningChanged also handles FailedToStart,
    // which emits no exited signal; collectors settle before it.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
    Process {
        id: sleepReader
        property var completion: null
        clearEnvironment: true
        environment: ({ PATH: null, DBUS_SYSTEM_BUS_ADDRESS: null, LC_ALL: "C" })
        stdout: StdioCollector { id: sleepReaderOut; waitForEnd: true }
        stderr: StdioCollector { id: sleepReaderErr; waitForEnd: true }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const read = root.reads[root.sleepReadIndex];
            const code = root.codeOf(completion);
            // A read that fails is an action not offered, as on a system
            // with no logind or display manager on its bus: its cause goes
            // to the log as information, not as a warning.
            if (code !== 0) console.info("power: read key=" + read.key + " exit=" + code + " stderr=" + JSON.stringify(sleepReaderErr.text.trim()));
            const next = Object.assign({}, root.reading);
            next[read.key] = Logic.readAnswer(read.judge, code, sleepReaderOut.text);
            root.reading = next;
            if (code === 0) root.passAnswered = true;
            root.sleepReadIndex++;
            root.readNextSleepAction();
        }
    }

    // The one run of `vgshell power <verb>`. It inherits the shell's
    // environment, the session's buses and XDG_SEAT_PATH among it, as the
    // route needs. Quickshell 0.3.1 emits runningChanged also for
    // FailedToStart, which has no exited signal; the collector settles
    // before it.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
    Process {
        id: actionRequest
        property var completion: null
        stderr: StdioCollector { id: actionErrors; waitForEnd: true }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            if (code !== 0) root.actionFailed(command[2], "failed", "argv=" + JSON.stringify(command) + " exit=" + code + " stderr=" + JSON.stringify(actionErrors.text.trim()));
        }
    }

    Process {
        id: sleepRequest
        property var completion: null
        clearEnvironment: true
        environment: ({ PATH: null, DBUS_SYSTEM_BUS_ADDRESS: null, LC_ALL: "C" })
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            if (code !== 0) {
                console.warn("power: sleep request exit=" + code);
                root.report("sleepProblem", Logic.sleepProblemText("failed", []));
            }
        }
    }

    // gdbus has its own bounded call timeout. The device run belongs to
    // this service; destroying the service also ends its Process child.
    Process {
        id: wakeDevice
        property var exitCode: null
        clearEnvironment: true
        environment: ({ PATH: null, DBUS_SYSTEM_BUS_ADDRESS: null, LC_ALL: "C" })
        stdout: StdioCollector { id: wakeOutput; waitForEnd: true }
        stderr: StdioCollector { id: wakeErrors; waitForEnd: true }
        onExited: code => { exitCode = code; }
        // FailedToStart emits runningChanged without exited in 0.3.1.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
        onRunningChanged: if (!running) root.finishWake(exitCode === null ? -1 : exitCode)
    }

    Process {
        id: profileReader
        command: ["gdbus", "call"].concat(root.profilesBus, ["--method", "org.freedesktop.DBus.Properties.GetAll", root.profilesInterface])
        stdout: StdioCollector { id: profileReaderOut; waitForEnd: true }
        onExited: code => {
            root.profile = Logic.profileView(code === 0 ? profileReaderOut.text : "");
            // A read already running at the failure predates the request
            // to check it. Only a fresh, available answer can clear it.
            if (!root.profileReadStale && root.profile.available && root.profile.active === root.failedProfile)
                root.failedProfile = "";
            if (root.profileReadStale) root.readProfiles();
        }
    }

    Process {
        id: profileWriter
        onExited: code => {
            if (code !== 0) {
                console.warn("power: profile write exit=" + code);
                if (root.profileWanted === "") root.failedProfile = root.profileWriting;
                root.readProfiles();
            }
            if (root.profileWanted !== "") root.writeProfile(root.profileWanted);
        }
    }

    Process {
        id: chargeWatch
        command: ["gdbus", "monitor"].concat(root.chargeBus)
        stdout: SplitParser { onRead: line => { if (Logic.chargeSignal(line)) root.readChargeLimits(); } }
    }

    // waitForEnd completes stdout before running becomes false. Failed
    // starts have no exited signal, so runningChanged owns completion.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
    Process {
        id: chargeReader
        property var exitCode: null
        stdout: StdioCollector { id: chargeOutput; waitForEnd: true }
        stderr: StdioCollector { id: chargeErrors; waitForEnd: true }
        onExited: code => { exitCode = code; }
        onRunningChanged: if (!running) root.finishChargeRead(exitCode === null ? -1 : exitCode)
    }

    // One read of the charge history, gone with its text once it ends.
    Component {
        id: historyRead
        Process {
            id: reader
            property string path: ""
            property var exitCode: null
            stdout: StdioCollector { id: historyOutput; waitForEnd: true }
            onExited: code => { exitCode = code; }
            onRunningChanged: {
                if (running) return;
                root.finishHistory(path, exitCode === null ? -1 : exitCode, historyOutput.text);
                reader.destroy();
            }
        }
    }

    FileView {
        id: lastSleepFile
        watchChanges: false
        printErrors: false
        onLoaded: {
            root.lastSleep = Logic.lastSleepRead(text());
            if (root.lastSleep === null) console.warn("power: last sleep record refused file=" + path);
        }
        onLoadFailed: error => {
            if (error !== FileViewError.FileNotFound) console.warn("power: last sleep record unreadable file=" + path + " error=" + FileViewError.toString(error));
        }
    }

    // FileView gives a new file the umask's mode, and this one tells when
    // the computer was in use. The record goes through the environment,
    // which only its user can read, never the argv every user can.
    Process {
        id: lastSleepWriter
        property var exitCode: null
        command: ["bash", "-c", "umask 077 && mkdir -p -- \"${1%/*}\" && printf '%s\\n' \"$VGS_LAST_SLEEP\" >\"$1.next\" && mv -T -- \"$1.next\" \"$1\"", "vgs-last-sleep", root.lastSleepPath]
        onExited: code => { exitCode = code; }
        onRunningChanged: if (!running && exitCode !== 0) console.warn("power: last sleep record not written exit=" + (exitCode === null ? -1 : exitCode));
    }

    Process {
        id: chargeWriter
        property var exitCode: null
        onExited: code => { exitCode = code; }
        onRunningChanged: if (!running) root.finishChargeWrite(exitCode === null ? -1 : exitCode)
    }
}
