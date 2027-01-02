.pragma library
.import qs.Commons 1.0 as Commons
// NetworkManager profile decisions. Service.qml owns the effects.
// nmcli's documented terse output: https://networkmanager.dev/docs/api/latest/nmcli.html
// The shapes parsed here are the readings of NetworkManager 1.58.1 that
// scripts/fixtures/vpn/ holds (VGS-1931 verify-first, 2026-10-20).
var WATCHDOG_MS = 10000;
var OPEN_POLL_MS = 3000;
var ACTION_MS = 30000;
var TEXT_MAX = 64;
// A host name is at most 253 octets; an endpoint adds brackets and a port.
var SERVER_MAX = 261;
var PROFILE_MAX = 32;
var SERVICE_PREFIX = "org.freedesktop.NetworkManager.";
var UUID = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

// Qt shares .pragma library state across this plugin's QML instances:
// https://doc.qt.io/qt-6/qtqml-javascript-resources.html
// The service attaches itself as the password connect's owner and
// releases it on destruction. Only this direct call carries the password,
// inside the one-use stdin closure; IPC, status and logs hold the uuid alone.
var connectOwner = null;
function attachConnect(owner) { connectOwner = owner; }
function releaseConnect(owner) { if (connectOwner === owner) connectOwner = null; }
// Connect UUID with PASSWORD: the owner's reply, `unavailable` with no
// service, or `refused: password=value` for a password nmcli cannot read.
function submitConnect(uuid, password) {
    const text = passwordLine(password);
    if (text === null) return "refused: password=value";
    if (connectOwner === null) return "unavailable";
    return connectOwner.connectWithPassword(uuid, process => {
        process.write(text);
        process.stdinEnabled = false;
    });
}

// The one passwd-file line nmcli reads on stdin, or null for an empty
// password or one that holds a NUL, where nmcli's reader would silently
// cut the password. nmcli 1.58.1 stops reading at a NUL, ends a line at
// LF or CR, ends the key at its first `:` or `=`, and unescapes the value
// with nm_utils_buf_utf8safe_unescape(STRIP_SPACES):
// a backslash starts an escape, and unescaped leading and trailing ASCII
// whitespace is stripped (src/libnmc-base/nm-client-utils.c,
// nmc_utils_parse_passwd_file; VGS-1932 verify-first § 2). So every
// backslash, CR and LF is escaped, and so is each space, tab, VT and FF at
// either end; whitespace inside the value, `:` and `=` pass as they are.
var PASSWORD_ENTRY = "vpn.secrets.password";
var EDGE_ESCAPES = { " ": "\\040", "\t": "\\t", "\v": "\\v", "\f": "\\f" };
function passwordLine(password) {
    if (typeof password !== "string" || password === "" || password.indexOf("\u0000") !== -1) return null;
    const value = password.replace(/\\/g, "\\\\").replace(/\r/g, "\\r").replace(/\n/g, "\\n");
    const parts = /^([ \t\v\f]*)([\s\S]*?)([ \t\v\f]*)$/.exec(value);
    const edge = run => run.replace(/[ \t\v\f]/g, c => EDGE_ESCAPES[c]);
    return PASSWORD_ENTRY + ":" + edge(parts[1]) + parts[2] + edge(parts[3]) + "\n";
}

function pollInterval(open, idleSeconds) {
    return open ? OPEN_POLL_MS : idleSeconds * 1000;
}

function clip(value, max) {
    var text = typeof value === "string" ? value.replace(/[\u0000-\u001f\u007f<]/g, "") : "";
    return text.length > max ? text.slice(0, max) : text;
}
function line(value) { return clip(value, TEXT_MAX); }

function isPlain(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

// The list read's outcome: `reading` before the first answer, `available`,
// `not-running` (nmcli exit 8), `no-answer` for any other failure, and
// `missing` while nmcli is not installed.
function emptyProfiles(state) { return { state: state, rows: [], count: 0, activeCount: 0 }; }

// `nmcli -t -f NAME,UUID,TYPE,STATE connection show`, a terse table whose
// fields escape `:` and `\` (Commons.Nmcli.fields).
// https://networkmanager.dev/docs/api/latest/nmcli.html#exit_status
var STATES = ["activated", "activating", "deactivating", ""];
var PROFILE_LIST_ARGV = ["nmcli", "-t", "-f", "NAME,UUID,TYPE,STATE", "connection", "show"];
function list(code, text) {
    if (code === 8) return emptyProfiles("not-running");
    if (code !== 0) return emptyProfiles("no-answer");
    const rows = [];
    for (const raw of String(text).split(/\r?\n/)) {
        if (raw === "") continue;
        const fields = Commons.Nmcli.fields(raw);
        if (fields === null || fields.length !== 4) return emptyProfiles("no-answer");
        if (fields[2] !== "vpn" && fields[2] !== "wireguard") continue;
        if (!UUID.test(fields[1]) || STATES.indexOf(fields[3]) === -1) return emptyProfiles("no-answer");
        rows.push({ uuid: fields[1].toLowerCase(), name: line(fields[0]), type: fields[2], state: fields[3] });
    }
    const activeCount = rows.filter(row => row.state === "activated").length;
    return { state: "available", rows: rows.slice(0, PROFILE_MAX), count: rows.length, activeCount: activeCount };
}

// The uuids one detail read covers, in a stable order, so an unchanged
// set reads nothing again.
function detailsKey(listing) {
    return listing.rows.map(row => row.uuid).sort().join(" ");
}
function detailsArgv(key) {
    const argv = ["nmcli", "-t", "-f", "connection.uuid,vpn.service-type,vpn.data,wireguard.peers", "connection", "show"];
    for (const uuid of key.split(" ")) argv.push("uuid", uuid);
    return argv;
}

// `vpn.data` is `key = value` pairs joined by `, `; a value's own comma is
// `\,`. Only SERVER_KEYS[service] is read: every other key, such as a
// certificate path, is skipped unread and never leaves this function.
var SERVER_KEYS = { openvpn: "remote", l2tp: "gateway", pptp: "gateway", sstp: "gateway", fortisslvpn: "gateway",
    openconnect: "gateway", vpnc: "IPSec gateway", strongswan: "address", libreswan: "right" };
function serverOf(service, data) {
    const wanted = SERVER_KEYS[service];
    if (wanted === undefined) return "";
    let pair = "";
    const pairs = [];
    for (let i = 0; i < data.length; i++) {
        const c = data[i];
        if (c === "\\" && i + 1 < data.length) { pair += c + data[i + 1]; i++; }
        else if (c === "," && data[i + 1] === " ") { pairs.push(pair); pair = ""; i++; }
        else pair += c;
    }
    pairs.push(pair);
    for (const entry of pairs) {
        const split = entry.indexOf(" = ");
        if (split === -1 || entry.slice(0, split) !== wanted) continue;
        let value = entry.slice(split + 3);
        // OpenVPN lists its remotes in one value; the first is the server.
        if (service === "openvpn") value = value.split(/\\,|,/)[0].trim();
        return clip(value.replace(/\\(.)/g, "$1"), SERVER_MAX);
    }
    return "";
}

// `wireguard.peers`: peers joined by `, `, each a public key then
// `name=value` attributes. The first peer's endpoint is the server; the
// keys and allowed addresses are skipped.
function endpointOf(peers) {
    const first = peers.split(", ")[0];
    const found = /(?:^|\s)endpoint=(\S+)/.exec(first);
    return found === null ? "" : clip(found[1], SERVER_MAX);
}

// The detail read: one block per profile, each starting at its
// `connection.uuid:` line; the value is everything after the line's first
// colon, unescaped. Answers { uuid: { service, server } } for the uuids
// asked for, or null when the read failed or omitted a requested profile.
function details(code, text, key) {
    if (code !== 0) return null;
    const asked = key.split(" ");
    const out = {};
    let uuid = "";
    let service = "";
    let data = "";
    let peers = null;
    function close() {
        if (uuid === "" || asked.indexOf(uuid) === -1) return;
        out[uuid] = { service: service, server: peers ? endpointOf(peers) : serverOf(service, data) };
    }
    for (const raw of String(text).split(/\r?\n/)) {
        const split = raw.indexOf(":");
        if (split === -1) continue;
        const name = raw.slice(0, split);
        const value = raw.slice(split + 1);
        if (name === "connection.uuid") {
            close();
            uuid = value.toLowerCase();
            service = "";
            data = "";
            peers = null;
        } else if (name === "vpn.service-type") {
            service = value.indexOf(SERVICE_PREFIX) === 0 ? value.slice(SERVICE_PREFIX.length) : "";
            if (!/^[A-Za-z0-9_-]{1,32}$/.test(service)) service = "";
        } else if (name === "vpn.data") data = value;
        else if (name === "wireguard.peers") peers = value;
    }
    close();
    return asked.every(uuid => out[uuid] !== undefined) ? out : null;
}

function addressArgv(uuid) {
    return ["nmcli", "-t", "-f", "GENERAL.STATE,IP4.ADDRESS", "connection", "show", "uuid", uuid];
}
// The first IPv4 address without its prefix while the profile is
// activated, "" while it has none yet, null when the read failed.
function address(code, text) {
    if (code !== 0) return null;
    const output = String(text);
    if (!/^GENERAL\.STATE:activated$/m.test(output)) return "";
    const found = /^IP4\.ADDRESS\[\d+\]:(\d{1,3}(?:\.\d{1,3}){3})\/\d{1,2}$/m.exec(output);
    return found === null ? "" : found[1];
}

// The one pattern table for nmcli's failure texts under LC_ALL=C. A text
// is classified here and dropped: it can repeat a path or a secret's name.
var SERVICE_MISSING = /The VPN service 'org\.freedesktop\.NetworkManager\.([A-Za-z0-9_-]{1,32})' was not installed\./;
var SECRET_MISSING = /^Warning: password for '([^'\n]{1,128})' not given in 'passwd-file'/gm;
var SECRETS_REQUIRED = /Secrets were required, but not provided|No valid secrets/;
var UNKNOWN_CONNECTION = /^Error: cannot delete unknown connection/m;
// The services whose connect asks for one password, vpn.secrets.password.
var PASSWORD_SERVICES = ["openvpn", "l2tp", "pptp", "sstp", "fortisslvpn"];

// The kind a failed `up` of ROW leaves on it: `needs-password`, `sign-in`
// (a secret VGS cannot ask for), `plugin-needed` with the service, or
// `failed`. -1 is a run the deadline ended. A connect that CARRIED the
// password leaves `password-tried` unless nmcli named a missing plugin or
// another secret: no listed type tells a refused password apart from
// another failure through nmcli (openvpn retries it until the deadline,
// the pppd types and Fortinet read Unknown reason; VGS-1932 verify-first
// § 6), so the row asks for the password again and claims nothing more.
function upFailure(code, text, row, carried) {
    const output = code === -1 ? "" : String(text);
    const plugin = SERVICE_MISSING.exec(output);
    if (plugin !== null) return { kind: "plugin-needed", service: plugin[1] };
    const missing = [];
    SECRET_MISSING.lastIndex = 0;
    for (let found = SECRET_MISSING.exec(output); found !== null; found = SECRET_MISSING.exec(output)) missing.push(found[1]);
    if (carried === true)
        return { kind: missing.some(name => name !== PASSWORD_ENTRY) ? "sign-in" : "password-tried", service: "" };
    if (missing.length === 0 && !SECRETS_REQUIRED.test(output)) return { kind: "failed", service: "" };
    const single = row.type === "vpn" && PASSWORD_SERVICES.indexOf(row.service) !== -1
        && missing.length === 1 && missing[0] === PASSWORD_ENTRY;
    return { kind: single ? "needs-password" : "sign-in", service: "" };
}

// An editor handoff invalidates every learned failure for its UUID: the
// editor may replace its credentials, type or plugin. Other profiles
// keep their failures. An empty UUID reads metadata without invalidation;
// only an omitted UUID is the internal requirements rescan after install.
function afterRescan(failures, editedUuid) {
    const kept = {};
    for (const uuid of Object.keys(failures)) {
        const keep = editedUuid === undefined
            ? failures[uuid].kind !== "sign-in" && failures[uuid].kind !== "plugin-needed"
            : uuid !== editedUuid;
        if (keep) kept[uuid] = failures[uuid];
    }
    return kept;
}

// The problem line { uuid, kind, text } a list or a rescan leaves, null
// when it no longer describes a listed profile: it belongs to the profile
// its action ran on and goes when that profile leaves ROWS. A connect's
// line goes with the failure the connect left, and a disconnect's line
// once the profile is no longer up.
function problemAfter(problem, rows, failures) {
    if (problem === null) return null;
    const row = rows.find(candidate => candidate.uuid === problem.uuid);
    if (row === undefined) return null;
    if (problem.kind === "profile-up" && failures[problem.uuid] === undefined) return null;
    if (problem.kind === "profile-down" && row.state === "") return null;
    return problem;
}

// A down's outcome: `down`, `inactive` for nmcli's exit 10, "Connection,
// device, or access point does not exist" (nmcli(1) EXIT STATUS), which
// leaves no active connection and so completes an off, else `failed`.
var NMCLI_NOT_FOUND = 10;
function downOutcome(code) { return code === 0 ? "down" : code === NMCLI_NOT_FOUND ? "inactive" : "failed"; }

// A delete's outcome: `removed`, `gone` when NetworkManager no longer
// holds the profile, else `failed`.
function removeOutcome(code, text) {
    if (code === 0) return "removed";
    return code !== -1 && UNKNOWN_CONNECTION.test(String(text)) ? "gone" : "failed";
}

var TYPE_NAMES = { openvpn: "OpenVPN", l2tp: "L2TP", pptp: "PPTP", sstp: "SSTP", fortisslvpn: "Fortinet SSL",
    openconnect: "OpenConnect", strongswan: "IPsec (strongSwan)", libreswan: "IPsec (Libreswan)", vpnc: "Cisco IPsec (vpnc)" };
function typeName(type, service) {
    if (type === "wireguard") return "WireGuard";
    return Object.prototype.hasOwnProperty.call(TYPE_NAMES, service) ? TYPE_NAMES[service] : "VPN";
}

