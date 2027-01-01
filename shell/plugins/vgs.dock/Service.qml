import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import "DockModel.js" as Model

// The dock's one owner of what every screen's Dock shows: the desktop
// entries, Hyprland's windows, the kept apps and the actions. DockModel.js
// decides, this file reads and runs.
//
// The windows are read when Hyprland tells that a window or a workspace
// came, went or moved, never on a timer. A focus or a title change is in its
// event, so it starts no process.
Item {
    id: root

    property var shell: null
    property bool registered: false
    readonly property var settings: shell === null ? null : shell.settings
    readonly property var kept: settings === null ? [] : Model.keptRows(settings.kept)
    // Plugins.qml assigns shell before the settings binding settles.
    // EdgeHost checks the edge at creation, so register from the settled
    // position and replace the window only when that position changes.
    readonly property string position: settings === null ? "" : settings.position
    property var releaseEdge: null
    onPositionChanged: {
        if (releaseEdge !== null) releaseEdge();
        releaseEdge = position === "" ? null : shell.layers.showEdge(dock);
    }

    // The last reading of Hyprland's windows and monitors.
    property var clients: []
    property var monitors: []
    property var terminalPrograms: []
    // A focus or title change can redraw items without a new program reading.
    readonly property var terminals: new Map(terminalPrograms.map(window => [window.address, window]))
    // The address of the window with the focus, "" for none, and null until
    // an event or the first reading tells it.
    property var active: null
    property var items: []
    property string gridScreen: ""
    property bool gridPicking: false
    signal gridDrop(string output, string app, real x, real y, var reserved)
    signal starting(string app)

    readonly property var facts: shell === null ? null : ({
        kept: kept, clients: clients, active: active || "", index: index, isMinimized: shell.minimize.isMinimized,
        terminals: terminals
    })
    onFactsChanged: if (facts !== null) items = Model.items(facts, items)

    // DesktopEntries.applications leaves out the NoDisplay entries. An app
    // that runs or is kept can have one, and byId and heuristicLookup read
    // the whole index
    // (https://quickshell.org/docs/v0.3.1/types/Quickshell/DesktopEntries/).
    // The classes are one text, so a reading that brings no new class builds
    // no new index.
    readonly property var applications: Array.from(DesktopEntries.applications.values)
    readonly property string classes: Array.from(new Set(clients.map(client => client.class))).filter(name => name !== "").sort().join("\n")
    readonly property var index: {
        const found = (classes === "" ? [] : classes.split("\n")).map(name => DesktopEntries.heuristicLookup(name)).concat(kept.map(row => DesktopEntries.byId(row.app)));
        return Model.index(Array.from(new Set(applications.concat(found.filter(entry => entry !== null)))).map(entry => ({
            id: entry.id, name: entry.name, startupClass: entry.startupClass, comment: entry.comment, icon: entry.icon, command: Array.from(entry.command)
        })));
    }

    // Publish the settings list only while it is in use. Window and focus
    // events leave the existing dock update path alone.
    readonly property var keptSettings: shell !== null && shell.status.viewedTab === "Settings" ? Model.keptSettingsRows(kept, index) : null
    onKeptSettingsChanged: {
        if (keptSettings === null) return;
        const reply = shell.status.set("keptApps", keptSettings);
        if (!shell.status.isOk(reply)) console.warn("dock: " + reply);
    }

    function iconOf(id) {
        const entry = index.ids.get(id.toLowerCase());
        return entry === undefined || entry.icon === "" ? "" : Quickshell.iconPath(entry.icon, true);
    }

    // Whether a window is on the workspace OUTPUT shows; true for an output
    // no reading names yet, so the dock never comes out over a window it has
    // not heard of.
    function occupied(output) {
        const monitor = monitors.find(monitor => monitor.name === output);
        return monitor === undefined || clients.some(client => client.mapped && client.monitor === monitor.id && shell.compositor.onScreen(client, monitors));
    }

    function read() {
        shell.compositor.readWindows(state => {
            if (!state.ok) {
                console.warn("dock: " + state.error);
                return;
            }
            monitors = state.monitors;
            if (active === null) {
                const last = state.clients.find(client => client.focusHistoryID === 0 && shell.compositor.onScreen(client, state.monitors));
                active = last === undefined ? "" : last.address;
            }
            // A focus event can overtake the reading it follows.
            clients = Model.focused(state.clients, active);
        });
    }

    function run(action) {
        const reply = perform(action);
        if (reply !== "ok") console.warn("dock: " + action.id + " " + reply);
    }

    function perform(action) {
        switch (action.id) {
        case "visibility": return shell.configure.set("when", action.when);
        case "open": {
            const entry = DesktopEntries.byId(action.entry);
            if (entry === null) return "refused: entry=" + action.entry + " gone";
            const reply = shell.run.detached(DesktopLaunch.entry(entry));
            if (reply === "ok") starting(entry.id);
            return reply;
        }
        case "focus":
        case "bring-back": return shell.compositor.reveal([action.address], false);
        case "minimize": return shell.minimize.window(action.address);
        case "close": return shell.compositor.closeWindow(action.address);
        case "keep": return pin(action.entry, action.before);
        case "move": return moveApp(action.key, action.before);
        case "left": return shiftApp(action.entry, -1);
        case "right": return shiftApp(action.entry, 1);
        case "remove": return shell.configure.set("kept", Model.remove(kept, action.entry));
        }
        throw new Error("dock: action " + JSON.stringify(action.id) + " unknown");
    }

    function moveApp(key, before) {
        const row = Model.reorder(items, key, before);
        const item = row.find(app => app.key === key);
        if (!item || row === items) return "ok";
        const reply = item.kept ? save(Model.move(kept, item.entry, Model.pinBefore(row, key))) : "ok";
        if (reply === "ok") items = row;
        return reply;
    }

    function shiftApp(entry, direction) {
        const change = Model.shift(kept, items, entry, direction);
        const reply = save(change.kept);
        if (reply === "ok") items = change.items;
        return reply;
    }

    function pin(entry, before) {
        const key = "app:" + entry;
        if (before !== undefined && items.some(item => item.key === key && item.kept))
            return moveApp(key, before);
        const row = before === undefined ? items : Model.reorder(items, key, before);
        const anchor = row.some(item => item.key === key) ? Model.pinBefore(row, key)
            : Model.pinAt(row, before);
        const reply = save(Model.keep(kept, entry, anchor));
        if (reply === "ok" && before !== undefined) items = Model.reorder(items, key, before);
        return reply;
    }

    function save(next) {
        if (next === null) return refuseFull();
        return next === kept ? "ok" : shell.configure.set("kept", next);
    }

    function refuseFull() {
        const entry = shell.manifest.status.keptApps;
        const reply = shell.notify.send({ title: entry.label, message: entry.limit.hint, icon: "pin", tone: "warning", transient: true });
        if (reply !== "ok") console.warn("dock: " + reply);
        return "refused: kept=full";
    }

    function toggleGrid() {
        return shell.surfaces.toggle("overlay", "{}");
    }

    function settingsAction(press) {
        if (press.key !== "keptApps") return "refused: action=" + press.key;
        if (press.action === "" && press.row === "")
            return Model.keptFull(kept) ? refuseFull() : shell.surfaces.summon("overlay", '{"pick":true}');
        if (press.action === "remove")
            return save(kept.filter(row => row.name !== press.row));
        return "refused: action=keptApps";
    }

    // The overlay owns the pointer. The edge copy alone knows the live
    // positions of its kept apps, so it takes the drop on its own screen.
    function gridAction(text) {
        const action = JSON.parse(text);
        if (!action || typeof action !== "object") return "refused: grid action";
        if (action.id === "show" && typeof action.output === "string") {
            gridPicking = action.pick === true;
            gridScreen = gridPicking ? "" : action.output;
            return "ok";
        }
        if (action.id === "hide") {
            gridScreen = "";
            gridPicking = false;
            return "ok";
        }
        if (gridPicking && action.id !== "keep") return "refused: grid action not offered";
        if (!gridPicking && gridScreen === "") return "refused: grid closed";
        if (typeof action.entry !== "string" || DesktopEntries.byId(action.entry) === null)
            return "refused: entry=gone";
        if (action.id === "open" || action.id === "keep") return perform({ id: action.id, entry: action.entry });
        if (action.id !== "drop" || !Number.isFinite(action.x) || !Number.isFinite(action.y))
            return "refused: grid action";
        const output = gridScreen;
        const registration = releaseEdge;
        // The bar can hide without a window event. Read its reservation
        // on release only where it affects the drop. The service owns the
        // callback so an edge window can disappear while the read runs.
        if (position === "bottom") gridDrop(output, action.entry, action.x, action.y, null);
        else shell.compositor.readWindows(state => {
            if (registration !== releaseEdge || gridScreen !== output) return;
            if (!state.ok) {
                console.warn("dock: " + state.error);
                return;
            }
            const monitor = state.monitors.find(m => m.name === output);
            if (monitor) gridDrop(output, action.entry, action.x, action.y, monitor.reserved);
        });
        return "ok";
    }

    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.shortcut.register("all-apps", "All apps", root.toggleGrid);
        shell.shortcut.register("minimize", "Minimize window", () => root.run({ id: "minimize" }));
        shell.ipc.handle("grid", root.gridAction);
        const reply = shell.status.handleActions(root.settingsAction);
        if (!shell.status.isOk(reply)) console.warn("dock: " + reply);
        shell.compositor.watchTerminalPrograms(windows => root.terminalPrograms = windows, () => root.kept.map(row => row.app));
        read();
    }

    Component {
        id: dock
        Dock { service: root }
    }

    // https://wiki.hypr.land/ipc/#events-list. Several events of one change
    // ask for one reading.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (root.shell === null) return;
            const data = String(event.data);
            switch (event.name) {
            case "openwindow":
            case "closewindow":
            case "movewindowv2":
            case "workspacev2":
            case "moveworkspacev2":
            case "activespecialv2":
            case "monitoraddedv2":
            case "monitorremovedv2":
                Qt.callLater(root.read);
                break;
            case "activewindowv2": {
                const change = Model.focusEvent(root.clients, root.active, data);
                if (change === null) return;
                root.active = change.active;
                root.clients = change.clients;
                break;
            }
            case "windowtitlev2": {
                const address = "0x" + data.slice(0, data.indexOf(",")).toLowerCase();
                const title = data.slice(data.indexOf(",") + 1);
                if (root.clients.some(client => client.address === address &&
                    (root.shell.minimize.isMinimized(client) || Model.entryOf(root.index, client.class) === null)))
                    root.clients = root.clients.map(client => client.address === address ? Object.assign({}, client, { title: title }) : client);
                break;
            }
            }
        }
    }
}
