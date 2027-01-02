import QtQuick
import qs.Commons
import qs.Ui
import "Memory.js" as Memory

// The System Settings window: the sidebar of every enabled section, and
// the chosen section beside it. A section is a plugin of kind `pane`; this
// window holds the exclusive `panes` capability, lists the sections from
// `shell.panes.list` and mounts one at a time through `shell.panes.mount`,
// which builds it with that plugin's own shell and destroys the one before
// it (docs/architecture/overview.md § Hosts and capabilities). The window host builds the window as a Hyprland window titled
// System Settings. It asks to be `size.panel.sm` wider than
// `size.window.width`, the sidebar's width beside a page as wide as a
// Settings page, or the width of the room its screen leaves
// (OverlayState.room) when that is less. It takes the output's window
// height cap so pane changes keep the same viewport.
//
// The detail draws the section's icon and name, and the Pane's "Show in
// bar" switch for a section with a bar widget, which places or removes the widget
// through `shell.panes.setPlaced`. The window owns the section's title,
// its inset and its scrolling; the section is a body drawn from x 0, which
// fills the room under the header, or grows to its implicit height and
// scrolls in the page's ScrollArea when it is taller (docs/architecture/design-system.md § Layout). Moving the
// sidebar's selection mounts nothing; entering a row does, and moves the
// keyboard into the section. Escape in a section returns the keyboard to
// the sidebar's search field; Escape there with no query is left to the
// window host, which closes the window.
//
// The payload is a JSON object: `{}` opens the section shown last, held in
// memory while the shell runs (Memory.js), or the first section;
// `{"pane":"<id>", ...}` opens that section and hands the payload without
// `pane` to its open(). An id no enabled section has opens like `{}` with
// a notice and logs the id. A payload that is no object, a `pane` that is no
// string or another key without `pane` throws out of open(), which refuses
// the summon.
FocusScope {
    id: root

    property var shell: null
    readonly property var panes: shell === null ? [] : shell.panes.list
    readonly property var screen: shell === null ? null : shell.screens.current
    // The id of the mounted section, or "".
    property string paneId: ""
    // The mounted section's name, kept for the notice when its row leaves
    // the list.
    property string paneName: ""
    property var paneDisposer: null
    // A plain sentence over the section, such as a deep link to an id no
    // section has or a refusal; the reply goes to the log. Cleared by the
    // next section shown.
    property string notice: ""
    readonly property var row: rowOf(paneId)
    // The keyboard opens in the section a deep link names, else on the
    // sidebar's search field, its primary input (design-system.md
    // § Keyboard).
    property bool entered: false
    // Set by the first open(); the list changing before it picks nothing.
    property bool opened: false
    readonly property Item initialFocus: entered ? detail : sidebar.searchField

    implicitWidth: Math.floor(Math.min(Theme.size.panel.sm + Theme.size.window.width, OverlayState.room(screen).width))
    readonly property bool followContentHeight: false
    implicitHeight: screen === null ? Theme.size.panel.maxHeight : OverlayState.windowRoom(screen).height
    focus: true

    function rowOf(id) { return panes.find(p => p.id === id) || null; }

    // A section that leaves the list while shown, disabled or removed, is
    // unmounted by the core; the window says so and shows the first section
    // left. A section that joins an open window showing none is shown.
    // Before open() runs, open() picks the section.
    onPanesChanged: {
        if (!opened || (paneId !== "" && rowOf(paneId) !== null)) return;
        const left = paneName;
        paneId = "";
        paneName = "";
        paneDisposer = null;
        const reply = panes.length > 0 ? show(panes[0].id, "{}") : "ok";
        if (left !== "" && reply === "ok") notice = left + " is no longer enabled. Choose another page or check Plugins.";
    }

    function open(payloadJson) {
        opened = true;
        const payload = JSON.parse(payloadJson === "" ? "{}" : payloadJson);
        if (payload === null || typeof payload !== "object" || Array.isArray(payload))
            throw new Error("payload must be a JSON object, got " + payloadJson);
        if (payload.pane === undefined) {
            const keys = Object.keys(payload);
            if (keys.length > 0) throw new Error("payload key " + JSON.stringify(keys[0]) + " needs pane");
            showLast();
            return;
        }
        if (typeof payload.pane !== "string")
            throw new Error("payload pane must be a section id, got " + JSON.stringify(payload.pane));
        const rest = Object.assign({}, payload);
        delete rest.pane;
        if (rowOf(payload.pane) === null) {
            showLast();
            notice = "That page is not among the enabled pages. Choose one in the sidebar or check Plugins.";
            console.warn("system: no section " + payload.pane);
            return;
        }
        show(payload.pane, JSON.stringify(rest));
        entered = paneId === payload.pane;
    }

    function close() {}

    // Show the section shown last, or the first; the keyboard stays on the
    // sidebar.
    function showLast() {
        entered = false;
        const last = rowOf(Memory.last()) !== null ? Memory.last() : panes.length > 0 ? panes[0].id : "";
        if (last !== "") show(last, "{}");
        sidebar.select(last);
    }

    // Mount section `id` with PAYLOADJSON; answers `ok` or the capability's
    // refusal, which the log keeps. The section takes the keyboard as it
    // is built (PaneHost), and keeps it.
    function show(id, payloadJson) {
        const target = rowOf(id);
        const result = shell.panes.mount(id, mountBox, payloadJson);
        if (typeof result !== "function") {
            notice = "Could not open " + (target === null ? "that page" : target.name) + ". " + mountProblem(result);
            console.warn("system: mount " + id + " " + result);
            return result;
        }
        paneDisposer = result;
        paneId = id;
        paneName = target.name;
        notice = "";
        Memory.remember(id);
        sidebar.select(id);
        return "ok";
    }

    function mountProblem(reply) {
        if (reply.startsWith("unknown: ")) return "The page is no longer listed. Choose another in the sidebar.";
        if (reply === "refused: scan=pending") return "VGS is scanning for plugins. Try again shortly.";
        if (reply === "refused: config=pending") return "VGS is loading settings. Try again shortly.";
        if (reply === "refused: config=unreadable") return "VGS could not read its default settings. Check the installation and restart VGS.";
        if (reply === "refused: config=newer") return "The default settings need a newer version of VGS. Update VGS and try again.";
        if (/^refused: config=(?:malformed|unparseable)$/.test(reply)) return "The default settings have an error. Reinstall VGS and try again.";
        if (reply === "refused: panes=host-missing") return "VGS is missing the part that opens pages. Restart VGS and try again.";
        if (reply === "refused: pane-container=missing") return "The space for this page is missing. Close System Settings and try again.";
        if (reply === "refused: pane-container=create-failed") return "VGS could not create the page. Close System Settings and try again.";
        if (/^refused: (?:disabled=|capability=|hyprland\.monitors=|restart=owed$)/.test(reply)) return Reply.line(reply);
        return "VGS could not tell why. Close System Settings and try again.";
    }

    // Enter section `id`: mount it unless it is shown, then give it the
    // keyboard. Answers `ok` or the refusal.
    function enterPane(id, reason) {
        if (id !== paneId) return show(id, "{}");
        detail.forceActiveFocus(reason === undefined ? Qt.TabFocusReason : reason);
        return "ok";
    }

    // Leave the section: the keyboard returns to the sidebar's search
    // field, with the shown section's row selected.
    function leavePane() {
        sidebar.select(paneId);
        sidebar.focusSearch(Qt.ShortcutFocusReason);
    }

    // Show section `id`'s widget in the bar, or remove it, the opposite of
    // its placement now; answers the capability's reply.
    function togglePlaced(id) {
        const target = rowOf(id);
        if (target === null) return "unknown: " + id;
        const reply = shell.panes.setPlaced(id, !target.placed);
        if (reply !== "ok") {
            notice = "Could not change " + target.name + " in the bar. " + placementProblem(reply);
            console.warn("system: setPlaced " + id + " " + reply);
        }
        return reply;
    }

    function placementProblem(reply) {
        if (reply.startsWith("unknown: ")) return "The page is no longer listed. Choose another in the sidebar.";
        if (Reply.settingsFileRefusal(reply)) return Reply.line(reply) + " Check shell.json and try again.";
        if (/^refused: placed=\S+ reason=no-bar-widget$/.test(reply)) return Reply.line(reply) + " Choose a page with a bar item.";
        if (/^refused: (?:user-config=|placed=\S+ reason=disabled$)/.test(reply)) return Reply.line(reply);
        return "VGS could not tell why. Try again.";
    }

    // Open the Plugins window, the plugin manager, through the shell's
    // summon command: the `surfaces` capability opens only this plugin's own
    // surfaces.
    function openSettings() {
        const reply = shell.run.detached(["vgshell", "ipc", "call", "shell", "summon", "window", "vgs.settings", "{}"]);
        if (reply !== "ok") {
            notice = "Could not open Plugins. " + (reply.startsWith("refused: argv=")
                ? "VGS rejected the launch command." : "VGS could not tell why.") + " Choose Plugin settings in the launcher.";
            console.warn("system: open Plugins " + reply);
        }
        return reply;
    }

    Sidebar {
        id: sidebar
        panel: root
        width: Math.min(Theme.size.panel.sm, Math.floor(root.width / 2))
        height: root.height
        focus: true
    }

    Divider {
        id: rule
        vertical: true
        x: sidebar.width
        height: root.height
    }

    FocusScope {
        id: detail
        x: rule.x + rule.width
        width: root.width - x
        height: root.height
        Keys.onEscapePressed: event => {
            root.leavePane();
            event.accepted = true;
        }

        Pane {
            id: page
            anchors.fill: parent
            container: "settingsPage"
            // Window destruction can clear mountBox before this binding stops.
            footer: mountBox !== null && mountBox.mounted !== null && mountBox.mounted.footer !== null ? [mountBox.mounted.footer] : []

            switches: [
                PaneSwitch {
                    objectName: "system-show-in-bar"
                    name: "Show in bar"
                    shown: root.row !== null && root.row.hasWidget
                    checked: root.row !== null && root.row.placed
                    onToggled: root.togglePlaced(root.paneId)
                }
            ]
            titleContent: [
                Item {
                    id: heading
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.row !== null
                    implicitHeight: Math.max(icon.implicitHeight, title.implicitHeight)

                    Icon {
                        id: icon
                        name: root.row === null ? "" : root.row.icon
                        size: Theme.icon.size.lg
                        color: Theme.color.text
                        y: title.y + title.topForLeadingIcon(height, title.y)
                    }
                    Label {
                        id: title
                        role: "windowTitle"
                        text: root.row === null ? "" : root.row.name
                        x: icon.width + Theme.control.gap
                        width: Math.max(0, parent.width - x)
                        elide: Text.ElideRight
                        y: topForCapCenter(heading.height)
                    }
                }
            ]

            header: [
                Column {
                    width: page.contentWidth
                    spacing: Theme.stack.group

                    Callout {
                        objectName: "system-notice"
                        text: root.notice
                        visible: text !== ""
                        tone: "danger"
                        width: parent.width
                    }

                }
            ]

            EmptyState {
                width: page.contentWidth
                visible: root.panes.length === 0
                iconName: "sliders-horizontal"
                text: "All pages are turned off"
                actionText: "Plugins"
                onActivated: root.openSettings()
            }

            // The holder's container: the core puts the mounted section in
            // it, filling it, with the section's implicit size as its own
            // (PaneHost). It fills the room under the header, or grows to
            // the section's height, and the page's ScrollArea scrolls it.
            Item {
                id: mountBox
                readonly property Item mounted: children.length > 0 ? children[children.length - 1] : null
                width: page.contentWidth
                // Teardown can still change the children after the binding's
                // scope object is gone. From Qt 6.12.1 a name found on that
                // object then throws ReferenceError (qtdeclarative 1365c04223),
                // while an id reads null, as the footer binding above reads
                // mountBox. So the binding names its objects and tests them
                // first.
                height: page === null || mountBox === null || mountBox.mounted === null ? 0 : Math.max(page.bodyRoom, mountBox.mounted.implicitHeight)
            }
        }
    }
}