// The payload the service publishes: the list's rows with their read
// details, the address while activated, the failure the last `up` left,
// the change in flight and its problem line.
function compose(listing, detailMap, addresses, failures, action, problem) {
    const rows = listing.rows.map(row => {
        const detail = detailMap[row.uuid];
        const failure = failures[row.uuid];
        const detailState = detail === undefined ? "reading" : detail === null ? "no-answer" : "available";
        let service = detailState === "available" ? detail.service : "";
        if (service === "" && failure !== undefined) service = failure.service;
        return {
            uuid: row.uuid, name: row.name, type: row.type, state: row.state, service: service,
            details: detailState, server: detailState === "available" ? detail.server : "",
            address: row.state === "activated" && typeof addresses[row.uuid] === "string" ? addresses[row.uuid] : "",
            failure: failure === undefined ? "" : failure.kind
        };
    });
    return { state: listing.state, rows: rows, count: listing.count, activeCount: listing.activeCount, action: action, problem: problem };
}

var SIGN_IN_REASON = "This VPN asks for sign-in details when it connects, and VGS cannot ask for them. Save them with Edit, or connect it from your VPN provider's app.";
var BUSY_REASON = "Wait until the current change is finished.";
var UNSUPPORTED_REASON = "VGS cannot show this VPN's sign-in. Connect it from your VPN provider's app.";

// The change in flight on ROW: `connecting`, `disconnecting`, `removing`
// or "".
function motion(row, action) {
    if (isPlain(action) && action.uuid === row.uuid)
        return action.kind === "profile-up" ? "connecting" : action.kind === "profile-down" ? "disconnecting" : "removing";
    return row.state === "activating" ? "connecting" : row.state === "deactivating" ? "disconnecting" : "";
}

// What a profile row shows: its state `key`, the secondary line and its
// tone, the switch's value and the reason it is disabled, and whether a
// spinner stands in for the switch. A profile reads Needs password both
// before its first password and after a connect with one failed
// (`password-tried`); its switch opens the prompt (VpnBody). A missing
// OpenVPN plugin reads from the core requirement scan, which can find an
// installed plugin before its first connect. Other plugins still read
// from the `up` that failed for them, since the manifest declares none.
var OPENVPN_SERVICE = "org.freedesktop.NetworkManager.openvpn";
// The way out a sentence names, to the kill switch's own switch. Its label,
// Block traffic if the VPN drops, carries an "if" clause of its own that
// runs into the sentence around it, so a sentence names the kill switch.
var KILL_OFF = "turn off the kill switch";
function sentence(words) {
    return words.charAt(0).toUpperCase() + words.slice(1);
}
// KILL_ON holds while the kill switch is set up and on (killSwitchOn): it
// arms no tunnel for a profile that is not WireGuard, so that profile's
// switch says so before a press. HELD is the profile the blocked-traffic
// notice names (blockedNotice), which reads Dropped with its switch on:
// VGS still means it on, and turning the switch off ends the block. Its
// `reconnect` offers a connect that keeps the block in place: the file
// already names it, so the arm wait passes on its holding line and nmcli
// runs (profileCommand, meantOnPlan).
var KILL_WIREGUARD_ONLY = "The kill switch works only with WireGuard. " + sentence(KILL_OFF) + " to connect this profile.";
function rowView(row, profiles, missing, killOn, held, paused) {
    const type = typeName(row.type, row.service);
    function view(key, words, extra) {
        return Object.assign({ key: key, type: type, secondary: type + " · " + words, danger: false, busy: false,
            connected: false, switchOn: false, reason: "", install: "", reconnect: false }, extra || {});
    }
    const moving = motion(row, profiles.action);
    // The switch shows where the change goes and waits for it.
    if (moving === "connecting") return view(moving, "Connecting…", { busy: true, switchOn: true, reason: BUSY_REASON });
    if (moving === "disconnecting") return view(moving, "Disconnecting…", { busy: true, connected: true, reason: BUSY_REASON });
    if (moving === "removing")
        return view(moving, "Removing…", { busy: true, connected: row.state === "activated", switchOn: row.state === "activated", reason: BUSY_REASON });
    if (paused === row.uuid) return view("paused", PORTAL_PAUSED, { switchOn: true });
    if (row.state === "activated") return view("connected", "Connected", { connected: true, switchOn: true });
    if (held === row.uuid) return view("dropped", "Dropped", { switchOn: true, reconnect: true });
    // The list arrives before its separate detail read. An empty service
    // from a completed read is distinct from a service not yet identified.
    if (row.type === "vpn" && row.details === "reading")
        return view("reading", "Reading…", { reason: "VGS is still loading this VPN." });
    if (row.type === "vpn" && row.details === "no-answer")
        return view("no-answer", "NetworkManager did not answer", { reason: "NetworkManager did not answer. Close this view and open it again to read this VPN." });
    if (row.type === "vpn" && row.service === "openconnect")
        return view("unsupported", "Connects in its own app", { reason: UNSUPPORTED_REASON });
    if (killOn === true && row.type !== "wireguard") return view("kill-switch", "Needs the kill switch off", { reason: KILL_WIREGUARD_ONLY });
    const declaredPlugin = row.type === "vpn" && row.service === "openvpn";
    if ((declaredPlugin && (missing || []).indexOf(OPENVPN_SERVICE) !== -1) || (!declaredPlugin && row.failure === "plugin-needed"))
        return view("plugin-needed", "Needs the " + type + " plugin", {
            reason: "To connect this VPN, install the " + type + " plugin.", install: declaredPlugin ? OPENVPN_SERVICE : "" });
    if (row.failure === "sign-in") return view("sign-in", "Asks for sign-in details VGS cannot ask", { reason: SIGN_IN_REASON });
    if (row.failure === "needs-password" || row.failure === "password-tried") return view("needs-password", "Needs password");
    if (row.failure === "failed") return view("failed", "Could not connect", { danger: true });
    return view("off", "Off");
}

var KINDS = ["profile-up", "profile-down", "profile-remove", "profile-details", "profile-check"];
// The editor owns profile edits. Its target must still be a published row.
function editorArgv(kind, uuid, profiles) {
    if (kind === "create") return { argv: ["nm-connection-editor", "--create", "--type=vpn"] };
    if (kind !== "edit") return { refusal: "refused: editor=kind" };
    if (profiles.state !== "available") return { refusal: "refused: profile=unavailable" };
    const row = profiles.rows.find(candidate => candidate.uuid === uuid);
    if (row === undefined) return { refusal: "refused: profile=absent" };
    return { argv: ["nm-connection-editor", "--edit=" + row.uuid] };
}

// The plan for one IPC request: { argv } for a change, { address: uuid }
// for an opened row's address read, { check: uuid } for a leak check of
// a connected WireGuard profile or of the one the state file names, whose
// drop the kill switch can hold (leakCheck, checkReads), or { refusal }. MEANT_ON is the
// profile the kill switch's state file names while its step is set up,
// else "". A disconnect of that profile after NetworkManager dropped it,
// while the state file names it, still runs nmcli down for a WireGuard
// profile: NetworkManager can have brought it back by itself since the
// last list read (D135), and a down of one already inactive is a
// completed off (downOutcome). A VPN-type profile, which NetworkManager
// never brings back, takes the state file's write alone, `argv` null.
function profileCommand(request, profiles, missing, killOn, meantOn) {
    if (!isPlain(request) || KINDS.indexOf(request.kind) === -1) return { refusal: "refused: profile=action" };
    if (profiles.state !== "available") return { refusal: "refused: profile=unavailable" };
    const row = profiles.rows.find(candidate => candidate.uuid === request.id);
    if (row === undefined) return { refusal: "refused: profile=absent" };
    if (request.kind === "profile-details") return { address: row.uuid };
    if (request.kind === "profile-check") {
        if (!checkReads(row)) return { refusal: "refused: profile=type" };
        return row.state === "activated" || (typeof meantOn === "string" && meantOn.toLowerCase() === row.uuid)
            ? { check: row.uuid } : { refusal: "refused: profile=state" };
    }
    if (request.kind === "profile-remove") return { argv: ["nmcli", "connection", "delete", "uuid", row.uuid] };
    if (request.kind === "profile-down") {
        const down = { argv: ["nmcli", "connection", "down", "uuid", row.uuid] };
        if (row.state === "activated" || row.state === "activating") return down;
        if (typeof meantOn === "string" && meantOn.toLowerCase() === row.uuid) return row.type === "wireguard" ? down : { argv: null };
        return { refusal: "refused: profile=state" };
    }
    const view = rowView(row, profiles, missing, killOn);
    if (view.connected || row.state === "activating") return { refusal: "refused: profile=state" };
    if (view.reason !== "") return { refusal: "refused: profile=" + view.key };
    return { argv: ["nmcli", "connection", "up", "uuid", row.uuid] };
}

// The plan for a password connect of UUID from the prompt: { argv }, with
// nmcli reading the passwd-file line on stdin and no `--ask`, which would
// read the stdin the file has taken, or { refusal }. Only a profile that
// reads Needs password takes a password.
function passwordCommand(uuid, profiles, missing, killOn) {
    if (profiles.state !== "available") return { refusal: "refused: profile=unavailable" };
    const row = profiles.rows.find(candidate => candidate.uuid === uuid);
    if (row === undefined) return { refusal: "refused: profile=absent" };
    if (rowView(row, profiles, missing, killOn).key !== "needs-password") return { refusal: "refused: profile=state" };
    return { argv: ["nmcli", "connection", "up", "uuid", row.uuid, "passwd-file", "/dev/stdin"] };
}

// Immediate replies are keys, never words to display. A stale switch can
// meet a different state from the one it showed when the user pressed it.
function profileRefusal(reply, kind, profiles, uuid, missing, expanded) {
    if (reply === "busy") return kind === "profile-check" ? "Another check is running. Wait until it finishes." : BUSY_REASON;
    if (reply === "unavailable" || /^unknown: (?:lease|refresh|action|import)$/.test(reply))
        return "The VPN service is unavailable. Close this view and open it again to retry.";
    if (reply === "refused: profile=absent") return "This VPN is no longer available. Check the list for another VPN.";
    if (reply === "refused: profile=unavailable" || reply === "refused: import=unavailable") {
        if (profiles.state === "missing") return "NetworkManager is missing. Install it to use VPNs.";
        if (profiles.state === "not-running") return "NetworkManager is not running. Start it and try again.";
        if (profiles.state === "reading") return "VGS is still loading your VPNs. Wait for the list and try again.";
        if (profiles.state === "no-answer" && expanded) return "NetworkManager did not answer. Press Try again.";
        return "The VPN list is unavailable. Close this view and open it again to retry.";
    }
    if (reply === "refused: profile=state") {
        if (kind === "profile-check") return "Check needs a connected VPN. Check its switch and try again.";
        if (kind === "profile-down") return "This VPN is already off. Check its switch for the current state.";
        if (kind === "profile-up") return "This VPN is already on or connecting. Wait for its switch to show the result.";
        if (kind === "password") return "This VPN is no longer asking for a password. Check its switch and try again.";
    }
    if (reply === "refused: profile=type") return "Check works only with WireGuard. Choose a WireGuard VPN to check it.";
    if (reply === "refused: profile=network-sign-in") return "You are signing in to this network. Finish signing in and try again.";
    if (reply === "refused: password=value") return "The password is empty or contains a null character. Enter it again.";
    if (reply === "refused: profile=sign-in") return SIGN_IN_REASON;
    if (reply === "refused: profile=unsupported") return UNSUPPORTED_REASON;
    if (reply === "refused: profile=kill-switch") return KILL_WIREGUARD_ONLY;
    if (reply === "refused: profile=plugin-needed") {
        const row = profiles.rows.find(candidate => candidate.uuid === uuid);
        const type = row === undefined ? "VPN" : typeName(row.type, row.service);
        return "This VPN needs the " + type + " plugin. Install it and try again.";
    }
    if (reply === "refused: profile=reading") return "VGS is still reading this VPN. Wait for its details and try again.";
    if (reply === "refused: profile=no-answer") return "NetworkManager did not answer. Close this view and open it again to read this VPN.";
    if (/^refused: profile=(?:connecting|disconnecting|removing)$/.test(reply)) return BUSY_REASON;
    if (reply === "refused: import=missing-tool") return "An import tool is missing. Press Import a VPN file again to see what to install.";
    if (/^refused: tui=(?:vgs\.vpn\/)?import reason=launcher-missing$/.test(reply))
        return "The terminal launcher is missing. Use the connection editor in VPN settings to create a VPN.";
    if (/^refused: notices=full limit=\d+$/.test(reply)) return "Close an open setup notice and try again.";
    if (kind === "edit" && missing.includes("nm-connection-editor")) return "The connection editor is missing. Try again to see the install offer.";
    const action = {
        "profile-up": "connect this VPN", password: "connect this VPN", "profile-down": "turn this VPN off",
        "profile-remove": "remove this VPN", "profile-check": "check this VPN", "profile-details": "read this VPN's address",
        refresh: "refresh your VPNs", import: "open the import window", edit: "open the connection editor", install: "open the install notice"
    };
    return "VGS could not " + action[kind] + ". It could not tell why. Try again.";
}

// Both the picker and NetworkManager can exit with the same code. Only
// the import window can say which one failed.
function importFailure(end) {
    if (end?.reason === "launcher-missing") return "The terminal launcher is missing. Use the connection editor in VPN settings to create a VPN.";
    if (end?.reason === "launcher-failed") return "The terminal for importing a VPN did not open. VGS could not tell why. Try again.";
    if (end?.reason === null && end.code === 0) return "";
    if (end?.reason === null && Number.isInteger(end.code))
        return "The import failed. VGS could not tell why. Check VPN for the profile before trying again.";
    return "VGS could not confirm the import. Check VPN for the profile before trying again.";
}

