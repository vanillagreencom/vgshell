import QtQuick
import Quickshell.Io
import Quickshell.Networking
import "VpnLogic.js" as Logic

// One sign-in pause for the current outer link. NetworkManager supplies
// the result Network uses to offer Sign in. The managed exception expires
// in nft, and NordVPN schedules its own reconnect if this service stops.
Item {
    id: root
    required property var controller

    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Networking/
    // NetworkManager supplies the connectivity updates. The existing
    // managed pause follows those updates.
    readonly property string link: !controller.killReady || !Networking.connectivityCheckEnabled ? ""
        : Networking.devices.values.filter(device => device.connected
            && (device.type === DeviceType.Wired || (device.type === DeviceType.Wifi && Networking.wifiEnabled)))
            .map(device => device.name).sort().join(" ")
    readonly property string nativeConnectivity: Networking.connectivity === NetworkConnectivity.Portal ? "portal"
        : Networking.connectivity === NetworkConnectivity.Full ? "full" : "other"
    readonly property string connectivity: link === "" ? "" : nativeConnectivity
    // A lost list has no identity. A disconnected device set is a known
    // change, even if the list did not answer.
    readonly property var outerKey: link === "" ? ""
        : controller.networks.state === "available" ? link + ":" + Logic.networkKey(controller.networks) : null
    readonly property var file: controller.killFile
    readonly property var status: controller.killStatus
    readonly property bool ready: controller.registered && controller.killReady && !controller.profilesMissing
    readonly property bool busy: controller.changeBusy
    readonly property bool actuating: commandKind !== ""
    readonly property bool blocksConnect: session !== null && !["done", "reset-failed", "resume-failed"].includes(session.phase)

    // Network.connected identifies the Wi-Fi association. Its active
    // network objects and the device can arrive separately on startup.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Network/
    readonly property string linkObservationKey: {
        if (Networking.backend !== NetworkBackendType.NetworkManager) return JSON.stringify({ wifi: null, devices: 0 });
        const active = Networking.devices.values.filter(device => device.connected
            && (device.type !== DeviceType.Wifi || Networking.wifiEnabled));
        const wifi = [];
        for (const device of active) {
            if (device.type !== DeviceType.Wifi) continue;
            const networks = device.networks.values.filter(network => network.connected);
            if (networks.length !== 1 || networks[0].name === "" || device.name === "") return JSON.stringify({ wifi: null, devices: active.length });
            wifi.push(JSON.stringify([device.name, networks[0].name]));
        }
        return JSON.stringify({ wifi: wifi.sort(), devices: active.length });
    }
    readonly property var linkObservation: JSON.parse(linkObservationKey)
    property int linkRevision: 0
    property int profileLinkRevision: -1
    property var join: null
    onLinkObservationChanged: {
        linkRevision++;
        observeJoin();
        if (controller.registered && !controller.nordMissing) Qt.callLater(controller.readProfiles);
    }
    readonly property var nordLink: Logic.nordLink(linkObservation, controller.networks, profileLinkRevision === linkRevision)
    readonly property bool checks: Networking.connectivityCheckEnabled && Networking.canCheckConnectivity
    property string nordNotice: "idle"
    property var managedResumeFailure: null
    readonly property bool needsRecovery: ["reconnect-failed", "unconfirmed"].includes(nordNotice)
    readonly property string portal: session?.provider !== "nord" ? nordNotice
        : session.phase === "open" || session.phase === "checking" ? "paused"
        : ["closing", "confirming", "waiting"].includes(session.phase) ? "reconnecting" : nordNotice
    readonly property string problem: [Logic.nordPortalProblem(portal),
        Logic.managedResumeProblem(managedResumeFailure)].filter(text => text !== "").join("\n")

    // File and status updates can come from a single read. Coalesce before
    // deciding, since FileView cannot start a fresh read inside onLoaded.
    readonly property var observed: [ready, outerKey, connectivity, file, status, busy, controller.profiles, controller.leakCheckRunning,
        controller.networks, linkRevision, nordLink, nativeConnectivity, checks, controller.nordMissing]
    onObservedChanged: Qt.callLater(advance)

    property var session: null
    property string commandKind: ""
    property int reads: 0

    function advance() {
        observeJoin();
        if (["kill-switch", "check-unavailable"].includes(nordNotice)
            && (!checks || nativeConnectivity === "full" || controller.nordMissing)) nordNotice = "idle";
        if (managedResumeFailure !== null) {
            const failure = managedResumeFailure;
            const noLongerWanted = file?.kind === "valid" && Logic.portalProfile(file) !== failure.uuid;
            const fresh = controller.profiles.state === "available" && controller.networks !== failure.before;
            const row = fresh ? controller.profiles.rows.find(candidate => candidate.uuid === failure.uuid) : null;
            if (noLongerWanted || (fresh && (!row || (failure.kind === "up" && row.state === "activated"))))
                clearManagedFailure();
        }
        if (session?.provider === "nord") { advanceNord(); return; }
        advanceManaged();
        if (session === null) startNord();
    }

    // A live tunnel proves activation only. A successful profile write
    // confirms the setting, including an explicit off that supersedes it.
    function autoconnectWritten(uuid) {
        if (managedResumeFailure?.uuid === uuid && managedResumeFailure.kind === "enable") clearManagedFailure();
    }

    function clearManagedFailure() {
        managedResumeFailure = null;
        if (session?.phase === "resume-failed") phase("done");
    }

    function advanceManaged() {
        if (!ready || file.kind !== "valid") return;
        const now = Math.floor(Date.now() / 1000);
        const uuid = Logic.portalProfile(file);
        if (session === null) {
            if (busy || !outerKey || uuid === "" || controller.profiles.state !== "available"
                || !controller.profiles.rows.some(row => row.uuid === uuid && row.type === "wireguard")) return;
            if (file.portalUntil !== "0") {
                if (status === null || status.state === "unreachable" || status.state === "unreadable") return;
                // The previous service's link identity is gone. Close
                // its exception before restoring the saved VPN intent.
                session = { provider: "wireguard", uuid: uuid, link: outerKey, until: file.portalUntil, phase: "closing" };
            } else {
                // A running leak check may rely on the closed kernel
                // rule for its outside DNS. Let its bounded read finish.
                if (controller.leakCheckRunning) return;
                const lease = Logic.portalOpen(file, status, outerKey, connectivity, now);
                if (lease === null) return;
                session = Object.assign(lease, { provider: "wireguard", phase: "saving" });
                const reply = controller.writeState(current => {
                    const plan = Logic.portalOpen(current, status, outerKey, connectivity, Math.floor(Date.now() / 1000));
                    return plan?.uuid === lease.uuid && outerKey === lease.link ? { portalUntil: lease.until } : null;
                }, ok => {
                    session = Object.assign({}, session, { phase: ok && file.portalUntil === lease.until ? "opening" : "done" });
                    requestRead();
                    Qt.callLater(advance);
                });
                if (reply !== "ok") session = null;
                return;
            }
        }
        if (session.phase === "saving" || session.phase === "clearing") return;
        if (session.phase === "opening" || session.phase === "open") {
            if (uuid !== session.uuid || file.mode === "off" || Logic.portalShouldClose(session, outerKey, connectivity, now)) {
                phase("closing");
            } else if (session.phase === "opening" && !busy && status?.reason === "portal-open" && status.profile === session.uuid) {
                phase("open");
                run("disable");
            } else if (session.phase === "opening") requestRead();
        }
        if (session.phase === "wait-expiry" && now >= Number(session.until)) {
            waitForClosed();
            return;
        }
        if (["open", "opening", "wait-expiry"].includes(session.phase) && !expiry.running) startExpiry();
        if (session.phase === "closing" && !controller.killBusy) {
            if (file.portalUntil === Logic.PORTAL_CLOSED || file.portalUntil === "0") {
                waitForClosed();
                return;
            }
            phase("clearing");
            const reply = controller.writeState(current => current.kind === "valid" && current.portalUntil !== "0"
                ? { portalUntil: Logic.PORTAL_CLOSED } : null, ok => {
                    if (ok && [Logic.PORTAL_CLOSED, "0"].includes(file.portalUntil)) waitForClosed();
                    else {
                        // The writer's own busy signal can wake this
                        // instance. Let nft expire the lease without
                        // another attempt against the same directory.
                        phase("wait-expiry");
                        Qt.callLater(advance);
                    }
                });
            if (reply !== "ok") phase("closing");
        }
        if (session.phase === "closed" && !busy && controller.profiles.state === "available") {
            const row = controller.profiles.rows.find(candidate => candidate.uuid === uuid && candidate.type === "wireguard");
            if (uuid !== session.uuid || !row) phase("done");
            else if (status !== session.before && Logic.portalClosed(file, status)) {
                phase("resuming");
                session = Object.assign({}, session, { name: row.name });
                run("enable");
            } else requestRead();
        }
        if (session.phase === "done" && !busy && (connectivity === "full" || (outerKey !== null && outerKey !== session.link))) {
            if (file.portalUntil === "0") { session = null; Qt.callLater(advance); return; }
            const stored = file.portalUntil;
            phase("resetting");
            const reply = controller.writeState(current => current.kind === "valid" && current.portalUntil === stored
                && (stored === Logic.PORTAL_CLOSED || Number(stored) <= now) ? { portalUntil: "0" } : null,
                ok => { if (ok && file.portalUntil === "0") session = null; else phase("reset-failed"); });
            if (reply !== "ok") phase("done");
        }
    }

    function observeJoin() {
        if (!controller.registered) return;
        const current = Logic.nordJoin(join, linkObservation.wifi, controller.networks);
        if (current === join) return;
        join = current;
        if (["kill-switch", "check-unavailable"].includes(nordNotice)) nordNotice = "idle";
    }

    function startNord() {
        if (join === null || !join.pending || busy || nordLink === null || controller.leakCheckRunning) return;
        join = Object.assign({}, join, { pending: false });
        if (nordLink === "" || controller.nordMissing || !checks || controller.profiles.activeCount !== 0) return;
        session = { provider: "nord", phase: "probing", link: nordLink, generation: join.generation, revision: linkRevision };
        run("nord-precheck");
    }

    function nordCheckCurrent() {
        return checks && join.generation === session.generation && nordLink === session.link
            && linkRevision === session.revision;
    }

    function managedTakesPriority(confirmedPortal) {
        if (!ready || file.kind !== "valid") return false;
        const uuid = Logic.portalProfile(file);
        return controller.profiles.state === "available" && controller.profiles.rows.some(row => row.uuid === uuid && row.type === "wireguard")
            && (file.portalUntil !== "0" || Logic.portalOpen(file, status, outerKey, confirmedPortal ? "portal" : connectivity, Math.floor(Date.now() / 1000)) !== null);
    }

    // The existing profile poll checks for user cancellation or a changed
    // kill switch. No external app status is read in the ordinary idle case.
    function profilePolled() {
        if (session?.provider === "nord") {
            advanceNord();
            if (!busy && session?.phase === "open") run("nord-observe");
        } else if (!busy && !controller.nordMissing) {
            if (nordNotice === "kill-switch") run("nord-blocked-status");
            else if (needsRecovery) run("nord-recovery");
        }
    }

    function advanceNord() {
        if (busy) return;
        const now = Date.now();
        const current = !checks || join.generation !== session.generation ? "" : nordLink;
        if (session.phase === "open" && Logic.portalShouldClose(session, current, nativeConnectivity, now)) {
            closeNord();
        } else if (session.phase === "waiting" && (now >= session.until || controller.networks !== session.before)) {
            phase("confirming");
            run("nord-confirm");
        } else if (["open", "waiting"].includes(session.phase) && !expiry.running) startExpiry();
    }

    function closeNord() {
        phase("closing");
        run("nord-guard");
    }

    function finishNord(notice) {
        expiry.stop();
        // A new join may be ineligible while the last reconnect still
        // needs attention. Only Connected clears that warning.
        if (session.phase !== "probing" || !needsRecovery) nordNotice = notice;
        session = null;
        Qt.callLater(advance);
    }

    function nordReadFailed(kind, code) {
        console.warn("vpn: operation=portal-" + kind + " completion=" + controller.completionWord(code) + " code=" + code);
    }

    function endedNord(kind, code, text) {
        const now = Date.now();
        switch (kind) {
        case "nord-precheck":
            const fresh = Logic.nordPortalCheck(code, text);
            if (fresh === "unreadable") nordReadFailed(kind, code);
            if (!nordCheckCurrent() || fresh === "" || controller.nordMissing || managedTakesPriority(fresh === "portal")) finishNord("idle");
            else if (fresh === "unreadable") finishNord("check-unavailable");
            else run("nord-settings");
            break;
        case "nord-settings":
            const kill = Logic.nordKillSwitch(code, text);
            if (kill === "unreadable") nordReadFailed(kind, code);
            if (!nordCheckCurrent() || controller.nordMissing || managedTakesPriority()) finishNord("idle");
            else if (kill === "unreadable") finishNord("check-unavailable");
            else {
                session = Object.assign({}, session, { kill: kill });
                run("nord-status");
            }
            break;
        case "nord-status":
            const state = Logic.nordStatus(code, text).state;
            if (state === "unreadable") nordReadFailed(kind, code);
            if (state === "connected") nordNotice = "idle";
            if (!nordCheckCurrent() || controller.nordMissing || nativeConnectivity === "full"
                || controller.profiles.activeCount !== 0 || managedTakesPriority()) finishNord("idle");
            else if (state === "unreadable") finishNord("check-unavailable");
            else if (state !== "connected") finishNord("idle");
            else if (session.kill === "enabled") finishNord("kill-switch");
            else {
                // D157 permits only this connected, kill-switch-off pause.
                session = Object.assign({}, session, { phase: "pausing", until: now + Logic.PORTAL_SECONDS * 1000 });
                run("nord-pause");
            }
            break;
        case "nord-pause":
            if (!Logic.nordPauseAcknowledged(code, text)) { finishNord("unconfirmed"); break; }
            session = Object.assign({}, session, { acknowledged: now });
            if (!nordCheckCurrent() || now >= session.until) closeNord();
            else {
                phase("checking");
                run("nord-postcheck");
            }
            break;
        case "nord-postcheck":
            const post = Logic.nordPortalCheck(code, text);
            if (post === "unreadable") nordReadFailed(kind, code);
            if (!nordCheckCurrent() || post !== "portal"
                || Logic.portalShouldClose(session, nordLink, nativeConnectivity, now)) closeNord();
            else { phase("open"); startExpiry(); }
            break;
        case "nord-observe":
        case "nord-guard":
            const live = Logic.nordStatus(code, text);
            if (live.state === "unreadable") nordReadFailed(kind, code);
            if (live.state === "connected" || (live.state === "disconnected" && now < session.until)) finishNord("idle");
            else if (live.state === "connecting") waitForNord(now + Logic.ACTION_MS, false);
            else if (!Logic.nordOwnsPause(session, live, session.readStarted, now)) finishNord("unconfirmed");
            else if (kind === "nord-guard") run("nord-connect");
            else Qt.callLater(advance);
            break;
        case "nord-connect":
            if (code !== 0) console.warn("vpn: operation=portal-nord-connect completion=" + controller.completionWord(code) + " code=" + code);
            session = Object.assign({}, session, { until: now + Logic.ACTION_MS, connectFailed: code > 0 });
            phase("confirming");
            run("nord-confirm");
            break;
        case "nord-confirm":
            const confirmed = Logic.nordStatus(code, text).state;
            if (confirmed === "unreadable") nordReadFailed(kind, code);
            if (confirmed === "connected") finishNord("idle");
            else if (confirmed === "connecting" && now < session.until) waitForNord(session.until, session.connectFailed);
            else finishNord(session.connectFailed ? "reconnect-failed" : "unconfirmed");
            break;
        case "nord-recovery":
            if (Logic.nordStatus(code, text).state === "connected") nordNotice = "idle";
            break;
        case "nord-blocked-status":
            const blocked = Logic.nordStatus(code, text).state;
            if (blocked === "unreadable") nordReadFailed(kind, code);
            if (nordNotice === "kill-switch" && blocked === "unreadable") nordNotice = "check-unavailable";
            else if (nordNotice === "kill-switch" && blocked === "connected") run("nord-blocked-settings");
            else nordNotice = "idle";
            break;
        case "nord-blocked-settings":
            const refreshed = Logic.nordKillSwitch(code, text);
            if (refreshed === "unreadable") nordReadFailed(kind, code);
            if (nordNotice === "kill-switch" && refreshed !== "enabled")
                nordNotice = refreshed === "unreadable" ? "check-unavailable" : "idle";
            break;
        }
    }

    function waitForNord(until, connectFailed) {
        session = Object.assign({}, session, { phase: "waiting", until: until, before: controller.networks, connectFailed: connectFailed });
        startExpiry();
    }

    function startExpiry() {
        const deadline = session.provider === "nord" ? session.until : Number(session.until) * 1000;
        expiry.interval = Math.max(1, Math.min(Logic.PORTAL_SECONDS * 1000, deadline - Date.now()));
        expiry.start();
    }
    function waitForClosed() {
        phase("closed");
        // An answer read before the write or deadline cannot confirm
        // that the kernel removed the exception.
        session = Object.assign({}, session, { before: status });
        requestRead();
    }
    function phase(next) {
        session = Object.assign({}, session, { phase: next });
        reads = 0;
        statusRetry.stop();
        if (!["opening", "open", "wait-expiry"].includes(next)) expiry.stop();
    }
    function requestRead() {
        if (statusRetry.running || reads * Logic.ARM_RETRY_MS >= Logic.ARM_WAIT_MS) return;
        reads++;
        statusRetry.start();
        controller.readKillStatus();
    }
    function run(kind) {
        commandKind = kind;
        actor.completion = null;
        const nord = kind.startsWith("nord-");
        if (kind === "nord-guard" || kind === "nord-observe") session = Object.assign({}, session, { readStarted: Date.now() });
        const argv = kind === "nord-postcheck" ? Logic.NORD_PORTAL_ARGV["nord-precheck"]
            : ["nord-guard", "nord-confirm", "nord-observe", "nord-blocked-status", "nord-recovery"].includes(kind) ? Logic.NORD_PORTAL_ARGV["nord-status"]
            : kind === "nord-blocked-settings" ? Logic.NORD_PORTAL_ARGV["nord-settings"] : Logic.NORD_PORTAL_ARGV[kind];
        actor.command = nord ? argv : Logic.portalCommand(kind, session.uuid);
        commandDeadline.interval = nord && kind !== "nord-connect" ? Logic.WATCHDOG_MS : Logic.ACTION_MS;
        commandDeadline.restart();
        actor.running = true;
    }
    function ended(code, text) {
        const kind = commandKind;
        commandDeadline.stop();
        if (kind.startsWith("nord-")) {
            commandKind = "";
            endedNord(kind, code, text);
            return;
        }
        if (code !== 0 && !(kind === "down" && Logic.downOutcome(code) === "inactive"))
            console.warn("vpn: operation=portal-" + kind + " completion=failed code=" + code);
        if (kind === "disable" && code === 0 && session.phase === "open") {
            run("down");
            return;
        }
        if (kind === "enable" && code === 0 && status?.reason !== "tunnel-up") {
            run("up");
            return;
        }
        commandKind = "";
        if (kind === "enable" || kind === "up")
            managedResumeFailure = code === 0 ? null : { kind: kind, uuid: session.uuid, name: session.name, before: controller.networks };
        // Keep the marker if NetworkManager could not restore autoconnect.
        // A restart can still recover it, and a manual Reconnect is allowed.
        if (kind === "enable" && code !== 0) phase("resume-failed");
        else if (kind === "enable" || kind === "up") phase("done");
        else if (code !== 0 && !(kind === "down" && Logic.downOutcome(code) === "inactive") && session.phase === "open") phase("closing");
        controller.readProfiles();
        Qt.callLater(advance);
    }
    Timer { id: expiry; objectName: "vpn-portal-expiry"; onTriggered: root.advance() }
    Timer { id: statusRetry; interval: Logic.ARM_RETRY_MS; onTriggered: root.advance() }
    Timer { id: commandDeadline; interval: Logic.ACTION_MS; onTriggered: actor.signal(9) }
    // Process owns the child and emits runningChanged on failure to
    // start. https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    Process {
        id: actor
        property var completion: null
        clearEnvironment: true
        environment: root.controller.nmcliEnvironment
        stdout: StdioCollector { id: output; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        onExited: (code, status) => { actor.completion = { code: code, status: status }; }
        onRunningChanged: if (!running && root.commandKind !== "") root.ended(root.controller.codeOf(completion), output.text)
    }
}
