.pragma library
.import qs.Commons 1.0 as Commons

// Qt shares .pragma library state across this plugin's QML instances:
// https://doc.qt.io/qt-6/qtqml-javascript-resources.html
// The service clears its endpoint on destruction. The direct calls carry
// one-use stdin closures; status and IPC hold public data alone.
var networkService = null;
function attachService(owner) { networkService = owner; }
function releaseService(owner) { if (networkService === owner) networkService = null; }
function submitJoin(request, feed, done) {
    return networkService === null ? "unavailable" : networkService.startJoin(request, feed, done);
}
function closeJoin(owner) { if (networkService !== null) networkService.cancelJoin(owner); }
function submitHotspot(kind, owner, feed) {
    return networkService === null ? "unavailable" : networkService.startHotspot(kind, owner, feed);
}
function closeHotspot(owner) { if (networkService !== null) networkService.cancelHotspotInput(owner); }

function hotspotReply(text) {
    try {
        const reply = JSON.parse(text);
        if (["active", "connecting", "stopping", "inactive", "unknown"].includes(reply.state) &&
            typeof reply.saved === "boolean" && typeof reply.written === "boolean" && typeof reply.name === "string" &&
            Number.isSafeInteger(reply.version) && reply.version >= 0 &&
            typeof reply.device === "string" && /^[A-Za-z0-9_.-]{0,15}$/.test(reply.device)) {
            const reason = typeof reply.reason === "string" && /^[a-z-]{1,40}$/.test(reply.reason) ? reply.reason : "";
            return { state: reply.state, saved: reply.saved, written: reply.written, version: reply.version,
                name: reply.name, device: reply.device, reason: reason };
        }
    } catch (_) {}
    return { state: "unknown", saved: false, written: false, version: 0, name: "", device: "", reason: "unreadable" };
}

// A reading no longer refreshed: its profile fields stay, its live state
// does not.
function hotspotStale(reading) {
    return { state: "unknown", saved: reading.saved, written: false, version: reading.version, name: reading.name, device: "", reason: "stale" };
}

// Which device the live hotspot occupies, from NetworkManager's activation,
// after a completed status read. Any completed read resolves ownership: an
// unknown reading keeps the previous device, none on a cold start, so a
// helper that cannot answer never hides the client list.
function hotspotOwnership(previous, reading) {
    const device = ["active", "connecting", "stopping"].includes(reading.state) ? reading.device
        : reading.state === "unknown" ? previous.device : "";
    return { resolved: true, device: device };
}

// owned: the hotspot occupies the station device, or a single-radio start
// is taking it; its client networks are not published. held: client
// scanning and station controls also wait while the first read is in
// flight, which never hides the connected link the bar reads.
function hotspotRadio(ownership, station, singleStart) {
    const owned = station !== "" && (ownership.device === station || singleStart);
    return { owned: owned, held: owned || (station !== "" && !ownership.resolved) };
}

function hotspotNameValid(name) {
    // encodeURIComponent rejects lone surrogates. The byte count comes from
    // the shared UTF-8 reader, so a multibyte name cannot be sent truncated.
    if (!name || /[\u0000-\u001f\u007f-\u009f]/.test(name)) return false;
    try { encodeURIComponent(name); } catch (_) { return false; }
    return Commons.SettingValues.utf8Bytes(name) <= 32;
}

function hotspotInput(name, password, saved) {
    if (password === "" && saved.saved && name === saved.name && name !== "") return "start";
    return hotspotNameValid(name) && /^[\x20-\x7e]{8,63}$/.test(password) ? "configure" : "";
}

// The saved profile can fail several checks. None identifies its owner.
var HOTSPOT_PROFILE = "VGS cannot use the saved hotspot profile. It may have an invalid name, incompatible settings or belong to another account. Ask your administrator to check it in NetworkManager.";