// Only the judged failure reaches the pane. A failed automatic connection
// setting stops the requested change before NetworkManager tries it.
function problem(kind, name, code, failure, writing) {
    const verb = kind === "profile-up" ? "connect" : kind === "profile-down" ? "disconnect" : "remove";
    if (writing) return "VGS could not change automatic connection, so it did not " + verb + " " + name + ". Try again.";
    if (failure?.kind === "needs-password") return name + " needs a password. Use its switch to enter it.";
    if (failure?.kind === "sign-in") return name + " needs sign-in details VGS cannot ask for. Save them with Edit in VPN settings or use your provider's app.";
    if (failure?.kind === "plugin-needed") return name + " needs the " + typeName("vpn", failure.service) + " plugin. Install it and try again.";
    if (failure?.kind === "password-tried") return "VGS could not connect " + name + ". It could not tell why. Check the password and try again.";
    if (code === -1) return "VGS could not confirm the change to " + name + ". Check its state before trying again.";
    const failed = "VGS could not " + verb + " " + name + ". ";
    if (code === 8) return failed + "NetworkManager is not running. Start it and try again.";
    return failed + "VGS could not tell why. Try again.";
}

// The one line the status entry, the flyout header and the bar's tooltip
// share. A profile connecting or disconnecting reads first, as the bar's
// spinner shows it: a Reconnect under the block, whose notice is null
// while it moves, then reads as the connect it is, not off. NOTICE is the
// blocked-traffic notice (blockedNotice), or null: while it shows, the
// line reads the drop, naming the profile when it is listed, not off or a
// connected count.
function summary(profiles, notice) {
    if (profiles.state === "missing") return "NetworkManager is not installed";
    if (profiles.state === "not-running") return "NetworkManager is not running";
    if (profiles.state === "no-answer") return "NetworkManager did not answer";
    if (profiles.state === "reading") return "Loading your VPNs";
    for (const row of profiles.rows) {
        const moving = motion(row, profiles.action);
        if (moving === "connecting") return "Connecting to " + row.name;
        if (moving === "disconnecting") return "Disconnecting from " + row.name;
    }
    if (isPlain(notice)) {
        const dropped = notice.uuid === "" ? undefined : profiles.rows.find(row => row.uuid === notice.uuid);
        return dropped === undefined ? "Dropped" : dropped.name + " dropped";
    }
    if (profiles.activeCount > 1) return profiles.activeCount + " VPNs connected";
    if (profiles.activeCount === 1) {
        const active = profiles.rows.find(row => row.state === "activated");
        return active === undefined ? "1 VPN connected" : "Connected to " + active.name;
    }
    return "Off";
}

// A drop the notice shows reads in the danger tone, as the notice does,
// even with another profile connected outside VGS.
function connection(profiles, notice) {
    const tone = isPlain(notice) ? "danger" : profiles.state === "available" && profiles.activeCount > 0 ? "ok" : "info";
    return { tone: tone, text: summary(profiles, notice) };
}

// The bar icon: hidden with no profile or no NetworkManager; a spinner
// while a profile connects or disconnects; the warning shield while a
// profile needs its password or could not connect; else connected or off.
// NOTICE, the blocked-traffic notice or null, reads as the drop in the
// tooltip, as the flyout header reads it (summary), and puts the danger
// state dot on whatever icon shows: a live problem shows through
// BarItem.stateDot (docs/architecture/design-system.md § Components).
function barView(profiles, notice) {
    const hidden = { shown: false, icon: "shield-off", tooltip: "VPN", spinning: false, warning: false, stateDot: "" };
    if (!isPlain(profiles) || profiles.state !== "available" || profiles.count === 0) return hidden;
    const rows = Array.isArray(profiles.rows) ? profiles.rows : [];
    const stateDot = isPlain(notice) ? "danger" : "";
    for (const row of rows) {
        const moving = motion(row, profiles.action);
        if (moving === "connecting" || moving === "disconnecting")
            return { shown: true, icon: "shield", spinning: true, warning: false, stateDot: stateDot, tooltip: "VPN: " + summary(profiles, notice) };
    }
    const alert = rows.find(row => row.state !== "activated"
        && (row.failure === "needs-password" || row.failure === "failed" || row.failure === "password-tried"));
    if (alert !== undefined)
        return { shown: true, icon: "shield-alert", spinning: false, warning: true, stateDot: stateDot,
            tooltip: alert.failure === "failed" ? "VPN: Could not connect " + alert.name : "VPN: " + alert.name + " needs a password" };
    return { shown: true, icon: profiles.activeCount > 0 ? "shield-check" : "shield-off", spinning: false, warning: false, stateDot: stateDot,
        tooltip: "VPN: " + summary(profiles, notice) };
}

// Leave room for the state line while keeping the source list unchanged.
var STATUS_DATA_BYTES = 32000;
// The kill switch's two entries follow: its drawn state and, once the
// step's first probe answers, its Setup entry.
function statusWrites(connectionLine, profileValue, killState, killSetup) {
    var profiles = Object.assign({}, profileValue, { rows: profileValue.rows.slice() });
    while (Commons.SettingValues.utf8Bytes(JSON.stringify(profiles)) > STATUS_DATA_BYTES) profiles.rows.pop();
    var writes = [["connection", connectionLine], ["profiles", profiles], ["killSwitchState", killState]];
    return killSetup === undefined ? writes : writes.concat([["killSwitch", killSetup]]);
}

// The kill switch (D129). The `vpn-kill-switch` system step installs the
// root half, config/system/kill-switch/vgs-kill-switch, whose header is the
// contract read here: its units arm the nftables table from STATE_FILE, and
// `vgs-kill-switch status` prints one status line from its socket. The
// shell writes the file and reads that line; it never touches the rule.
var STATE_FILE = "/var/lib/vgshell/vpn/state";
// A writer renames a dot-prefixed temporary file in this directory over
// the state file, then creates PENDING_FILE, which starts a sync even when
// the rename landed while one ran (the root script's header).
var STATE_DIR = STATE_FILE.slice(0, STATE_FILE.lastIndexOf("/"));
var PENDING_FILE = STATE_DIR + "/pending";
var STATE_MAX = 4096;
var KILL_MODES = ["block", "block-lan", "off"];
// The longest wait for the table to arm before a connect, and the pause
// between two status reads while it waits (design: two seconds).
var ARM_WAIT_MS = 2000;
var ARM_RETRY_MS = 200;
var STATUS_ARGV = ["vgs-kill-switch", "status"];
var STATE_UUID = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

// The state file's text as the root script's parse_state reads it: each
// of version, meant-on, kill-switch and portal-until once, no other key,
// one key=value per line. Its reader takes the first STATE_MAX + 1
// bytes and strips trailing line feeds, so they are allowed; an empty line
// between keys is not. Answers { kind: "valid", meantOn, mode,
// portalUntil } or { kind: "malformed" }.
function readState(text) {
    const malformed = { kind: "malformed" };
    const raw = String(text).slice(0, STATE_MAX + 1).replace(/\n+$/, "");
    if (raw.length > STATE_MAX) return malformed;
    const fields = {};
    for (const line of raw.split("\n")) {
        const split = line.indexOf("=");
        if (split === -1) return malformed;
        const key = line.slice(0, split);
        const value = line.slice(split + 1);
        if (Object.prototype.hasOwnProperty.call(fields, key)) return malformed;
        fields[key] = value;
        if (key === "version" ? value !== "1"
            : key === "meant-on" ? value !== "" && !STATE_UUID.test(value)
            : key === "kill-switch" ? KILL_MODES.indexOf(value) === -1
            : key === "portal-until" ? !/^(0|[1-9][0-9]{0,11})$/.test(value)
            : true) return malformed;
    }
    if (Object.keys(fields).length !== 4) return malformed;
    return { kind: "valid", meantOn: fields["meant-on"], mode: fields["kill-switch"], portalUntil: fields["portal-until"] };
}

// The temporary file one write fills before its rename: `.state.` and ten
// letters or digits, as the root script's own writer names it, drawn
// from RANDOM, a function answering [0, 1) such as Math.random.
var TEMP_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
function tempPath(random) {
    let name = "";
    for (let i = 0; i < 10; i++) name += TEMP_CHARS.charAt(Math.floor(random() * TEMP_CHARS.length));
    return STATE_DIR + "/.state." + name;
}

function stateText(fields) {
    return "version=1\nmeant-on=" + fields.meantOn + "\nkill-switch=" + fields.mode + "\nportal-until=" + fields.portalUntil + "\n";
}

// The text a change of FILE, the last read of the state file, writes:
// PATCH's keys over the read, every other key kept. A missing file reads as
// off. A file outside the grammar takes what `vgs-kill-switch off` writes
// for one, kill-switch=block and portal-until=0, so its owner's later
// change fails closed. Null while the file is unread or unreadable: a
// write then could drop a key another writer set.
function stateChange(file, patch) {
    const base = file.kind === "valid" ? file
        : file.kind === "missing" ? { meantOn: "", mode: "off", portalUntil: "0" }
        : file.kind === "malformed" ? { meantOn: "", mode: "block", portalUntil: "0" }
        : null;
    if (base === null) return null;
    return stateText({
        meantOn: patch.meantOn === undefined ? base.meantOn : patch.meantOn,
        mode: patch.mode === undefined ? base.mode : patch.mode,
        portalUntil: patch.portalUntil === undefined ? base.portalUntil : patch.portalUntil
    });
}

// D129's root sync enforces this same ceiling in the kernel. A persisted
// expired marker keeps a shell restart from reopening the same pause.
var PORTAL_SECONDS = 300;
var PORTAL_CLOSED = "1";
var PORTAL_PAUSED = "Paused until you sign in to this network";
function portalProfile(file) {
    return file.kind === "valid" ? file.meantOn.toLowerCase() : "";
}
function portalOpen(file, status, link, connectivity, now) {
    const uuid = portalProfile(file);
    if (uuid === "" || file.mode === "off" || file.portalUntil !== "0" || !link || connectivity !== "portal"
        || status === null || status.profile !== uuid || !["tunnel-down", "tunnel-up"].includes(status.reason)) return null;
    return { uuid: uuid, until: String(now + PORTAL_SECONDS), link: link };
}
// The caller uses the lease's clock units: seconds for the kernel marker,
// milliseconds for the app lease held in memory.
function portalShouldClose(lease, link, connectivity, now) {
    return now >= Number(lease.until) || (link !== null && link !== lease.link) || connectivity === "full";
}
function portalClosed(file, status) {
    if (status === null) return false;
    if (file.mode === "off") return status.state === "off" && status.reason === "disarmed";
    return status.profile === portalProfile(file) && ["tunnel-down", "tunnel-up"].includes(status.reason);
}
function portalCommand(kind, uuid) {
    if (kind === "disable" || kind === "enable") {
        return autoconnectArgv(kind === "disable" ? "profile-down" : "profile-up", { uuid: uuid, type: "wireguard" }, true);
    }
    return ["nmcli", "connection", kind, "uuid", uuid];
}

// nmcli's `connectivity check` waits for a new NetworkManager result and
// prints one enum (https://networkmanager.dev/docs/api/latest/nmcli.html#networking).
// Only Limited and Portal can authorize a pause, and only Portal keeps it open.
var NORD_PORTAL_ARGV = {
    "nord-precheck": ["nmcli", "--wait", "10", "networking", "connectivity", "check"],
    "nord-settings": ["nordvpn", "settings"],
    "nord-status": ["nordvpn", "status"],
    "nord-pause": ["nordvpn", "pause", "5m"],
    "nord-connect": ["nordvpn", "connect"]
};
function nordPortalCheck(code, text) {
    if (code !== 0) return "unreadable";
    const result = text.trim();
    if (result === "portal" || result === "limited") return result;
    return ["full", "none", "unknown"].includes(result) ? "" : "unreadable";
}

// Seed the first known topology, including an already-connected startup.
// Incomplete native Wi-Fi readings preserve the prior set. Losing one of
// several links cannot turn a retained link into a new join.
function nordJoin(previous, wifi, networks) {
    if (wifi === null) return previous;
    if (previous === null) {
        if (networks.state !== "available" || (wifi.length === 0 && networks.activeWifi.length !== 0)) return null;
        return { wifi: wifi, generation: 0, pending: false };
    }
    if (wifi.length === previous.wifi.length && wifi.every((key, index) => key === previous.wifi[index])) return previous;
    return { wifi: wifi, generation: previous.generation + 1, pending: wifi.length === 1 && !previous.wifi.includes(wifi[0]) };
}

// null is unreadable or a list from before the last native link change;
// "" is a known departure or ambiguous uplink. The profile list catches
// active connection types outside Quickshell's Ethernet and Wi-Fi models.
function nordLink(observation, networks, fresh) {
    if (observation.devices > 1) return "";
    if (observation.wifi === null) return null;
    if (observation.wifi.length !== 1) return "";
    if (!fresh || networks.state !== "available") return null;
    if (networks.active.length !== 1 || networks.activeWifi.length !== 1) return "";
    return JSON.stringify([observation.wifi[0], networks.activeWifi[0]]);
}

// NordVPN 6.1.1 prints these fields in cli/cli_settings.go and
// cli/cli_status.go. Other lines can carry account or server details.
// Only the uniquely named fields leave this reader.
function nordField(text, name) {
    const prefix = name + ":";
    const values = text.split(/\r?\n/).filter(line => line.startsWith(prefix));
    if (values.length === 0) return undefined;
    if (values.length !== 1 || !values[0].startsWith(prefix + " ")) return null;
    return values[0].slice(prefix.length + 1);
}
function nordKillSwitch(code, text) {
    const value = code === 0 ? nordField(text, "Kill Switch") : null;
    return value === "enabled" || value === "disabled" ? value : "unreadable";
}
function nordStatus(code, text) {
    if (code !== 0) return { state: "unreadable" };
    const state = nordField(text, "Status");
    const time = nordField(text, "Pause time left");
    if (state === "Paused" && typeof time === "string") {
        // formatDuration prints MM:SS until the duration includes hours.
        const parts = /^(?:([0-9]{2}):)?([0-5][0-9]):([0-5][0-9])$/.exec(time);
        if (parts !== null && parts[1] !== "00") {
            const remaining = Number(parts[1] || 0) * 3600 + Number(parts[2]) * 60 + Number(parts[3]);
            if (remaining > 0 && remaining <= 24 * 3600) return { state: "paused", remaining: remaining };
        }
    } else if (time === undefined && ["Connected", "Disconnected", "Connecting"].includes(state)) {
        return { state: state.toLowerCase() };
    }
    return { state: "unreadable" };
}
function nordPauseAcknowledged(code, text) {
    // cli/cli_pause.go prints PauseSuccess only on CodeSuccess.
    return code === 0 && /^Connection paused for 5m\.(?:\r?\n)?$/.test(text);
}

