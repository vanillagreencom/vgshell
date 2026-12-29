import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "AccountStatus.js" as Words

// One presence reader, refreshed after a key write, an accounts TUI run
// or a keyring change. It publishes the key list in the page's words.
Item {
    id: root
    property var shell: null
    property var queuedMetadataOnly: null
    readonly property bool pending: queuedMetadataOnly !== null
    property bool metadataOnly: false
    property int code: -1
    property string output: ""
    readonly property var accountsState: shell === null ? null : shell.tui.state["accounts"]
    readonly property var accountsEndedAt: accountsState === null || accountsState === undefined ? null : accountsState.endedAt
    readonly property string program: String(Qt.resolvedUrl("backend/keys.js")).replace(/^file:\/\//, "")
    onShellChanged: refresh()
    onAccountsEndedAtChanged: if (accountsEndedAt !== null) refresh()
    // Configuration checks refresh the daemon. Keyring events read metadata only.
    signal refreshed()
    signal keyringChanged()

    function readKeyring() {
        if (shell === null) return;
        refresh(true);
        keyringChanged();
    }

    // Only metadata broadcasts reach this Process. The bus matches the
    // Secret Service sender and also reports its arrival or departure, so a
    // keyring that starts after the shell gets read too. GNOME Keyring emits
    // CollectionChanged as well as updating the Locked property.
    // https://github.com/GNOME/gnome-keyring/blob/master/daemon/dbus/gkd-secret-objects.c
    // https://www.freedesktop.org/software/systemd/man/latest/busctl.html
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/SplitParser/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    Process {
        id: keyringMonitor
        command: ["busctl", "--user",
            "--match=type='signal',sender='org.freedesktop.secrets',path_namespace='/org/freedesktop/secrets',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',arg0namespace='org.freedesktop.Secret'",
            "--match=type='signal',sender='org.freedesktop.secrets',path='/org/freedesktop/secrets',interface='org.freedesktop.Secret.Service',member='CollectionChanged'",
            "--match=type='signal',sender='org.freedesktop.DBus',path='/org/freedesktop/DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.freedesktop.secrets'",
            "monitor"]
        running: root.shell !== null && !root.shell.requirements.missing.includes("busctl")
        clearEnvironment: true
        environment: {
            const env = { PATH: Quickshell.env("PATH"), LANG: "C.UTF-8", SYSTEMD_COLORS: "0", SYSTEMD_LOG_TARGET: "console" };
            const runtime = Quickshell.env("XDG_RUNTIME_DIR");
            const address = Quickshell.env("DBUS_SESSION_BUS_ADDRESS");
            // sd-bus uses the runtime socket only if no address is set.
            // https://github.com/systemd/systemd/blob/v263/src/libsystemd/sd-bus/sd-bus.c
            if (runtime) env.XDG_RUNTIME_DIR = runtime;
            if (address) env.DBUS_SESSION_BUS_ADDRESS = address;
            return env;
        }
        stdout: SplitParser {
            // bus-dump prints eight spaces per nesting level plus two for the
            // header. Locked is either a dictionary key or an invalidated
            // property. A string value such as a label is nested deeper.
            // https://github.com/systemd/systemd/blob/v263/src/libsystemd/sd-bus/bus-dump.c
            onRead: line => {
                if (/^  Sender=.*  Member=(CollectionChanged|NameOwnerChanged)$/.test(line)
                        || /^(?: {18}| {26})STRING "Locked";$/.test(line)) Qt.callLater(root.readKeyring);
            }
        }
        stderr: SplitParser {
            // busctl prints this after BecomeMonitor succeeds, in text mode.
            // Reread once to cover a change before the match rules took effect.
            // https://github.com/systemd/systemd/blob/v263/src/busctl/busctl.c
            onRead: line => { if (line === "Monitoring bus message stream.") Qt.callLater(root.readKeyring); }
        }
        onRunningChanged: if (!running && root.shell !== null && !root.shell.requirements.missing.includes("busctl"))
            console.warn("jarvis-keys: subscription=ended")
    }

    function refresh(onlyMetadata = false) {
        if (shell === null) return;
        if (probe.running) {
            // A configuration refresh also reads metadata, so it takes precedence.
            queuedMetadataOnly = queuedMetadataOnly !== false && onlyMetadata;
            return;
        }
        queuedMetadataOnly = null;
        metadataOnly = onlyMetadata;
        code = -1;
        output = "";
        probe.running = true;
    }
    function publish() {
        let shown = null;
        try {
            if (code !== 0) throw new Error("probe");
            const rows = JSON.parse(output);
            shown = rows.map(row => Words.keyHint(row) === "" ? { label: row.label, value: row.value }
                : { label: row.label, value: row.value, hint: Words.keyHint(row) });
            // A row's diagnostic key goes to the log; the page shows words.
            for (const row of rows) if (typeof row.hint === "string") console.warn(row.hint);
        } catch (error) {
            console.warn("jarvis-keys: presence=failed");
        }
        let replies = shown === null ? [] : [shell.status.set("keys", shown)];
        if (shown === null || replies.some(reply => !shell.status.isOk(reply))) {
            if (shown !== null) console.warn("jarvis-keys: presence=invalid");
            replies = [shell.status.set("keys", [])];
            if (replies.some(reply => !shell.status.isOk(reply))) throw new Error("jarvis-keys: status=refused");
        }
        if (replies.some(reply => reply !== "ok")) return false;
        if (!root.metadataOnly) refreshed();
        return true;
    }
    Process {
        id: probe
        command: ["node", root.program, "presence"]
        clearEnvironment: true
        environment: ({
            PATH: Quickshell.env("PATH"), HOME: Quickshell.env("HOME"),
            XDG_CONFIG_HOME: Quickshell.env("XDG_CONFIG_HOME"), XDG_STATE_HOME: Quickshell.env("XDG_STATE_HOME"),
            XDG_DATA_HOME: Quickshell.env("XDG_DATA_HOME"), XDG_RUNTIME_DIR: Quickshell.env("XDG_RUNTIME_DIR"),
            DBUS_SESSION_BUS_ADDRESS: Quickshell.env("DBUS_SESSION_BUS_ADDRESS"), LANG: "C.UTF-8"
        })
        stdout: StdioCollector { onStreamFinished: root.output = text }
        // Never forward helper stderr. The keyed status owns this diagnosis.
        stderr: StdioCollector {}
        onExited: (code, status) => root.code = status === 0 ? code : -1
        onRunningChanged: {
            if (running) return;
            if (root.publish() && root.pending) Qt.callLater(root.refresh, root.queuedMetadataOnly);
        }
    }
}