// WRITTEN: NetworkManager confirmed this action's new name and password.
function hotspotFailure(kind, reason, written) {
    const kept = kind === "configure" && written ? " The name and password are saved." : "";
    const action = kind === "stop" ? "stop" : "start";
    const check = "Check the hotspot state before trying again.";
    const causes = {
        "activation-failed": "NetworkManager could not start the hotspot. VGS could not tell why. Check the Wi-Fi connection and try again.",
        "activation-refused": "NetworkManager refused to start the hotspot. Check the hotspot settings and try again.",
        "channel-unavailable": "The Wi-Fi channel cannot host a hotspot while the connection is active. Disconnect Wi-Fi or connect to another network, then try again.",
        "device-busy": "The Wi-Fi card or another hotspot change is busy. Wait for the connection to settle and try again.",
        "device-unavailable": "The Wi-Fi card is unavailable for the hotspot. Check that it is connected and try again.",
        "foreign-profile": HOTSPOT_PROFILE,
        "invalid-input": "Check the hotspot name and password.",
        "networkmanager-unreadable": "VGS could not read NetworkManager’s reply. " + check,
        "no-reply": "NetworkManager did not answer in time. VGS is checking the hotspot again. Wait for the result before trying again.",
        "no-saved-profile": "Set the hotspot name and password in Network settings.",
        "no-secrets": "NetworkManager has no saved password for the hotspot. Enter it in Network settings.",
        "permission-denied": "NetworkManager denied the hotspot change. Ask your administrator to check your permissions.",
        "profile-write-failed": "NetworkManager could not save the hotspot. VGS could not tell why. Check the hotspot settings and try again.",
        "radio-changed": "The Wi-Fi card changed. Try starting the hotspot again.",
        "radio-unreadable": "Network could not read the Wi-Fi card. Try again.",
        "single-radio-firewall": "This card needs to disconnect from Wi-Fi to start a hotspot. The firewall blocks sharing on this card. Use another Wi-Fi card that supports both connections.",
        "stop-failed": "NetworkManager could not stop the hotspot. Check whether it is still on and try again.",
        "timeout": "The hotspot did not " + action + " in time. " + check,
        "unavailable": "VGS could not confirm the hotspot " + action + ". " + check,
        "unreadable": "VGS could not confirm the hotspot " + action + ". The helper returned no usable answer. " + check
    };
    const failure = Object.prototype.hasOwnProperty.call(causes, reason) ? causes[reason]
        : "The hotspot could not " + action + ". VGS could not tell why. " + check;
    return failure + kept;
}

function hotspotStatusProblem(reason) {
    if (reason === "foreign-profile") return HOTSPOT_PROFILE;
    if (reason === "permission-denied") return "NetworkManager denied the hotspot check. Ask your administrator to check your permissions.";
    if (reason === "no-reply" || reason === "timeout") return "The hotspot check took too long. VGS is checking again.";
    if (reason === "unreadable" || reason === "networkmanager-unreadable") return "VGS could not read the hotspot state. VGS is checking again.";
    return "VGS could not check the hotspot. It could not tell why. Reopen Network to check again.";
}

function hotspotSetupProblem(reason) {
    if (reason === "busy" || reason.endsWith(" reason=busy-other"))
        return "Another system change is in progress. Wait for it to finish and try again.";
    if (reason === "launcher-missing" || reason.endsWith(" reason=launcher-missing"))
        return Commons.Reply.line("refused: tui=core/system reason=launcher-missing");
    if (reason === "launcher-failed" || reason === "unstarted")
        return "VGS could not open the hotspot setup window. Try again.";
    if (reason === "refused: system=action reason=unreported")
        return "VGS could not check the hotspot setup. Reopen Network and try again.";
    if (reason === "vanished")
        return "VGS could not confirm whether hotspot setup finished. Check Hotspot in Network settings before trying again.";
    return "Hotspot setup did not finish. VGS could not tell why. Check Hotspot in Network settings before trying again.";
}

// MISSINGSECRET: NetworkManager reported no password for this revision of
// the profile, so it counts as unsaved until a configure writes one.
function hotspotView(reading, step, pending, writable, wifiEnabled, stationConnected, problem, tools, missingSecret) {
    const inactive = reading.state === "inactive";
    const reason = step?.reason || "";
    const mode = step?.state === "ready" && reason === "single-radio" ? "single-radio" : "concurrent";
    const setup = step?.state === "needed" && reason === "setup";
    const ready = step?.state === "ready" && (reason === "configured" || reason === "single-radio");
    const reasons = {
        "ambiguous-radio": "VGS could not choose a Wi-Fi card for the hotspot. Connect to Wi-Fi on the card you want to use, then reopen Network.",
        "ap-unsupported": "This Wi-Fi card cannot run a hotspot. Use a card that supports access point mode.",
        "wifi-missing": "VGS could not find a Wi-Fi card. Connect one and reopen Network.",
        "firewall-unreadable": "VGS could not read the firewall state. Ask your administrator to check it, then reopen Network.",
        "firewalld-active": "The hotspot is unavailable while firewalld is running. Ask your administrator about sharing your connection.",
        "interface-foreign": "Another service is using the hotspot interface. Ask your administrator to check which service uses it.",
        "nixos-unsupported": "NixOS manages the system changes this hotspot needs. Check your NixOS configuration.",
        "other-account": "Another account set up the hotspot. Ask that account’s owner to check its settings.",
        "radio-unreadable": hotspotFailure("start", "radio-unreadable"),
        "single-radio-firewall": hotspotFailure("start", reason)
    };
    // NetworkManager bounds its own deactivation; a connecting hotspot can
    // still be stopped.
    const transition = reading.state === "stopping" ? "stop" : "";
    const disabledReason = pending !== "" || transition !== "" ? ""
        : reading.state === "active" || reading.state === "connecting" ? ""
        : reading.reason === "stale" ? "Checking the hotspot."
        : reading.reason === "foreign-profile" ? HOTSPOT_PROFILE
        : !wifiEnabled ? "Turn on Wi-Fi to start a hotspot."
        : !writable ? "NetworkManager is unavailable for hotspot changes. Check the network service and reopen Network."
        : step === undefined ? "Checking the Wi-Fi card."
        : tools.length > 0 ? "To start a hotspot, VGS needs " + tools.join(" and ") + "."
        : !setup && !ready ? reasons[reason] || "VGS could not confirm hotspot setup. It could not tell why. Reopen Network to check again."
        : !inactive ? hotspotStatusProblem(reading.reason) : "";
    return {
        state: reading.state, saved: reading.saved && !missingSecret, name: reading.name, pending: pending || transition,
        // A confirmed refusal shows in the flyout even while its checkbox
        // can open Settings.
        refused: ["single-radio-firewall", "firewalld-active"].includes(reason),
        warning: inactive && stationConnected && mode === "single-radio" ? "Starting the hotspot will disconnect Wi-Fi." : "",
        disabledReason: disabledReason, problem: problem, setup: setup, mode: mode, tools: tools
    };
}