// REVISIT(D157): use a conditional resume if NordVPN exposes pause ownership.
// 6.1.1's daemon/state/connection_info.go measures the pause with Go's
// monotonic time and truncates its seconds. The pause started somewhere
// between request and acknowledgment, and the status sampled within its
// own read. A wall clock jump or sleep can make these observations disagree.
// Without a matching interval before the earliest possible expiry, leave the
// daemon's own reconnect in charge. The CLI check and connect are not atomic.
function nordOwnsPause(lease, status, readStarted, readEnded) {
    if (status.state !== "paused" || readStarted < lease.acknowledged || readEnded < readStarted || readEnded >= lease.until) return false;
    // Date.now() and the CLI expose different clock resolutions.
    const minimum = Math.floor((lease.until - readEnded) / 1000) - 1;
    const maximum = Math.floor((lease.acknowledged + PORTAL_SECONDS * 1000 - readStarted) / 1000);
    return status.remaining >= minimum && status.remaining <= maximum;
}

function nordPortalProblem(state) {
    switch (state) {
    case "idle": return "";
    case "paused": return "NordVPN: " + PORTAL_PAUSED;
    case "reconnecting": return "Reconnecting NordVPN…";
    case "kill-switch": return "NordVPN’s kill switch blocks network sign-in. Open NordVPN to review its kill switch before signing in.";
    case "check-unavailable": return "VGS could not check whether NordVPN can pause for network sign-in. Open NordVPN to check the connection and kill switch.";
    case "reconnect-failed": return "NordVPN did not reconnect. Open NordVPN to connect.";
    case "unconfirmed": return "NordVPN’s connection could not be confirmed. Open NordVPN to check.";
    }
    throw new Error("vpn: unknown NordVPN portal state");
}

function managedResumeProblem(failure) {
    if (failure === null) return "";
    if (failure.kind === "enable") return "VGS could not restore automatic reconnection for " + failure.name + ". In VPN settings, use Edit to turn automatic connection back on.";
    if (failure.kind === "up") return "VGS could not reconnect " + failure.name + ". Reconnect the VPN.";
    throw new Error("vpn: unknown managed resume operation");
}

// What a profile change KIND of UUID, of NetworkManager TYPE, writes
// first: { patch, arm, previous }, { refuse } for no write and no change,
// or null for no write. A connect names its profile and, with the kill
// switch on, waits for the table to arm; with the switch on, a profile
// that is not WireGuard is refused with the reason the root half gives
// it, since it arms no tunnel for one. A disconnect or a remove of the
// profile the file names clears it, so the block does not hold for a
// profile the user turned off; over a malformed file it writes what
// `vgs-kill-switch off` writes, meant-on= over the block base, since the
// cache can still arm one. With the step not set up there is no file to
// write. A file VGS could not read may name the profile, so every change
// plans a write, which stateChange refuses.
function meantOnPlan(kind, uuid, ready, file, type) {
    if (!ready || (kind !== "profile-up" && kind !== "profile-down" && kind !== "profile-remove")) return null;
    if (file.kind === "reading" || file.kind === "unreadable")
        return { patch: { meantOn: kind === "profile-up" ? uuid : "" }, arm: true, previous: "" };
    // The profile list holds lowercase uuids; the grammar admits either case.
    const named = file.kind === "valid" ? file.meantOn.toLowerCase() : "";
    // The mode stateChange keeps or writes.
    const mode = file.kind === "valid" ? file.mode : file.kind === "malformed" ? "block" : "off";
    if (kind === "profile-up") {
        if (mode !== "off" && type !== "wireguard") return { refuse: "profile-not-wireguard" };
        return { patch: { meantOn: uuid }, arm: mode !== "off", previous: named };
    }
    if (named === uuid || file.kind === "malformed") return { patch: { meantOn: "" }, arm: false, previous: named };
    return null;
}

// The connection.autoconnect write that runs before a profile change KIND
// of ROW, as argv, or null (D135): yes before a connect while the kill
// switch step is set up (READY), which keeps meant-on; no before every
// off, so an off stays off even when an earlier yes outlived the step.
// NetworkManager implements autoconnect for no VPN-type profile
// (nm-settings-nmcli(5), connection.autoconnect), so only a WireGuard
// profile takes it. A remove deletes the profile, which leaves
// NetworkManager nothing to bring back.
function autoconnectArgv(kind, row, ready) {
    if (row.type !== "wireguard") return null;
    if (kind === "profile-down") return ["nmcli", "connection", "modify", "uuid", row.uuid, "connection.autoconnect", "no"];
    if (kind === "profile-up" && ready === true) return ["nmcli", "connection", "modify", "uuid", row.uuid, "connection.autoconnect", "yes"];
    return null;
}

// `vgs-kill-switch status`: one line, as the root script's status_pattern
// holds it. A failed read is a reading too: `unreadable` when the script's
// refusal, the first line of ERRORS, says the socket answered with no
// status line, else `unreachable`, as for its own status=unreachable, a
// run that never started and any other output.
var STATUS_LINE = /^state=(off|holding|passing|unavailable) reason=([a-z-]{1,40}) blocked=([0-9]{1,20}) tunnel=([A-Za-z0-9_.-]{0,15}) profile=((?:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})?) peers=([0-9a-fA-F.:\[\],]*)$/;
var STATUS_UNREADABLE = /^vgs-kill-switch: refused: status=unreadable(?: |$)/;
function killStatus(code, text, errors) {
    const found = code === 0 ? STATUS_LINE.exec(String(text).replace(/\n$/, "")) : null;
    if (found === null) {
        const unreadable = code === 1 && STATUS_UNREADABLE.test(String(errors === undefined ? "" : errors).split("\n")[0]);
        return { state: unreadable ? "unreadable" : "unreachable", reason: "", blocked: "0", tunnel: "", profile: "", peers: [] };
    }
    return { state: found[1], reason: found[2], blocked: found[3].replace(/^0+(?=[0-9])/, ""), tunnel: found[4], profile: found[5].toLowerCase(), peers: found[6] === "" ? [] : found[6].split(",") };
}

// What a status read means to a connect of UUID waiting for the table:
// `armed` with the table in place for UUID, `unavailable` when the root
// half armed for UUID without a usable profile, `failed` for a read that
// gave no line, else `waiting`. Only a line whose profile= is UUID
// answers: a line left from the previous profile, or from a sync still
// running, never does, and cache-unreadable, which a sync shows between
// deleting the cache and writing it again, names no profile.
// device-uncovered is `armed`: the table is in place for UUID, and a
// rollback for a device the root half cannot judge would drop the block
// it does hold.
function armOutcome(status, uuid) {
    if (status === null) return "waiting";
    if (status.state === "unreachable" || status.state === "unreadable") return "failed";
    if (status.profile !== uuid) return "waiting";
    if (status.state === "holding" || status.state === "passing") return "armed";
    if (status.state === "unavailable" && status.reason === "device-uncovered") return "armed";
    return status.state === "unavailable" ? "unavailable" : "waiting";
}

// Why the root half cannot use the profile, or which traffic it cannot
// judge, in a sentence, from its status reason. NAME is the profile's.
function unavailableWords(reason, name) {
    switch (reason) {
    case "profile-not-wireguard": return name + " is not a WireGuard profile. Choose a WireGuard VPN to use the kill switch.";
    case "profile-missing": return "The VPN profile is gone. Choose another VPN.";
    case "endpoint-hostname": return name + " names its server by host name. In VPN settings, use Edit to enter the server's IP address for the kill switch.";
    case "endpoint-invalid": return name + "'s server address is not valid. In VPN settings, use Edit to correct the server address.";
    case "interface-invalid": return name + "'s network interface name is not valid. In VPN settings, use Edit to enter a short name without spaces.";
    case "profile-unread":
    case "cache-unreadable": return "The kill switch could not read " + name + ". Check the profile in VPN settings and try again.";
    case "device-uncovered": return "The kill switch cannot check one of the network devices, so traffic can go out through it without the VPN. Check your network devices before using the VPN.";
    }
    return "The kill switch cannot use " + name + ". Check the profile in VPN settings before trying again.";
}

// The problem line a profile change the kill switch stopped leaves.
// CAUSE is `write` (the state file was not saved), `timeout` (the table
// did not arm in ARM_WAIT_MS) or `unavailable` with the status REASON.
// CAUSE `unchecked` is a wait in which no status read gave a line, and
// `setup` one that ended while the step reads needed. With
// UNRESTORED, the rollback of the state file failed, so it still names
// NAME and the table can block traffic for it.
function stageProblem(kind, name, cause, reason, unrestored) {
    const verb = kind === "profile-up" ? "connect" : kind === "profile-down" ? "disconnect" : "remove";
    if (cause === "setup")
        return "The kill switch needs to be set up again, so VGS did not connect " + name + ". Use Set up in the kill switch row.";
    if (unrestored === true)
        return "VGS did not connect " + name + " and could not clear it from the kill switch. " + sentence(KILL_OFF) + " to clear it.";
    if (cause === "write") return "VGS could not save the kill switch setting, so it did not " + verb + " " + name + ". It could not tell why. Try again.";
    if (cause === "unchecked") return "VGS could not check the kill switch, so it did not connect " + name + ". " + sentence(KILL_OFF) + " to connect without it.";
    if (cause === "timeout") return "The kill switch did not start, so VGS did not connect " + name + ". " + sentence(KILL_OFF) + " to connect without it.";
    return unavailableWords(reason, name) + " VGS did not connect it.";
}

// Whether STATUS gives the table armed for UUID, a lower-case uuid: a
// table without a usable profile is armed too, and its own line says so
// (killSwitchView).
function tableArmed(status, uuid) {
    const outcome = armOutcome(status, uuid);
    return outcome === "armed" || outcome === "unavailable";
}
// The wait a switch change takes, over BEFORE, the file as the write read
// it, and STATUS, the last status read: null for none, else { uuid, held }
// with uuid the profile in lower case. A change that leaves the switch on
// while the file names a profile waits for that profile's table, since the
// write keeps meant-on and the sync arms for it; a switch that was on
// already keeps a table STATUS gives, so it waits only when STATUS gives
// none, as after a failed arm. HELD marks a switch turned on from off while
// STATUS still gives the table: that line can predate the off's own sync,
// so only the wait's last read decides (switchArmRead). With no profile
// named nothing arms until a connect, whose own wait checks the table
// (meantOnPlan).
function switchArm(before, mode, status) {
    if (!isPlain(before) || before.kind !== "valid" || before.meantOn === "" || (mode !== "block" && mode !== "block-lan")) return null;
    const uuid = String(before.meantOn).toLowerCase();
    const armed = tableArmed(status, uuid);
    if (before.mode !== "off") return armed ? null : { uuid: uuid, held: false };
    return { uuid: uuid, held: armed };
}
// Whether the line a switch arm for UUID left still holds over FILE, the
// last read, and STATUS, the last status read: while the file names UUID
// with the switch on and STATUS does not give its table.
function switchArmStands(uuid, file, status) {
    if (uuid === "" || !isPlain(file) || file.kind !== "valid" || file.mode === "off" || String(file.meantOn).toLowerCase() !== uuid) return false;
    return !tableArmed(status, uuid);
}
// The problem line a switch turned on leaves when no table armed for
// NAME, the profile the file names: CAUSE `timeout` when the status reads
// gave no table for it, `unchecked` when none of them gave a line.
function switchArmProblem(cause, name) {
    const words = cause === "unchecked"
        ? "VGS could not check that the kill switch started for " + name + ", so traffic may not be blocked if it drops."
        : "The kill switch did not start for " + name + ", so traffic is not blocked if it drops.";
    return words + " To try again, " + KILL_OFF + ", then turn it on again.";
}

// The step's reading as one word: `checking` before the first probe,
// `setup` while it can be applied, `ready`, `denied`, `unknown` or
// `absent`.
function stepWord(step) {
    if (!isPlain(step)) return "checking";
    if (step.state === "needed" || step.state === "nixos") return "setup";
    return ["ready", "denied", "unknown", "absent"].indexOf(step.state) !== -1 ? step.state : "unknown";
}

// What a leak check reads of the kill switch with STEP its system step:
// `none` when the step rules out a table (absent, or denied for NixOS,
// systemd or nftables), so the check judges it off; else `read`, its
// status. A table can be armed while the step reads anything else: an
// update that changes the step's files leaves the installed ones running
// until Set up, a failed unit leaves the table in place, and the status
// socket answers any local user, another account's table too (D129).
var KILL_RULED_OUT = ["nixos-unsupported", "systemd-missing", "nft-missing"];
function absentDenial(reason) {
    return KILL_RULED_OUT.find(cause => reason === cause + "-never-set-up");
}
function checkKillPlan(step) {
    const word = stepWord(step);
    return word === "absent" || (word === "denied" && (KILL_RULED_OUT.indexOf(step.reason) !== -1
        || absentDenial(step.reason) !== undefined)) ? "none" : "read";
}
// The kill switch status a leak check judges from a status read while
// the step reads READY or not: STATUS, killStatus's reading, or null for
// not set up when the step is not set up and the status command never
// started, since the step installs it (vgshell-system vpn-kill-switch).
function checkKillStatus(ready, status, started) {
    return !ready && !started ? null : status;
}

// The value the service publishes as `killSwitchState`, which the flyout
// and the section draw (killSwitchView). SETTLING holds from a write's
// end until a status read started after it has ended, the grace a sync
// takes to follow the write.
function killSwitchState(step, file, status, busy, problem, settling) {
    const valid = file.kind === "valid";
    return {
        step: stepWord(step), reason: isPlain(step) && typeof step.reason === "string" ? step.reason : "",
        file: file.kind, mode: valid ? file.mode : file.kind === "missing" ? "off" : "", meantOn: valid ? file.meantOn : "",
        status: status, busy: busy === true, problem: typeof problem === "string" ? problem : "", settling: settling === true
    };
}

