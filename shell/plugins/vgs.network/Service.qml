import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "NetworkLogic.js" as Logic

// One scanner owner for every open network surface. Leases are keyed by
// the QML instance; closing one view cannot turn another view's scan off.
Item {
    id: root
    property var shell: null
    property bool registered: false
    property var leases: ({})
    property var scannerDevice: null
    property string serviceState: "unavailable"
    property string access: "unavailable"
    property var operation: null
    property var joinFeed: null
    property var joinDone: null
    readonly property string joinHelperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/join-network")).replace(/^file:\/\//, ""))
    readonly property string hotspotHelperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/hotspot")).replace(/^file:\/\//, ""))
    property var hotspotReading: Logic.hotspotReply("")
    property string hotspotPending: ""
    property string hotspotOwner: ""
    property var hotspotFeed: null
    property bool hotspotProbeCurrent: false
    property bool hotspotProbeReplied: false
    property string hotspotProblem: ""
    // The interface NetworkManager's live hotspot activation occupies, and
    // the mode of the start in flight.
    // Unresolved until the first status read completes: a hotspot that
    // outlived an earlier instance may hold the station card.
    property var hotspotOwnership: ({ resolved: false, device: "" })
    // A lost reply's fresh read waits behind a read already running.
    property bool hotspotReconcileQueued: false
    property string hotspotRequestMode: ""
    // A new view session or a lost source starts a new generation; a reply
    // from an older one publishes no live state.
    property int hotspotGeneration: 0
    property int hotspotActionGeneration: 0
    // The profile VersionId NetworkManager last reported no password for.
    property real hotspotMissingVersion: -1
    readonly property var hotspotStep: shell === null ? undefined : shell.system.state["wifi-hotspot"]
    readonly property var hotspotTools: shell === null ? [] : (hotspotStep?.reason === "iw-missing" ? ["iw"] : [])
        .concat(shell.requirements.missing.includes("dnsmasq") ? ["dnsmasq"] : [])
    readonly property var hotspot: Logic.hotspotView(hotspotReading, hotspotStep, hotspotPending,
        Logic.writable(state) && nmcliPresent, Networking.wifiEnabled && Networking.wifiHardwareEnabled,
        hotspotDevice !== null && hotspotDevice.connected, hotspotProblem, hotspotTools,
        hotspotMissingVersion === hotspotReading.version)
    readonly property var action: operation === null ? ({ kind: "idle" }) : ({
        kind: operation.kind === "psk" ? "connect" : operation.kind, key: operation.key, known: operation.known
    })
    // Native methods return no result for a D-Bus refusal. One watchdog
    // bounds an unacknowledged request and an observed transition.
    readonly property int requestTimeout: 10000
    readonly property int transitionTimeout: 120000
    readonly property int terminalGrace: 1000
    property var prompt: null
    property string problem: ""
    property var detailBook: Logic.NO_DETAILS
    readonly property var securityVariants: ({
        Wpa3SuiteB192: WifiSecurityType.Wpa3SuiteB192, Sae: WifiSecurityType.Sae,
        Wpa2Eap: WifiSecurityType.Wpa2Eap, Wpa2Psk: WifiSecurityType.Wpa2Psk,
        WpaEap: WifiSecurityType.WpaEap, WpaPsk: WifiSecurityType.WpaPsk,
        StaticWep: WifiSecurityType.StaticWep, DynamicWep: WifiSecurityType.DynamicWep,
        Leap: WifiSecurityType.Leap, Owe: WifiSecurityType.Owe, Open: WifiSecurityType.Open,
        Unknown: WifiSecurityType.Unknown
    })
    readonly property var failureVariants: ({
        NoSecrets: ConnectionFailReason.NoSecrets, WifiAuthTimeout: ConnectionFailReason.WifiAuthTimeout,
        WifiClientFailed: ConnectionFailReason.WifiClientFailed
    })
    readonly property var devices: Networking.devices.values.filter(d => d.name !== "vgs-ap0")
    readonly property var wifiDevice: devices.find(d => d.type === DeviceType.Wifi) || null
    readonly property var hotspotDevice: {
        const candidates = devices.filter(d => d.type === DeviceType.Wifi && d.nmManaged);
        const linked = candidates.filter(d => d.connected);
        return linked.length === 1 ? linked[0] : candidates.length === 1 ? candidates[0] : null;
    }
    // A single-radio hotspot runs on the station device itself; the station
    // probe cannot see that card while it is in AP mode.
    readonly property bool hotspotSingleStart: hotspotRequestMode === "single-radio" && ["start", "configure"].includes(hotspotPending)
    readonly property var hotspotRadio: Logic.hotspotRadio(hotspotOwnership, wifiDevice === null ? "" : wifiDevice.name, hotspotSingleStart)
    readonly property bool hotspotOwnsRadio: hotspotRadio.owned
    readonly property bool hotspotRadioHeld: hotspotRadio.held
    readonly property var wifiObjects: wifiDevice && !hotspotOwnsRadio ? wifiDevice.networks.values : []
    readonly property var wifiRows: Logic.ordered(wifiObjects.map(n => ({
        key: JSON.stringify([n.device.name, n.name]), name: n.name, interface: n.device.name,
        strength: Logic.strength(n.signalStrength), security: Logic.enumName(n.security, securityVariants),
        known: n.known, connected: n.connected, changing: n.stateChanging
    })))
    readonly property var wiredRows: Logic.ethernetOrdered(devices.filter(d => d.type === DeviceType.Wired).map(d => ({
        name: d.name, connected: d.connected, managed: d.nmManaged, autoconnect: d.autoconnect,
        speed: d.linkSpeed, link: d.hasLink, state: Logic.ethernetState(d.nmManaged, d.connected, d.hasLink)
    })))
    readonly property bool backendAvailable: Networking.backend === NetworkBackendType.NetworkManager
    readonly property bool managed: devices.length === 0 || devices.some(d => d.nmManaged)
    readonly property bool connected: devices.some(d => d.connected && (d.type !== DeviceType.Wifi || (Networking.wifiEnabled && !hotspotOwnsRadio)))
    // Quickshell's Network.connected follows the active connection on each
    // device, so switching Wi-Fi on the same adapter clears the memory.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Network/
    readonly property var portalObservation: Logic.portalObservation(devices
        .filter(d => d.type === DeviceType.Wired || d.type === DeviceType.Wifi)
        .map(d => [d.name, d.connected && (d.type === DeviceType.Wired || (Networking.wifiEnabled && !hotspotOwnsRadio))
            ? d.networks.values.filter(n => n.connected).map(n => n.name).sort() : null]))
    readonly property string portalConnectionKey: portalObservation.key
    property int connectivityGeneration: 0
    property var connectivityRequest: null
    // Quickshell reports the last NetworkManager result before a new check.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Networking/Networking/
    readonly property string nativeConnectivity: Logic.enumName(Networking.connectivity, ({
        Unknown: NetworkConnectivity.Unknown, None: NetworkConnectivity.None,
        Limited: NetworkConnectivity.Limited, Portal: NetworkConnectivity.Portal, Full: NetworkConnectivity.Full
    }))
    property string checkedConnectivity: nativeConnectivity
    property var previousPortalObservation: null  // Before the first connected device appears.
    property bool portalRemembered: false
    property string connectivityProblem: ""
    readonly property string state: Logic.state(serviceState, backendAvailable, managed, access,
        connected, checkedConnectivity, Networking.connectivityCheckEnabled,
        Networking.wifiEnabled, wifiDevice !== null)
    readonly property int leaseCount: Object.keys(leases).length
    readonly property bool portalAvailable: portalConnectionKey !== "" && (state === "portal" || (state === "limited" && portalRemembered))
    readonly property bool nmcliPresent: shell !== null && shell.requirements.missing.indexOf("nmcli") === -1
    readonly property string routerLink: leaseCount > 0 && nmcliPresent && access === "allowed" && Logic.writable(state)
        && wifiDevice?.nmManaged && !hotspotRadioHeld && hotspotPending === "" && operation === null
        && wifiRows.filter(row => row.connected).length === 1 ? portalConnectionKey : ""
    property int routerGeneration: 0
    property var routerOffer: null
    property var routerRequest: null
    property string routerReadProblem: ""
    readonly property bool routerBusy: routerRequest !== null && !["discover", "profile"].includes(routerRequest.phase)
    readonly property var dnsSteps: shell === null ? ({}) : shell.system.state
    readonly property var dns: dnsReading()

    function dnsReading() {
        const providers = ["cloudflare", "google", "custom"];
        const steps = providers.map(provider => dnsSteps["dns-" + provider]);
        // SystemSteps has no readings before its first report.
        if (steps.some(step => step === undefined))
            return { kind: "pending", provider: "", ready: "", hint: "", disabledReason: "VGS is still checking your DNS provider." };
        const unavailable = steps.find(step => !["ready", "needed", "nixos"].includes(step.state));
        if (unavailable !== undefined) {
            const resolver = dnsSteps["service-resolved"];
            const stopped = unavailable.reason === "resolved-inactive";
            const startResolver = stopped && resolver?.state === "needed" && resolver.reason === "inactive";
            const reason = stopped && resolver?.reason === "resolv-conf-not-stub" ? "stopped-bypass"
                : stopped ? resolver?.reason : unavailable.reason;
            const causes = {
                "inactive": "The DNS service is stopped. Start it to set the provider here.",
                "unit-missing": "The DNS service systemd-resolved is missing. Install it to set the provider here.",
                "unit-masked": "The DNS service systemd-resolved is masked. Remove the mask before starting the service.",
                "unit-static": "The DNS service systemd-resolved cannot start at startup. Set the provider where you manage DNS.",
                "stopped-bypass": "This computer does not use systemd-resolved for DNS. Set the provider where you manage DNS for /etc/resolv.conf.",
                "resolv-conf-not-stub": "systemd-resolved is running, but this computer does not use it for DNS. To set the provider here, point /etc/resolv.conf to /run/systemd/resolve/stub-resolv.conf.",
                "foreign-dropin": "The file /etc/systemd/resolved.conf.d/60-vgs-dns.conf is not from VGS. Remove it first.",
                "networkmanager-missing": "Install NetworkManager to get nmcli and change the DNS provider.",
                "networkmanager-inactive": "Start NetworkManager first.",
                "no-profile": "Connect to a Wi-Fi or wired network first."
            };
            return { kind: "unavailable", provider: "", ready: "", hint: "", startResolver: startResolver,
                disabledReason: causes[reason] || "The DNS provider could not be read. Check the network services and try again." };
        }
        // probe_all preserves the reason when needed becomes nixos. The
        // same status actions open core configuration guidance there.
        const configurationManaged = steps.some(step => step.state === "nixos");
        const guidance = configurationManaged ? "NixOS decides DNS. Choose a provider to see what to add to your configuration." : "";
        const ready = steps.findIndex(step => step.state === "ready");
        if (ready >= 0) return { kind: "ready", provider: providers[ready], ready: providers[ready], configurationManaged: configurationManaged, hint: guidance, disabledReason: "" };
        if (steps.some(step => step.reason === "foreign"))
            return { kind: "foreign", provider: "", ready: "", configurationManaged: configurationManaged, hint: ["If you choose a provider, it replaces your own DNS servers until you go back to the network default", guidance].filter(Boolean).join(". "), disabledReason: "" };
        if (steps.some(step => step.reason === "partial"))
            return { kind: "partial", provider: "", ready: "", configurationManaged: configurationManaged, hint: ["Some saved networks do not use your DNS provider. Choose it again to change them all.", guidance].filter(Boolean).join(" "), disabledReason: "" };
        return { kind: "default", provider: "default", ready: "", configurationManaged: configurationManaged, hint: guidance, disabledReason: "" };
    }
    readonly property var snapshot: ({ state: state, access: access, text: Logic.summary({ state: state, wifi: wifiRows, ethernet: wiredRows }),
        connectivity: connectivityProblem === "" ? checkedConnectivity : "Unknown",
        wifi: wifiRows, ethernet: wiredRows, wifiEnabled: Networking.wifiEnabled,
        wifiHardwareEnabled: Networking.wifiHardwareEnabled, hasWifi: wifiDevice !== null,
        wifiAutoconnect: wifiDevice ? wifiDevice.autoconnect : false, wifiInterface: wifiDevice ? wifiDevice.name : "",
        writable: Logic.writable(state) && !routerBusy, portalAvailable: portalAvailable,
        routerAvailable: routerOffer !== null, routerReady: routerRequest === null,
        action: action, prompt: prompt, problem: problem || routerReadProblem || connectivityProblem, details: detailBook.readings, dns: dns,
        hotspot: hotspot, hotspotOwnsRadio: hotspotRadioHeld })

    // nmcli waits for a fresh result; only its current link may publish.
    // https://networkmanager.dev/docs/api/latest/nmcli.html#networking
    // NetworkManager answers a check without network-control access with
    // "Not authorized to recheck connectivity" (NetworkManager 1.58).
    function checkConnectivity() {
        if (portalConnectionKey === "" || !Logic.canCheckAccess(access) || !Networking.canCheckConnectivity || !Networking.connectivityCheckEnabled || !nmcliPresent) return;
        if (connectivityProbe.running || connectivityRequest !== null) return;
        connectivityRequest = { key: portalConnectionKey, generation: connectivityGeneration };
        connectivityProbe.running = true;
    }
    function finishConnectivity(text, code) {
        const pending = connectivityRequest;
        connectivityRequest = null;
        if (pending === null) return;
        if (pending.key !== portalConnectionKey || pending.generation !== connectivityGeneration) {
            Qt.callLater(root.checkConnectivity);
            return;
        }
        const value = Logic.checkedConnectivity(text, code);
        if (value === "Unknown") {
            connectivityProblem = "NetworkManager could not confirm internet access. VGS will check again.";
            console.warn("network: connectivity check unavailable exit=" + code);
            return;
        }
        checkedConnectivity = value;
        rememberPortal(portalConnectionKey);
        connectivityProblem = "";
    }
    // Limited means this check detected no portal. Keep an earlier Portal
    // for the same connected link until NetworkManager reports Full or None.
    // https://networkmanager.dev/docs/api/latest/nm-dbus-types.html#NMConnectivityState
    function rememberPortal(key) {
        if (!Networking.connectivityCheckEnabled || key === "" || ["Full", "None"].includes(checkedConnectivity))
            portalRemembered = false;
        else if (checkedConnectivity === "Portal") portalRemembered = true;
    }
    Process {
        id: connectivityProbe
        objectName: "network-connectivity-check"
        command: ["nmcli", "--wait", String(root.requestTimeout / 1000), "networking", "connectivity", "check"]
        environment: ({ LC_ALL: "C" })
        stdout: StdioCollector { id: connectivityText; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        onExited: code => root.finishConnectivity(connectivityText.text, code)
        // FailedToStart emits runningChanged without exited in Quickshell 0.3.1.
        onRunningChanged: if (!running && root.connectivityRequest !== null) root.finishConnectivity("", -1)
    }
    Connections {
        target: Networking
        function onConnectivityCheckEnabledChanged() {
            root.connectivityGeneration++;
            root.checkedConnectivity = root.nativeConnectivity;
            root.portalRemembered = false;
            root.connectivityProblem = "";
            Qt.callLater(root.checkConnectivity);
        }
    }
    function openPortal() {
        if (shell === null || !portalAvailable) return "refused: portal=unavailable";
        if (shell.requirements.missing.includes("xdg-open")) {
            shell.requirements.offer(["xdg-open"]);
            return "refused: portal=missing-tool";
        }
        // Fixed HTTP lets the network redirect the browser to its sign-in
        // page. No address supplied by the network becomes a command.
        // Chromium preloads archlinux.org with include_subdomains HSTS, so
        // its probe URL upgrades to HTTPS before a hotel can redirect HTTP.
        // Apple's success page is cacheable. Each click must reach this network.
        const reply = shell.run.detached(["xdg-open", "http://captive.apple.com/hotspot-detect.html?" + Math.random().toString(16).slice(2)]);
        if (reply === "ok") {
            problem = "";
        } else {
            problem = Logic.actionProblem(reply, state, "sign-in");
        }
        return reply;
    }
    onPortalObservationChanged: {
        observePortalLinks();
        detailBook = Logic.relinkDetails(detailBook, portalObservation.devices);
    }
    function observePortalLinks() {
        const previous = previousPortalObservation;
        const current = portalObservation;
        if (previous === null && current.key === "") return;
        previousPortalObservation = current;
        if (current.key === (previous?.key ?? "")) return;
        connectivityGeneration++;
        if (previous === null) {
            rememberPortal(current.key);
        } else if (!Logic.portalLinksRetained(previous, current)) {
            checkedConnectivity = nativeConnectivity;
            portalRemembered = false;
        }
        connectivityProblem = "";
        Qt.callLater(root.checkConnectivity);
    }
    onNativeConnectivityChanged: {
        connectivityGeneration++;
        checkedConnectivity = nativeConnectivity;
        rememberPortal(portalConnectionKey);
        connectivityProblem = "";
        Qt.callLater(root.checkConnectivity);
    }
    // A portal or an open Network view checks every 10 s. Other unresolved
    // results back off to 300 s, bounding periodic checks on a closed limited
    // LAN to one per interval. NetworkManager state changes update immediately.
    readonly property int connectivityInterval: state === "portal" || leaseCount > 0 ? 10000 : 300000
    Timer {
        objectName: "network-connectivity-poll"
        interval: root.connectivityInterval
        repeat: true
        running: root.portalConnectionKey !== "" && (root.checkedConnectivity === "Unknown"
            || root.connectivityProblem !== "" || ["portal", "limited"].includes(root.state) || root.leaseCount > 0)
            && Networking.canCheckConnectivity && Networking.connectivityCheckEnabled
            && Logic.canCheckAccess(root.access) && root.nmcliPresent
        onTriggered: {
            root.checkConnectivity();
            root.checkRouter();
        }
    }

    // A link that ends and returns can have the same name. Invalidate by
    // generation, including on the last close, even with checks disabled.
    onRouterLinkChanged: {
        routerGeneration++;
        routerOffer = null;
        routerReadProblem = "";
        Qt.callLater(root.checkRouter);
    }
    function checkRouter() {
        if (routerLink === "" || routerRequest !== null) return;
        routerRequest = Logic.routerRequest(wifiDevice.name, routerGeneration, null);
        runRouter();
    }
    function useRouter() {
        if (routerRequest !== null) return "busy";
        if (routerLink === "" || routerOffer === null) return "refused: router=unavailable";
        problem = "";
        routerRequest = Logic.routerRequest(wifiDevice.name, routerGeneration, routerOffer);
        routerOffer = null;
        runRouter();
        return "ok";
    }
    function runRouter() {
        routerProcess.command = routerRequest.argv;
        routerProcess.exitCode = -1;
        routerProcess.running = true;
    }
    function finishRouter(code, text) {
        const request = routerRequest;
        const next = Logic.routerStep(request, code, text, routerGeneration);
        if (next.argv) {
            routerRequest = next;
            runRouter();
            return;
        }
        routerOffer = next.phase === "offer" ? next.lease : null;
        routerRequest = null;
        routerReadProblem = next.phase === "read-failed" ? Logic.routerProblem(next) : "";
        if (next.phase === "applied") {
            // A probe from before the route cannot answer for the new path.
            connectivityGeneration++;
            checkConnectivity();
        } else if (next.phase === "failed" || next.phase === "restore-failed") {
            problem = Logic.routerProblem(next);
        }
        if (request.generation !== routerGeneration) Qt.callLater(root.checkRouter);
    }
    Process {
        id: routerProcess
        property int exitCode: -1
        environment: ({ LC_ALL: "C" })
        stdout: StdioCollector { id: routerText; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        // A failed start has no exited signal. Advance only once the process
        // is idle, even when the view closed during a write.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
        onExited: (code, status) => exitCode = status === 0 ? code : -1
        onRunningChanged: if (!running && root.routerRequest !== null) root.finishRouter(exitCode, routerText.text)
    }

    function publish() {
        if (shell === null) return;
        const writes = [
            ["network", snapshot],
            ["connection", { tone: state === "connected" ? "ok" : Logic.writable(state) ? "info" : "warning", text: Logic.stateText(state) }],
            ["detailsTool", { tone: nmcliPresent ? "ok" : "info", text: nmcliPresent ? "Available" : "To see connection details, install nmcli." }],
            ["hotspotSetup", { tone: "info", text: "Hotspot setup", action: hotspot.setup }]
        ];
        for (const provider of ["cloudflare", "google", "custom"]) {
            writes.push(["dns" + provider, { tone: "info", text: "DNS provider", action: dns.disabledReason === "" && (dns.provider !== provider || provider === "custom") }]);
        }
        const dnsDefault = { tone: "info", text: "Network default" };
        if (dns.disabledReason === "" && dns.ready !== "") dnsDefault.action = dns.ready;
        writes.push(["dnsDefault", dnsDefault]);
        writes.push(["dnsResolver", { tone: "info", text: "DNS service", action: dns.startResolver === true }]);
        for (let i = 0; i < writes.length; i++) {
            const reply = shell.status.set(writes[i][0], writes[i][1]);
            if (!shell.status.isOk(reply)) console.warn("network status: " + reply);
        }
    }
    onSnapshotChanged: publish()
    onNmcliPresentChanged: {
        if (!nmcliPresent) access = "unavailable";
        else Qt.callLater(root.checkConnectivity);
        publish();
    }
    onWifiDeviceChanged: {
        prompt = null;
        if (operation !== null && operation.kind === "join") cancelJoin(operation.owner);
        else finishOperation(operation === null ? "" : Logic.actionProblem("refused: device=absent"));
        if (wifiDevice === null) expireHotspot();
        Qt.callLater(root.moveScanner);
        Qt.callLater(root.resolveHotspotOwnership);
    }
    onLeaseCountChanged: {
        moveScanner();
        if (leaseCount === 0) expireHotspot();
    }
    onBackendAvailableChanged: {
        if (!backendAvailable) expireHotspot();
        Qt.callLater(root.resolveHotspotOwnership);
    }
    onHotspotRadioHeldChanged: moveScanner()
    onWifiObjectsChanged: {
        if (operation !== null && operation.kind !== "join" && wifiObjects.indexOf(operation.network) === -1)
            finishOperation(Logic.actionProblem("refused: network=absent"));
        if (prompt !== null && network(prompt.key) === null) {
            prompt = null;
            problem = Logic.actionProblem("refused: network=absent");
        }
    }

    // Quickshell 0.3.1 lists a network only while its device scans, is
    // connected to it or holds its settings, and setting scannerEnabled
    // asks for a scan, again at most every scan interval
    // (network/nm/wireless.cpp).
    function moveScanner() {
        const next = leaseCount > 0 && !hotspotRadioHeld ? wifiDevice : null;
        if (scannerDevice !== null && scannerDevice !== next) scannerDevice.scannerEnabled = false;
        scannerDevice = next;
        if (scannerDevice !== null) scannerDevice.scannerEnabled = true;
        else if (wifiDevice !== null) wifiDevice.scannerEnabled = false;
    }
    Component.onCompleted: {
        observePortalLinks();
        rememberPortal(portalConnectionKey);
        Logic.attachService(root);
    }
    Component.onDestruction: {
        Logic.releaseService(root);
        joinFeed = null;
        joinDone = null;
        hotspotFeed = null;
        if (scannerDevice !== null) scannerDevice.scannerEnabled = false;
    }

    function lease(arg) {
        const request = JSON.parse(arg);
        if (typeof request.id !== "string" || request.id === "" || typeof request.open !== "boolean") return "refused: lease=value";
        const next = Object.assign({}, leases);
        if (request.open) next[request.id] = true;
        else delete next[request.id];
        leases = next;
        if (request.open) refresh();
        return "ok";
    }

    function network(key) {
        return wifiObjects.find(n => JSON.stringify([n.device.name, n.name]) === key) || null;
    }

    function finishOperation(message) {
        watchdog.stop();
        operation = null;
        if (message !== "") problem = message;
    }

    function beginOperation(kind, n, key) {
        prompt = null;
        problem = "";
        operation = { kind: kind, key: key, network: n, known: n.known, changing: false };
        watchdog.interval = requestTimeout;
        watchdog.restart();
    }

    function reconcile(n) {
        const pending = operation;
        if (pending === null || pending.network !== n) return;
        const result = Logic.operationResult(pending.kind, n.connected, n.known, n.stateChanging, pending.changing);
        if (result === "complete") {
            finishOperation(""); prompt = null; problem = "";
        } else if (n.stateChanging && !pending.changing) {
            operation = Object.assign({}, pending, { changing: true });
            watchdog.interval = transitionTimeout;
            watchdog.restart();
        } else if (result === "terminal") {
            // The state property can precede the credentials failure signal.
            // Keep its matching owner during that signal's delivery window.
            watchdog.interval = terminalGrace;
            watchdog.restart();
        }
    }

    function expired() {
        if (operation === null) return;
        const n = operation.network;
        if (n !== null && Logic.operationResult(operation.kind, n.connected, n.known, n.stateChanging, operation.changing) === "complete") {
            finishOperation(""); prompt = null; problem = "";
        } else {
            finishOperation("NetworkManager did not confirm the change in time. Check the network before trying again.");
        }
    }

    Timer {
        id: watchdog
        objectName: "network-operation-watchdog"
        repeat: false
        onTriggered: root.expired()
    }

    function startJoin(request, feed, done) {
        if (!Logic.writable(state)) return "refused: network=" + state;
        if (operation !== null || joinHelper.running || hotspotPending !== "" || hotspotRadioHeld || routerBusy) return "busy";
        if (!nmcliPresent || wifiDevice === null || request.interface !== wifiDevice.name || !Networking.wifiEnabled) return "refused: device=unavailable";
        prompt = null;
        problem = "";
        operation = { kind: "join", owner: request.owner, key: JSON.stringify([request.interface, request.name]), known: false, network: null };
        joinFeed = feed;
        joinDone = done;
        joinHelper.command = ["python3", joinHelperPath, request.interface, request.name, request.hidden, request.method, request.identity, request.domain];
        joinHelper.stdinEnabled = true;
        joinHelper.running = true;
        return "ok";
    }
    function cancelJoin(owner) {
        if (operation === null || operation.kind !== "join" || operation.owner !== owner) return;
        joinDone = null;
        joinFeed = null;
        joinHelper.stdinEnabled = false;
        // SIGTERM closes the helper worker's lifetime pipe. Service removal
        // sends SIGKILL to its direct child; the same pipe then closes.
        joinHelper.running = false;
    }
    function finishJoin(value) {
        joinFeed = null;
        if (operation === null || operation.kind !== "join") return;
        const done = joinDone;
        joinDone = null;
        const notice = Logic.joinProblem(value);
        finishOperation(notice);
        if (done !== null) done(value, notice);
    }
    Process {
        id: joinHelper
        objectName: "network-join-helper"
        clearEnvironment: true
        environment: ({ PATH: null, HOME: null, XDG_RUNTIME_DIR: null, DBUS_SYSTEM_BUS_ADDRESS: null, DBUS_SESSION_BUS_ADDRESS: null })
        stdout: StdioCollector { id: joinOutput; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        // Quickshell 0.3.1 Process.write needs a started child. Closing stdin
        // flushes queued bytes: https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
        onStarted: {
            const once = root.joinFeed;
            root.joinFeed = null;
            if (once !== null) once(joinHelper);
        }
        onExited: {
            let value = { kind: "unknown", cleanup: "unknown" };
            try { value = JSON.parse(joinOutput.text); } catch (_) {}
            root.finishJoin(value);
        }
        // Process emits exited before runningChanged on normal completion.
        // FailedToStart emits runningChanged alone (0.3.1 process.cpp).
        onRunningChanged: if (!running && root.operation !== null && root.operation.kind === "join") root.finishJoin({ kind: "start-failed", cleanup: "not-needed" })
    }

    function refreshHotspot() {
        if (shell === null || leaseCount === 0 || wifiDevice === null || !backendAvailable || hotspotProbe.running || hotspotPending !== "") return;
        readHotspot();
    }

    function readHotspot() {
        hotspotProbeCurrent = true;
        hotspotProbeReplied = false;
        hotspotProbe.running = true;
    }

    function startHotspot(kind, owner, feed) {
        if (shell === null || !["configure", "start", "stop"].includes(kind)) return "unavailable";
        if (hotspot.pending !== "" || operation !== null || routerBusy) return "busy";
        if (kind === "stop") {
            if (hotspot.state !== "active" && hotspot.state !== "connecting") return "unavailable";
        } else if (hotspot.state !== "inactive" || hotspot.disabledReason !== "" || hotspotDevice === null ||
            (kind === "start" && !hotspot.saved) || (kind === "configure" && typeof feed !== "function")) {
            return "unavailable";
        }
        // The session admitting the action; checking, setup and launch carry it.
        const request = { kind: kind, station: hotspotDevice?.name || "", mode: hotspot.mode, warned: hotspot.warning !== "",
            generation: hotspotGeneration };
        hotspotProbeCurrent = false;
        hotspotProblem = "";
        hotspotOwner = owner;
        hotspotFeed = feed || null;
        hotspotRequestMode = request.mode;
        if (kind === "stop") {
            runHotspot(request);
        } else {
            hotspotPending = "checking";
            checkHotspotStep(request, true);
        }
        return "ok";
    }

    function checkHotspotStep(request, maySetUp) {
        const reply = shell.system.refresh(() => {
            if (request.kind === "configure" && root.hotspotFeed === null) {
                root.finishHotspot("");
                return;
            }
            const current = root.hotspotStep;
            // A reading that names no mode is not a change of mode: the
            // view shows its own cause.
            if (!(current?.state === "ready" && ["single-radio", "configured"].includes(current.reason)) &&
                !(current?.state === "needed" && current.reason === "setup")) {
                root.finishHotspot("");
                return;
            }
            // Use the mode the user saw before clicking. A changed reading
            // may require a warning before they can start on one radio.
            const single = request.mode === "single-radio";
            const expected = single ? "single-radio" : "configured";
            if (root.hotspotDevice?.name !== request.station || !Networking.wifiEnabled ||
                !Networking.wifiHardwareEnabled || root.hotspot.mode !== request.mode ||
                (single && root.hotspotDevice.connected && !request.warned)) {
                root.finishHotspot("The Wi-Fi setup changed. Check the hotspot and try again.");
            } else if (current?.state === "ready" && current.reason === expected) {
                root.runHotspot(request);
            } else if (maySetUp && !single && root.hotspot.setup) {
                root.prepareHotspot(request);
            } else {
                root.finishHotspot("VGS could not confirm the hotspot setup. Check Hotspot in Network settings before trying again.");
            }
        });
        if (reply !== "ok") finishHotspot("VGS could not check the hotspot setup. Reopen Network and try again.");
    }

    function prepareHotspot(request) {
        hotspotPending = "setup";
        const reply = shell.status.act("hotspotSetup", undefined, undefined, end => {
            if (request.kind === "configure" && root.hotspotFeed === null) {
                root.finishHotspot("");
            } else if (end.code === 0) {
                // The core starts its own probe on exit. Request an
                // acknowledged read before trusting the refreshed step.
                root.checkHotspotStep(request, false);
            } else {
                root.finishHotspot(Logic.hotspotSetupProblem(end.reason || ""));
            }
        });
        if (!shell.status.isOk(reply) || reply !== "ok") {
            finishHotspot(Logic.hotspotSetupProblem(reply));
        }
    }

    function runHotspot(request) {
        const kind = request.kind;
        hotspotPending = kind;
        hotspotActionGeneration = request.generation;
        const args = kind === "stop" ? [kind] : [kind, request.station, request.mode];
        hotspotHelper.command = ["python3", "-I", hotspotHelperPath].concat(args);
        hotspotHelper.stdinEnabled = kind === "configure";
        hotspotHelper.running = true;
    }

    function cancelHotspotInput(owner) {
        if (hotspotOwner !== owner || hotspotFeed === null) return;
        if (hotspotPending === "checking" || hotspotPending === "setup") {
            // The terminal is independent. Let its completion clear the
            // pending state, but never start the AP after its form closed.
            hotspotFeed = null;
            hotspotOwner = "";
        } else {
            hotspotFeed = null;
            hotspotHelper.stdinEnabled = false;
        }
    }

    function finishHotspot(message) {
        hotspotFeed = null;
        hotspotOwner = "";
        hotspotProblem = message;
        hotspotPending = "";
        hotspotRequestMode = "";
        Qt.callLater(root.refreshHotspot);
    }

    // LIVE: a view session is open to show the reading; otherwise only its
    // ownership and profile fields are kept.
    function setHotspotReading(reading, live) {
        hotspotOwnership = Logic.hotspotOwnership(hotspotOwnership, reading);
        hotspotReading = live ? reading : Logic.hotspotStale(reading);
    }

    // One read when the service starts, so ownership resolves without a
    // view. A completed read resolves it, so this runs at most once per
    // instance once it answers.
    function resolveHotspotOwnership() {
        if (hotspotOwnership.resolved || shell === null || wifiDevice === null || !backendAvailable ||
            hotspotProbe.running || hotspotPending !== "") return;
        readHotspot();
    }

    // After a lost reply NetworkManager may have acted: actions stay held
    // until a fresh status read answers.
    function reconcileHotspot() {
        if (shell === null || wifiDevice === null || !backendAvailable) {
            hotspotPending = "";
            return;
        }
        hotspotPending = "reconcile";
        if (hotspotProbe.running) {
            hotspotProbeCurrent = false;
            hotspotReconcileQueued = true;
            return;
        }
        readHotspot();
    }

    // A reading no one refreshes is no longer live. Drop any read in flight
    // so a reopened view shows a fresh answer, never the old one.
    function expireHotspot() {
        hotspotGeneration += 1;
        hotspotProbeCurrent = false;
        hotspotReading = Logic.hotspotStale(hotspotReading);
    }

    // A lease starts the read immediately on open. A bounded repeat while a
    // view is open sees external profile edits and state changes on the AP.
    Timer {
        interval: 3000
        repeat: true
        running: root.leaseCount > 0
        onTriggered: root.refreshHotspot()
    }
    Process {
        id: hotspotProbe
        objectName: "network-hotspot-probe"
        clearEnvironment: true
        environment: ({ PATH: null, HOME: null, DBUS_SYSTEM_BUS_ADDRESS: null })
        command: ["python3", "-I", root.hotspotHelperPath, "status"]
        stdout: StdioCollector { id: hotspotStatus; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        onExited: {
            root.hotspotProbeReplied = true;
            if (root.hotspotProbeCurrent) root.setHotspotReading(Logic.hotspotReply(hotspotStatus.text), root.leaseCount > 0);
        }
        onRunningChanged: {
            if (running) return;
            // Only the queued fresh read, or its bounded failure, ends a
            // reconciliation.
            if (root.hotspotReconcileQueued) {
                root.hotspotReconcileQueued = false;
                Qt.callLater(root.readHotspot);
                return;
            }
            if (!root.hotspotProbeCurrent) Qt.callLater(root.refreshHotspot);
            else if (!root.hotspotProbeReplied) root.setHotspotReading(Logic.hotspotReply(""), root.leaseCount > 0);
            if (root.hotspotPending === "reconcile") root.hotspotPending = "";
        }
    }
    Process {
        id: hotspotHelper
        objectName: "network-hotspot-helper"
        clearEnvironment: true
        environment: ({ PATH: null, HOME: null, XDG_RUNTIME_DIR: null, DBUS_SYSTEM_BUS_ADDRESS: null, DBUS_SESSION_BUS_ADDRESS: null })
        stdout: StdioCollector { id: hotspotOutput; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        // Quickshell 0.3.1 Process.write needs a started child, as joinHelper does.
        onStarted: {
            const once = root.hotspotFeed;
            root.hotspotFeed = null;
            try {
                if (once !== null) once(hotspotHelper);
            } finally {
                hotspotHelper.stdinEnabled = false;
            }
        }
        onExited: code => {
            const reading = Logic.hotspotReply(hotspotOutput.text);
            const kind = root.hotspotPending;
            const kept = kind === "stop" && !reading.saved && reading.name === ""
                ? Object.assign({}, reading, { saved: root.hotspotReading.saved, name: root.hotspotReading.name }) : reading;
            // Only the session that admitted the action, still open, may
            // publish its live result. Others keep profile fields and message.
            const current = root.hotspotActionGeneration === root.hotspotGeneration && root.leaseCount > 0;
            // A crash prints no reply, which reads as unreadable.
            const failed = code !== 0 || reading.reason !== "";
            const message = failed ? Logic.hotspotFailure(kind, reading.reason || "unreadable", reading.written) : "";
            if (reading.reason === "no-secrets") root.hotspotMissingVersion = reading.version;
            else if (kind === "configure" && reading.written) root.hotspotMissingVersion = -1;
            if (current && reading.reason === "no-reply") {
                // NetworkManager may have acted: hold actions, publishing
                // nothing live, until a fresh read answers.
                root.hotspotReading = Logic.hotspotStale(kept);
                root.hotspotFeed = null;
                root.hotspotOwner = "";
                root.hotspotRequestMode = "";
                root.hotspotProblem = message;
                root.reconcileHotspot();
            } else {
                root.setHotspotReading(kept, current);
                root.finishHotspot(message);
            }
            // A single-radio card is visible to the setup probe again only
            // once the hotspot leaves it.
            if (kind === "stop") root.shell.system.refresh();
        }
        onRunningChanged: if (!running && ["configure", "start", "stop"].includes(root.hotspotPending))
            root.finishHotspot("VGS could not start the hotspot helper. Reopen Network and try again.");
    }
    // The helper bounds itself at 20 s; these end a child that did not, so
    // a stalled read still completes and resolves ownership.
    Timer {
        interval: 30000
        running: hotspotHelper.running
        onTriggered: hotspotHelper.running = false
    }
    Timer {
        interval: 30000
        running: hotspotProbe.running
        onTriggered: hotspotProbe.running = false
    }

    function act(arg) {
        const request = JSON.parse(arg);
        if (request.kind === "sign-in") return openPortal();
        if (request.kind === "check-connectivity") { checkConnectivity(); checkRouter(); return "ok"; }
        if (request.kind === "use-router") return useRouter();
        if (request.kind === "cancel") { prompt = null; problem = ""; return "ok"; }
        if (!Logic.writable(state)) return "refused: network=" + state;
        if ((operation !== null && operation.kind === "join") || hotspotPending !== "" || routerBusy) return "busy";
        if (request.kind === "radio") {
            if (Networking.wifiEnabled) {
                prompt = null;
                const retry = operation?.kind === "forget" ? "Turn Wi-Fi on and choose Forget again."
                    : operation?.kind === "disconnect" ? "Check that the network disconnected."
                    : "Turn Wi-Fi on and select the network again.";
                finishOperation(operation === null ? "" : "Wi-Fi was turned off before the change finished. " + retry);
            }
            Networking.wifiEnabled = !Networking.wifiEnabled;
            return "ok";
        }
        if (request.kind === "autoconnect") {
            const device = devices.find(d => d.name === request.interface);
            if (!device) return "refused: device=absent";
            device.autoconnect = !device.autoconnect;
            return "ok";
        }
        if (hotspotRadioHeld) return "busy";
        const n = network(request.key);
        if (n === null) return "refused: network=absent";
        if (!n.device.nmManaged) return "refused: network=unmanaged";
        if (operation !== null || n.stateChanging) return "busy";
        if (["connect", "disconnect", "forget", "psk"].indexOf(request.kind) === -1) return "refused: action=unknown";
        beginOperation(request.kind, n, request.key);
        if (request.kind === "connect") n.connect();
        else if (request.kind === "disconnect") n.disconnect();
        else if (request.kind === "forget") n.forget();
        // psk only owns safe preparatory state. The masked field calls
        // NetworkManager directly; the secret never crosses this handler.
        return "ok";
    }

    function failed(n, reason) {
        const pending = operation;
        if (pending === null || pending.network !== n || ["connect", "psk"].indexOf(pending.kind) === -1) return;
        const security = Logic.enumName(n.security, securityVariants);
        finishOperation("");
        const reasonName = Logic.enumName(reason, failureVariants);
        if (Logic.shouldReprompt(reasonName, security, pending.known)) {
            prompt = { key: pending.key, name: n.name };
            problem = pending.known ? Logic.promptReason(reasonName) : "";
        } else {
            prompt = null;
            problem = security.indexOf("Eap") >= 0
                ? "Enterprise Wi-Fi could not connect. Check the saved identity and domain with your administrator, then try again."
                : "The network could not connect. VGS could not tell why. Check that it is in range and try again.";
        }
    }

    Instantiator {
        model: root.wifiDevice ? root.wifiDevice.networks : null
        delegate: Connections {
            required property var modelData
            target: modelData
            function onConnectionFailed(reason) { root.failed(modelData, reason); }
            function onConnectedChanged() { root.reconcile(modelData); }
            function onStateChanged() { root.reconcile(modelData); }
            function onStateChangingChanged() { root.reconcile(modelData); }
            function onKnownChanged() { root.reconcile(modelData); }
        }
    }

    function refresh() {
        if (shell === null) return "unavailable";
        shell.system.refresh();
        refreshHotspot();
        checkConnectivity();
        checkRouter();
        if (!serviceProbe.running && shell.requirements.missing.indexOf("systemctl") === -1) serviceProbe.running = true;
        if (!nmcliPresent) access = "unavailable";
        else if (!permissions.running) permissions.running = true;
        return "ok";
    }
    Process {
        id: serviceProbe
        command: ["systemctl", "show", "--property=LoadState", "--property=ActiveState", "NetworkManager.service"]
        stdout: StdioCollector { id: unitText; waitForEnd: true }
        onExited: code => { root.serviceState = Logic.serviceProbe(unitText.text, code); }
    }
    Process {
        id: permissions
        command: ["nmcli", "-t", "-f", "PERMISSION,VALUE", "general", "permissions"]
        stdout: StdioCollector { id: permissionText; waitForEnd: true }
        onExited: code => { root.access = Logic.permission(permissionText.text, code); }
    }
    Process {
        id: detailsProcess
        stdout: StdioCollector { id: detailText; waitForEnd: true }
        onExited: code => root.finishDetails(code === 0 ? Logic.details(detailText.text) : null)
        // FailedToStart emits runningChanged without exited in Quickshell 0.3.1.
        onRunningChanged: {
            if (running) return;
            root.finishDetails(null);
            Qt.callLater(root.readDetails);
        }
    }
    function details(interfaceName) {
        if (!nmcliPresent) return "refused: details=missing-tool";
        if (!devices.some(d => d.name === interfaceName)) return "refused: device=absent";
        detailBook = Logic.askDetails(detailBook, portalObservation.devices, interfaceName);
        readDetails();
        return "ok";
    }
    function readDetails() {
        if (detailsProcess.running) return;
        detailBook = Logic.startDetails(detailBook, portalObservation.devices);
        if (detailBook.running === null) return;
        detailsProcess.command = ["nmcli", "-t", "device", "show", detailBook.running.name];
        detailsProcess.running = true;
    }
    function finishDetails(rows) {
        if (detailBook.running !== null) detailBook = Logic.answerDetails(detailBook, rows);
    }
    onShellChanged: {
        if (shell === null) return;
        if (!registered) {
            registered = true;
            shell.ipc.handle("lease", root.lease);
            shell.ipc.handle("action", root.act);
            shell.ipc.handle("details", root.details);
            shell.ipc.handle("refresh", arg => root.refresh());
            shell.ipc.handle("open", arg => shell.surfaces.summon("panel", arg || "{}"));
            refresh();
            Qt.callLater(root.resolveHotspotOwnership);
        }
        publish();
    }
}