// Pure decisions for Quickshell.Networking snapshots. Signal strength is
// Quickshell's share from zero to one, not NetworkManager's percentage.
// Enum toString() is localized display wording, not a stable identity.
function enumName(value, variants) {
    return Object.keys(variants).find(name => variants[name] === value) || "Unknown";
}

function strength(value) {
    return Number.isFinite(value) ? Math.round(Math.max(0, Math.min(1, value)) * 100) : 0;
}

// The Wi-Fi glyph for a strength percentage, in even quarters: under 25
// draws no arc, 25 to 49 one, 50 to 74 two, 75 and over all three.
function wifiIcon(percent) {
    return percent >= 75 ? "wifi" : percent >= 50 ? "wifi-high" : percent >= 25 ? "wifi-low" : "wifi-zero";
}

function securityLabel(security) {
    const labels = {
        Wpa3SuiteB192: "WPA3 Enterprise", Sae: "WPA3", Wpa2Eap: "WPA2 Enterprise",
        Wpa2Psk: "WPA2", WpaEap: "WPA Enterprise", WpaPsk: "WPA",
        StaticWep: "WEP", DynamicWep: "WEP Enterprise", Leap: "LEAP",
        Owe: "Open, but encrypted", Open: "Open", Unknown: "Unknown security"
    };
    return Object.prototype.hasOwnProperty.call(labels, security) ? labels[security] : labels.Unknown;
}

// A network's state in its row's words, "" for one neither joined nor saved.
function wifiStatus(row) {
    return row.changing ? "Connecting…" : row.connected ? "Connected" : row.known ? "Saved" : "";
}

function supportsPsk(security) {
    return security === "WpaPsk" || security === "Wpa2Psk" || security === "Sae";
}

function supportsEnterprise(security) {
    return security === "WpaEap" || security === "Wpa2Eap";
}

function shareable(row) {
    return !!row && !!row.known && (supportsPsk(row.security) || row.security === "Open" || row.security === "Owe" || row.security === "StaticWep");
}

// share-qr sends one fixed refusal on stderr. A failed start, crash or
// unexpected reply gives no evidence of a particular cause.
function shareFailure(code, error) {
    if (code === 1) {
        switch (error) {
        case "network-share: refused: unsupported-security\n":
            return "This network’s sign-in method cannot be shared by QR code. Choose a saved network that uses a password or no sign-in.";
        case "network-share: refused: device-unreadable\n":
            return "VGS could not check the Wi-Fi device. Check that Wi-Fi is on in Network, then try again.";
        case "network-share: refused: list-unreadable\n":
            return "VGS could not read your saved networks. Reopen Network and try sharing again.";
        case "network-share: refused: profile-unreadable\n":
            return "VGS could not read this saved network. Reopen Network and choose Share QR code again.";
        case "network-share: refused: profile-missing\n":
            return "VGS could not find a saved profile for this network. Connect to it again before sharing.";
        case "network-share: refused: password-unavailable\n":
            return "VGS could not read the saved password. Connect to this network and enter the password if asked, then try sharing again.";
        case "network-share: refused: encoder-failed\n":
            return "The QR encoder could not make a code. Check qrencode under Tools on the Network plugin’s Details tab.";
        case "network-share: refused: invalid-matrix\n":
            return "The QR encoder returned an invalid code. Close this view and choose Share QR code again.";
        }
    }
    return "VGS could not tell why sharing failed. Close this view and choose Share QR code again.";
}