// The `killSwitch` step: nothing before the first probe, so
// Settings reads it as Checking. Only one whose units failed after the
// setup is a problem: one the user never added is an extra.
function killSwitchSetup(step) {
    switch (stepWord(step)) {
    case "checking": return undefined;
    case "setup": return { tone: step.reason === "units-failed" ? "warning" : "info", text: "Not set up", action: true };
    case "ready": return { tone: "ok", text: "Set up", action: false };
    case "absent": return { hidden: true };
    case "denied": return { tone: "warning", text: "Not available", action: false, available: false, hint: deniedWords(step.reason) };
    }
    return { tone: "warning", text: "Could not check", action: false, available: false, hint: "VGS could not read the kill switch setup. VGS checks again each time you open Settings." };
}

function killSwitchRefusal(reply, setup) {
    switch (reply) {
    case "refused: kill-switch=not-set-up": return "The kill switch needs setup. Use Set up in the kill switch row.";
    case "refused: kill-switch=mode": return "VGS could not use that kill switch setting. Try again.";
    case "refused: system=action reason=unreported": return "VGS could not check the kill switch setup. Close VPN and open it again.";
    case "refused: action=killSwitch reason=not-offered": return "The kill switch setup has changed. Check the kill switch row again.";
    case "refused: tui=core/system reason=launcher-missing": return "VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it.";
    case "refused: tui=core/system reason=busy-other": return "Another setup is running. Finish the open window first, then try again.";
    }
    return setup ? "VGS could not open the kill switch setup. It could not tell why. Try again."
        : "VGS could not save the kill switch setting. It could not tell why. Try again.";
}

function deniedWords(reason) {
    switch (absentDenial(reason) || reason) {
    case "nixos-unsupported": return "The kill switch is not available on NixOS. Check your VPN app for its own kill switch.";
    case "other-account": return "Another account on this computer set up the kill switch. Use that account to change it.";
    case "systemd-missing": return "The kill switch needs systemd. Check your VPN app for its own kill switch.";
    case "nft-missing": return "The kill switch needs nftables. Install the nftables package.";
    }
    return "The kill switch is not available on this computer. Check your VPN app for its own kill switch.";
}

// Whether STATE, the published `killSwitchState`, reads the kill switch set
// up and on.
function killSwitchOn(state) {
    return isPlain(state) && state.step === "ready" && (state.mode === "block" || state.mode === "block-lan");
}

// A disconnect or removal can clear a named VPN or rewrite a damaged
// file. An unread setting cannot rule out a live block.
function disconnectCanRelease(state, uuid) {
    if (!isPlain(state)) return false;
    // Before the first setup there is no file to load. Only the inventory's
    // positive absence reading can settle that otherwise unread state.
    const absent = (state.step === "setup" && state.reason === "never-set-up")
        || (state.step === "denied" && absentDenial(state.reason) !== undefined);
    if (absent)
        return state.file !== "reading" || state.status !== null || state.busy !== false || state.settling !== false;
    if (state.file === "malformed" || state.file === "unreadable" || state.file === "reading") return true;
    if (state.status?.profile === uuid && state.status.state !== "off") return true;
    // A later denial does not erase evidence of a named block from a
    // previous ready read.
    return (state.mode === "block" || state.mode === "block-lan") && state.meantOn.toLowerCase() === uuid;
}

function pausedProfile(state) {
    return killSwitchOn(state) && isPlain(state.status) && state.status.reason === "portal-open"
        && state.status.profile === String(state.meantOn).toLowerCase() ? state.status.profile : "";
}

// The blocked-traffic notice over the profiles, from STATE, the published
// `killSwitchState`, and PROFILES: null unless the kill switch is set up
// and on, the state file names a profile and the status read says
// holding for that profile with its tunnel gone. The notice stays hidden
// during a connect, when the table arms before the tunnel comes up.
// Disconnecting the named profile ends the block (profileCommand).
// When the profile is absent, `uuid` is empty and turning the kill switch off ends it.
function blockedNotice(state, profiles) {
    if (!killSwitchOn(state) || state.file !== "valid" || state.meantOn === "") return null;
    if (pausedProfile(state) !== "") return null;
    const named = state.meantOn.toLowerCase();
    if (!isPlain(state.status) || state.status.state !== "holding" || state.status.profile !== named) return null;
    const rows = isPlain(profiles) && Array.isArray(profiles.rows) ? profiles.rows : [];
    const meant = rows.find(row => row.uuid === named);
    if (meant === undefined)
        return { uuid: "", text: "The VPN dropped, and the kill switch blocks traffic. " + sentence(KILL_OFF) + " to end the block." };
    if (meant.state === "activated" || meant.state === "activating" || motion(meant, profiles.action) !== "") return null;
    return { uuid: meant.uuid, text: "VPN dropped: traffic blocked" };
}

var KILL_COUNT_INFO = "How often programs tried to go around the VPN while that was blocked. One app can try many times.\nThe count starts again when you start the VPN, the kill switch or this computer, and sometimes after an update of VGS.";
var KILL_LAN_HINT = "Needed for printers, shared folders, containers and virtual machines";
// These reports take precedence over the profile and the local file read.
// The root status names the rule and what the service can do with it.
var KILL_RULE_WARNINGS = {
    "rule-missing": "The firewall rule is missing. Turn the kill switch off and back on to restore it.",
    "state-unusable": "The kill switch is blocking traffic because it could not read its setting. Turn off the VPN kill switch to end the block.",
    "watcher-failed": "The kill switch stopped applying changes. Turn off the VPN kill switch to end the block.",
    "watcher-unread": "VGS could not check whether the kill switch can apply changes. Turn off the VPN kill switch to end the block."
};
// What the kill switch row draws from STATE, the published
// `killSwitchState`, and PROFILES, for the profile names: whether it
// shows, Set up in place of the switch, the switch and Allow local
// network with their states and the reason they are disabled, and the
// line under them with its tone, "" or `danger`, and `countInfo`, the
// switch's info while its line is the refused count.
function killSwitchView(state, profiles) {
    const view = { shown: true, setup: false, switchOn: false, lanShown: false, lanOn: false, reason: "", hint: "", tone: "", countInfo: "" };
    if (!isPlain(state) || state.step === "absent") return Object.assign(view, { shown: false });
    const fill = extra => Object.assign(view, extra);
    const status = isPlain(state.status) ? state.status : null;
    const warning = status !== null && Object.prototype.hasOwnProperty.call(KILL_RULE_WARNINGS, status.reason)
        ? { hint: KILL_RULE_WARNINGS[status.reason], tone: "danger" } : null;
    switch (state.step) {
    case "checking": return fill({ reason: "Wait until VGS checks the kill switch setup." });
    case "setup": return fill(Object.assign({ setup: true, hint: "Set up installs a firewall service that keeps the block in place when VGS is not running" }, warning));
    case "denied": return fill({ reason: deniedWords(state.reason), hint: deniedWords(state.reason) });
    case "unknown": return fill({ reason: "VGS could not check the kill switch setup.", hint: "VGS could not check the kill switch setup. VGS checks again each time you open Settings." });
    }
    if (state.file === "reading") return fill({ reason: "Wait until VGS reads the kill switch setting." });
    if (state.file === "unreadable")
        return fill(Object.assign({ reason: "VGS could not read the kill switch setting.", hint: "VGS could not read the kill switch setting. Turn off the VPN kill switch to end the block.", tone: "danger" }, warning));
    const on = state.mode === "block" || state.mode === "block-lan";
    fill({ switchOn: on, lanShown: on, lanOn: state.mode === "block-lan", reason: state.busy ? "Wait until VGS saves this setting." : "" });
    if (warning !== null) return fill(warning);
    if (state.problem !== "") return fill({ hint: state.problem, tone: "danger" });
    if (state.file === "malformed")
        return fill({ hint: "The kill switch setting is invalid. Turn off the VPN kill switch to end the block.", tone: "danger" });
    // A saved setting and the live firewall can disagree after a failed
    // sync. A disconnect's write is never proof that the block ended.
    if (!on && (status === null || status.state === "off")) return view;
    if (!on && status.state === "holding")
        return fill({ hint: "The firewall is still blocking traffic. Turn off the VPN kill switch to end the block.", tone: "danger" });
    if (!on && status.state === "passing")
        return fill({ hint: "The VPN kill switch is still active. Turn it off to end the block.", tone: "danger" });
    if (pausedProfile(state) !== "") return fill({ hint: "While you sign in, websites and DNS can go around the VPN" });
    const rows = isPlain(profiles) && Array.isArray(profiles.rows) ? profiles.rows : [];
    const meant = rows.find(row => row.uuid === String(state.meantOn).toLowerCase());
    const name = meant !== undefined ? meant.name : "the VPN";
    if (status === null) return fill({ hint: "VGS is checking the firewall" });
    switch (status.state) {
    case "passing": return fill({ hint: "On for " + name });
    // Beside the blocked-traffic notice, which says what holds and the way
    // out, the line is the root half's refused count, with what it counts
    // in the switch's info (docs/architecture/design-system.md § Copy).
    // The counter counts the packets the table refused since it was last
    // created: the root half creates it when the VPN or the switch is
    // turned on in VGS and at boot, and deletes it at every off
    // (vgs-kill-switch, sync).
    case "holding":
        if (blockedNotice(state, profiles) === null) return fill({ hint: "Only the VPN can use the internet" });
        return fill({ hint: "Refused traffic " + status.blocked + (status.blocked === "1" ? " time" : " times") + " since the kill switch started",
            countInfo: KILL_COUNT_INFO });
    case "unavailable": {
        // The root half still passes tailscale0, DHCP and, under block-lan,
        // the local network, so the line names the way out, not a scope.
        const words = unavailableWords(status.reason, meant !== undefined ? meant.name : "the VPN profile");
        return fill({ hint: sentence(words) + " " + sentence(KILL_OFF) + " to end the block.", tone: "danger" });
    }
    case "off":
        if (state.meantOn === "") return fill({ hint: "Starts when you connect a VPN here" });
        // Naming a profile with no rule in place: while a write runs or
        // its sync may still be arming, no claim; with the profile
        // connected, the units did not arm or the table was removed, and
        // a write, which turning the switch off and on makes, starts a
        // sync again. A profile not connected is the problem line's to
        // explain.
        if (state.busy || state.settling || meant === undefined || meant.state !== "activated") return view;
        return fill({ hint: "The kill switch is not active for " + name + ", so traffic is not blocked if it drops. To start it, " + KILL_OFF + ", then turn it on again.", tone: "danger" });
    }
    // unreachable and unreadable: either way VGS cannot tell.
    return fill({ hint: "VGS cannot check whether the kill switch is blocking traffic. Turn it off if traffic is blocked." });
}

// The leak check (VGS-2398). The service takes its readings when a
// connect it ran ends and when the user presses Check, never on a timer,
// and keeps no reading but the last check's kill switch count. Each
// reading is parsed here, and leakCheck judges them.
//
// It reads WireGuard profiles alone, the kill switch's scope (D129): nmcli
// fills GENERAL.IP-IFACE from the active connection's device, which for a
// NetworkManager VPN-plugin connection is the parent device, the uplink,
// so the check would judge the uplink as the tunnel.
function checkReads(row) {
    return isPlain(row) && row.type === "wireguard";
}

// The tunnel's network interface: GENERAL.IP-IFACE of the profile while
// it is activated. nmcli 1.58.1 prints nothing, with exit 0, for a profile
// that is not active (recorded under LC_ALL=C, 2026-11-11;
// scripts/fixtures/vpn/link*.txt).
function linkArgv(uuid) {
    return ["nmcli", "-t", "-f", "GENERAL.STATE,GENERAL.IP-IFACE", "connection", "show", "uuid", uuid];
}
// An interface name as the kill switch's status line admits one.
var LINK_NAME = /^[A-Za-z0-9_.-]{1,15}$/;
// { kind: "active", link } while the profile is activated, `inactive`
// while it is not, else `unreadable`.
function linkRead(code, text) {
    if (code !== 0) return { kind: "unreadable" };
    const output = String(text);
    if (output.trim() === "") return { kind: "inactive" };
    const state = /^GENERAL\.STATE:(.*)$/m.exec(output);
    if (state === null) return { kind: "unreadable" };
    if (state[1] !== "activated") return { kind: "inactive" };
    const link = /^GENERAL\.IP-IFACE:(.*)$/m.exec(output);
    return link !== null && LINK_NAME.test(link[1]) ? { kind: "active", link: link[1] } : { kind: "unreadable" };
}

// The route an internet address of each family takes: the kernel's
// answer for a documentation address (RFC 5737, RFC 3849), which no route
// names in particular. `ip route get` follows the policy rules a
// WireGuard profile adds and sends nothing.
var ROUTE_PROBES = { ipv4: "192.0.2.1", ipv6: "2001:db8::1" };
function routeArgv(family, address = ROUTE_PROBES[family], link = "") {
    const argv = ["ip", "-j", family === "ipv6" ? "-6" : "-4", "route", "get", address];
    return link === "" ? argv : argv.concat(["oif", link]);
}
// iproute2 7.3.0 under LC_ALL=C, recorded in network namespaces on
// 2026-11-11 (scripts/fixtures/vpn/route-*.txt): one JSON route whose `dev`
// is the link it leaves by; with no route, exit 2 and one of these lines.
var NO_ROUTE = /^RTNETLINK answers: (?:Network is unreachable|No route to host)$/;
// { kind: "via", link }, `none` for no route out, else `unreadable`.
function routeRead(code, text, errors) {
    if (code === 2 && NO_ROUTE.test(String(errors).replace(/\n+$/, ""))) return { kind: "none" };
    if (code !== 0) return { kind: "unreadable" };
    let routes;
    try { routes = JSON.parse(String(text)); } catch (error) { return { kind: "unreadable" }; }
    if (!Array.isArray(routes) || routes.length !== 1 || !isPlain(routes[0])
        || typeof routes[0].dev !== "string" || !LINK_NAME.test(routes[0].dev)) return { kind: "unreadable" };
    return { kind: "via", link: routes[0].dev };
}

// systemd-resolved's settings through its varlink interface:
// io.systemd.Resolve.DumpDNSConfiguration, whose DNSConfiguration entries
// are the global settings (no ifname, ifindex or delegate), each link's
// and each delegate's, with `defaultRoute`, `servers`, `fallbackServers`
// (global only) and `searchDomains`, which holds the search and the
// route-only domains (introspected on systemd 262, 2026-11-11). `~.`
// reads as the domain "." with routeOnly true.
var DNS_ARGV = ["varlinkctl", "--json=short", "call", "/run/systemd/resolve/io.systemd.Resolve",
    "io.systemd.Resolve.DumpDNSConfiguration", "{}"];
