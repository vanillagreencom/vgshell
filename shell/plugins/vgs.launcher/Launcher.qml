import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
// Namespaced: the launcher's own IconButton shares a name with qs.Ui's.
import qs.Ui as Ui
import "Appearance.js" as Appearance
import "MenuModel.js" as MenuModel
import "Motion.js" as Motion

// The launcher: the Spotlight glass card the overlay host draws on the
// screen it was summoned on. It opens as a bare search field; typing
// searches every menu row and application, `f:` and `F:` search files and
// folders, and Ctrl+B or the menu button shows the category tree. A payload
// with `mode` `select` or `input` turns it into a picker that answers
// through two files (README). Closed, it holds no surface: the host builds
// it on summon and destroys it on hide. Every value it draws with is `look`,
// its own table resolved against the Glass page's style and the theme's
// accent alone.
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation.
    property var shell: null
    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "launcher", clear: Appearance.CLEAR })

    // ------------------------------------------------------------ lifecycle

    property bool opened: false
    // "menu", or a picker: "select" or "input".
    property string mode: "menu"
    readonly property bool requestMode: mode === "select" || mode === "input"
    // { selectionFile, doneFile } while a picker waits for its answer.
    property var request: null
    property string prompt: ""
    property var options: []
    property int requestWidth: 0
    property int requestMaxHeight: 0

    // The host calls open() on summon and again on a summon while open. A
    // payload the judge refuses throws, and the host refuses the summon.
    function open(payloadJson) {
        if (look === null) throw new Error("launcher: refused: appearance");
        const judged = MenuModel.parsePayload(payloadJson, Quickshell.env("XDG_RUNTIME_DIR") || "");
        if (!judged.ok) throw new Error("launcher: refused: " + judged.error);
        const payload = judged.payload;
        // A picker still waiting is answered `cancel` by the next summon.
        finishRequest(null);
        pendingRoute = null;
        if (payload.mode !== "menu") openRequest(payload);
        else if (menusReady) openRoute(payload.menu, payload.query);
        else {
            const provisional = payload.menu === "root";
            pendingRoute = { menu: payload.menu, query: payload.query, provisional: provisional };
            // The merged root can be a link or action. Show its container
            // now, but resolve the route only once both files have answered.
            if (provisional) openMenu("root", payload.query, "");
        }
    }

    property var pendingRoute: null
    onMenusReadyChanged: {
        if (!menusReady || pendingRoute === null) return;
        const payload = pendingRoute;
        pendingRoute = null;
        openRoute(payload.menu, payload.provisional ? filterText : payload.query, payload.provisional);
    }

    // The host calls close() before it destroys the surface.
    function close() {
        pendingRoute = null;
        finishRequest(null);
        fileSearch.clear();
        opened = false;
    }

    Component.onDestruction: finishRequest(null)

    function holdsHide() { return actionProc.running; }

    // Close from inside: the card fades out, then the host takes the
    // surface down.
    function dismiss() {
        if (actionProc.running) {
            notice = MenuModel.actionErrorText("refused: reason=busy");
            rebuildDisplay();
            return;
        }
        pendingRoute = null;
        if (!opened) return;
        opened = false;
        cardEntrance.stop();
        card.closing = true;
        cardExit.restart();
    }

    function hideSurface() {
        if (actionProc.running) return;
        if (root.shell === null) return;
        const reply = root.shell.surfaces.hide("overlay");
        if (reply !== "ok") console.error("launcher: hide refused: " + reply);
    }

    function cancel() {
        finishRequest(null);
        dismiss();
    }

    // A press on another screen closes the launcher as a click outside its
    // card does; the summon host calls this.
    function pressedOnOtherScreen() {
        cancel();
    }

    // ------------------------------------------------------------ the menu

    readonly property string shippedPath: decodeURIComponent(String(Qt.resolvedUrl("menu.json")).replace(/^file:\/\//, ""))
    readonly property string userDir: Paths.configDir + "/launcher"
    readonly property string userPath: userDir + "/menu.json"
    property var shippedEntries: []
    property var userEntries: []
    // A menu file the judge refused, by source, shown as a notice row.
    property var menuErrors: ({})
    // Why the last merge left the user's file out, "" when it merged.
    property string mergeError: ""
    property var items: ({})
    property var itemOrder: []
    property bool rowsLoaded: false
    // Each file has been read or found absent at least once.
    property bool shippedSettled: false
    property bool userSettled: false
    readonly property bool menusReady: shippedSettled && userSettled
    property var providersLoaded: ({})
    // Commands a row's `requires` names that are not on PATH.
    property var missing: []
    // Every listed TUI, which the menu's `tui` rows resolve against. The
    // core assigns `shell` after creation, so the rows resolve again then,
    // and whenever a plugin's enable changes the list.
    readonly property var tuiEntries: shell === null ? [] : shell.tui.entries
    onTuiEntriesChanged: {
        items = MenuModel.resolveTuiRows(items, itemOrder, tuiEntries);
        if (opened) rebuildDisplay();
    }

    // The enabled plugins' rows, which merge between the shipped file and
    // the user's; they follow enablement and each toggle row's setting.
    readonly property var pluginMenu: shell === null ? [] : shell.shortcut.menu
    readonly property string shortcutRevision: shell === null ? "" : shell.shortcut.revision
    onPluginMenuChanged: rebuildItems()
    onShortcutRevisionChanged: refreshPluginProviders()

    function readMenu(source, path, text) {
        const parsed = MenuModel.parseMenu(text);
        const errors = Object.assign({}, menuErrors);
        delete errors[source];
        if (parsed.ok) {
            if (source === "shipped") shippedEntries = parsed.entries;
            else userEntries = parsed.entries;
        } else {
            console.error("launcher: menu refused: file=" + path + " " + parsed.error);
            errors[source] = parsed.error;
            if (source === "shipped") shippedEntries = [];
            else userEntries = [];
        }
        menuErrors = errors;
        rebuildItems();
    }

    function rebuildItems() {
        const merged = MenuModel.mergeMenu(shippedEntries, userEntries, MenuModel.pluginEntries(pluginMenu));
        if (merged.error !== "" && merged.error !== mergeError)
            console.error("launcher: menu refused: file=" + userPath + " " + merged.error);
        mergeError = merged.error;
        for (const id of merged.refused)
            console.warn("launcher: menu refused: plugin row " + id + " is a shipped row");
        items = MenuModel.resolveTuiRows(merged.items, merged.itemOrder, tuiEntries);
        itemOrder = merged.itemOrder;
        providersLoaded = ({});
        rowsLoaded = true;
        refreshPluginProviders();
        checkRequires();
        if (opened && menusReady) {
            rebuildDisplay();
            loadProvider(activeMenu);
            if (filterText.trim()) loadProvidersForSearch();
        }
    }

    FileView {
        id: shippedFile
        path: root.shippedPath
        blockLoading: false
        printErrors: false
        onLoaded: {
            root.readMenu("shipped", path, text());
            root.shippedSettled = true;
        }
        onLoadFailed: error => {
            root.readMenu("shipped", path, "");
            root.shippedSettled = true;
        }
    }

    // A watcher adds only a directory that exists when it is built, so the
    // user menu's directory is
    // made before its watch starts: a menu first created there while the
    // launcher is open is then read. A directory that could not be made is
    // logged and the watch starts anyway, reading the menu as absent.
    Process {
        id: userDirProc
        property var completion: null
        property bool settled: false
        command: ["mkdir", "-p", "--", root.userDir]
        running: true
        stderr: StdioCollector { id: userDirErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            if (completion === null || completion.code !== 0 || completion.status !== 0)
                console.error("launcher: menu directory failed: dir=" + root.userDir + " " + JSON.stringify(completion) + "\n" + userDirErr.text.trim());
            settled = true;
        }
    }

    // Read again on every change, a change that lands during a read
    // included. The first read ends after open(), so a route waits for
    // userSettled in pendingRoute.
    LazyLoader {
        active: userDirProc.settled
        WatchedFile {
            path: root.userPath
            onChanged: read()
            onLoaded: content => {
                root.readMenu("user", path, content);
                root.userSettled = true;
            }
            onLoadFailed: error => {
                if (error === FileViewError.FileNotFound) {
                    const errors = Object.assign({}, root.menuErrors);
                    delete errors.user;
                    root.menuErrors = errors;
                    root.userEntries = [];
                    root.rebuildItems();
                } else {
                    root.readMenu("user", path, "");
                }
                root.userSettled = true;
            }
        }
    }

    // Every command any row requires, checked in one process per menu.
    function checkRequires() {
        const wanted = [];
        for (const id of itemOrder)
            for (const command of items[id].requires)
                if (wanted.indexOf(command) === -1) wanted.push(command);
        if (wanted.length === 0) {
            missing = [];
            return;
        }
        if (requiresProc.running) {
            requiresProc.again = true;
            return;
        }
        requiresProc.completion = null;
        requiresProc.command = ["sh", "-c", "for c do command -v -- \"$c\" >/dev/null 2>&1 || printf '%s\\n' \"$c\"; done", "sh"].concat(wanted);
        requiresProc.running = true;
    }

    Process {
        id: requiresProc
        property var completion: null
        property bool again: false
        stdout: StdioCollector { id: requiresOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            if (completion === null || completion.code !== 0 || completion.status !== 0)
                console.error("launcher: requires check failed: " + JSON.stringify(completion));
            else root.missing = requiresOut.text.split("\n").filter(line => line.length > 0);
            if (again) {
                again = false;
                root.checkRequires();
            }
            if (root.opened) root.rebuildDisplay();
        }
    }

    // ------------------------------------------------------------ providers

    function loadProvider(id) {
        const entry = items[id];
        if (!entry || !entry.provider || providersLoaded[id]) return;
        const loaded = Object.assign({}, providersLoaded);
        loaded[id] = true;
        providersLoaded = loaded;
        if (entry.provider === "apps") mergeAppRows(id);
        else if (entry.provider === "themes") loadThemes(id);
        else if (entry.provider === "plugin") loadPluginRows(id);
    }

    // The menus are picked before the first load: an apps menu's load
    // replaces the items and the order, and drops the rows of applications
    // that left.
    function refreshPluginProviders() {
        if (!rowsLoaded || shell === null) return;
        const pending = itemOrder.filter(id => items[id].provider === "plugin");
        for (const id of pending) {
            const loaded = Object.assign({}, providersLoaded);
            delete loaded[id];
            providersLoaded = loaded;
            loadProvider(id);
        }
    }

    function loadProvidersForSearch() {
        const active = items[activeMenu] ? activeMenu : "root";
        const pending = itemOrder.filter(id => items[id].provider && !providersLoaded[id]
            && (active === "root" || id === active || MenuModel.isDescendantOf(items, id, active)));
        for (const id of pending) loadProvider(id);
    }

    // The items and the order a model step answered, replaced together.
    function setRows(merged) {
        items = merged.items;
        itemOrder = merged.itemOrder;
        if (opened) rebuildDisplay();
    }

    function swapRows(menuId, rows) {
        setRows(MenuModel.swapProviderRows(items, itemOrder, menuId, rows));
    }

    // The fields of every desktop entry an application row reads.
    function desktopApps() {
        return DesktopEntries.applications.values.map(entry => ({
            id: entry.id, name: entry.name, genericName: entry.genericName, comment: entry.comment, keywords: entry.keywords, icon: entry.icon
        }));
    }

    function mergeAppRows(menuId) {
        swapRows(menuId, desktopApps().map(app => AppSearch.appRow(menuId, app)));
    }

    function loadPluginRows(menuId) {
        if (shell === null) return;
        const rows = shell.shortcut.rows(menuId).map(row => MenuModel.pluginRow(menuId, row));
        if (!MenuModel.providerRowsChanged(items, itemOrder, menuId, rows)) return;
        swapRows(menuId, rows);
    }

    Connections {
        target: DesktopEntries.applications
        // With no apps menu loaded the step answers the maps it took, and
        // nothing shown changes.
        function onValuesChanged() {
            const next = MenuModel.swapAppMenus(root.items, root.itemOrder, root.providersLoaded, root.desktopApps());
            if (next.items !== root.items) root.setRows(next);
        }
    }

    // Theme packages come from the theme capability; a list that fails
    // shows why in place of the rows.
    function loadThemes(menuId) {
        if (shell === null || shell.theme === undefined) return;
        shell.theme.list(listing => {
            if (listing.packages === null) {
                root.swapRows(menuId, [MenuModel.themeRow(menuId, { name: "unlisted", state: "refused", reason: listing.reason })]);
                return;
            }
            root.swapRows(menuId, listing.packages.map(pkg => MenuModel.themeRow(menuId, pkg)));
        });
    }

    // ------------------------------------------------------------ navigation

    property string activeMenu: "root"
    property string filterText: ""
    property int selectedIndex: 0
    property bool cursorActive: false
    // The selection a hover took, handed back when the pointer leaves the
    // list; an index of -1 hands nothing back, as after a click.
    property var pointerFrom: ({ index: -1, active: false })
    property var navStack: []
    // The root opens as a bare search field; its categories show while
    // this is on (Ctrl+B or the menu button).
    property bool showCategories: false
    readonly property bool spotlightRoot: !requestMode && activeMenu === "root"
    readonly property bool searching: filterText.length > 0
    readonly property var fileQuery: requestMode ? MenuModel.fileMode("") : MenuModel.fileMode(filterText)
    readonly property string fileMode: fileQuery.mode
    // While set, the list shows the applications that open this file.
    property var openWithTarget: null
    property var openWithApps: []
    // The file whose right-click flyout is open, or "" while it is closed.
    readonly property string flyoutPath: fileFlyout.opened ? fileFlyout.targetPath : ""
    // One line the launcher owes the user now, such as an action it cannot
    // take; the next edit of the search clears it.
    property string notice: ""

    // A route naming an action or a plugin's row runs it without opening;
    // one naming a link follows it. A plugin row's refusal opens the root
    // with the refusal as its notice, as a picked row's does.
    function openRoute(route, query, provisional) {
        const target = MenuModel.routeTarget(items, itemOrder, route);
        if (provisional && target.action === "open" && target.menu === "root") {
            // The visible card is already on the resolved route; keep its
            // input, caret and navigation rather than opening it again.
            loadProvider(activeMenu);
            if (!fileMode && filterText.trim()) loadProvidersForSearch();
            rebuildDisplay();
            return;
        }
        let refusal = "";
        if (target.action === "run") {
            runAction(target.id);
            return;
        }
        if (target.action === "shortcut" || target.action === "plugin") {
            const reply = shell === null ? "refused: shell=none" : shell.shortcut.activate(target.shortcut, target.item);
            if (reply === "ok") {
                closeRoute();
                return;
            }
            console.error("launcher: shortcut " + target.shortcut + " " + reply);
            refusal = MenuModel.actionErrorText(reply);
        }
        openMenu(target.action === "open" ? target.menu : "root", query, refusal);
    }

    function openMenu(menu, query, refusal) {
        mode = "menu";
        request = null;
        resetState();
        notice = refusal;
        activeMenu = menu;
        navStack = [];
        cursorActive = true;
        show();
        if (menusReady) loadProvider(activeMenu);
        if (query) setFilter(query);
    }

    function closeRoute() {
        if (opened) dismiss();
        else Qt.callLater(hideSurface);
    }

    function openRequest(payload) {
        resetState();
        mode = payload.mode;
        prompt = payload.prompt;
        options = payload.options;
        request = { selectionFile: payload.selectionFile, doneFile: payload.doneFile };
        requestWidth = payload.width;
        requestMaxHeight = payload.maxHeight;
        activeMenu = "root";
        navStack = [];
        cursorActive = mode !== "input";
        show();
    }

    // Every open starts clean: no category tree, file search, open-with
    // list, flyout or notice from an earlier one.
    function resetState() {
        showCategories = false;
        openWithTarget = null;
        openWithApps = [];
        notice = "";
        filterText = "";
        selectedIndex = 0;
        fileSearch.clear();
        fileFlyout.dismiss();
        cursorPlate.disarm();
    }

    function show() {
        navReset = true;
        navDirection = 0;
        const reopened = card.closing;
        opened = true;
        if (reopened) {
            cardExit.stop();
            card.closing = false;
        }
        if (!card.entered || reopened) card.enter();
        rebuildDisplay();
        Qt.callLater(() => field.forceActiveFocus());
    }

    function setFilter(next) {
        freezeCardTop();
        filterText = next;
        selectedIndex = 0;
        cursorActive = mode !== "input";
        notice = "";
        cursorPlate.disarm();
        openWithTarget = null;
        if (fileMode) fileSearch.request(fileMode, fileQuery.query);
        else if (fileSearch.mode) fileSearch.clear();
        if (menusReady && !requestMode && !fileMode && filterText.trim()) loadProvidersForSearch();
        rebuildDisplay();
    }

    function setActiveMenu(id, forward, fromPointer) {
        navReset = true;
        navDirection = forward ? 1 : -1;
        freezeCardTop();
        if (!items[id]) id = "root";
        if (forward && id !== activeMenu) navStack = navStack.concat([activeMenu]);
        activeMenu = id;
        filterText = "";
        selectedIndex = 0;
        cursorActive = true;
        notice = "";
        if (fromPointer) cursorPlate.arm();
        else cursorPlate.disarm();
        // A provider's list may have changed since it last opened.
        if (items[id] && items[id].provider) {
            const loaded = Object.assign({}, providersLoaded);
            delete loaded[id];
            providersLoaded = loaded;
        }
        rebuildDisplay();
        loadProvider(id);
    }

    function goBack() {
        if (activeMenu === "root") return false;
        if (navStack.length > 0) {
            const previous = navStack[navStack.length - 1];
            navStack = navStack.slice(0, -1);
            setActiveMenu(previous, false);
            return true;
        }
        const active = items[activeMenu];
        setActiveMenu(active && active.parent ? active.parent : "root", false);
        return true;
    }

    function toggleCategories() {
        showCategories = !showCategories;
        navDirection = 0;
        selectedIndex = 0;
        cursorPlate.disarm();
        rebuildDisplay();
    }

    // ------------------------------------------------------------ actions

    function runArgv(argv) {
        const reply = shell === null ? "refused: shell=none" : shell.run.detached(argv);
        if (reply !== "ok") console.error("launcher: run " + JSON.stringify(argv) + " " + reply);
        return reply;
    }

    function actionFailed(reason) {
        console.error("launcher: action " + reason);
        if (!opened) openRoute("root", "");
        notice = MenuModel.actionErrorText(reason);
        rebuildDisplay();
    }

    function runAction(id) {
        const entry = items[id];
        if (!MenuModel.isDescendantOf(items, id, "system")) {
            if (runArgv(entry.run) === "ok") closeRoute();
            return;
        }
        if (actionProc.running) {
            actionFailed("refused: reason=busy");
            return;
        }
        actionProc.completion = null;
        actionProc.command = entry.run;
        actionProc.running = true;
    }

    // A managed Process ends with this overlay, so keep it until the System
    // request ends. In 0.3.1 runningChanged also reports FailedToStart,
    // which has no exited signal; waitForEnd settles stderr before it.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
    Process {
        id: actionProc
        property var completion: null
        stderr: StdioCollector { id: actionErr; waitForEnd: true }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            if (completion !== null && completion.code === 0 && completion.status === 0) root.closeRoute();
            else root.actionFailed("argv=" + JSON.stringify(command) + " exit=" + JSON.stringify(completion) + " stderr=" + JSON.stringify(actionErr.text.trim()));
        }
    }

    // A listed TUI by key. The launcher closes on the core's shown answer;
    // any other answer is logged and stays in the list as a notice.
    function openTui(key) {
        const reply = shell === null ? "refused: shell=none" : shell.tui.open(key);
        if (reply === "ok") {
            dismiss();
            return;
        }
        console.error("launcher: tui " + key + " " + reply);
        notice = MenuModel.actionErrorText(reply);
        rebuildDisplay();
    }

    // A plugin's row: its global through the shortcut capability, which
    // runs only a listed row's registered shortcut. The launcher closes on
    // `ok`; a refusal is logged and stays in the list as a notice.
    function activateShortcut(key, item) {
        const reply = shell === null ? "refused: shell=none" : shell.shortcut.activate(key, item);
        if (reply === "ok") {
            dismiss();
            return;
        }
        console.error("launcher: shortcut " + key + " " + reply);
        notice = MenuModel.actionErrorText(reply);
        rebuildDisplay();
    }

    function launchApp(appId) {
        const entry = DesktopEntries.byId(appId);
        if (entry === null) {
            notice = "This app is no longer installed. Open another app.";
            rebuildDisplay();
            return;
        }
        if (runArgv(DesktopLaunch.entry(entry)) === "ok") dismiss();
    }

    function activateIndex(index, fromPointer) {
        if (index < 0 || index >= displayModel.count) {
            if (mode === "input") finishAndDismiss(filterText);
            return;
        }
        const row = displayModel.get(index);
        switch (row.kind) {
        case "option":
            finishAndDismiss(MenuModel.selectionOf(row));
            return;
        case "file":
        case "folder":
            if (runArgv(DesktopLaunch.open(row.path)) === "ok") dismiss();
            return;
        case "openwith":
            runOpenWith(row.target, row.path);
            return;
        case "menu":
        case "link":
            setActiveMenu(row.target || row.itemId, true, fromPointer);
            return;
        case "app":
            launchApp(items[row.itemId].appId);
            return;
        case "action":
            runAction(row.itemId);
            return;
        case "tui":
            openTui(items[row.itemId].tuiKey);
            return;
        case "shortcut":
            activateShortcut(items[row.itemId].shortcut, undefined);
            return;
        case "plugin":
            activateShortcut(items[row.itemId].shortcut, items[row.itemId].item);
            return;
        case "theme":
            applyTheme(items[row.itemId].theme);
            return;
        case "unavailable":
        case "notice":
            const reference = PageReference.parse(row.detail);
            if (reference.page !== "") shell.surfaces.openPage(reference.page, reference.tab);
            else caret.nudge();
            return;
        }
        console.error("launcher: row kind " + row.kind + " has no action");
    }

    function applyTheme(name) {
        if (shell === null || shell.theme === undefined) return;
        const reply = shell.theme.apply(name, result => {
            if (!MenuModel.applySucceeded(result)) console.error("launcher: theme " + name + " " + JSON.stringify(result));
        });
        if (reply === "ok") dismiss();
        else {
            notice = MenuModel.actionErrorText(reply);
            rebuildDisplay();
        }
    }

    // The package Remove picker opens with no arguments, so nothing can hand
    // it the package of one application. Delete points at that picker instead
    // of removing anything.
    function requestRemove() {
        if (!cursorActive || selectedIndex < 0 || selectedIndex >= displayModel.count) return;
        if (displayModel.get(selectedIndex).kind !== "app") return;
        notice = "Open Remove packages to choose what to remove.";
        rebuildDisplay();
    }

    // ------------------------------------------------------------ pickers

    function finishAndDismiss(selection) {
        finishRequest(selection);
        dismiss();
    }

    // Answer a waiting picker once: its selection, then `ok` in the done
    // file, or `cancel` alone. A selection write that fails says `error` in
    // the done file, and is logged. The selection is written here, while
    // the launcher is alive to pick; the done file is written by a detached
    // process through the run capability, since a cancel also comes from
    // close() as the host destroys the launcher, and it is renamed into
    // place, so a waiter never reads half of it.
    function finishRequest(selection) {
        if (request === null) return;
        const answer = request;
        request = null;
        let status = selection === null ? "cancel" : "ok";
        if (selection !== null) {
            selectionWriter.failed = false;
            selectionWriter.path = answer.selectionFile;
            selectionWriter.setText(selection + "\n");
            if (selectionWriter.failed) status = "error";
        }
        runArgv(["sh", "-c", "printf '%s\\n' \"$1\" >\"$2.tmp\" && mv -f -- \"$2.tmp\" \"$2\"", "sh", status, answer.doneFile]);
    }

    FileView {
        id: selectionWriter
        property bool failed: false
        preload: false
        // SIGTERM ends the shell with no handler run, so a write left to
        // the worker thread would be lost with it.
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onSaveFailed: error => {
            failed = true;
            console.error("launcher: selection write failed: file=" + path + " error=" + error);
        }
    }


    // ------------------------------------------------------------ files

    FileSearch {
        id: fileSearch
        look: root.look
        onResultsChanged: if (root.opened && root.fileMode && !root.openWithTarget) root.rebuildDisplay()
        onErrorChanged: if (root.opened && root.fileMode) root.rebuildDisplay()
    }

    function row(itemId, kind, icon, appIcon, label, target, detail, path) {
        return { itemId: itemId, kind: kind, icon: icon, appIcon: appIcon, label: label, target: target, detail: detail, path: path, childCount: 0, score: 0, section: "" };
    }

    function fileRows() {
        const rows = [];
        if (openWithTarget) {
            for (const app of openWithApps)
                rows.push(row("with:" + app.desktopFile, "openwith", "", app.icon, app.name, app.desktopFile, app.isDefault ? "Default" : "", openWithTarget.path));
            rows.push(row("with:reveal", "openwith", "folder-open", "", "Show in folder", "reveal", "", openWithTarget.path));
            rows.push(row("with:copy", "openwith", "copy", "", "Copy path", "copy", "", openWithTarget.path));
            return rows;
        }
        if (fileSearch.error) rows.push(row("notice.files", "notice", "info", "", "File search unavailable", "", fileSearch.error, ""));
        for (const hit of fileSearch.results)
            rows.push(row("file:" + hit.path, fileMode === "d" ? "folder" : "file", "", fileSearch.iconFor(hit.mime), hit.name, "", hit.dir, hit.path));
        return rows;
    }

    function showOpenWith(path, name) {
        Ui.KeyNavLogic.returnFocus(field);
        fileFlyout.dismiss();
        openWithTarget = { path: path, name: name };
        openWithApps = [];
        navReset = true;
        navDirection = 1;
        fileSearch.loadApps(path, apps => {
            if (!root.openWithTarget || root.openWithTarget.path !== path) return;
            root.openWithApps = apps;
            root.navReset = true;
            root.rebuildDisplay();
        });
        selectedIndex = 0;
        rebuildDisplay();
    }

    function leaveOpenWith() {
        openWithTarget = null;
        navReset = true;
        navDirection = -1;
        selectedIndex = 0;
        rebuildDisplay();
    }

    function runOpenWith(action, path) {
        let argv;
        if (action === "reveal") argv = DesktopLaunch.open(path.substring(0, path.lastIndexOf("/")) || "/");
        else if (action === "copy") argv = ["wl-copy", "--", path];
        else argv = ["gio", "launch", action, path];
        if (runArgv(argv) === "ok") dismiss();
    }

    // The right-click flyout for a file row, at a point in the card's parent.
    function openFileFlyout(path, name, px, py) {
        if (openWithTarget) leaveOpenWith();
        fileFlyout.targetPath = path;
        fileFlyout.items = [];
        fileFlyout.openAt(px, py);
        fileSearch.loadApps(path, apps => {
            if (fileFlyout.targetPath !== path) return;
            const entries = apps.map(app => ({ id: "app:" + app.desktopFile, label: app.name, icon: app.icon, detail: app.isDefault ? "Default" : "" }));
            if (entries.length > 0) entries.push({ separator: true, id: "sep" });
            entries.push({ id: "reveal", label: "Show in folder", glyph: "folder-open" });
            entries.push({ id: "copy", label: "Copy path", glyph: "copy" });
            fileFlyout.items = entries;
        });
    }

    // ------------------------------------------------------------ rows

    ListModel { id: displayModel }

    // The list motion of qs.Ui, ListCursor and ListEntrance, at the
    // launcher's own timings and distances, in the shape of
    // `motion.list`: the curves are the launcher's, which D023 keeps its
    // own, so the theme reaches them through its motion scale alone.
    readonly property var listMotion: ({
        travel: bezierStep(look.motion.duration.medium1, look.motion.curve.emphasizedDecel),
        resize: bezierStep(look.motion.duration.medium1, look.motion.curve.standard),
        fade: bezierStep(look.motion.duration.short4, look.motion.curve.standard),
        enter: bezierStep(look.motion.duration.medium2, look.motion.curve.emphasizedDecel),
        stagger: look.motion.duration.stagger,
        staggerRows: look.row.staggerRows,
        rise: look.row.enterY
    })
    function bezierStep(duration, curve) {
        return { duration: duration, easing: Easing.BezierSpline, curve: Motion.bezier(curve) };
    }

    // Rows new since the last rebuild fade in, staggered; rows that stay
    // appear at once, so typing never flickers the list. A menu change
    // (`navReset`) treats every row as new and slides it in from the side it
    // came from (`navDirection`: 1 into a submenu, -1 back out).
    property var freshIds: ({})
    property int navDirection: 0
    property bool navReset: false
    property int layoutSerial: 0

    function displayedIds() {
        const ids = {};
        if (!navReset) for (let i = 0; i < displayModel.count; i++) ids[displayModel.get(i).itemId] = true;
        return ids;
    }

    function markFresh(previous, rows) {
        const fresh = {};
        for (const r of rows) {
            if (!previous[r.itemId]) fresh[r.itemId] = true;
        }
        freshIds = fresh;
        navReset = false;
        freshReset.restart();
    }

    // Qt ListModel moves retain delegates (Qt 6 ListModel.move). Keep a
    // staying row's delegate when a rebuild changes its place or data; on a
    // menu change (`reset`), clear and append so every row enters fresh.
    function reconcileRows(rows, reset) {
        if (reset) {
            displayModel.clear();
            for (const r of rows) displayModel.append(r);
            return;
        }
        const needed = Object.create(null);
        for (const r of rows) needed[r.itemId] = (needed[r.itemId] || 0) + 1;
        let pos = 0;
        while (pos < displayModel.count) {
            const id = displayModel.get(pos).itemId;
            if (needed[id] > 0) {
                needed[id] -= 1;
                pos += 1;
            } else {
                let end = pos + 1;
                while (end < displayModel.count && !(needed[displayModel.get(end).itemId] > 0)) end += 1;
                displayModel.remove(pos, end - pos);
            }
        }
        for (let i = 0; i < rows.length; i++) {
            const next = rows[i];
            let at = i;
            while (at < displayModel.count && displayModel.get(at).itemId !== next.itemId) at++;
            if (at === displayModel.count) displayModel.insert(i, next);
            else {
                if (at !== i) displayModel.move(at, i, 1);
                const current = displayModel.get(i);
                for (const role of Object.keys(next))
                    if (current[role] !== next[role]) displayModel.setProperty(i, role, next[role]);
            }
        }
    }

    Timer {
        id: freshReset
        interval: root.look.motion.freshReset
        onTriggered: {
            root.freshIds = ({});
            root.navDirection = 0;
        }
    }

    function noticeRows() {
        const rows = [];
        if (notice) rows.push(row("notice:now", "notice", "info", "", notice, "", "", ""));
        if (requestMode || fileMode || !(searching || showCategories || activeMenu !== "root")) return rows;
        for (const shown of MenuModel.menuNotices(menuErrors, mergeError))
            rows.push(row("notice:menu:" + shown.source, "notice", "info", "", shown.source === "user" ? "Your menu is unavailable" : "The VGS menu is unavailable", "", MenuModel.menuErrorText(shown.error, shown.source === "user" ? userPath : shippedPath), ""));
        return rows;
    }

    function rebuildDisplay() {
        cursorPlate.rebuilt();
        const previous = displayedIds();
        let rows = [];
        const active = items[activeMenu] ? activeMenu : "root";
        const query = filterText.trim();
        if (requestMode) rows = mode === "input" ? [] : MenuModel.optionRows(options, filterText);
        else if (!menusReady || !rowsLoaded) rows = [];
        else if (fileMode) rows = fileRows();
        else if (query) rows = MenuModel.searchRows(items, itemOrder, active, query, missing);
        else if (active !== "root" || showCategories) rows = MenuModel.menuRows(items, itemOrder, active, missing);
        if (!loadingMenu) rows = noticeRows().concat(rows);
        const reset = navReset;
        markFresh(previous, rows);
        reconcileRows(rows, reset);
        layoutSerial += 1;
        if (displayModel.count === 0) selectedIndex = 0;
        else if (selectedIndex >= displayModel.count) selectedIndex = displayModel.count - 1;
        else if (selectedIndex < 0) selectedIndex = 0;
        resultList.forceLayout();
        revealCursor();
        cursorPlate.rebuilt();
    }

    // Rows fold on whole rows: the cursor row stays flush with the edge it
    // moves toward.
    function revealCursor() {
        if (displayModel.count === 0) return;
        resultList.positionViewAtIndex(selectedIndex, ListView.Contain);
        const item = resultList.itemAtIndex(selectedIndex);
        if (!item) return;
        if (selectedIndex < displayModel.count - 1) {
            const maxY = Math.max(resultList.originY, resultList.originY + resultList.contentHeight - resultList.height);
            const overhang = item.y + item.height - (resultList.contentY + resultList.height);
            if (overhang > 0) resultList.contentY = Math.min(resultList.contentY + overhang, maxY);
        }
        if (selectedIndex > 0) {
            const underhang = resultList.contentY - item.y;
            if (underhang > 0) resultList.contentY = Math.max(resultList.contentY - underhang, resultList.originY);
        }
    }

    function pageRows() {
        const height = rowHeightFor(filterText ? "x" : "");
        return Math.max(1, Math.floor((resultList.height + look.row.spacing) / (height + look.row.spacing)));
    }

    // Hover moves the cursor only once the pointer has moved since the
    // list last changed under it, so a resting pointer steals nothing; the
    // list's ListCursor judges a motion.
    function selectFromPointer(index, item, mouse) {
        if (!cursorPlate.hoverTakes(item.mapToItem(null, mouse.x, mouse.y))) return;
        if (cursorPlate.hovered === null) pointerFrom = { index: selectedIndex, active: cursorActive };
        cursorPlate.hover(item);
        cursorActive = true;
        selectedIndex = index;
    }

    // A click chooses the row: leaving the list keeps it.
    function selectFromClick(index) {
        pointerFrom = { index: -1, active: false };
        cursorActive = true;
        selectedIndex = index;
    }

    function pointerLeft() {
        if (pointerFrom.index < 0 || pointerFrom.index >= displayModel.count) return;
        selectedIndex = pointerFrom.index;
        cursorActive = pointerFrom.active;
    }

    // ------------------------------------------------------------ geometry

    function rowHeightFor(detail) {
        if (requestMode) return detail ? look.row.detailHeight : look.row.height;
        return filterText ? look.row.detailHeight : look.row.height;
    }

    function availableRowsHeight() {
        const top = !requestMode ? centeredTop : (cardTop >= 0 ? cardTop : look.card.margin);
        const chrome = look.card.padding * 2 + look.header.height + look.card.gap;
        let available = height - top - look.card.margin - chrome;
        if (!requestMode) available = Math.min(available, Math.round(height * look.card.tallest) - chrome);
        if (requestMode && requestMaxHeight > 0) available = Math.min(available, requestMaxHeight);
        return available;
    }

    // Every row when they fit; otherwise the card ends on a whole row and
    // the scrollbar marks the overflow.
    function foldedHeight(totals, available) {
        if (totals.length === 0) return look.row.height;
        if (totals[totals.length - 1] <= available) return totals[totals.length - 1];
        let full = 0;
        while (full < totals.length && totals[full] <= available) full++;
        return full > 0 ? totals[full - 1] : Math.max(available, look.row.height);
    }

    function rowListHeight(serial) {
        if (mode === "input") return 0;
        if (loadingMenu) return Math.max(look.row.height, menuSpinner.implicitHeight);
        if (displayModel.count === 0) return searching && !requestMode ? look.row.height : 0;
        const totals = [];
        let total = 0;
        for (let i = 0; i < displayModel.count; i++) {
            if (i > 0) total += look.row.spacing;
            total += rowHeightFor(displayModel.get(i).detail);
            totals.push(total);
        }
        return foldedHeight(totals, availableRowsHeight());
    }

    readonly property bool loadingMenu: !requestMode && !menusReady
    readonly property int cardWidth: Math.min(requestMode ? requestWidth : look.card.width, width - 2 * look.card.margin)
    readonly property int visibleRowsHeight: rowListHeight(layoutSerial)
    readonly property int cardHeight: Math.min(look.card.padding * 2 + look.header.height + (visibleRowsHeight > 0 ? look.card.gap + visibleRowsHeight : 0), height - 2 * look.card.margin)
    // A picker's first keystroke freezes its top line, so it grows down
    // instead of re-centring; the launcher always sits on its fixed line.
    property int cardTop: -1
    readonly property int centeredTop: requestMode ? Math.max(look.card.margin, Math.round((height - cardHeight) / 2)) : Math.round(height * look.card.top)
    readonly property int effectiveCardTop: requestMode && cardTop >= 0 ? cardTop : centeredTop

    function freezeCardTop() {
        if (opened && cardTop < 0) cardTop = effectiveCardTop;
    }

    // ------------------------------------------------------------ drawing

    // The launcher latency probe reads the card and plate's glass branch.
    readonly property var hintBackgroundContext: ({ fill: card.effectiveFill, plate: look.highlight.plate, sheen: look.highlight.sheen })

    // A click outside the card closes it.
    // pointer-cursor-exempt: a press here is a click away from the card, not a control
    // keyboard-path: Escape closes the launcher when no search or user-opened submenu must close first
    MouseArea {
        anchors.fill: parent
        onClicked: root.cancel()
    }

    // The card's edge light turns to the accent while a search runs.
    Ui.GlassSurface {
        id: card
        surface: "launcher"
        lit: root.searching
        width: root.cardWidth
        height: Math.min(root.cardHeight, root.height - root.look.card.margin - root.effectiveCardTop)
        radius: Math.min(height / 2, root.look.card.radius)
        // Without glass the raised surface at its own corner, no rounder
        // than the card's shape, so Square draws square there too (D132).
        standard: ({ background: card.raised.background, border: card.raised.border, radius: Math.min(card.raised.radius, root.look.card.radius) })
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.effectiveCardTop + lift
        padding: root.look.card.padding
        transformOrigin: Item.Top
        opacity: 0
        property real lift: 0
        property bool entered: false
        property bool closing: false
        // Height animates only once the card is on screen, so it never
        // shrinks from an earlier size as it opens.
        property bool settled: false

        Behavior on height {
            enabled: card.settled
            Anim { duration: root.look.motion.duration.medium2; curve: root.look.motion.curve.standard }
        }

        // Start values live here rather than as `from:`, so a reopen during
        // the exit fade continues from where the card is.
        function enter() {
            entered = true;
            opacity = 0;
            scale = root.look.card.enterScale;
            lift = -root.look.card.lift;
            cardEntrance.restart();
            Qt.callLater(() => { card.settled = true; });
        }

        ParallelAnimation {
            id: cardEntrance
            Anim { target: card; property: "opacity"; to: 1; duration: root.look.motion.duration.short4; curve: root.look.motion.curve.standard }
            Anim { target: card; property: "scale"; to: 1; duration: root.look.motion.duration.medium4; curve: root.look.motion.curve.emphasizedDecel }
            Anim { target: card; property: "lift"; to: 0; duration: root.look.motion.duration.medium4; curve: root.look.motion.curve.emphasizedDecel }
        }

        ParallelAnimation {
            id: cardExit
            Anim { target: card; property: "opacity"; to: 0; duration: root.look.motion.duration.short3; curve: root.look.motion.curve.emphasizedAccel }
            Anim { target: card; property: "scale"; to: root.look.card.exitScale; duration: root.look.motion.duration.short3; curve: root.look.motion.curve.emphasizedAccel }
            onFinished: {
                if (!card.closing) return;
                card.closing = false;
                Qt.callLater(root.hideSurface);
            }
        }

        // pointer-cursor-exempt: it holds the presses on the card, so they never reach the click-away area
        // keyboard-path: the card itself has no action; the search field owns the launcher keys
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        Column {
            anchors.fill: parent
            anchors.margins: card.contentInset
            spacing: root.look.card.gap

            Item {
                width: parent.width
                height: root.look.header.height

                SearchGlyph {
                    id: searchGlyph
                    look: root.look
                    anchors.left: parent.left
                    anchors.leftMargin: root.look.header.glyphInset
                    y: headerText.y + headerReading.topForLeadingIcon(height, headerText.y)
                    opacity: root.searching ? root.look.search.active : root.look.search.idle
                    Behavior on opacity {
                        Anim { duration: root.look.motion.duration.short4; curve: root.look.motion.curve.standard }
                    }
                }

                // The placeholder and the open-with title, drawn while the
                // field shows no text.
                Text {
                    id: headerText
                    textFormat: Text.PlainText
                    anchors.left: field.left
                    anchors.right: field.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.openWithTarget ? "Open \u201c" + root.openWithTarget.name + "\u201d with\u2026"
                        : root.filterText ? "" : field.Accessible.name
                    color: root.look.text.foreground
                    opacity: root.filterText ? 1 : root.look.text.header.idle
                    font.family: root.look.font.family.sans
                    font.pixelSize: root.look.text.header.size
                    font.letterSpacing: root.look.text.header.letterSpacing
                    style: Text.Raised
                    styleColor: root.look.text.shadow
                    elide: Text.ElideLeft
                }

                // The header line's leading icon reading, which the glyph
                // takes its top from. It reads the header line, not the
                // query, so the glyph stays still while the user types; an
                // empty line reads as mixed case. It draws nothing, and its
                // font binding replaces Label's role font whole, as
                // ContextMenu.qml's entryReading does.
                Ui.Label {
                    id: headerReading
                    visible: false
                    text: headerText.text
                    font: headerText.font
                }

                // The search: Qt's own text input, so paste, copy, selection
                // and caret moves work as in any field. `filterText` stays the
                // one source the launcher reads. A user edit changes the text
                // inside the item and leaves this binding in place; only a
                // QML assignment would break it, and setText ignores an equal
                // value, so the launcher's own writes reach the field without
                // a loop (qquicktextinput.cpp, Qt 6.11.2). Qt pastes the
                // primary selection on a middle-button release where the
                // clipboard supports it, as zwp_primary_selection does.
                // focus-indicator: the launcher's caret and the ListCursor plate show the launcher focus
                TextInput {
                    id: field
                    anchors.left: searchGlyph.right
                    anchors.leftMargin: root.look.header.textGap
                    anchors.right: menuButton.visible ? menuButton.left : parent.right
                    anchors.rightMargin: root.look.header.textInset
                    anchors.verticalCenter: parent.verticalCenter
                    focus: true
                    clip: true
                    text: root.filterText
                    // Typing hides the placeholder, not the input's name.
                    Accessible.name: root.requestMode ? root.prompt : (root.spotlightRoot || !root.items[root.activeMenu] ? "Search" : (root.items[root.activeMenu].title || root.items[root.activeMenu].label))
                    // The open-with title replaces the query, which stays the search.
                    opacity: root.openWithTarget ? 0 : 1
                    color: root.look.text.foreground
                    selectionColor: root.look.caret.halo
                    selectedTextColor: root.look.text.foreground
                    font.family: root.look.font.family.sans
                    font.pixelSize: root.look.text.header.size
                    font.letterSpacing: root.look.text.header.letterSpacing
                    // The launcher draws its own Caret, so the field's stays empty.
                    cursorDelegate: Item {}
                    // Qt's TextInput sets no pointer shape of its own.
                    HoverHandler {
                        cursorShape: Qt.IBeamCursor
                    }

                    // Before the field, so the launcher's keys win; a key
                    // handleKey leaves goes on to the field.
                    Keys.priority: Keys.BeforeItem
                    Keys.onPressed: event => {
                        event.accepted = root.handleKey(event);
                    }
                    onTextEdited: {
                        root.setFilter(text);
                        caret.nudge();
                    }
                }

                Caret {
                    id: caret
                    look: root.look
                    height: Math.round(headerText.font.pixelSize * root.look.caret.height)
                    anchors.verticalCenter: parent.verticalCenter
                    x: root.openWithTarget ? headerText.x + Math.min(headerText.contentWidth, headerText.width) + root.look.caret.gap
                        : field.x + (root.filterText ? field.cursorRectangle.x + root.look.caret.gap : -root.look.caret.rest)
                    running: root.opened
                    lit: root.searching
                    Behavior on x {
                        Anim { duration: root.look.motion.duration.short2; curve: root.look.motion.curve.standard }
                    }
                }

                IconButton {
                    id: menuButton
                    look: root.look
                    label: "Categories"
                    visible: root.spotlightRoot
                    anchors.right: parent.right
                    anchors.rightMargin: root.look.header.buttonInset
                    anchors.verticalCenter: parent.verticalCenter
                    checked: root.showCategories
                    onClicked: root.toggleCategories()

                    MenuGlyph {
                        anchors.centerIn: parent
                        look: root.look
                        open: root.showCategories
                        color: menuButton.checked ? root.look.palette.accent : root.look.text.foreground
                        emphasis: menuButton.hovered || root.showCategories ? root.look.menuGlyph.active : root.look.menuGlyph.idle
                    }
                }

                // The hairline between the field and its results.
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.bottom
                    anchors.topMargin: card.contentInset
                    anchors.leftMargin: -root.look.card.padding
                    anchors.rightMargin: -root.look.card.padding
                    height: root.look.row.dividerWidth
                    color: root.look.row.divider
                    opacity: root.visibleRowsHeight > 0 ? 1 : 0
                    Behavior on opacity {
                        Anim { duration: root.look.motion.duration.short4; curve: root.look.motion.curve.standard }
                    }
                }
            }

            Item {
                width: parent.width
                height: root.visibleRowsHeight

                Ui.Spinner {
                    description: "Loading applications"
                    Ui.Tooltip { text: menuSpinner.description }
                    id: menuSpinner
                    objectName: "launcher-loading"
                    anchors.centerIn: parent
                    visible: root.opened && root.loadingMenu
                    size: root.look.spinner.size
                    color: root.look.spinner.color
                    trackColor: root.look.spinner.track
                    strokeWidth: root.look.spinner.stroke
                    duration: root.look.spinner.duration
                    Accessible.name: "Loading menu"
                }

                ListView {
                    id: resultList
                    // No picks during the exit fade.
                    enabled: root.opened
                    visible: !root.loadingMenu
                    anchors.fill: parent
                    model: displayModel
                    clip: true
                    spacing: root.look.row.spacing
                    boundsBehavior: Flickable.StopAtBounds
                    acceptedButtons: Qt.NoButton
                    Ui.TouchpadScroll { view: resultList }

                    // One plate glides between rows: the list motion of
                    // qs.Ui at the launcher's own timings, drawn as its own
                    // glass plate. It snaps rather than glides when the list
                    // was rebuilt or the cursor jumped.
                    Ui.ListCursor {
                        id: cursorPlate
                        parent: resultList.contentItem
                        motion: root.listMotion
                        background: Highlight { look: root.look }
                        // A rebuild destroys the row under the plate; the
                        // plate stays for the row that takes the cursor next.
                        shown: root.cursorActive && displayModel.count > 0
                        onPointerLeft: root.pointerLeft()
                    }

                    delegate: LauncherRow {
                        look: root.look
                        listMotion: root.listMotion
                        launcher: root
                        plate: cursorPlate
                        width: ListView.view.width
                    }
                }

                Text {
                    anchors.fill: parent
                    visible: !root.loadingMenu && root.searching && displayModel.count === 0 && !(root.fileMode && fileSearch.busy) && !root.openWithTarget && !root.requestMode
                    textFormat: Text.PlainText
                    text: "No results"
                    color: root.look.text.detail.color
                    font.family: root.look.font.family.sans
                    font.pixelSize: root.look.text.empty.size
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                // A slim scrollbar that widens under the pointer and drags.
                Ui.SlimScrollBar {
                    id: scrollbar
                    flickable: resultList
                    anchors.right: parent.right
                    anchors.rightMargin: -root.look.scrollbar.width
                    width: root.look.scrollbar.width
                    thin: root.look.scrollbar.thin
                    wide: root.look.scrollbar.wide
                    minLength: root.look.scrollbar.minHeight
                    color: root.look.text.foreground
                    radius: root.look.radius.shaped
                    idleOpacity: root.look.scrollbar.idle
                    movingOpacity: root.look.scrollbar.moving
                    activeOpacity: root.look.scrollbar.active
                    widthStep: root.bezierStep(root.look.motion.duration.short4, root.look.motion.curve.standard)
                    opacityStep: root.bezierStep(root.look.motion.duration.medium2, root.look.motion.curve.standard)
                }
            }
        }
    }

    ContextMenu {
        id: fileFlyout
        look: root.look
        motion: root.listMotion
        property string targetPath: ""
        function dismiss() {
            targetPath = "";
            close();
        }
        onTriggered: id => {
            const path = targetPath;
            if (id === "reveal" || id === "copy") root.runOpenWith(id, path);
            else if (id.indexOf("app:") === 0) root.runOpenWith(id.substring(4), path);
        }
    }

    // ------------------------------------------------------------ keys

    Ui.KeyNav {
        id: listNav
        count: displayModel.count
        currentIndex: root.selectedIndex
        wrap: true
        // While the field shows text, Home, End and Delete edit it.
        textEntry: root.filterText !== "" && !root.openWithTarget
        spaceActivates: false
        pageSize: root.pageRows()
        cursor: cursorPlate
        onMoved: index => {
            root.cursorActive = true;
            root.selectedIndex = index;
            root.revealCursor();
        }
        onActivated: index => root.activateIndex(index)
        onMenuRequested: index => root.openSelectedFileFlyout()
        onRemoved: index => root.requestRemove()
    }

    function activateMenuLike(index) {
        if (index < 0 || index >= displayModel.count) return false;
        const row = displayModel.get(index);
        if (row.kind === "menu" || row.kind === "link" || row.kind === "openwith") {
            activateIndex(index);
            return true;
        }
        return false;
    }

    function selectedFileRow() {
        if (!cursorActive || selectedIndex < 0 || selectedIndex >= displayModel.count) return null;
        const row = displayModel.get(selectedIndex);
        return row.kind === "file" || row.kind === "folder" ? row : null;
    }

    function openSelectedFileFlyout() {
        const row = selectedFileRow();
        if (row === null) return false;
        const item = resultList.itemAtIndex(selectedIndex);
        if (!item) return false;
        const at = item.mapToItem(root, item.width - root.look.flyout.margin, item.height);
        openFileFlyout(row.path, row.label, at.x, at.y);
        return true;
    }

    function navigate(direction) {
        switch (direction) {
        case "up":
            listNav.moveBy(-1);
            return;
        case "down":
            listNav.moveBy(1);
            return;
        case "left":
            if (openWithTarget) leaveOpenWith();
            else if (!filterText) goBack();
            return;
        case "right":
            if (cursorActive && displayModel.count > 0) activateMenuLike(selectedIndex);
            return;
        default:
            throw new Error("launcher: direction=" + direction);
        }
    }

    // One key press, answered true when the launcher took it.
    function handleKey(event) {
        const key = event.key;
        const plain = event.modifiers === Qt.NoModifier;
        const enter = key === Qt.Key_Return || key === Qt.Key_Enter;
        if (fileFlyout.opened) return fileFlyout.handleKey(event);
        if (openWithTarget && (key === Qt.Key_Escape || key === Qt.Key_Left || (key === Qt.Key_Backspace && plain))) {
            leaveOpenWith();
            return true;
        }
        if (enter && (event.modifiers & Qt.ShiftModifier) && fileMode && !openWithTarget && cursorActive && displayModel.count > 0) {
            const pick = displayModel.get(selectedIndex);
            if (pick.kind === "file" || pick.kind === "folder") showOpenWith(pick.path, pick.label);
            return true;
        }
        if (key === Qt.Key_B && event.modifiers === Qt.ControlModifier && !requestMode) {
            if (spotlightRoot) toggleCategories();
            return true;
        }
        if (key === Qt.Key_Escape) {
            if (filterText) setFilter("");
            else if (navStack.length > 0) goBack();
            else cancel();
            return true;
        }
        if (filterText && ((key === Qt.Key_Backspace && event.modifiers === Qt.ControlModifier) || (key === Qt.Key_W && event.modifiers === Qt.ControlModifier))) {
            setFilter(MenuModel.dropWord(filterText));
            caret.nudge();
            return true;
        }
        if (key === Qt.Key_U && event.modifiers === Qt.ControlModifier) {
            setFilter("");
            return true;
        }
        if ((key === Qt.Key_Backspace || key === Qt.Key_Left) && !filterText) {
            goBack();
            return true;
        }
        // Right moves the field's caret until it reaches the end of the text.
        if (key === Qt.Key_Right && plain && (openWithTarget || field.cursorPosition === field.length)) {
            if (cursorActive && displayModel.count > 0) activateMenuLike(selectedIndex);
            if (displayModel.count > 0) cursorActive = true;
            return true;
        }
        if (listNav.handle(event)) return true;
        if (enter) {
            if (mode === "input") finishAndDismiss(filterText);
            else if (requestMode) {
                if (displayModel.count > 0) activateIndex(cursorActive ? selectedIndex : 0);
            } else if (cursorActive) activateIndex(selectedIndex);
            else if (displayModel.count > 0) cursorActive = true;
            return true;
        }
        // Text, paste, copy, selection and caret keys go to the field.
        return false;
    }
}