// A saved profile remains known after failed authentication. Retrying that
// profile repeats the failure. NoSecrets also prompts for a new network.
function shouldReprompt(reason, security, known) {
    return supportsPsk(security) && (reason === "NoSecrets"
        || (known && (reason === "WifiAuthTimeout" || reason === "WifiClientFailed")));
}

// The dialog asks for a password below the reason. None of these signals
// establishes that the saved password was wrong.
function promptReason(reason) {
    if (reason === "WifiAuthTimeout") return "The Wi-Fi sign-in did not finish in time.";
    if (reason === "WifiClientFailed") return "The Wi-Fi connection failed.";
    return "NetworkManager needed a password to connect.";
}

function joinProblem(value) {
    const saving = value.phase === "create";
    let message;
    switch (value.kind) {
    case "ok": return "";
    case "canceled": message = ""; break;
    case "invalid": message = "The join details are missing or invalid. Check the fields and try again."; break;
    case "start-failed": message = "The join helper could not start. Reopen Network and try again."; break;
    case "refused":
        message = "NetworkManager denied permission to " + (saving ? "save" : "connect to") +
            " this network. Ask your administrator for access and try again.";
        break;
    case "timeout":
        message = "NetworkManager did not " + (saving ? "save the network" : "connect") +
            " in time. Check the saved networks before trying again.";
        break;
    case "failed":
        message = saving ? "NetworkManager could not save the network. VGS could not tell why. Check the network name and try again."
            : "NetworkManager could not connect. VGS could not tell why. Check the network details and try again.";
        break;
    default: message = "VGS could not confirm the result. Check the connection before trying again.";
    }
    if (value.cleanup === "failed") {
        const cleanup = "VGS could not remove the new profile. It may still be saved. Check your saved networks.";
        return message ? message + " " + cleanup : cleanup;
    }
    return message;
}

function actionProblem(reply, state, kind) {
    switch (reply) {
    case "ok": return "";
    case "busy": return "Wait until the current network change is finished.";
    case "unavailable": return "The network service is unavailable. Reopen Network and try again.";
    case "refused: device=absent": return "The network device is no longer available. Reconnect it and try again.";
    case "refused: device=unavailable": return "VGS could not use this Wi-Fi card. Check that Wi-Fi is on and reopen the join form.";
    case "refused: network=absent": return state === "absent" ? stateText(state)
        : "This network is no longer available. Move closer and select it again when it appears.";
    case "refused: network=unmanaged": return stateText("unmanaged");
    case "refused: network=stopped": return stateText("stopped");
    case "refused: network=denied": return stateText("denied");
    case "refused: network=auth": return stateText("auth");
    case "refused: network=unavailable": return stateText("unavailable");
    case "refused: portal=missing-tool": return "";
    case "refused: portal=unavailable": return "The sign-in page is no longer available. Check the connection and choose Sign in if it appears.";
    case "refused: router=unavailable": return "The router is no longer available for this connection. Reconnect and check for the router option again.";
    case "refused: action=unknown": return "VGS did not recognize this network action. Reopen Network and try again.";
    default: return kind === "sign-in" ? "VGS could not open the network sign-in page. It could not tell why. Choose Sign in again."
        : "The network action failed. VGS could not tell why. Try again.";
    }
}

function ordered(rows) {
    return rows.slice().sort((a, b) => Number(b.connected) - Number(a.connected)
        || Number(b.known) - Number(a.known) || b.strength - a.strength
        || a.name.localeCompare(b.name) || a.key.localeCompare(b.key));
}

function serviceProbe(text, code) {
    if (code !== 0) return "unavailable";
    const fields = {};
    String(text).split(/\r?\n/).forEach(line => {
        const equal = line.indexOf("=");
        if (equal > 0) fields[line.slice(0, equal)] = line.slice(equal + 1);
    });
    if (fields.LoadState === "not-found") return "absent";
    if (fields.LoadState !== "loaded") return "unavailable";
    if (fields.ActiveState === "active") return "running";
    if (["inactive", "failed", "deactivating", "activating", "reloading"].indexOf(fields.ActiveState) >= 0) return "stopped";
    return "unavailable";
}

function permission(text, code) {
    if (code !== 0) return "unavailable";
    const lines = String(text).split(/\r?\n/);
    const prefix = "org.freedesktop.NetworkManager.network-control:";
    for (let i = 0; i < lines.length; i++) {
        if (lines[i].indexOf(prefix) !== 0) continue;
        const value = lines[i].slice(prefix.length);
        if (value === "yes") return "allowed";
        if (value === "no") return "denied";
        if (value === "auth") return "auth";
        return "unavailable";
    }
    return "unavailable";
}

function canCheckAccess(access) {
    return access !== "denied" && access !== "auth";
}