// The name a lookup target with no link of its own reads as: the global
// servers, a delegate's or the compiled-in fallback servers. No interface
// name holds a space (LINK_NAME).
var GLOBAL_DNS = "global servers";
// resolved's routing holds for programs that read /etc/resolv.conf only
// while it names resolved's stub (the global entry's `resolvConfMode`,
// stub or static). In uplink or foreign mode it lists servers that such
// programs (musl or static binaries, dig, Go's own resolver) ask directly.
// Programs using nss-resolve still use resolved's scopes in both modes.
var RESOLVED_MODES = ["stub", "static"];
var DIRECT_MODES = ["uplink", "foreign"];
// { kind: "scopes", scopes: [{ link, defaultRoute, domains }], fallback }
// for each entry that holds a DNS server, the global servers taking every
// name no domain routes, as for a default-route link; `fallback` when the
// global settings list fallback servers. `direct` keeps those same scopes
// while the listed servers' routes are still pending. Else `unreadable`.
function dnsRead(code, text) {
    const unreadable = { kind: "unreadable" };
    if (code !== 0) return unreadable;
    let reply;
    try { reply = JSON.parse(String(text)); } catch (error) { return unreadable; }
    if (!isPlain(reply) || !Array.isArray(reply.configuration)) return unreadable;
    const absent = value => value === undefined || value === null;
    const list = value => absent(value) ? [] : value;
    const scopes = [];
    let fallback = false;
    let mode = null;
    for (const entry of reply.configuration) {
        if (!isPlain(entry)) return unreadable;
        const global = absent(entry.ifname) && absent(entry.ifindex) && absent(entry.delegate);
        const servers = list(entry.servers);
        const domains = list(entry.searchDomains);
        if (!Array.isArray(servers) || !Array.isArray(domains) || !Array.isArray(list(entry.fallbackServers))
            || domains.some(domain => !isPlain(domain) || typeof domain.name !== "string" || domain.name === "")) return unreadable;
        if (global) {
            fallback = fallback || list(entry.fallbackServers).length > 0;
            mode = entry.resolvConfMode;
        }
        if (servers.length === 0) continue;
        const link = global || !absent(entry.delegate) ? GLOBAL_DNS : entry.ifname;
        if (typeof link !== "string" || (link !== GLOBAL_DNS && !LINK_NAME.test(link))) return unreadable;
        if (!global && typeof entry.defaultRoute !== "boolean") return unreadable;
        // resolved keeps a domain without its final dot, the root as ".".
        const names = domains.map(domain => domain.name === "." ? "." : domain.name.toLowerCase().replace(/\.$/, ""));
        scopes.push({ link: link, defaultRoute: global || entry.defaultRoute, domains: names });
    }
    if (DIRECT_MODES.indexOf(mode) !== -1) return { kind: "direct", scopes: scopes, fallback: fallback };
    return RESOLVED_MODES.indexOf(mode) !== -1 ? { kind: "scopes", scopes: scopes, fallback: fallback } : unreadable;
}

