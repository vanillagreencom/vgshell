import QtQuick
import qs.Commons
import qs.Ui

// The Plugins window: every plugin the manager lists, and one page per
// plugin, drawn from its manager row alone. The window host builds it as a
// Hyprland window titled Plugins, which Hyprland floats, frames and
// focuses like any other window, its top at `size.window.topShare` of the
// monitor's height. It asks to be `size.window.width` wide, or the
// screen's room's width when that is less, and as tall as the page it
// shows, the list or a plugin page's shown tab, up to the one cap on a
// shell window's height (OverlayState.windowRoom), read from the screen
// its `screens` capability gives; each page's Pane takes the same cap, so
// the window host maps it at that height. Once it shows, each
// change of the shown page, the list, another plugin's page or another
// tab, resizes it by the same rule through its `compositor` capability,
// keeping its width and its top, so only its bottom edge moves. A change
// inside a page, such as a rescan's rows, keeps the size.
// The pages fill whatever size the window has, and a page taller than it
// scrolls, with the scroll area's edge cue. The list page and the plugin page
// sit side by side and slide on `motion.duration.normal`, so a
// `motion.scale` of 0 makes a push or a pop instant; the page not shown is
// hidden once the slide ends, so the keyboard reaches the shown page alone.
// Escape pops a page; on the list it is left to the window host, which
// closes the window. Enabling, disabling, showing a widget in the bar, a
// setting and a key go through the manager capability; the rows come back
// from the core, so the window shows what the configuration holds. Adding,
// updating and removing a plugin open the manager's core TUIs, a floating
// terminal where each question stays a question, a plugin's setup button
// opens its own TUI, and Install shows the core's requirement notice; the
// window stays open behind them, and its rows change once the command
// there ends. Each open asks the manager for
// a scan, so a command installed or a setup run from a terminal while the
// shell ran reads as it now is: each scan raises the requirements revision
// a plugin's service re-reads its own state on.
//
// The payload is a JSON object: `{}` opens the list, `{"plugin":"<id>"}`
// that plugin's page on its Settings tab, `{"plugin":"<id>","tab":"<tab>"}`
// on that tab, or on Settings when the page has no such tab, and an id no
// plugin has opens the list with a notice naming it. A row of the list
// opens its plugin's page on Setup while the plugin asks for a setup step
// (SetupState.setupNeeds), else on Settings, and the row's warning icon opens it
// on Setup. Any other key,
// a tab without a plugin, or a payload that is no object, throws out of
// open(), which refuses the summon. A plugin that leaves the manager's rows
// while its page is shown, as a removal's rescan does, returns the window
// to the list with a notice naming it.
//
// A plugin page that holds an unsaved edit is left only after a prompt:
// the back button, Escape, the title's menu, a deep link to another page,
// another tab and a hide by the shell each ask once, Save, Discard or
// Cancel, over a scrim. Save writes every edit and leaves when each was
// accepted, Discard drops them and leaves, and Cancel, Escape and a press
// on the scrim stay. A request that comes while the prompt shows replaces
// the one it waits on, so no second prompt opens. The window host asks
// `holdsHide()` before it hides the window, and the window hides itself
// through its `surfaces` capability once the prompt is answered. A close
// through Hyprland asks nothing: the window is gone, and its edits with it.
//
// Remove my line on a Keys row asks first, over a scrim: the confirmation
// says which line of which file goes, that Hyprland reloads and that Undo
// puts it back. Remove line runs it; Cancel, Escape and a press on the
// scrim keep the line. Either answer returns the keyboard to the row.
FocusScope {
    id: root

    property var shell: null
    readonly property var plugins: shell === null ? [] : shell.manager.plugins
    // Plugin id -> its failed requirement install, which its Setup steps
    // show with Try again (retryInstall).
    readonly property var installFailures: shell === null ? ({}) : shell.manager.installFailures
    readonly property string title: shell === null ? "" : shell.manifest.name
    readonly property var screen: shell === null ? null : shell.screens.current
    // The key capture a Keys row's field asks to press a combo.
    readonly property var capture: shell === null ? null : shell.shortcut.capture
    // The last refusal or failure the manager answered, by stepKey: a call
    // for a plugin, shown on its page, a status step (D061), shown under
    // its line, and a setup screen, shown under its buttons, each until a
    // later call there succeeds.
    property var replies: ({})
    // The secret write running, { step, verb }, its stepKey and "store" or
    // "clear", or null.
    property var writing: null
    // The page shown: "" for the list, else a plugin id.
    property string page: ""
    // The plugin page drawn, kept while it slides out on a pop.
    property string drawn: ""
    property PluginPage detail: null
    // A line the list shows over the search field, such as a deep link to
    // an id no plugin has.
    property string notice: ""
    // False while a summon places the page, so the window opens on it
    // without a slide.
    property bool sliding: false

    // What leaving the page waits on while the prompt asks: a function
    // that leaves, or null while no prompt shows.
    property var pending: null
    // The item that held the keyboard when the prompt opened, and how it
    // took it, so an answer hands the keyboard back with its ring.
    property Item askedFrom: null
    property int askedReason: Qt.OtherFocusReason

    readonly property var current: drawn === "" ? null : rowOf(drawn)
    // The Keys row whose user line waits on the removal prompt, and that
    // line, as { field, row }, or null.
    property var removal: null
    // A rows list's question before a row action, { list, button }
    // (confirmAction), or null.
    property var question: null
    property Item initialFocus: pending !== null || removal !== null ? prompt : page === "" ? list.initialFocus : detail.initialFocus

    implicitWidth: Math.floor(Math.min(Theme.size.window.width, OverlayState.room(screen).width))
    // The tallest the window opens, which each page takes as its
    // maximumHeight, so the window host maps a long page at it too.
    readonly property real maxHeight: screen === null ? Theme.size.panel.maxHeight : OverlayState.windowRoom(screen).height
    // The shown page's height. It sizes the window only as it maps: the
    // window host calls open() before it shows the window, Quickshell 0.3.1
    // polishes the item tree just before it maps (proxywindow.cpp
    // setVisibleDirect, QTBUG-126704), and a FloatingWindow takes a new
    // implicit size only while hidden (floatingwindow.cpp trySetHeight), so
    // fitWindow() asks Hyprland for it after a page change.
    implicitHeight: Math.min(maxHeight, Math.ceil(page === "" ? list.fitHeight : detail.fitHeight))
    // The page shown, as a page change resizes the window: the list, or a
    // plugin id and its tab.
    readonly property string shownPage: page === "" ? "" : page + "/" + detail.tab
    focus: true

    function rowOf(id) { return plugins.find(p => p.id === id) || null; }

    // A change while the window is hidden needs no resize, since the window
    // maps at its implicit height. callLater runs one fit, and one report,
    // for the changes of one turn, such as a page's id and its tab
    // (https://doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method).
    onShownPageChanged: {
        Qt.callLater(reportPage);
        if (root.Window.window !== null && root.Window.window.visible) Qt.callLater(fitWindow);
    }
    // The core tells each plugin while its page is the one shown, and the
    // tab it shows (shell.status.viewed and viewedTab), once both settle:
    // show() sets the page before the tab, and a new row keeps the last
    // tab by name (PluginPage onHasSetupChanged), so the page passes
    // through the tab the last page showed. After close() the core hears
    // no page again: the window host destroys the instance next
    // (PluginSlot.unload), and a report still queued would outlive it.
    property bool closed: false
    function reportPage() {
        if (!closed) shell.manager.viewPage(page, page === "" ? "" : detail.tab);
    }

    // Resize the shown window to the shown page's height once Hyprland
    // answers and the page is laid out, so the last change wins. Hyprland
    // owns a mapped window's size, and its floating resize keeps the
    // window's centre, not its top (v0.56.2
    // src/layout/algorithm/floating/default/DefaultFloatingAlgorithm.cpp:198-208,
    // resizeTarget), so the resize and a move back to the client's own
    // top-left go as one request through the `compositor` capability's
    // placeWindow, and no frame draws the box between them: the top and
    // the width stay and only the bottom edge moves. The height is the
    // page's, up to the cap of the screen the client is on now
    // (OverlayState.windowRoom), and up to the bottom of that screen's
    // room (OverlayState.room) from the client's top, so a window the user
    // dragged low keeps its top and its page scrolls. The settings smoke
    // row reads the top and the height back. The window is the one client
    // of the shell's app-id, `org.vgs.shell`, which shell.qml's AppId pragma
    // and HyprlandLayer.APP_WINDOW own and a plugin cannot import, titled
    // with this plugin's name, as the window host titles it.
    function fitWindow() {
        shell.compositor.readWindows(state => {
            if (root.Window.window === null || !root.Window.window.visible) return;
            if (!state.ok) {
                console.warn("settings: resize " + state.error);
                return;
            }
            settle(root.page === "" ? list : detail);
            const own = state.clients.filter(c => c.class === "org.vgs.shell" && c.title === root.title && c.mapped);
            if (own.length !== 1) {
                console.warn("settings: resize clients=" + own.length + " title=" + root.title);
                return;
            }
            const client = own[0];
            // A tiled or fullscreen window is the user's layout choice.
            if (client.floating !== true || client.fullscreen !== 0) return;
            // The monitor the client is on now, which a drag may have
            // changed since the window opened, as the screen of that name.
            const monitors = state.monitors.filter(m => m.id === client.monitor);
            if (monitors.length !== 1) {
                console.warn("settings: resize monitors=" + monitors.length + " id=" + client.monitor);
                return;
            }
            // Read by index, as Compositor.focusedScreen reads
            // Quickshell.screens.
            const all = shell.screens.all;
            let screen = null;
            for (let i = 0; i < all.length; i++)
                if (all[i].name === monitors[0].name) screen = all[i];
            if (screen === null) {
                console.warn("settings: resize screen=none monitor=" + monitors[0].name);
                return;
            }
            // The room's bottom in global logical pixels: a ShellScreen's y
            // is its output's logical position, the space of a client's
            // `at`. The room keeps `size.window.gutter` free inside the work
            // area, since Hyprland draws the border outside the window's box.
            const room = OverlayState.room(screen);
            const bottom = Math.floor(screen.y + room.y + room.height);
            const height = Math.min(Math.ceil(root.page === "" ? list.fitHeight : detail.fitHeight), OverlayState.windowRoom(screen).height, bottom - client.at[1]);
            if (height < 1) {
                console.warn("settings: resize top=" + client.at[1] + " bottom=" + bottom);
                return;
            }
            if (client.size[1] === height) return;
            const placed = shell.compositor.placeWindow(client.address, client.at[0], client.at[1], client.size[0], height);
            if (!Reply.isOk(placed)) console.warn("settings: place " + placed);
        });
    }

    // Lay out every positioner under ITEM, the deepest first, so its height
    // holds the page now shown: a Column places its children once per frame
    // (https://doc.qt.io/qt-6/qml-qtquick-column.html#forceLayout-method),
    // and the settings smoke row read the Hyprland answer arrive before that
    // frame after a tab change, with the old tab's height.
    function settle(item) {
        const found = [item];
        for (let i = 0; i < found.length; i++)
            for (const child of found[i].children) found.push(child);
        for (let i = found.length - 1; i >= 0; i--)
            if (typeof found[i].forceLayout === "function") found[i].forceLayout();
    }

    onPluginsChanged: {
        if (page === "" || rowOf(page) !== null) return;
        const gone = page;
        // Its fields went with its row, so nothing is left to ask about.
        cancelLeave();
        askedFrom = null;
        showList();
        notice = gone + " is no longer listed.";
    }

    // Run `then`, which leaves the shown plugin page: now when the page
    // holds no unsaved edit, else once the prompt is answered Save or
    // Discard. A waiting summon can report why its continuation did not run.
    function leave(then, cancelled) {
        if (detail === null || !detail.dirty) {
            cancelLeave();
            then();
            return true;
        }
        if (pending === null) {
            askedFrom = root.Window.activeFocusItem;
            askedReason = askedFrom !== null && askedFrom.focusReason !== undefined ? askedFrom.focusReason : Qt.OtherFocusReason;
        }
        const previous = pending;
        pending = { run: then, cancel: cancelled };
        if (previous !== null && previous.cancel !== undefined) previous.cancel("cancelled");
        return false;
    }

    function cancelLeave() {
        const previous = pending;
        pending = null;
        if (previous !== null && previous.cancel !== undefined) previous.cancel("cancelled");
    }

    // The prompt's answer: `save`, `discard` or `cancel`.
    function answer(choice) {
        const then = pending;
        if (then === null) return;
        const left = choice === "save" ? detail.save() : choice === "discard";
        if (choice === "discard") detail.discard();
        // A refused key takes the keyboard to its field; else it returns
        // to the item the prompt took it from.
        const held = prompt.activeFocus;
        pending = null;
        if (held && askedFrom !== null) askedFrom.forceActiveFocus(askedReason);
        askedFrom = null;
        if (left) then.run();
        else if (then.cancel !== undefined) then.cancel(choice === "save" ? "unsaved" : "cancelled");
    }

    // Open ROW, a user line a Keys row cites, at its line in the user's
    // editor.
    function openUserLine(row) {
        const answer = shell.tui.edit(row.config, row.line);
        if (answer !== "ok") console.warn("settings: edit " + answer);
    }

    // FIELD, a Keys row, asks to take ROW, a user line holding its key, out
    // of the user's file.
    function confirmRemoval(field, row) {
        removal = { field: field, row: row };
    }

    // LIST, a rows list, asks before it hands on BUTTON, a row action that
    // declares `confirm` (Steps.rowsView): the window's prompt asks its
    // `title` with its `question`, Cancel first in focus.
    function confirmAction(list, button) {
        question = { list: list, button: button };
    }

    function answerQuestion(accepted) {
        const asked = question;
        question = null;
        if (asked === null) return;
        asked.list.forceActiveFocus(Qt.OtherFocusReason);
        if (accepted) asked.list.press(asked.button, true);
    }

    // The rows editor plugin ID asked its page to open last, its save
    // with the typed SECRET, whose end reaches DONE, and its cancel
    // (PluginStatus.openEditor). A refusal reads in the form.
    function editorOf(id) {
        return shell.manager.editorOf(id);
    }
    function saveEditor(id, key, form, secret, done) {
        return shell.manager.saveEditor(id, key, form, secret, done);
    }
    function cancelEditor(id, key, form) {
        return keep(stepKey(id, key), shell.manager.cancelEditor(id, key, form));
    }

    function answerRemoval(accepted) {
        const asked = removal;
        removal = null;
        if (asked === null) return;
        asked.field.forceActiveFocus(Qt.OtherFocusReason);
        if (accepted) asked.field.removeLine(asked.row);
    }

    // The window host asks before it hides the window: true keeps it open
    // while the prompt asks about the page's unsaved edit.
    function holdsHide() {
        if (detail === null || !detail.dirty) return false;
        leave(() => Qt.callLater(() => root.shell.surfaces.hide("window")));
        return true;
    }

    // Where a reply is kept: plugin `id`, then, for a status step, its
    // entry `key` and, for a secret, its `account`, or for a row action,
    // its row's id, joined by "/".
    function stepKey(id, key, account) {
        return [id].concat(key === undefined ? [] : [key], account === undefined ? [] : [account]).join("/");
    }
    // The reply kept under stepKey(id, key, account), or "".
    function replyOf(id, key, account) {
        return replies[stepKey(id, key, account)] || "";
    }

    // Keep one manager reply under STEP, a stepKey, and answer it.
    function keep(step, reply, destination) {
        const next = Object.assign({}, replies);
        if (Reply.isOk(reply)) delete next[step];
        else {
            next[step] = Reply.line(reply, plugins, undefined, destination);
            console.warn("settings: " + step + " " + reply);
        }
        replies = next;
        return reply;
    }

    function open(payloadJson, done) {
        const payload = JSON.parse(payloadJson === "" ? "{}" : payloadJson);
        if (payload === null || typeof payload !== "object" || Array.isArray(payload))
            throw new Error("payload must be a JSON object, got " + payloadJson);
        for (const key of Object.keys(payload))
            if (key !== "plugin" && key !== "tab") throw new Error("payload key " + JSON.stringify(key) + " unknown, want plugin or tab");
        if (payload.plugin !== undefined && typeof payload.plugin !== "string")
            throw new Error("payload plugin must be a plugin id, got " + JSON.stringify(payload.plugin));
        if (payload.tab !== undefined && (payload.plugin === undefined || typeof payload.tab !== "string"))
            throw new Error("payload tab must be a tab's text beside a plugin, got " + payloadJson);
        // Each open reads the system again: a scan asked for while one runs
        // starts when it ends, so `ok` and `busy` both mean a fresh one.
        shell.manager.rescan();
        const place = () => {
            sliding = false;
            notice = "";
            if (payload.plugin === undefined) showList(Qt.OtherFocusReason);
            else if (rowOf(payload.plugin) === null) {
                showList(Qt.OtherFocusReason);
                notice = "No plugin named " + payload.plugin + " is available.";
            } else show(payload.plugin, Qt.OtherFocusReason, payload.tab);
            Qt.callLater(() => { root.sliding = true; });
        };
        // A bare summon of the current plugin refreshes it in place.
        if (done === undefined && payload.tab === undefined && payload.plugin === page) {
            cancelLeave();
            place();
            return "ok";
        }
        leave(() => {
            const missing = payload.plugin !== undefined && rowOf(payload.plugin) === null;
            place();
            if (done !== undefined) done(missing ? "unknown: " + payload.plugin : "ok");
        }, done === undefined ? undefined : reason => done("refused: page-open=" + reason));
        return "ok";
    }

    function close() {
        cancelLeave();
        closed = true;
        shell.manager.viewPage("", "");
    }

    function showList(reason) {
        page = "";
        list.focusSearch(reason);
    }

    function show(id, reason, tab) {
        // Build the detail page on its first visit. createObject parents it
        // alongside the list, so it stays available for slides and focus
        // until the window closes.
        // https://doc.qt.io/qt-6/qml-qtqml-component.html#createObject-method
        if (detail === null) {
            detail = detailComponent.createObject(pages);
            if (detail === null) throw new Error("could not build the plugin page");
        }
        notice = "";
        drawn = id;
        page = id;
        detail.open(reason === undefined ? Qt.TabFocusReason : reason, tab === undefined ? "Settings" : tab);
    }

    // Open the page of plugin `id` on `tab`, a tab's text, Settings when
    // none is named or the page has no such tab; answers `ok`,
    // `unknown: <id>`, or `refused: unsaved=<page>` while the prompt asks.
    // A reference passes `done(source, outcome)` to receive the answer
    // after that prompt, including on a link within the shown plugin.
    function openPlugin(id, reason, tab, done) {
        if (rowOf(id) === null) return "unknown: " + id;
        if (id === page && done === undefined) {
            show(id, reason, tab);
            return "ok";
        }
        const from = page;
        const accepted = leave(() => {
            show(id, reason, tab);
            if (done !== undefined) done(from, "ok");
        }, done === undefined ? undefined : refusal => done(from, "refused: page-open=" + refusal));
        return accepted || done !== undefined ? "ok" : "refused: unsaved=" + from;
    }

    // Open the page of plugin `id` as its row of the list does: on Setup
    // while the plugin asks for a setup step, else on Settings; answers as
    // openPlugin does.
    function openRow(id, reason) {
        const row = rowOf(id);
        if (row === null) return "unknown: " + id;
        return openPlugin(id, reason, SetupState.setupNeeds(row.status, row.requirements, row.setupLifecycle) ? "Setup" : "Settings");
    }

    // Pop the plugin page to the list; answers `ok`, or `refused:
    // unsaved=<page>` while the prompt asks first.
    function back() {
        const from = page;
        return leave(() => showList(Qt.TabFocusReason)) ? "ok" : "refused: unsaved=" + from;
    }

    // Turn plugin `id` on or off, ENABLED, as its Enabled switch and a
    // line's Turn on ask; answers the manager's reply, kept under its own
    // step key so a line beside another action never reads it. Turn on
    // asks for true, so a second press before the page updates keeps it on.
    function setEnabled(id, enabled) {
        if (rowOf(id) === null) return "unknown: " + id;
        return keep(stepKey(id, actionKey("enable")), shell.manager.setEnabled(id, enabled));
    }

    // Show plugin `id`'s widget in the bar, or hide it, the opposite of its
    // placement now; answers the manager's reply. The page offers it only
    // for a plugin with a kind besides its widget, which stays enabled.
    function togglePlaced(id) {
        const row = rowOf(id);
        if (row === null) return "unknown: " + id;
        return writePlacement(id, !row.placed, id);
    }

    function writePlacement(id, placed, pageId) {
        return keep(pageId, shell.manager.setPlaced(id, placed));
    }

    // Write VALUE, the user's choice on the page, to plugin `id`'s setting
    // `key` through the manager's choice route, which tells the plugin of
    // it (PluginStatus.handleChoice); a refusal reads at the page head.
    function writeSetting(id, key, value) {
        return keep(id, shell.manager.setSetting(id, key, value));
    }

    // Write VALUE as the time of FIELD, an idle stage another plugin owns
    // that plugin `id`'s page draws as its row KEY (PluginLogic.fieldRows
    // `reference`), through the manager's stage write; its refusal is
    // kept under the row.
    function writeIdleSetting(id, key, field, value) {
        return keep(stepKey(id, key), shell.manager.setIdleSetting(field.stage, value, field.identity));
    }

    // Open the screen the Add entry of plugin `id`'s field `key` names,
    // which adds an offer; a refusal reads at the page head.
    function addChoice(id, key) {
        return keep(id, shell.manager.addChoice(id, key));
    }
    // Ask plugin `id` to play VALUE, an offer of its field `key` that
    // declares `preview`; a refusal reads at the page head.
    function previewChoice(id, key, value) {
        return keep(id, shell.manager.previewChoice(id, key, value));
    }
    // Ask plugin `id` to read its choices status `key` again, as its select
    // opens; answers the manager's reply, which no page shows.
    function refreshChoices(id, key) {
        return shell.manager.refreshChoices(id, key);
    }

    // Open the update of installed plugin `id` or its removal in a floating
    // terminal, or the requirement notice for its missing commands, through
    // the manager; each answers the manager's reply, the notice's kept under
    // its own step key, which Review reads. The terminal is a newer
    // window, which Hyprland focuses and stacks over this one, and the
    // notice sits on a layer over every window, so this window stays open
    // behind them and its rows show the command's result once it ends.
    function updatePlugin(id) { return keep(id, shell.manager.update(id)); }
    function removePlugin(id) { return keep(id, shell.manager.remove(id)); }
    function installRequirements(id) { return keep(stepKey(id, actionKey("tools")), shell.manager.installRequirements(id)); }
    // Run plugin `id`'s failed requirement install again, the Setup step's
    // Try again; its reply is kept under its own step key.
    function retryInstall(id) { return keep(stepKey(id, actionKey("retry")), shell.manager.retryInstall(id)); }

    // Run the action of plugin `id`'s status entry `key` through the
    // manager, or with `row` its row action `rowAction` on the row of that
    // id, a reply kept under the row's id: its floating TUI, which Hyprland focuses over this window,
    // or the requirement notice; answers the manager's reply (D061).
    function act(id, key, row, rowAction) {
        return keep(stepKey(id, key, row), shell.manager.act(id, key, row, rowAction));
    }

    // Run the source action of plugin `id`'s stored key list `key` for its
    // key `account` (PluginLogic.statusActionRequest), the floating TUI that
    // makes such a key, which Hyprland focuses over this window; answers the
    // manager's reply, kept under sourceKey, apart from the key's writes.
    function actSource(id, key, account) {
        return keep(stepKey(id, key, sourceKey(account)), shell.manager.act(id, key, account, "source"));
    }

    // Where a key's source action keeps its reply in stepKey's account
    // place: no account holds a space (PluginLogic.SECRET_ACCOUNT_PATTERN),
    // so it never meets the key's own write.
    function sourceKey(account) {
        return "source " + account;
    }

    // The step key of setup screen `name`, which `replyOf` reads its reply
    // under: a status key holds no colon, so a screen and a status entry of
    // one name keep their replies apart.
    function tuiKey(name) {
        return "tui:" + name;
    }

    // The step key of a page action that is neither a screen nor a status
    // entry's: "enable", Turn on and the Enabled switch, "tools", the
    // requirement notice, "retry", a failed install's Try again, or
    // "setup-link", the page's Setup navigation. The
    // colon keeps it apart from a status key.
    function actionKey(kind) {
        return "action:" + kind;
    }

    // Every refusal the page head shows once: the plugin's own, kept under
    // its id, then its separate action replies.
    function headReplies(id) {
        return [replyOf(id), replyOf(id, actionKey("enable")), replyOf(id, actionKey("tools")),
            replyOf(id, actionKey("retry")), replyOf(id, actionKey("setup-link"))].filter(reply => reply !== "");
    }

    // Open plugin `id`'s setup screen `name`, a TUI its manifest lists,
    // through the manager, which opens it as it opens a status step's;
    // answers the manager's reply.
    function openTui(id, name) {
        return keep(stepKey(id, tuiKey(name)), shell.manager.openTui(id, name));
    }

    // Open the plugin's window or panel over this window. This page stays
    // open and shows the reply.
    function openSurface(id) {
        return keep(id, shell.manager.open(id));
    }

    // Open `link`, a setting description's or a status hint's link, which
    // the manager judged (PluginLogic.linkError): its https address opens
    // in the default browser through the desktop open route. Plugin `id`'s
    // page shows the reply.
    function openLink(id, link) {
        return keep(id, shell.run.detached(DesktopLaunch.open(link.url)));
    }

    // Open what a hint's or an info's reference names (LinkText): a file
    // reference's path (PageReference.file) through the core edit route,
    // `shell.tui.edit`, else plugin `id`'s page on `tab`, Settings for "",
    // after the edit prompt resolves. A pane plugin opens in the
    // panes holder unless the reference explicitly names Setup or Settings/Keys.
    // A reference to a plugin that is not
    // listed opens nothing.
    function openPage(id, tab, reason = Qt.OtherFocusReason) {
        const file = PageReference.file(id);
        if (file !== "") {
            const answer = shell.tui.edit(file);
            if (answer !== "ok") console.warn("settings: file link " + answer);
            return answer;
        }
        const row = rowOf(id);
        if (row !== null && row.kinds.indexOf("pane") !== -1 && PageReference.place(tab).tab !== "Setup" && tab !== "Settings/Keys") return openPane(id);
        const destination = PageReference.place(tab).tab === "Setup" ? { page: id, tab: tab } : undefined;
        const reply = openPlugin(id, reason, tab === "" ? undefined : tab, (source, outcome) => {
            if (destination !== undefined) keep(stepKey(source, actionKey("setup-link")), outcome, destination);
        });
        if (reply.startsWith("unknown: ")) console.warn("settings: page link " + reply);
        return reply;
    }

    // Open the plugin's page in the panes holder over this window, as
    // Open does its surface.
    function openPane(id) {
        return keep(id, shell.manager.openPane(id));
    }

    // Store what the user typed as plugin `id`'s secret `account`, listed
    // in its status entry `key`, or clear it, through the manager, which
    // writes libsecret; each answers the manager's reply, and the write's
    // end, a failure included, reads under the line. The secret goes to the
    // manager alone: no reply, log line or property here holds it.
    function storeSecret(id, key, account, secret) {
        return secretStep(stepKey(id, key, account), "store", done => shell.manager.storeSecret(id, key, account, secret, done));
    }
    function clearSecret(id, key, account) {
        return secretStep(stepKey(id, key, account), "clear", done => shell.manager.clearSecret(id, key, account, done));
    }

    function secretStep(step, verb, call) {
        const reply = keep(step, call(result => {
            if (root.writing !== null && root.writing.step === step) root.writing = null;
            root.keep(step, result.ok ? "ok" : "refused: secret write failed " + result.reason);
        }));
        if (Reply.isOk(reply)) writing = { step: step, verb: verb };
        return reply;
    }

    // One of the list heading's manager steps, VERB, run by CALL: its
    // refusal stays over the list until a later step answers, and the log
    // keeps the machine reply; answers that reply.
    function listStep(verb, call) {
        const reply = call();
        notice = Reply.line(reply);
        if (notice !== "") console.warn("settings: " + verb + " " + reply);
        return reply;
    }

    // Open the add of a plugin from a git URL in a floating terminal through
    // the manager.
    function addPlugin() {
        return listStep("add", () => shell.manager.add());
    }

    // Ask the core's reset question through the manager; the notice sits on
    // a layer over every window, so this window stays open behind it.
    function resetVgs() {
        return listStep("reset", () => shell.manager.reset());
    }

    // Set the key of shortcut `shortcut` of plugin `id`: a key string
    // rebinds, null unbinds, undefined resets to the manifest's key;
    // answers the manager's reply.
    function writeKey(id, shortcut, key) {
        return keep(id, shell.manager.setKey(id, shortcut, key));
    }

    // Escape on a plugin page pops it; on the list it goes on to the window
    // host, which closes the window.
    Keys.onEscapePressed: event => {
        if (page === "") event.accepted = false;
        else back();
    }

    Item {
        anchors.fill: parent
        clip: true

        Item {
            id: pages
            width: 2 * root.width
            height: root.height
            x: root.page === "" ? 0 : -root.width
            Behavior on x {
                enabled: root.sliding
                NumberAnimation { id: slide; duration: Theme.motion.duration.normal; easing.type: Theme.motion.easing.standard }
            }

            // The page not shown is hidden once the slide ends, so Tab,
            // Shift+Tab and the pointer reach the shown page alone; both
            // draw while they slide.
            ListPage {
                id: list
                panel: root
                maximumHeight: root.maxHeight
                width: root.width
                height: root.height
                visible: root.page === "" || slide.running
                focus: root.page === ""
            }

            Component {
                id: detailComponent

                PluginPage {
                    panel: root
                    maximumHeight: root.maxHeight
                    row: root.current
                    x: root.width
                    width: root.width
                    height: root.height
                    visible: root.page !== "" || slide.running
                    focus: root.page !== ""
                }
            }
        }
    }

    Scrim {
        visible: prompt.visible
        onClicked: prompt.removing ? root.answerRemoval(false) : prompt.asking ? root.answerQuestion(false) : root.answer("cancel")
    }

    // The window's one prompt: the unsaved edit's, else a Keys row's
    // removal, else a rows list's question before a row action.
    Dialog {
        id: prompt
        readonly property var asked: root.removal
        readonly property bool removing: root.pending === null && asked !== null
        readonly property bool asking: root.pending === null && asked === null && root.question !== null
        anchors.centerIn: parent
        visible: root.pending !== null || root.removal !== null || root.question !== null
        availableHeight: root.height
        title: removing ? "Remove your Hyprland shortcut?" : asking ? root.question.button.title : "Save your changes?"
        message: removing && asked !== null ? "VGS deletes line " + asked.row.line + " of " + asked.row.place + " and reloads Hyprland, so " + asked.field.bind.key + " runs only " + asked.field.label + ". Undo puts the line back."
            : asking ? root.question.button.question
            : root.current === null ? "" : root.current.name + " has unsaved changes."
        actions: removing ? [
            { label: "Remove line", role: "accept" },
            { label: "Cancel", role: "cancel", focused: true }
        ] : asking ? [
            { label: root.question.button.label, role: "accept" },
            { label: "Cancel", role: "cancel", focused: true }
        ] : [
            { label: "Discard", role: "discard" },
            { label: "Save", role: "accept" }
        ]
        onVisibleChanged: if (visible) forceActiveFocus()
        onAccepted: removing ? root.answerRemoval(true) : asking ? root.answerQuestion(true) : root.answer("save")
        onDiscarded: root.answer("discard")
        // Escape and the scrim stay on the page.
        onRejected: removing ? root.answerRemoval(false) : asking ? root.answerQuestion(false) : root.answer("cancel")
    }
}