function checkedConnectivity(text, code) {
    if (code !== 0) return "Unknown";
    const values = { portal: "Portal", limited: "Limited", full: "Full", none: "None", unknown: "Unknown" };
    const value = text.trim();
    return Object.prototype.hasOwnProperty.call(values, value) ? values[value] : "Unknown";
}

// NetworkManager 1.58.0, src/nmcli/devices.c:241-246,1833-1848 and
// common.c:58-65,113-138,331. One device show covers the other interfaces
// too. The default field set omits DHCP4. A gateway alone misses routes
// with no next hop, such as a tunnel's default.
var ROUTER_READ = ["nmcli", "-t", "-f",
    "GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CON-PATH,GENERAL.CON-UUID,IP4.ADDRESS,IP4.GATEWAY,IP4.ROUTE,DHCP4.OPTION",
    "device", "show"];

function ipv4Number(text) {
    const parts = text.split(".");
    if (parts.length !== 4 || parts.some(part => !/^(0|[1-9][0-9]{0,2})$/.test(part) || Number(part) > 255)) return null;
    return parts.reduce((number, part) => number * 256 + Number(part), 0);
}

function ipv4Prefix(text) {
    const match = /^([0-9.]+)\/(0|[1-9][0-9]?)$/.exec(text);
    if (!match || Number(match[2]) > 32) return null;
    const address = ipv4Number(match[1]);
    return address === null ? null : { address: address, prefix: Number(match[2]) };
}

// Both endpoints must be unicast hosts on this subnet. A /31 has two
// hosts and no broadcast address (RFC 3021).
function onLink(address, router) {
    const local = ipv4Prefix(address);
    const next = ipv4Number(router);
    if (local === null || next === null || local.prefix === 0 || local.prefix === 32 || local.address === next) return false;
    const size = Math.pow(2, 32 - local.prefix);
    return Math.floor(local.address / size) === Math.floor(next / size) &&
        [local.address, next].every(host => host >= 0x01000000 && host < 0xe0000000 &&
            (host >>> 24) !== 127 && (local.prefix === 31 || (host % size !== 0 && host % size !== size - 1)));
}

// The internal DHCP client exports both options even when it ignores
// option 3. Option 121 is a sequence of prefix and next-hop pairs.
// NetworkManager 1.58.0, src/core/dhcp/nm-dhcp-nettools.c:439-565.
function missingDefault(routes) {
    const words = routes.split(" ");
    if (words.length % 2 !== 0) return false;
    for (let i = 0; i < words.length; i += 2) {
        const destination = ipv4Prefix(words[i]);
        if (destination === null || destination.prefix === 0 || ipv4Number(words[i + 1]) === null) return false;
    }
    return true;
}

// Reject duplicate or missing numbered fields. A truncated device or a
// malformed route cannot establish the absence of another default.
function routeDevices(text) {
    const devices = [];
    let device = null;
    for (const line of text.split(/\r?\n/)) {
        if (line === "") continue;
        const columns = Commons.Nmcli.fields(line);
        if (columns === null || columns.length !== 2) return null;
        const [field, value] = columns;
        if (field === "GENERAL.DEVICE") {
            if (!value || devices.some(row => row.name === value)) return null;
            device = { name: value, fields: {}, addresses: [], routes: [], options: [] };
            devices.push(device);
        } else if (device === null) return null;
        else if (/^(GENERAL\.(TYPE|STATE|CON-PATH|CON-UUID)|IP4\.GATEWAY)$/.test(field)) {
            if (device.fields[field] !== undefined) return null;
            device.fields[field] = value;
        } else {
            const match = /^(IP4\.ADDRESS|IP4\.ROUTE|DHCP4\.OPTION)\[([1-9][0-9]*)\]$/.exec(field);
            if (!match) return null;
            const list = match[1] === "IP4.ADDRESS" ? device.addresses : match[1] === "IP4.ROUTE" ? device.routes : device.options;
            if (Number(match[2]) !== list.length + 1) return null;
            list.push(value);
        }
    }
    return devices;
}