// resolv.conf(5) § Description: one IPv4 or IPv6 address per nameserver
// line. A malformed entry or no entries leaves the reading incomplete.
// Both stubs stand for the scopes already read (systemd-resolved.service(8)
// § /etc/resolv.conf and § Description).
function dnsServerRoutes(text) {
    const servers = String(text).split("\n").filter(line => /^nameserver(?:[ \t\r]|$)/.test(line));
    if (servers.length === 0) return null;
    const routes = [];
    for (const line of servers) {
        const server = /^nameserver[ \t]+([^ \t\r#;]+)/.exec(line);
        if (server === null) return null;
        const address = server[1];
        if (address === "127.0.0.53" || address === "127.0.0.54") continue;
        if (IPV4.test(address)) routes.push(routeArgv("ipv4", address));
        else {
            // ip validates the IPv6 literal. Admit only an address and an
            // optional interface scope, never additional route-get terms.
            const ipv6 = /^([\da-f.]*:[\da-f:.]*)(?:%([A-Za-z0-9_.-]{1,15}))?$/i.exec(address);
            if (ipv6 === null) return null;
            routes.push(routeArgv("ipv6", ipv6[1], ipv6[2] || ""));
        }
    }
    return routes;
}
// The domains Tailscale routes to tailscale0 for its own names: MagicDNS
// under ts.net and the reverse zones of its addresses, 100.64.0.0/10 and
// fd7a:115c:a1e0::/48 (systemd 262's DumpDNSConfiguration on a host
// running Tailscale, 2026-11-11). Any other domain there is one a tailnet
// admin routes to a nameserver outside the VPN.
var TAILNET_ZONE = /^(?:.+\.)?(?:ts\.net|(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.100\.in-addr\.arpa|0\.e\.1\.a\.c\.5\.1\.1\.a\.7\.d\.f\.ip6\.arpa)$/;
function tailnetOnly(scope, domain) {
    return scope.link === "tailscale0" && TAILNET_ZONE.test(domain);
}
function unique(links) {
    return links.filter((link, index) => links.indexOf(link) === index);
}
// Where a lookup goes, by systemd-resolved.service(8) § Protocols and
// routing: a name under a routing or search domain goes to the targets
// whose matching domain has the most labels, "." matching every name with
// none; a name no domain matches goes to every default-route link and the
// global servers, and with none of those to the fallback servers.
function unroutedLinks(dns) {
    const links = dns.scopes.filter(scope => scope.defaultRoute).map(scope => scope.link);
    return links.length === 0 && dns.fallback ? [GLOBAL_DNS] : links;
}
// Where a lookup for some internet name can go: any domain but "." takes
// some names to its target, sharing them with a tunnel that holds the
// same domain, and the rest go to the targets that hold ".", or unrouted.
// Tailscale's own domains take no name of the internet. The names of the
// targets, each once.
function lookupLinks(dns) {
    const named = dns.scopes.filter(scope => scope.domains.some(domain => domain !== "." && !tailnetOnly(scope, domain)));
    const root = dns.scopes.filter(scope => scope.domains.indexOf(".") !== -1);
    return unique(named.concat(root).map(scope => scope.link).concat(root.length > 0 ? [] : unroutedLinks(dns)));
}
// Where a lookup of NAME, lower case with no final dot, goes: the targets
// of its longest matching domain, else unrouted.
function nameLinks(dns, name) {
    let best = -1;
    let links = [];
    for (const scope of dns.scopes) for (const domain of scope.domains) {
        if (domain !== "." && name !== domain && !name.endsWith("." + domain)) continue;
        const depth = domain === "." ? 0 : domain.split(".").length;
        if (depth > best) { best = depth; links = []; }
        if (depth === best) links.push(scope.link);
    }
    return unique(best === -1 ? unroutedLinks(dns) : links);
}

// The public-IP service answers for any WireGuard provider. It returns
// an IPv4 address with no sign-in (VGS-2398 facts, 2026-11-08). -q reads no
// curlrc; no redirect is followed. The URL names the host absolute, with
// a final dot, so the lookup is of INSIGHTS_HOST alone, the name
// publicPlan judges: glibc retries a failed lookup of a relative name
// with each resolv.conf search domain appended (resolv/res_query.c
// __res_context_search), and systemd-resolved sends such a name to the
// link that holds the domain, the Wi-Fi's (VGS-2495). curl 8.23.0 keeps
// the dot in the lookup and the Host header and checks the certificate
// against the name without it, and the service answers that request
// (recorded run on VGS-2495, 2026-11-13).
// REVISIT(D151): Change the public-IP source if it stops serving other WireGuard providers.
var INSIGHTS_HOST = "api.nordvpn.com";
var INSIGHTS_URL = "https://" + INSIGHTS_HOST + "./v1/helpers/ips/insights";
var INSIGHTS_SECONDS = 10;
var INSIGHTS_MAX = 4096;
function insightsArgv(link) {
    return ["curl", "-q", "--silent", "--show-error", "--fail", "--ipv4", "--interface", "if!" + link, "--proto", "=https",
        "--max-time", String(INSIGHTS_SECONDS), "--max-filesize", String(INSIGHTS_MAX), INSIGHTS_URL];
}
// curl's exit codes (curl(1) § Exit codes, curl 8.23.0) as the reason
// keys checkView words; -1 is a run the check's deadline ended.
var CURL_REASONS = { "-1": "timeout", 6: "lookup", 7: "connect", 22: "refused", 28: "timeout", 35: "secure",
    45: "interface", 60: "secure", 63: "malformed" };
var IPV4 = /^(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])(?:\.(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])){3}$/;
// A place name the answer gives, or null for one that is no short text.
function placeName(value) {
    return typeof value === "string" && value.length <= TEXT_MAX && !/[\u0000-\u001f\u007f<]/.test(value) ? value.trim() : null;
}
// The answer, untrusted: at most INSIGHTS_MAX characters of one JSON
// object whose `ip` is an IPv4 address and whose `country` is short text,
// and `city` too when present. { kind: "ok", ip, country, city } or
// { kind: "failed", reason }: never a blank or a guessed field.
function insights(code, text) {
    if (code !== 0) return { kind: "failed", reason: CURL_REASONS[code] || "request" };
    const raw = String(text);
    let answer = null;
    try {
        if (raw.length <= INSIGHTS_MAX) answer = JSON.parse(raw);
    } catch (error) {
        answer = null;
    }
    if (!isPlain(answer) || typeof answer.ip !== "string" || !IPV4.test(answer.ip)) return { kind: "failed", reason: "malformed" };
    const country = placeName(answer.country);
    const city = answer.city === undefined || answer.city === null ? "" : placeName(answer.city);
    if (country === null || country === "" || city === null) return { kind: "failed", reason: "malformed" };
    return { kind: "ok", ip: answer.ip, country: country, city: city };
}
// Whether a check of a connected profile asks the provider, over READINGS
// with every reading in but `public`: { kind: "ask", link } through the
// tunnel's interface while lookups of the provider's name stay in the
// tunnel or the armed kill switch blocks the rest, else the failed answer
// with its reason. curl
// looks the provider's name up through the system resolver: --interface
// binds the transfer alone, and Arch's curl 8.23.0, built without c-ares,
// refuses --dns-interface ("the installed libcurl version does not
// support this", run 2026-11-11), so a lookup the judge cannot place in
// the tunnel is never made.
function publicPlan(readings, portalInProgress) {
    if (readings.link.kind !== "active") return { kind: "failed", reason: readings.link.kind === "unreadable" ? "link" : "inactive" };
    const dns = leakCheck(Object.assign({}, readings, { public: null }), null, INSIGHTS_HOST, portalInProgress).dns.verdict;
    if (dns === "tunnel" || dns === "blocked") return { kind: "ask", link: readings.link.link };
    return { kind: "failed", reason: dns === "leak" || dns === "portal" ? "lookups-leak" : "lookups-unknown" };
}

// The links every armed kill switch passes besides its tunnel (D129).
var KILL_PASSES = ["tailscale0"];
// Whether count A, as killStatus gives it, is above B.
function countAbove(a, b) {
    return a.length !== b.length ? a.length > b.length : a > b;
}
// The kill switch as one check reads it, from STATUS, killStatus's
// reading or null while the kill switch is not set up: `holding` (armed,
// its tunnel gone), `on` (armed: passing, or unavailable, which arms
// closed), `off` or `unknown`, with its refused count and, against BEFORE,
// the last check's reading, the count then and whether it rose.
function killReading(status, before) {
    const off = { state: "off", profile: "", tunnel: "", blocked: "", previous: "", rising: false };
    if (status === null || status.state === "off") return off;
    if (status.state !== "holding" && status.state !== "passing" && status.state !== "unavailable") return Object.assign(off, { state: "unknown" });
    const previous = isPlain(before) && (before.state === "holding" || before.state === "on") && before.profile === status.profile ? before.blocked : "";
    return { state: status.state === "holding" ? "holding" : "on", profile: status.profile, tunnel: status.tunnel,
        blocked: status.blocked, previous: previous, rising: previous !== "" && countAbove(status.blocked, previous) };
}

// One check of profile UUID over READINGS { uuid, link (linkRead), status
// (killStatus, or null while the kill switch is not set up), ipv4 and
// ipv6 (routeRead), dns (dnsRead), public (insights or publicPlan's
// failure, or null when not asked) }, with BEFORE the last check's
// `kill`, or null, and HOST, when given, the one name whose lookups DNS
// judges, else every name. A reading whose command is not installed is
// { kind: "missing", command }. Each family reads `tunnel` when it leaves
// by the tunnel alone, `none` with no route out, `blocked` when the armed
// kill switch refuses what leaves elsewhere, `leak` with the link it
// leaves by, or `unknown` with its reason, and the command to install
// for `missing`, for any reading that could not be taken or read: never
// a pass.
function leakCheck(readings, before, host, portalInProgress) {
    const kill = killReading(readings.status, before);
    const reason = readings.status?.reason;
    const tunnel = readings.link.kind === "active" ? readings.link.link : "";
    const passes = kill.tunnel === "" ? KILL_PASSES : KILL_PASSES.concat([kill.tunnel]);
    const unknown = (reason, install) => ({ verdict: "unknown", link: "", reason: reason, install: install || "" });
    const verdict = (word, link) => ({ verdict: word, link: link, reason: "", install: "" });
    // OUTS: the links it leaves by, or the unknown verdict of its reading.
    function judge(outs) {
        if (readings.link.kind === "unreadable") return unknown("link");
        if (!Array.isArray(outs)) return outs;
        if (outs.length === 0) return verdict("none", "");
        const outside = outs.filter(name => name !== tunnel);
        if (outside.length === 0) return verdict("tunnel", "");
        const passed = outside.find(name => passes.indexOf(name) !== -1);
        if (passed !== undefined) return verdict("leak", passed);
        if (reason === "portal-open") return verdict("portal", outside[0]);
        if (kill.state === "holding" || kill.state === "on") {
            // These reports outrank portal-open in the root status. An
            // outside lookup cannot rely on the block while one stands.
            if (portalInProgress || ["watcher-failed", "watcher-unread", "cache-unreadable", "device-uncovered"].includes(reason))
                return unknown("kill");
            return verdict("blocked", "");
        }
        return kill.state === "unknown" ? unknown("kill") : verdict("leak", outside[0]);
    }
    const unread = reading => reading.kind === "missing" ? unknown("missing", reading.command) : unknown("read");
    const route = reading => reading.kind === "via" ? [reading.link] : reading.kind === "none" ? [] : unread(reading);
    function dnsTargets(dns) {
        if (dns.kind === "direct" && dns.routes === undefined) return unknown("resolv-conf");
        if (dns.kind !== "scopes" && dns.kind !== "direct") return unread(dns);
        const links = host === undefined ? lookupLinks(dns) : nameLinks(dns, host);
        if (dns.kind === "direct") {
            for (const server of dns.routes) {
                if (server.kind === "missing") return unread(server);
                if (server.kind === "unreadable") return unknown("dns-route");
                if (server.kind === "via") links.push(server.link);
            }
        }
        return links.length === 0 ? unknown("lookups") : links;
    }
    return {
        uuid: readings.uuid, kill: kill, public: readings.public,
        ipv4: judge(route(readings.ipv4)), ipv6: judge(route(readings.ipv6)),
        dns: judge(dnsTargets(readings.dns))
    };
}

// Whether CHECK, the published `leakCheck`, no longer describes its
// profile after a list read NetworkManager answered with ROWS: its
// result, or the one in flight, was of the profile connected and the list
// shows it not connected, or the other way round. A later connect is
// another connection, so the result goes, also for a change VGS did not
// make. ACTION, the change in flight, holds its own profile back: a list
// read that started before its end still shows the state before it
// (Service.runEnded).
function checkStale(check, rows, action) {
    if (!isPlain(check) || (check.busy !== true && !isPlain(check.result))) return false;
    if (isPlain(action) && action.uuid === check.uuid) return false;
    const row = rows.find(candidate => candidate.uuid === check.uuid);
    return row === undefined || (row.state === "activated") !== check.active;
}

// What a profile row draws of CHECK, the published `leakCheck` ({ uuid,
// busy, active, result }, or null), for ROW, whose switch the blocked-
// traffic notice names when HELD is its uuid: whether it shows, Check's
// disabled reason, the public address and its place, one line per family
// and the kill switch line. Each line is { text, error, hint, link,
// install }: its value, the error line for a leak or a reading that
// failed, and for a command not installed a hint whose LINK words offer
// INSTALL (Field `hintLink`).
var PUBLIC_INFO = "VGS asks " + INSIGHTS_HOST + ", a NordVPN server, which address websites see. It asks each time VGS connects a VPN, and when you choose Check.";
var CHECK_REASONS = {
    link: "VGS could not read the VPN's network interface. Choose Check to try again.",
    inactive: "The VPN is not connected. Reconnect it, then choose Check.",
    "lookups-leak": "VGS did not ask because DNS can go outside the VPN. If you are signing in to the network, finish first. Otherwise, route DNS through the VPN before choosing Check.",
    "lookups-unknown": "VGS did not ask because it could not check where DNS lookups go. Choose Check to try again.",
    interface: "VGS could not send the question through the VPN. Choose Check to try again.",
    lookup: "VGS could not find " + INSIGHTS_HOST + ". Choose Check to try again.",
    connect: INSIGHTS_HOST + " did not answer. Choose Check to try again.",
    timeout: INSIGHTS_HOST + " did not answer in " + INSIGHTS_SECONDS + " seconds. Choose Check to try again.",
    refused: INSIGHTS_HOST + " refused the question. Choose Check to try again.",
    secure: "VGS could not make a secure connection to " + INSIGHTS_HOST + ". Choose Check to try again.",
    malformed: INSIGHTS_HOST + " sent an answer VGS cannot read. Choose Check to try again.",
    request: "The question to " + INSIGHTS_HOST + " did not complete. Choose Check to try again."
};
// What a user installs for each command a check runs, as the requirement's
// package is named upstream; the install notice picks the package per
// package manager (manifest `requirements`).
// The reasons VGS did not ask, which read as a check not made, not failed.
var NOT_ASKED = ["lookups-leak", "lookups-unknown"];
var CHECK_INSTALLS = { ip: "iproute2", varlinkctl: "systemd", curl: "curl" };
var FAMILIES = [["ipv4", "IPv4"], ["ipv6", "IPv6"], ["dns", "DNS"]];
function checkLine(text, error) {
    return { text: text, error: error || "", hint: "", link: "", install: "" };
}
function installLine(command, what) {
    const link = "Install " + CHECK_INSTALLS[command];
    return { text: "Could not check", error: "", hint: link + " to check " + what, link: link, install: command };
}
function familyLine(key, family) {
    const dns = key === "dns";
    switch (family.verdict) {
    case "tunnel": return checkLine("In the VPN");
    case "none": return checkLine("Not used");
    case "blocked": return checkLine("Blocked by the kill switch");
    case "portal": return checkLine(dns ? "DNS goes around the VPN while you sign in to the network" : "Websites go around the VPN while you sign in to the network");
    case "leak":
        if (family.link === GLOBAL_DNS) return checkLine("Leaks", "Your DNS can go around the VPN. Others can see which websites you open. Route DNS through the VPN, then choose Check.");
        return checkLine("Leaks", (dns ? "DNS can go through " : "Traffic goes through ") + family.link + ", around the VPN. Route " + (dns ? "DNS" : "this traffic") + " through the VPN, then choose Check.");
    }
    switch (family.reason) {
    case "missing": return installLine(family.install, "this");
    case "link": return checkLine("Could not check", CHECK_REASONS.link);
    case "kill": return checkLine("Could not check", "VGS could not check whether the kill switch blocks it. Choose Check to try again.");
    case "lookups": return checkLine("Could not check", "VGS could not find where name lookups go. Choose Check to try again.");
    case "resolv-conf": return checkLine("Could not check", "VGS could not read a DNS server from /etc/resolv.conf. Choose Check to try again.");
    case "dns-route": return checkLine("Could not check", "VGS could not read the route to a DNS server. Choose Check to try again.");
    }
    return checkLine("Could not check", dns ? "VGS could not read the DNS settings. Choose Check to try again." : "VGS could not read the route. Choose Check to try again.");
}
function killLine(kill) {
    if (kill.state === "unknown") return checkLine("Could not check", "VGS could not read the kill switch. Choose Check to try again.");
    const times = kill.blocked + (kill.blocked === "1" ? " time" : " times");
    return checkLine((kill.state === "holding" ? "Blocking" : "On") + ", refused traffic " + times
        + (kill.rising ? ", up from " + kill.previous + " at the last check" : ""));
}
function checkView(check, row, held) {
    const view = { shown: false, reason: "", publicShown: false, public: checkLine(""), place: "", families: [], killShown: false, kill: checkLine("") };
    if (!checkReads(row)) return view;
    const active = row.state === "activated";
    if (!active && held !== row.uuid) return view;
    const mine = isPlain(check) && check.uuid === row.uuid ? check : null;
    // A result of the profile connected does not describe its drop, nor
    // the other way round (checkStale drops one a later list outdates).
    const result = mine !== null && !mine.busy && mine.active === active && isPlain(mine.result) ? mine.result : null;
    const busy = mine !== null && mine.busy;
    Object.assign(view, { shown: true, publicShown: active, reason: busy ? "Wait until the check ends." : "" });
    if (result === null) {
        view.public = checkLine(busy ? "Checking…" : "Not checked");
        if (busy) view.families = FAMILIES.map(pair => Object.assign({ key: pair[0], label: pair[1] }, checkLine("Checking…")));
        return view;
    }
    const answer = result.public;
    if (isPlain(answer) && answer.kind === "ok") {
        view.public = checkLine(answer.ip);
        view.place = answer.city === "" ? answer.country : answer.city + ", " + answer.country;
    } else if (isPlain(answer) && answer.reason === "missing") {
        view.public = installLine("curl", "the public address");
    } else {
        const reason = isPlain(answer) && CHECK_REASONS[answer.reason] !== undefined ? answer.reason : "request";
        view.public = checkLine(NOT_ASKED.indexOf(reason) !== -1 ? "Not checked" : "Could not check", CHECK_REASONS[reason]);
    }
    view.families = FAMILIES.map(pair => Object.assign({ key: pair[0], label: pair[1] }, familyLine(pair[0], result[pair[0]])));
    // A kill switch that is off has its own row in the flyout and section.
    return Object.assign(view, { killShown: result.kill.state !== "off", kill: killLine(result.kill) });
}

// Connect automatically (VGS-2399). The list read the profiles come from,
// `nmcli -t -f NAME,UUID,TYPE,STATE connection show`, also holds every
// saved connection with its state, so the service decides from
// NetworkManager's own profiles, and NetworkManager's own activation
// connects the chosen VPN profile, through the same connect a press runs
// (profileCommand), so the kill switch's state file names it first
// (D129). The types are the connection.type setting names nmcli prints in
// terse mode (scripts/fixtures/vpn/list.txt; nm-settings-nmcli(5)).
//
// A profile names a connection setting, not a place (overseer ruling on
// VGS-2399). A Wi-Fi profile is trusted by its uuid: it matches every
// network with the same name and password, or the same name when it is
// open. A wired profile matches any cable in its port, so a wired network
// is trusted by its router instead (VGS-2506, wiredIdentity): a hotel
// cable on the same subnet has another router, and a network that copies
// both the subnet and the router's hardware address is trusted too. A
// Bluetooth or mobile profile matches any phone or carrier and is never
// trusted.
var WIFI_TYPE = "802-11-wireless";
var WIRED_TYPE = "802-3-ethernet";
// Every other activated connection is a network that is not trusted,
// unknown uplink types included (pppoe, vlan, bond), except these, which
// carry no uplink of their own and stay up on any network: the VPN
// profiles themselves, loopback, a tun such as tailscale0, a bridge such
// as docker0 (a bridge that enslaves the uplink activates the uplink's own
// profile too), dummy and veth.
var LOCAL_TYPES = ["vpn", "wireguard", "loopback", "tun", "bridge", "dummy", "veth"];
// A Settings select offers at most this many choices
// (PluginLogic.STATUS_LIST_MAX); active networks come first.
var NETWORK_MAX = 64;
// The longest label of a published choice (PluginLogic.STATUS_LABEL_MAX).
var CHOICE_MAX = 60;
// The longest problem line the Settings field takes (PluginLogic.STATUS_TEXT_MAX).
var PROBLEM_MAX = 200;

function emptyNetworks(state) { return { state: state, rows: [], active: [], activeWifi: [], activeWired: [], wiredName: "", count: 0 }; }

// A printable choice label of at most CHOICE_MAX characters, as line()
// keeps text: no control character and no `<`, which a label's AutoText
// would read as markup; FALLBACK for a name with nothing printable.
function choiceLabel(value, fallback) {
    const text = clip(String(value).replace(/[\u0080-\u009f\u2028\u2029]/g, ""), CHOICE_MAX).trim();
    return text === "" ? fallback : text;
}

// The networks of the list read: { state: "available", rows, active,
// activeWifi, activeWired, wiredName, count }. `rows` are the saved Wi-Fi
// profiles, the ones a user trusts by uuid, [{ uuid, name, type, active }],
// the active ones first and at most NETWORK_MAX; `active` is the uuid of
// every activated connection that is not LOCAL_TYPES, and `activeWifi` and
// `activeWired` of those that are Wi-Fi and wired, each sorted;
// `wiredName` is the name of the first active wired profile, "" for none.
// `unreadable` for a read that failed or a row outside the grammar, which
// decides nothing.
function networkList(code, text) {
    if (code !== 0) return emptyNetworks("unreadable");
    const rows = [];
    const active = [];
    const activeWifi = [];
    const wired = [];
    for (const raw of String(text).split(/\r?\n/)) {
        if (raw === "") continue;
        const fields = Commons.Nmcli.fields(raw);
        if (fields === null || fields.length !== 4) return emptyNetworks("unreadable");
        if (LOCAL_TYPES.indexOf(fields[2]) !== -1) continue;
        if (!UUID.test(fields[1]) || STATES.indexOf(fields[3]) === -1) return emptyNetworks("unreadable");
        const uuid = fields[1].toLowerCase();
        const up = fields[3] === "activated";
        if (up) active.push(uuid);
        if (up && fields[2] === WIRED_TYPE) wired.push({ uuid: uuid, name: choiceLabel(fields[0], "Wired network") });
        if (fields[2] !== WIFI_TYPE) continue;
        if (up) activeWifi.push(uuid);
        rows.push({ uuid: uuid, name: choiceLabel(fields[0], "Wi-Fi"), type: "Wi-Fi", active: up });
    }
    const shown = rows.filter(row => row.active).concat(rows.filter(row => !row.active));
    wired.sort((a, b) => a.uuid < b.uuid ? -1 : a.uuid > b.uuid ? 1 : 0);
    return { state: "available", rows: shown.slice(0, NETWORK_MAX), active: active.sort(), activeWifi: activeWifi.sort(),
        activeWired: wired.map(row => row.uuid), wiredName: wired.length === 0 ? "" : wired[0].name, count: rows.length };
}

// The choices of the Connect automatically select: Off, which stands for
// the empty setting, then each listed profile by uuid.
function vpnChoices(profiles) {
    const rows = isPlain(profiles) && profiles.state === "available" ? profiles.rows : [];
    return [{ label: "Off", value: "off" }].concat(rows.map(row => ({ label: choiceLabel(row.name, typeName(row.type, row.service)), value: row.uuid })));
}
// The choices of a Trusted networks item: each saved wired entry of
// ITEMS, the `trustedNetworks` setting, whether or not it is active, then
// each saved Wi-Fi profile by uuid.
function networkChoices(networks, items) {
    const wired = trustedRead(items).wired.filter((value, index, all) => all.indexOf(value) === index).map(value => {
        const found = WIRED_ENTRY.exec(value);
        return { label: "Wired network " + found[1] + " · " + found[2], value: value };
    });
    const rows = isPlain(networks) && networks.state === "available" ? networks.rows.map(row => ({ label: row.name, value: row.uuid })) : [];
    return wired.concat(rows).slice(0, NETWORK_MAX);
}

// The identity of a wired network (VGS-2506): the IPv4 subnet of the
// device's address that holds its router, and the router's hardware
// address. `nmcli -t -f IP4.GATEWAY,IP4.ADDRESS device show IFACE`
// (wiredRouteArgv) prints `IP4.GATEWAY:<router>` and
// `IP4.ADDRESS[n]:<address>/<prefix>` for a connected device, and an
// empty `IP4.GATEWAY:` with exit 0 for one with no IPv4 router or no
// connection (NetworkManager 1.58.1 on a wired host, 2026-11-11; nmcli(1)
// `device show`). `ip -j neigh show ROUTER dev IFACE` (wiredNeighArgv)
// prints one object with `dst`, `lladdr` and `state`, `[]` with exit 0
// for no entry, and no `lladdr` in INCOMPLETE or FAILED (iproute2 7.3.0,
// on that host and in a network namespace, 2026-11-11). The kernel holds
// the entry only after traffic to or from the router, and nothing here
// asks for one: an entry not read is a network not trusted.
var HARDWARE = /^[0-9a-f]{2}(?::[0-9a-f]{2}){5}$/;
// The states whose `lladdr` the kernel resolved or was given (ip-neighbour(8)).
var NEIGH_STATES = ["REACHABLE", "STALE", "DELAY", "PROBE", "PERMANENT"];
// A wired entry's `network`, beside a Wi-Fi entry's profile uuid.
var WIRED_ENTRY = /^wired (\d{1,3}(?:\.\d{1,3}){3}\/\d{1,2}) ([0-9a-f]{2}(?::[0-9a-f]{2}){5})$/;

// A dotted IPv4 address as one number, or null (IPV4, the leak check's).
function ipv4Number(text) {
    if (!IPV4.test(text)) return null;
    const parts = text.split(".").map(Number);
    return ((parts[0] * 256 + parts[1]) * 256 + parts[2]) * 256 + parts[3];
}
function ipv4Text(number) { return [number >>> 24, (number >>> 16) & 255, (number >>> 8) & 255, number & 255].join("."); }
function wiredRouteArgv(device) { return ["nmcli", "-t", "-f", "IP4.GATEWAY,IP4.ADDRESS", "device", "show", device]; }
function wiredNeighArgv(device, route) { return ["ip", "-j", "neigh", "show", route.router, "dev", device]; }
// { router, subnet } from the device read, or null for no IPv4 router, a
// router no address's subnet holds, or a read that failed.
function wiredRoute(code, text) {
    if (code !== 0) return null;
    const lines = String(text).split(/\r?\n/);
    const gateways = lines.map(line => /^IP4\.GATEWAY:(.*)$/.exec(line)).filter(found => found !== null);
    const router = gateways.length === 1 ? ipv4Number(gateways[0][1]) : null;
    if (router === null) return null;
    for (const line of lines) {
        const found = /^IP4\.ADDRESS\[\d+\]:([0-9.]+)\/(\d{1,2})$/.exec(line);
        const address = found === null ? null : ipv4Number(found[1]);
        const prefix = found === null ? 33 : Number(found[2]);
        if (address === null || prefix > 32) continue;
        const mask = prefix === 0 ? 0 : (0xffffffff << (32 - prefix)) >>> 0;
        const subnet = (address & mask) >>> 0;
        if (subnet === ((router & mask) >>> 0)) return { router: ipv4Text(router), subnet: ipv4Text(subnet) + "/" + prefix };
    }
    return null;
}
// { subnet, router }, the router's hardware address in lower case, from
// ROUTE and the neighbour read, or null: unread.
function wiredIdentity(route, code, text) {
    if (!isPlain(route) || code !== 0) return null;
    let entries;
    try { entries = JSON.parse(String(text)); } catch (error) { return null; }
    if (!Array.isArray(entries) || entries.length !== 1 || !isPlain(entries[0])) return null;
    const entry = entries[0];
    const hardware = typeof entry.lladdr === "string" ? entry.lladdr.toLowerCase() : "";
    if (entry.dst !== route.router || !HARDWARE.test(hardware) || !Array.isArray(entry.state) || entry.state.length === 0
        || entry.state.some(state => NEIGH_STATES.indexOf(state) === -1)) return null;
    return { subnet: route.subnet, router: hardware };
}
function wiredEntry(identity) { return "wired " + identity.subnet + " " + identity.router; }
// The line a wired network's row shows while its router is unread, after
// the switch's read (trust-wired) or the read at a network change. It says
// only why the switch reads off: the switch beside it is the one action,
// and turning it on reads the router again.
var WIRED_UNREAD = "VGS could not read the router, so this network is not trusted. Turn the switch on again to retry.";
// The entry the active wired network would save, from IDENTITIES, one
// wiredIdentity per active wired profile: { value } or { problem },
// the line its row shows when it cannot be trusted.
function wiredCapture(identities) {
    if (!Array.isArray(identities) || identities.length === 0) return { problem: "No wired network is active. Connect a cable and try again." };
    if (identities.length !== 1) return { problem: "VGS cannot tell which wired network to trust. Connect only one cable and try again." };
    if (identities[0] === null) return { problem: WIRED_UNREAD };
    return { value: wiredEntry(identities[0]) };
}
// The published `wired`: { value, problem }, VALUE the active wired
// network's entry from IDENTITIES (WiredIdentity's value), "" for none,
// and PROBLEM the capture's line, else WIRED_UNREAD while a read left an
// identity unread, so a connect on the trusted cable says why.
function wiredStatus(identities, problem) {
    const capture = wiredCapture(identities);
    const unread = Array.isArray(identities) && identities.indexOf(null) !== -1;
    return { value: capture.value === undefined ? "" : capture.value, problem: problem !== "" ? problem : unread ? WIRED_UNREAD : "" };
}

// The trusted networks of the `trustedNetworks` setting, a list of
// { name, network } items: { wifi, wired }, the profile uuids and the
// wired entries. An item with no network chosen yet trusts nothing. A
// saved uuid that is not a Wi-Fi profile trusts nothing either
// (autoConnectPlan).
function trustedRead(items) {
    const read = { wifi: [], wired: [] };
    for (const item of Array.isArray(items) ? items : []) {
        if (!isPlain(item) || typeof item.network !== "string") continue;
        if (UUID.test(item.network)) read.wifi.push(item.network.toLowerCase());
        else if (WIRED_ENTRY.test(item.network)) read.wired.push(item.network);
    }
    return read;
}
// The `trustedNetworks` setting with NETWORK, a profile uuid or a wired
// entry, trusted when WANTED, or not. Every other item stays as it is; a
// new item takes the lowest whole number no item names, as the Settings
// page's list editor names one.
function trustedChange(items, network, wanted) {
    const list = Array.isArray(items) ? items.filter(isPlain) : [];
    const holds = item => typeof item.network === "string" && item.network.toLowerCase() === network;
    if (!wanted) return list.filter(item => !holds(item));
    if (list.some(holds)) return list;
    let n = 1;
    while (list.some(item => item.name === String(n))) n += 1;
    return list.concat([{ name: String(n), network: network }]);
}

// The decision's memory: `seen`, the active networks of the last readable
// list as one key, null before the first; `pending`, a network change not
// yet decided; `problem`, why the last decision connected nothing, or
// null: { kind: "unread" }, { kind: "gone" }, or for the chosen profile
// { kind: "refused", uuid, name, reason }, the reason its switch gave the
// last connect, which no decision keeps, or { kind: "failed", uuid, name,
// reason }, a connect that started and did not complete.
function autoConnectStart() { return { seen: null, pending: false, problem: null }; }
// The active networks of NETWORKS as the one key `seen` holds.
function networkKey(networks) { return networks.active.join(" "); }

// One decision, at each list read, over MEMORY: CHOICE, the setting's
// profile uuid or ""; TRUSTED, trustedRead; NETWORKS, networkList;
// PROFILES, the published profiles; BUSY while a profile change or a kill
// switch write runs, or before the kill switch step's first reading, which
// decides whether the connect writes the state file first; WIRED, one
// wiredIdentity per active wired profile, read for this change, or null
// before the read. Answers { why, uuid, memory }: `uuid` the profile to
// connect, else "". A change of the active networks, the first readable
// list included, is decided once: it connects the chosen profile while an
// active network is neither a trusted Wi-Fi profile nor a wired network
// whose identity is a trusted wired entry, and no VPN profile is up. A
// change that a wired identity could still decide waits, as `identify`,
// for WIRED. A change the switch refused
// stays undecided (autoConnectReply), so the next read connects once its
// cause is gone. A deliberate off (autoConnectOff) leaves it decided until
// the next change. With no
// profile chosen, a change is decided as it comes, so choosing one later
// connects nothing until the next change. An unreadable list decides
// nothing and keeps its change pending.
function autoConnectPlan(memory, choice, trusted, networks, profiles, busy, wired) {
    const wanted = typeof choice === "string" ? choice.toLowerCase() : "";
    const readable = isPlain(networks) && networks.state === "available" && isPlain(profiles) && profiles.state === "available";
    const key = readable ? networkKey(networks) : null;
    const plan = (why, next, uuid) => ({ why: why, uuid: uuid === undefined ? "" : uuid, memory: next });
    if (wanted === "") return plan("off", { seen: readable ? key : memory.seen, pending: false, problem: null });
    if (!readable) return plan("unread", { seen: memory.seen, pending: memory.pending, problem: { kind: "unread", state: profiles?.state } });
    const pending = memory.seen !== key || memory.pending;
    const row = profiles.rows.find(candidate => candidate.uuid === wanted);
    if (row === undefined) return plan("gone", { seen: key, pending: false, problem: { kind: "gone" } });
    // A failure of the chosen profile stays until a change is decided again
    // or the profile connects, and goes with the choice. A refusal is the
    // switch's answer to the last connect: only a wait, which decides
    // nothing, keeps it; the next connect asks again.
    const ours = isPlain(memory.problem) && memory.problem.uuid === wanted && row.state !== "activated";
    const failed = ours && memory.problem.kind === "failed" ? memory.problem : null;
    if (!pending) return plan("settled", { seen: key, pending: false, problem: failed });
    if (busy) return plan("waiting", { seen: key, pending: true, problem: ours ? memory.problem : null });
    const decided = { seen: key, pending: false, problem: null };
    if (profiles.rows.some(candidate => candidate.state === "activated" || candidate.state === "activating")) return plan("connected", decided);
    if (networks.active.length === 0) return plan("offline", decided);
    const untrusted = networks.active.filter(uuid => networks.activeWifi.indexOf(uuid) === -1 || trusted.wifi.indexOf(uuid) === -1);
    if (untrusted.length === 0) return plan("trusted", decided);
    if (trusted.wired.length > 0 && untrusted.every(uuid => networks.activeWired.indexOf(uuid) !== -1)) {
        if (wired === null) return plan("identify", { seen: key, pending: true, problem: ours ? memory.problem : null });
        // One identity per active wired profile, each a trusted entry.
        if (wired.length === untrusted.length && wired.every(identity => identity !== null && trusted.wired.indexOf(wiredEntry(identity)) !== -1))
            return plan("trusted", decided);
    }
    return plan("connect", decided, row.uuid);
}
// The user turned a profile off: no network change is pending.
function autoConnectOff(memory) { return Object.assign({}, memory, { pending: false }); }

// The switch's refusals a user acts on: the profile, its plugin, its saved
// sign-in or the kill switch. Their reason is the problem line; any other
// refusal is a state that passes, such as a detail read or a change in
// flight, and shows none.
var USER_REFUSALS = ["kill-switch", "plugin-needed", "sign-in", "unsupported", "no-answer"];
// MEMORY after the connect autoConnectPlan asked for answered REPLY, the
// IPC action's: `ok` keeps it. Anything else, `busy` included, leaves the
// change undecided, so the next read asks again and connects once the
// cause is gone: the chosen profile connects, the user turns it off or the
// network changes first. A refusal of ROW a user acts on shows REASON, the
// one its switch shows (rowView), "" for none.
function autoConnectReply(memory, reply, row, reason) {
    if (reply === "ok") return memory;
    const found = /^refused: profile=([a-z-]+)$/.exec(String(reply));
    const shown = found !== null && USER_REFUSALS.indexOf(found[1]) !== -1;
    return Object.assign({}, memory, { pending: true, problem: shown ? { kind: "refused", uuid: row.uuid, name: row.name, reason: reason } : null });
}
// MEMORY after a connect it started failed later, at the kill switch or in
// nmcli: ROW's failure with TEXT, the problem line the change left.
function autoConnectFailed(memory, row, text) {
    return Object.assign({}, memory, { problem: { kind: "failed", uuid: row.uuid, name: row.name, reason: text } });
}
// The problem line under Connect automatically, "" for none.
function autoConnectText(problem) {
    if (!isPlain(problem)) return "";
    if (problem.kind === "unread") {
        if (problem.state === "not-running") return "NetworkManager is not running, so VGS did not connect a VPN. Start it and try again.";
        if (problem.state === "missing") return "NetworkManager is missing, so VGS did not connect a VPN. Install it and try again.";
        if (problem.state === "reading") return "VGS is still reading the network list. Wait for it to finish.";
        if (problem.state === "no-answer") return "VGS could not read the VPN list, so it did not connect a VPN. Press Try again in VPN settings.";
        return "VGS could not read your saved networks, so it did not connect a VPN. Close this window and open it again to retry.";
    }
    if (problem.kind === "gone") return "This VPN is no longer saved. Set another VPN.";
    const name = problem.name.replace(/[\u0080-\u009f\u2028\u2029]/g, "");
    const text = problem.kind === "failed" ? "VGS tried to connect " + name + " automatically." : "VGS did not connect " + name + " automatically.";
    let reason = (problem.reason || "VGS could not tell why. Try connecting the VPN yourself.").replace(/[\u0080-\u009f\u2028\u2029]/g, "");
    if (reason.length > PROBLEM_MAX && name !== "") reason = reason.replace(name, "this VPN");
    if (reason.length > PROBLEM_MAX) return "Automatic connection failed. Check the VPN's switch for the reason and try again.";
    const full = text + " " + reason;
    if (full.length <= PROBLEM_MAX) return full;
    // A delayed failure already names the VPN. The reason and its remedy
    // take precedence over repeating the name in the status text.
    const short = "Automatic connection failed. " + reason;
    return short.length <= PROBLEM_MAX ? short : reason;
}
