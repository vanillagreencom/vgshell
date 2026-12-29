import QtQuick
import Quickshell
import Quickshell.Hyprland
import "Dispatch.js" as Dispatch
import "PluginLogic.js" as Logic
import "HyprlandLayer.js" as Layer

// Owns shortcut registrations across plugin instances. Each registration
// belongs to its instance lifetime and releases its native object with it.
// Key capture, the Settings key field's press-the-key entry, is the
// `capture` member, which KeyCapture owns. The enabled plugins' launcher
// rows, Registry.menu, are the `menu` member, and `activate` runs the
// shortcut a listed row names.
Scope {
    id: root
    property var shortcuts: ({})
    // HyprlandState, whose foreign binds the key capture's hint reads.
    property var bindsSource: null
    readonly property alias keyCapture: capture

    KeyCapture { id: capture; bindsSource: root.bindsSource }

    // The names registered since the last log line, by appid: mutated in
    // place, so no binding follows it.
    readonly property var unlogged: ({})
    property bool readingStartupShortcuts: false
    property var startupShortcutCensus: null
    property string startupShortcutReadError: ""

    function startupShortcutsReady() {
        if (ServiceGate.release === "") return false;
        // The CLI and Wayland use different sockets. An IPC reply can reach
        // the CLI before Hyprland has processed the register requests.
        const census = startupShortcutCensus;
        startupShortcutCensus = null;
        if (census !== null && Object.keys(shortcuts).every(key => census.has(key)
            && (shortcuts[key].companion === null || census.has(Layer.releaseShortcutName(key)))))
            return true;
        if (!readingStartupShortcuts) {
            readingStartupShortcuts = true;
            startupShortcutsReader.read(["hyprctl", "-j", "globalshortcuts"], null);
        }
        return false;
    }

    HyprctlReader {
        id: startupShortcutsReader
        label: "startup-shortcuts"
        onReadDone: (request, text, failure) => {
            root.readingStartupShortcuts = false;
            const read = failure === ""
                ? Dispatch.jsonReplies(text, [["globalshortcuts", "array"]], label)
                : { ok: false, error: failure.split(" stderr=")[0] };
            if (!read.ok && read.error !== root.startupShortcutReadError)
                console.warn("shortcuts: " + read.error);
            root.startupShortcutReadError = read.ok ? "" : read.error;
            if (!read.ok) return;
            // Hyprland also lists portal hotkeys with an explicit app_id.
            root.startupShortcutCensus = new Set(read.values[0]
                .filter(row => row !== null && typeof row.name === "string" && row.app_id === undefined)
                .map(row => row.name));
        }
    }

    Component.onCompleted: {
        registerCoreShortcut("vgs", "package-review-settings", "Open package review settings", () => {
            const reply = Capabilities.runDetached(["vgshell", "pkg", "review-settings"]);
            if (reply !== "ok") console.warn("package review settings: " + reply);
        });
        const capture = Layer.OVERLAY_CAPTURE;
        for (const direction of Layer.overlayCaptureDirections())
            registerCoreShortcut(capture.appid, capture.shortcuts[direction], "Navigate the open overlay " + direction, () => Plugins.navigateOverlay(direction));
    }

    function provider(ctx) {
        // REVISIT(D059): A compositor readback API could include later user overrides.
        return {
            get keys() { return Layer.shortcutKeys(Registry.hyprlandSections, ctx.id, Registry.hyprlandBindPlan); },
            register: (name, description, onPressed, onReleased) => root.registerShortcut(ctx, name, description, onPressed, onReleased),
            // Every enabled plugin's launcher rows, a frozen copy per read.
            get menu() { return Logic.frozenJson(Registry.menu.rows); },
            rows: menuId => root.rows(menuId),
            get revision() { return root.providerRevision(); },
            activate: (key, item) => root.activate(key, item),
            capture: capture.provider(ctx)
        };
    }

    // One registration owns the main GlobalShortcut and, for an onReleased
    // caller, its release companion. The instance owns one disposer for both.
    function registerShortcut(ctx, name, description, onPressed, onReleased) {
        Capabilities.checkName("shortcut", name);
        const shortcut = root.registerHeldShortcut(ctx.id, name, description, onPressed, onReleased);
        return ctx.onDispose(() => root.releaseShortcut(ctx.id + ":" + name, shortcut));
    }

    // Run the press handler of global KEY, `<plugin id>:<name>`, for a
    // launcher row: only a key a listed row names and a live registration
    // holds, as PluginLogic.menuActivation answers.
    function providerValues() {
        const out = {};
        const plugins = {};
        for (const row of Registry.menu.rows) if (row.provider) plugins[row.plugin] = true;
        for (const id of Object.keys(plugins)) out[id] = PluginStatus.valuesOf(id);
        return out;
    }

    function rows(menuId) {
        let owner = null;
        for (const row of Registry.menu.rows) if (row.id === menuId && row.provider) owner = row;
        return Logic.frozenJson(owner === null ? [] : Logic.providerRows(Registry.menu.rows, menuId, PluginStatus.valuesOf(owner.plugin)));
    }

    function providerRevision() {
        // Reads Registry.menu and each provider's status record, so bindings
        // refresh after either provider membership or its published rows
        // change, and not after another plugin's status write.
        return Registry.menu.rows.filter(row => row.provider).map(row => row.plugin + ":" + PluginStatus.revisionOf(row.plugin)).join("|");
    }

    function activate(key, item) {
        const answer = Logic.menuActivation(Registry.menu.rows, shortcuts, key, item, providerValues());
        if (answer === "ok") shortcuts[key].handler(item);
        return answer;
    }

    function registerCoreShortcut(appid, name, description, onPressed) {
        Capabilities.checkName("shortcut", name);
        registerHeldShortcut(appid, name, description, onPressed);
    }

    function registerHeldShortcut(appid, name, description, onPressed, onReleased) {
        if (typeof onPressed !== "function")
            throw new Error("refused: shortcut=" + name + " handler=not-a-function");
        if (onReleased !== undefined && typeof onReleased !== "function")
            throw new Error("refused: shortcut=" + name + " release-handler=not-a-function");
        const key = appid + ":" + name;
        if (Logic.hasOwn(shortcuts, key))
            throw new Error("refused: shortcut=" + key + " held");
        const shortcut = shortcutComponent.createObject(root, { appid: appid, name: name, description: String(description || "") });
        shortcut.handler = onPressed;
        if (onReleased !== undefined) {
            shortcut.releaseHandler = onReleased;
            const companion = releaseComponent.createObject(shortcut, { appid: appid, name: Layer.releaseShortcutName(name), description: String(description || "") });
            companion.owner = shortcut;
            shortcut.companion = companion;
        }
        const next = Object.assign({}, shortcuts);
        next[key] = shortcut;
        shortcuts = next;
        (unlogged[appid] = unlogged[appid] || []).push(name);
        // Qt.callLater calls logRegistered once however often one turn asks
        // (https://doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method), so
        // the names a plugin registers together share a line.
        Qt.callLater(root.logRegistered);
        return shortcut;
    }

    // One line per appid, the core's `vgs` included, so a registration
    // that is missing reads in the shell's log.
    function logRegistered() {
        for (const appid of Object.keys(unlogged)) {
            console.info("shortcuts: plugin=" + appid + " registered=" + unlogged[appid].join(","));
            delete unlogged[appid];
        }
    }

    // The lock can take the release. Cancel rather than submit the recording,
    // even if this runs before the locked hello.
    function cancelHolds() {
        for (const shortcut of Object.values(shortcuts))
            if (shortcut.stroke.kind === "held") shortcut.finish("idle", true);
    }

    function releaseShortcut(key, shortcut) {
        const rest = Object.assign({}, root.shortcuts);
        delete rest[key];
        root.shortcuts = rest;
        try { shortcut.finish("disposed"); }
        finally { shortcut.destroy(); }
    }

    // The `pressed` property shadows the `pressed` signal from script, so
    // the handler runs from the signal handler instead of a connect().
    Component {
        id: shortcutComponent
        GlobalShortcut {
            id: shortcut
            property var handler: null
            property var releaseHandler: null
            property var companion: null
            property var stroke: ({ kind: "idle" })
            readonly property var effectiveKey: Layer.shortcutKeys(Registry.hyprlandSections, appid, Registry.hyprlandBindPlan)[name]
            readonly property Timer holdDeadline: Timer {
                // Bound a missing release to the shipped voxtype recording limit.
                interval: 210000
                onTriggered: {
                    shortcut.logHoldEvent("release-timeout");
                    shortcut.finish("idle", true);
                }
            }

            function logHoldEvent(reason) {
                console.info("shortcuts: global=" + appid + ":" + name + " hold=" + reason);
            }

            function finish(nextKind, expired = false) {
                const held = stroke.kind === "held";
                holdDeadline.stop();
                stroke = { kind: nextKind };
                if (held) releaseHandler(expired);
            }

            onEffectiveKeyChanged: {
                if (stroke.kind === "held" && stroke.key !== effectiveKey)
                    finish("idle");
            }

            onPressed: {
                if (stroke.kind === "disposed") { logHoldEvent("disposed"); return; }
                if (releaseHandler === null) { handler(); return; }
                // A queued press can arrive after the lock has cancelled holds.
                if (Capabilities.sessionLock.sessionProvider({}).locked) {
                    logHoldEvent("locked");
                    return;
                }
                if (stroke.kind === "held") { logHoldEvent("duplicate-press"); return; }
                // Registry can change before Hyprland replaces its old binds.
                const key = Layer.shortcutKeys(Registry.hyprlandSections, appid, Registry.hyprlandBindPlan)[name];
                if (key === null || key === undefined) {
                    logHoldEvent(Registry.hyprlandBindPlan === null ? "bind-plan-pending" : "no-effective-key");
                    return;
                }
                stroke = { kind: "held", key: key };
                holdDeadline.start();
                handler();
            }
            // The companion owns the physical release edge. A native release
            // can also arrive when Hyprland clears its binds during reload.
        }
    }

    // The companion bind ignores modifiers, so it also fires on releases of
    // unrelated chords, and a virtual keyboard can send one: it only ends a
    // stroke a press started.
    Component {
        id: releaseComponent
        GlobalShortcut {
            property var owner: null
            onReleased: {
                if (owner.stroke.kind === "held") owner.finish("idle");
            }
        }
    }

}