// Match the whole lease privately, including expiry and server identity.
// Readback requires the one new default on the same activation and lease.
function routerLease(text, iface, installed) {
    const devices = routeDevices(text);
    const wifi = devices?.find(row => row.name === iface);
    if (!wifi || !/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,14}$/.test(iface)) return null;
    const path = wifi.fields["GENERAL.CON-PATH"];
    const uuid = wifi.fields["GENERAL.CON-UUID"];
    if (wifi.fields["GENERAL.TYPE"] !== "wifi" || wifi.fields["GENERAL.STATE"] !== "100 (connected)" ||
        !/^\/org\/freedesktop\/NetworkManager\/ActiveConnection\/[1-9][0-9]*$/.test(path) ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(uuid)) return null;
    const options = {};
    for (const option of wifi.options) {
        const match = /^([a-z0-9_]+) = (.*)$/.exec(option);
        if (!match || options[match[1]] !== undefined) return null;
        options[match[1]] = match[2];
    }
    const router = options.routers;
    const address = wifi.addresses[0];
    if (wifi.addresses.length !== 1 || !router || !onLink(address, router) ||
        !missingDefault(options.rfc3442_classless_static_routes || "") ||
        (options.ip_address !== undefined && options.ip_address !== address.split("/")[0])) return null;
    let defaults = 0;
    for (const device of devices) {
        const fields = device.fields;
        const gateway = fields["IP4.GATEWAY"];
        if (!fields["GENERAL.TYPE"] || !fields["GENERAL.STATE"] || fields["GENERAL.CON-PATH"] === undefined ||
            fields["GENERAL.CON-UUID"] === undefined || (device.addresses.length && gateway === undefined)) return null;
        if (gateway && (!installed || device !== wifi || gateway !== router)) return null;
        for (const line of device.routes) {
            const match = /^dst = ([0-9.]+\/[0-9]+), nh = ([0-9.]+)(?:, .+)?$/.exec(line);
            const destination = match && ipv4Prefix(match[1]);
            if (!destination || ipv4Number(match[2]) === null) return null;
            if (destination.prefix === 0) {
                if (!installed || device !== wifi || destination.address !== 0 || match[2] !== router) return null;
                defaults++;
            }
        }
    }
    if (defaults !== (installed ? 1 : 0)) return null;
    return { uuid: uuid, router: router, identity: JSON.stringify([iface, path, uuid, address, wifi.options]) };
}

// Recheck the profile on press, then take the last device snapshot before
// writing. The request carries only the service's own offer. A link change
// invalidates reads but never cancels a write's verification or restoration.
function routerRequest(iface, generation, offer) {
    return { phase: offer ? "confirm" : "discover", iface: iface, generation: generation, lease: offer,
        argv: offer ? routerProfile(offer.uuid) : ROUTER_READ };
}

function routerProfile(uuid) {
    return ["nmcli", "-t", "-f", "ipv4.never-default,ipv4.ignore-auto-routes", "connection", "show", "uuid", uuid];
}

function routerStep(request, code, text, generation) {
    const { phase, iface, lease } = request;
    const current = request.generation === generation;
    const next = (phase, argv) => Object.assign({}, request, { phase: phase, argv: argv });
    // NM 1.58.0 man/nmcli.xml:1502-1532 and src/core/devices/nm-device.c:14791-14793.
    // Modify is temporary. Reapply takes the saved connection, which also
    // resets other temporary edits. A failed write may already have landed.
    if (phase === "restore") return { phase: code === 0 ? "failed" : "restore-failed", reason: request.reason, restored: code === 0 };
    if (phase === "modify" && code === 0 && current) return next("verify", ROUTER_READ);
    if (phase === "modify" || phase === "verify") {
        const after = phase === "verify" && code === 0 && current ? routerLease(text, iface, true) : null;
        if (after && after.identity === lease.identity) return { phase: "applied" };
        const reason = !current ? "invalidated" : phase === "modify" ? "apply" : "verify";
        return Object.assign(next("restore", ["nmcli", "device", "reapply", iface]), { reason });
    }
    const discovery = phase === "discover" || phase === "profile";
    if (!current) return { phase: discovery ? "none" : "failed", reason: "invalidated" };
    if (code !== 0) return { phase: discovery ? "read-failed" : "failed", reason: phase === "confirm" || phase === "profile" ? "profile" : "routes" };
    if (phase === "profile" || phase === "confirm") {
        const settings = text.trim().split(/\r?\n/);
        if (settings.length !== 2 || !settings.includes("ipv4.never-default:no") ||
            !settings.includes("ipv4.ignore-auto-routes:no")) {
            const changed = settings.includes("ipv4.never-default:yes") || settings.includes("ipv4.ignore-auto-routes:yes");
            return { phase: discovery ? "none" : "failed", reason: changed ? "changed" : "unconfirmed" };
        }
        return discovery ? { phase: "offer", lease: lease } : next("recheck", ROUTER_READ);
    }
    const reading = routerLease(text, iface, false);
    if (phase === "discover") {
        if (!reading) return { phase: "none" };
        return Object.assign(next("profile", routerProfile(reading.uuid)), { lease: reading });
    }
    if (phase !== "recheck" || !reading) return { phase: "failed", reason: "unconfirmed" };
    if (reading.identity !== lease.identity) return { phase: "failed", reason: "changed" };
    return next("modify", ["nmcli", "device", "modify", iface, "+ipv4.routes", "0.0.0.0/0 " + reading.router]);
}

function routerProblem(result) {
    if (!["read-failed", "failed", "restore-failed"].includes(result.phase)) return "";
    if (result.reason === "routes" || result.reason === "profile") {
        const source = result.reason === "routes" ? "network routes" : "saved network profile";
        return "VGS could not read the " + source + ". Reconnect and check again.";
    }
    const cause = result.reason === "apply" ? "NetworkManager could not apply the router change."
        : result.reason === "verify" ? "VGS could not verify the router change."
        : result.reason === "changed" ? "The connection or its settings changed before VGS could confirm the router."
        : result.reason === "invalidated" ? "VGS could no longer confirm the router change."
        : "VGS could not confirm the router change.";
    if (result.phase === "restore-failed") return cause + " NetworkManager could not reapply the saved settings. Reconnect to restore them.";
    if (result.restored) return cause + " NetworkManager reapplied the saved settings. Reconnect and check again.";
    return cause + " Check the connection and try again.";
}

// Quickshell publishes devices and active Wi-Fi rows separately at startup.
// https://github.com/quickshell-mirror/quickshell/tree/2b4501a282689792b62e94f3fb30d8f512324fe6/src/network/nm
function portalObservation(devices) {
    const key = devices.filter(([, networks]) => networks !== null)
        .map(link => JSON.stringify(link)).sort().join("\n");
    return { devices, key };
}

function portalLinksRetained(previous, current) {
    if (previous.key === "" || current.key === "") return false;
    return previous.devices.every(([name, networks]) => {
        const next = current.devices.find(link => link[0] === name)?.[1];
        const active = next !== undefined && next !== null;
        if (networks === null) return !active;
        return active && (networks.length === 0 ||
            (networks.length === next.length && networks.every((network, index) => network === next[index])));
    });
}

function state(service, backend, managed, access, connected, connectivity, checks, wifiEnabled, hasWifi) {
    if (service === "absent" || service === "stopped") return service;
    if (service !== "running" || !backend) return "unavailable";
    if (!canCheckAccess(access)) return access;
    if (!managed) return "unmanaged";
    if (connected && checks && connectivity === "Portal") return "portal";
    if (connected && checks && connectivity === "Limited") return "limited";
    if (connected) return "connected";
    if (hasWifi && !wifiEnabled) return "radio-off";
    return "offline";
}

function stateText(value) {
    const words = {
        absent: "NetworkManager is not installed on this computer.",
        stopped: "NetworkManager is not running on this computer. Start it and reopen Network.",
        unmanaged: "NetworkManager does not manage this device. Ask your administrator to enable it.",
        denied: "NetworkManager denied access to network changes. Ask your administrator for access.",
        auth: "Network changes need authorization. Ask your administrator for access.",
        limited: "Connected with limited internet access.",
        portal: "Connected. Sign in to this network to use the internet.",
        connected: "Connected", "radio-off": "Wi-Fi is off.",
        offline: "Not connected", unavailable: "NetworkManager did not answer. Try again."
    };
    return Object.prototype.hasOwnProperty.call(words, value) ? words[value] : words.unavailable;
}

// A wired device's state from NetworkManager's management, the device's
// connection and the physical link. A device with no link has no cable.
function ethernetState(managed, connected, link) {
    if (!managed) return "unmanaged";
    if (connected) return "connected";
    return link ? "disconnected" : "no-cable";
}

function ethernetText(state) {
    const words = { connected: "Connected", disconnected: "Not connected", "no-cable": "Cable not connected", unmanaged: "VGS does not control this connection" };
    return Object.prototype.hasOwnProperty.call(words, state) ? words[state] : words.disconnected;
}

function ethernetOrdered(rows) {
    return rows.slice().sort((a, b) => Number(b.state === "connected") - Number(a.state === "connected")
        || a.name.localeCompare(b.name));
}

// The line that names what the computer is connected through: the joined
// Wi-Fi network, else the first connected wired device, else the state.
function summary(network) {
    const joined = (network.wifi || []).find(row => row.connected);
    if (network.state === "connected" && joined) return "Connected to " + (joined.name === "" ? "a hidden network" : joined.name);
    const wired = (network.ethernet || []).find(row => row.state === "connected");
    if (network.state === "connected" && wired) return "Connected through " + wired.name;
    return stateText(network.state);
}

function writable(state) {
    return ["connected", "offline", "radio-off", "limited", "portal"].indexOf(state) >= 0;
}

// The nmcli fields a details view draws, in drawn order, under the words it
// draws them with. nmcli numbers the values of one kind: IP4.DNS[1], [2].
var DETAIL_LABELS = [
    { field: /^GENERAL\.HWADDR$/, label: "Hardware address" },
    { field: /^IP4\.ADDRESS\[\d+\]$/, label: "IPv4 address" },
    { field: /^IP4\.GATEWAY$/, label: "IPv4 gateway" },
    { field: /^IP4\.DNS\[\d+\]$/, label: "IPv4 DNS servers" },
    { field: /^IP6\.ADDRESS\[\d+\]$/, label: "IPv6 address" },
    { field: /^IP6\.GATEWAY$/, label: "IPv6 gateway" },
    { field: /^IP6\.DNS\[\d+\]$/, label: "IPv6 DNS servers" }
];

// nmcli -t escapes backslashes and colons. Split only the first unescaped
// colon: IPv6 and other values can contain escaped colons of their own.
// Several values of one kind stand on lines of their own under one label.
function details(text) {
    const lines = String(text).split(/\r?\n/).map(line => Commons.Nmcli.fields(line))
        .filter(columns => columns !== null && columns.length >= 2);
    return DETAIL_LABELS.map(entry => ({
        label: entry.label,
        value: lines.filter(columns => entry.field.test(columns[0]))
            .map(columns => columns.slice(1).join(":")).filter(value => value !== "").join("\n")
    })).filter(row => row.value !== "");
}

// The address readings behind the open details views, by device name, and
// the reads still to make, since one nmcli runs at a time. A reading belongs
// to its device's link when nmcli was asked: the networks the device was
// connected to (portalObservation, whose `devices` is `links` here).
// relinkDetails drops a reading, and the answer of a read in flight, once
// that link changes, so no network shows the addresses of another one or of
// its own earlier connection.
var NO_DETAILS = { readings: {}, queue: [], running: null };

function linkOf(links, name) {
    return JSON.stringify(links.find(link => link[0] === name) || null);
}

function askDetails(book, links, name) {
    const link = linkOf(links, name);
    const held = book.readings[name];
    const asked = book.queue.includes(name) ||
        (book.running !== null && book.running.name === name && book.running.link === link);
    const reading = { link: link, state: "loading", rows: held !== undefined && held.link === link ? held.rows : [] };
    return {
        readings: Object.assign({}, book.readings, { [name]: reading }),
        queue: asked ? book.queue : book.queue.concat([name]), running: book.running
    };
}

function startDetails(book, links) {
    if (book.running !== null || book.queue.length === 0) return book;
    const name = book.queue[0];
    return { readings: book.readings, queue: book.queue.slice(1), running: { name: name, link: linkOf(links, name) } };
}

// ROWS is null for a read that failed.
function answerDetails(book, rows) {
    const run = book.running;
    const held = book.readings[run.name];
    const reading = { link: run.link, state: rows === null ? "failed" : "ready", rows: rows || [] };
    return {
        readings: held !== undefined && held.link === run.link ? Object.assign({}, book.readings, { [run.name]: reading }) : book.readings,
        queue: book.queue, running: null
    };
}

function relinkDetails(book, links) {
    const readings = {};
    Object.keys(book.readings).filter(name => book.readings[name].link === linkOf(links, name))
        .forEach(name => { readings[name] = book.readings[name]; });
    const run = book.running;
    // A link that ends and returns reads the same, so the read in flight
    // loses its own for good.
    const running = run !== null && run.link !== linkOf(links, run.name) ? { name: run.name, link: "" } : run;
    return { readings: readings, queue: book.queue.filter(name => readings[name] !== undefined), running: running };
}

// Where the open details view reads its addresses: `device` with the device
// to read, `missing-tool`, or `none`. DEVICE is the open device's name, ""
// for none, and ROW the open network's row, null for none. A device counts
// only while NETWORK lists it, so one that returns under open details is
// read again.
function addressSource(network, toolReady, device, row) {
    const name = device !== "" ? device : row !== null && row.connected ? row.interface : "";
    const listed = name !== "" && (name === network.wifiInterface || (network.ethernet || []).some(entry => entry.name === name));
    if (!listed) return { kind: "none", device: "" };
    return toolReady ? { kind: "device", device: name } : { kind: "missing-tool", device: "" };
}

// What a network's details view draws: the facts of its row, then the
// addresses READING holds, null for none, while they are this network's.
function networkFacts(row, reading) {
    if (row === null) return [];
    const own = reading !== null && row.connected && reading.link === JSON.stringify([row.interface, [row.name]]);
    return [
        { label: "Status", value: wifiStatus(row) || "Not connected" },
        { label: "Security", value: securityLabel(row.security) },
        { label: "Signal strength", value: row.strength + "%" }
    ].concat(own ? reading.rows : []);
}

// A terminal unsuccessful connect needs a short signal-delivery grace in
// the service, because credentials failures can follow the state change.
function operationResult(kind, connected, known, changing, observedChanging) {
    if ((kind === "connect" || kind === "psk") && connected) return "complete";
    if (kind === "disconnect" && !connected && !changing) return "complete";
    if (kind === "forget" && !known) return "complete";
    if (observedChanging && !changing && (kind === "connect" || kind === "psk")) return "terminal";
    return "pending";
}
