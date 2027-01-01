pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import "PluginLogic.js" as Logic
import "ConfigLogic.js" as ConfigLogic
import "Lifetime.js" as Lifetime

// Every live plugin instance. Builds each instance the hosts ask for from
// the Registry's manifests, mounts bar widgets into the active bar's
// sections, keeps every live instance's settings current, releases what
// an instance registered when it goes, owns enable, disable and a
// widget's placement, and answers the readbacks the validation rows use.
// Hosts call the slot API; they never build a plugin or assign a plugin
// property themselves.
Singleton {
    id: root

    // Hosts by kind, registered on completion. summon/hide/toggle route here.
    property var hosts: Object.create(null)
    property var paneHost: null

    // Every instance on a surface, keyed by a host-supplied key, for the
    // IPC introspection the smoke reads. A row is { id, kind, origin,
    // instance, capabilities, settingsKey, providers, lifetime, screen }:
    // `origin` is "core" for an instance the core built and
    // "plugin" for an item a plugin drew itself and registered through its
    // `builtins` capability; `kind` is the built instance's kind, or the
    // registering instance's kind for a registered item; `settingsKey` is
    // the JSON of the settings the instance holds, `providers` the
    // capability providers made for it, and `lifetime` owns its pending
    // releases.
    property var built: Object.create(null)
    // The catalog's service slot. Non-service records do not publish here.
    property var builtServices: []
    // Per bar instance, the widgets the core mounted in each of its
    // sections, keyed by the bar's host key: { row, sections: { <section>:
    // { entries, placed } } }, `entries` one { revision, locator, origin,
    // widget } per wanted layout entry, in order, `widget` null where the
    // build failed. Not a binding input; read and replaced only by the
    // reconciler.
    property var mounts: Object.create(null)
    // Entry URLs the engine compiled in this process. A compiled URL is
    // served from the engine cache after the core changes; a first build is
    // refused because it would compile changed core files from disk.
    property var compiledUrls: Object.create(null)
    // JSON [hostKey, kind, id] -> { id, kind, revision, screenName, error }:
    // the source revision whose build failed at that address and why,
    // settings change cannot repair code. The plugin manager lists `error`.
    // A source change or screen removal expires the record. Stored screen
    // names survive the destruction of the screen objects they identify.
    property var failedBuilds: Object.create(null)
    // Null, or the bar-widget drag the press holds on one bar host.
    // `point` is the drag's last pointer point and `edge` the end of its
    // section's shown widgets that point stands past (barDragEdge).
    property var barDrag: null
    // The focus grab that holds a bar widget's press, or null. It ends
    // with the press, or with the remove question that release opened, not
    // with the drag, and dies with the widget.
    property QtObject barPressGrab: null

    // Startup-only work stays separate from plugin instances and never
    // holds a host's build. The queue owns each immutable scan snapshot.
    property bool migrationsStarted: false
    property var migrationQueue: []
    property var migration: null

    function startMigrations() {
        if (migrationsStarted || !Config.ready || !Registry.scanned) return;
        migrationsStarted = true;
        migrationQueue = Object.keys(Registry.manifests).sort().filter(id => {
            const manifest = Registry.manifests[id];
            return manifest.__migrate && Registry.sourceOf(manifest) === "bundled" && !Registry.isEnabled(id);
        }).map(id => {
            const manifest = Registry.manifests[id];
            return { id: id, revision: manifest.__revision, loadUrl: manifest.__loadUrl };
        });
        runMigration();
    }

    function runMigration() {
        if (migration !== null) return;
        // A user can enable a later entry while an earlier hook waits.
        // Its service owns migration once enabled, so drop that attempt.
        while (migrationQueue.length > 0 && Registry.isEnabled(migrationQueue[0].id))
            migrationQueue = migrationQueue.slice(1);
        if (migrationQueue.length === 0) return;
        migration = migrationQueue[0];
        migrationQueue = migrationQueue.slice(1);
        migrationProcess.completion = null;
        migrationProcess.timedOut = false;
        migrationProcess.command = [decodeURIComponent(migration.loadUrl.replace(/^file:\/\//, "")) + "/migrate", "disabled"];
        migrationProcess.running = true;
    }

    Process {
        id: migrationProcess
        property var completion: null
        property bool timedOut: false
        // Quickshell 0.3.1 Process: null parsers close both output channels;
        // hook output can contain secrets and must never reach the log.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
        stdout: null
        stderr: null
        // Process::onFinished emits exited before runningChanged;
        // onErrorOccurred(FailedToStart) emits only runningChanged.
        // v0.3.1/src/io/process.cpp is the source for this ordering.
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onStarted: migrationDeadline.start()
        onRunningChanged: {
            if (running || root.migration === null) return;
            migrationDeadline.stop();
            const failure = timedOut ? "timeout" : completion === null ? "start-failed"
                : completion.code !== 0 || completion.status !== 0 ? "exit-failed" : "";
            if (failure !== "") console.error("plugins: migration id=" + root.migration.id + " failure=" + failure);
            root.migration = null;
            Qt.callLater(root.runMigration);
        }
    }

    Timer {
        id: migrationDeadline
        // Runner child-wait bounds (VGS-1841): moveKeyringItems covers
        // CREDENTIAL_PARTS + OLD_ACCOUNTS, nine accounts; moveKeyringItem
        // has six 10 s probes/searches plus 30 s store and clear: 1080 s.
        // stopDisabledUnits: eight 10 s calls, 80 s. writeInstall and old
        // unit removal: three 10 s calls, 30 s. withStateLock: 30 s.
        // Total 1220 s. Add one lock period (30 s) for local overhead;
        // the margin is policy, not a measured duration.
        interval: (1220 + 30) * 1000
        onTriggered: {
            migrationProcess.timedOut = true;
            // Process.signal targets this owned child only. Quickshell
            // also kills its owned Process on teardown (0.3.1 reference).
            migrationProcess.signal(9);
        }
    }

    // The source revisions of every instance the core built, which a scan
    // keeps on disk while the instance lives.
    function liveRevisions() {
        const out = Object.create(null);
        for (const hostKey of Object.keys(built))
            for (const row of built[hostKey])
                if (row.origin === "core") out[row.revision] = true;
        for (const queued of migrationQueue) out[queued.revision] = true;
        if (migration !== null) out[migration.revision] = true;
        return Object.keys(out);
    }

    // Every change reaches every live instance through one reconcile: a
    // configuration change at once; a settled lending change at once; a
    // registry change after the slots keyed on it have moved, having first
    // dropped the failure memory of plugins that are gone or changed.
    Connections {
        target: Config
        function onEffectiveChanged() { root.reconcile(); }
        function onReadyChanged() { Qt.callLater(root.giveFirstPresence); Qt.callLater(root.startMigrations); }
    }
    Connections {
        target: Registry
        function onLendingChanged() { root.reconcile(); }
        function onChanged() {
            root.pruneFailures();
            Qt.callLater(root.reconcile);
            Qt.callLater(root.giveFirstPresence);
        }
    }
    Connections {
        target: Capabilities.keyCapture
        function onEndedChanged() {
            const ended = Capabilities.keyCapture.ended;
            // Escape and compositor exits end the capture while the pointer
            // is still held, so the later release must not drop the widget.
            if (root.barDrag !== null && ended.item === root.barDrag.item && ended.reason !== "commit")
                root.cancelBarDrag();
        }
    }
    // Place every widget that has no presence yet (PluginLogic.firstPresence)
    // in one user-file write: after a scan that changed the plugin set and
    // when the configuration turns ready, so a plugin shows in the bar when
    // it is installed or first discovered. The write names each placed
    // widget, so the next call finds nothing to do. A refused write is
    // logged and the next scan tries again.
    function giveFirstPresence() {
        if (!Config.ready || !Registry.scanned) return;
        const named = Logic.firstPresence(Registry.manifests, Config.effective);
        if (named.length === 0) return;
        const written = Config.writeUser(Logic.withFirstPresence(Config.user, Registry.manifests, Config.effective));
        if (written === "ok") console.info("plugins: first presence placed=" + named.join(","));
        else console.error("plugins: first presence not written: " + written);
    }
    Connections {
        target: Quickshell
        function onScreensChanged() { root.pruneFailures(); }
    }

    function pruneFailures() {
        const manifests = Registry.manifests;
        const screens = Quickshell.screens.map(screen => screen.name);
        const failures = Object.create(null);
        for (const key of Object.keys(failedBuilds)) {
            const failure = failedBuilds[key];
            if (Logic.hasOwn(manifests, failure.id) && manifests[failure.id].__revision === failure.revision
                && (failure.screenName === null || screens.indexOf(failure.screenName) !== -1))
                failures[key] = failure;
        }
        failedBuilds = failures;
    }

    // The scoped object a plugin receives as `shell`: its manifest, its
    // settings, and the providers made for this instance, one per capability
    // its manifest gives the instance's kind. Nothing else on it. A settings
    // change hands over a new object holding the same providers.
    function facadeFor(manifest, settings, providers) {
        const facade = { manifest: manifest, settings: settings };
        for (const name of Object.keys(providers))
            facade[name] = providers[name];
        return facade;
    }

    // Build one plugin entry point under `parent` and hand it its own
    // facade. `context` holds host-owned properties the instance receives
    // by name (a bar's `screen`); `screen` is the screen the instance draws
    // on, which its `screens` capability reports, null for a kind with no
    // screen. Properties are assigned after creation, never as initial
    // properties, which cross a QVariant conversion that drops functions and
    // turns nested lists into non-Array sequences. Returns the attempt's
    // built, refused or failed state. A failure in the plugin's
    // own code is remembered for this host, kind and id; a refusal on
    // enablement, lending or restart debt is not, since each can change
    // independently.
    function createInstance(id, kind, parent, hostKey, context, screen) {
        const manifest = Registry.manifests[id];
        if (manifest === undefined) { console.error("plugins: unknown: " + id); return { state: "refused" }; }
        const key = JSON.stringify([hostKey, kind, id]);
        if (failedRevision(hostKey, kind, id) === manifest.__revision) return { state: "failed" };
        const restart = restartRefusal(id, kind);
        if (restart !== "") {
            console.info("plugins: " + id + " " + kind + " not built: restart=owed");
            Notices.restartOwed();
            return { state: "refused" };
        }
        const result = attemptInstance(id, kind, parent, hostKey, context, screen);
        if (result.state === "failed")
            rememberFailure(key, id, kind, manifest.__revision, screen, result);
        return result;
    }

    // A plugin file the running engine has not compiled is not built against
    // a core that changed on disk after start; `vgshell restart` builds it
    // from the changed core.
    function restartRefusal(id, kind) {
        const url = Registry.entryUrl(id, kind);
        return Registry.coreChanged && url !== "" && !Logic.hasOwn(compiledUrls, url) ? "refused: restart=owed" : "";
    }

    function failedRevision(hostKey, kind, id) {
        const key = JSON.stringify([hostKey, kind, id]);
        return Logic.hasOwn(failedBuilds, key) ? failedBuilds[key].revision : null;
    }

    function rememberFailure(key, id, kind, revision, screen, failure) {
        const failures = Object.assign(Object.create(null), failedBuilds);
        failures[key] = { id: id, kind: kind, revision: revision, screenName: screen ? screen.name : null, error: failure.error };
        failedBuilds = failures;
    }

    // One build attempt: { state: "built", instance }, { state: "refused" }
    // when enablement or exclusive lending stands in the way, or
    // { state: "failed", error } when the plugin's manifest or code does,
    // `error` being the logged cause without the plugin's id.
    function attemptInstance(id, kind, parent, hostKey, context, screen) {
        const refused = { state: "refused" };
        const failed = error => {
            console.error("plugins: " + id + " " + error);
            return { state: "failed", error: error };
        };
        const enable = Registry.enableRefusal(id);
        if (enable !== "") { console.error("plugins: " + enable); return refused; }
        const url = Registry.entryUrl(id, kind);
        if (url === "") return failed("declares no " + kind + " entry point");
        const manifest = Registry.manifests[id];
        const lent = Logic.lendRefusal(Capabilities.exclusiveHolders(), manifest, Registry.sourceOf(manifest));
        if (lent !== "") { console.error("plugins: " + id + " " + lent); return refused; }
        const component = Qt.createComponent(url);
        if (component.status !== Component.Ready) return failed("failed to load: " + component.errorString());
        compiledUrls[url] = true;
        // No initial properties: that path drops functions and arrays, so
        // `shell` and the context are assigned once the object exists.
        const instance = component.createObject(parent);
        if (instance === null) return failed("created no object");
        if (!(instance instanceof Item)) {
            instance.destroy();
            return failed(kind + " not built: entry point must be an Item");
        }
        const settings = Logic.deliveredSettings(Config.effective, manifest).settings;
        const onScreen = screen !== undefined && screen !== null ? screen : null;
        const row = { id: id, kind: kind, origin: "core", revision: manifest.__revision, instance: instance, capabilities: Logic.instanceCapabilities(manifest, kind), settingsKey: JSON.stringify(settings), providers: {}, lifetime: Lifetime.create(e => console.error("plugins: " + id + " disposer failed: " + e.message)), screen: onScreen };
        try {
            row.providers = Capabilities.providersFor({ id: id, manifest: manifest, kind: kind, hostKey: hostKey, screen: onScreen, onDispose: row.lifetime.register, get active() { return row.lifetime.active; } });
        } catch (e) {
            row.lifetime.drain();
            instance.destroy();
            return failed("capabilities failed: " + e.message);
        }
        try {
            instance.shell = facadeFor(manifest, settings, row.providers);
            for (const key of Object.keys(context || {}))
                instance[key] = context[key];
            record(hostKey, row);
            // A configure write the instance makes while it takes `shell`
            // or its context publishes before the row is recorded, so the
            // reconcile it runs passes this row by; the refresh hands the
            // row what it missed. Recording first instead would let that
            // reconcile assign `shell` again from inside the instance's own
            // `shell` change, whose bindings Qt then keeps stale
            // (Config.publish states the fact).
            refreshRow(row);
            if (kind === "bar") mountBar(hostKey, row);
        } catch (e) {
            const error = failed(kind + " not built: " + e.message);
            if (kind === "bar" && Logic.hasOwn(mounts, hostKey) && mounts[hostKey].row === row) unmountBar(hostKey);
            if (Logic.hasOwn(built, hostKey) && built[hostKey].indexOf(row) !== -1) destroyBuilt(hostKey, instance);
            else {
                row.lifetime.drain();
                instance.destroy();
            }
            return error;
        }
        return { state: "built", instance: instance };
    }

    // A bar widget: built like any instance on its bar's screen, then given
    // the properties BarWidget declares. `frame` is what the shared
    // widget frame reads and calls: the plugin's name, its Settings page,
    // the keys in effect, whether hiding also turns the plugin off, the
    // unplace, the README link, the pane-shared Settings link, and drag hooks.
    // `locator` is { id, section, nth }: which layout entry with this id the
    // widget's drag moves. A widget that does not declare them is destroyed.
    function createWidget(id, parent, barRow, hostKey, locator, unplaced) {
        const result = createInstance(id, "bar-widget", parent, hostKey, null, barRow.screen);
        if (result.state !== "built") return null;
        const instance = result.instance;
        try {
            instance.bar = barRow.instance;
            instance.moduleName = id;
            instance.settings = instance.shell.settings;
            instance.unplaced = unplaced;
            instance.frame = unplaced ? null : widgetFrame(hostKey, id, locator, instance);
        } catch (e) {
            const error = "bar-widget not built: " + e.message;
            console.error("plugins: " + id + " " + error);
            destroyBuilt(hostKey, instance);
            rememberFailure(hostKey, "bar-widget", id, Registry.manifests[id].__revision, barRow.screen, error);
            return null;
        }
        return instance;
    }

    function widgetFrame(hostKey, id, locator, item) {
        return {
            describe: () => root.frameFacts(id, item),
            hide: () => root.setPlaced(id, false),
            openSettings: () => root.openSettingsPage(root.frameFacts(id, item).page),
            // The widget leaves a refused reference's words as words, so
            // the reply is logged here once, as capability `surfaces`'
            // openPage logs it. `done`, when given, is the open's end as
            // openReference hands it, dropped once the widget is gone. A
            // builtin's row has no lifetime of its own and leaves `built`
            // through its disposer while its bar lives, so the widget lives
            // while its row is recorded, for either origin.
            openPage: (page, tab, done) => {
                const widget = { get active() { return Logic.hasOwn(built, hostKey) && rowFor(hostKey, item) !== undefined; } };
                const reply = root.openReference(page, tab, Capabilities.tuis.guarded(widget, done, "frame=openPage"));
                if (!Reply.isOk(reply)) console.warn("plugins: " + id + " openPage " + reply);
                return reply;
            },
            openReadme: () => {
                const url = root.frameFacts(id, item).readme;
                return url === "" ? "refused: readme=none" : Capabilities.runDetached(DesktopLaunch.open(url));
            },
            holdPress: token => root.holdBarPress(hostKey, item, token),
            dragStart: (point, token) => root.dragStart(hostKey, id, locator, item, point, token),
            dragMove: (point, token) => {
                if (root.ownsDrag(item, token)) root.dragMove(hostKey, point);
            },
            dragEnd: (point, token, cancel) => root.dragEnd(hostKey, item, point, token, cancel),
            dragCancel: () => root.cancelRemoveAsk(item)
        };
    }
    // A drag takes the keys through the window-free key capture: making a
    // layer surface's keyboard interactivity exclusive ends a held press
    // (Hyprland v0.56.2 LayerSurface.cpp onCommit, releaseAllMouseButtons).
    Component { id: gapComponent; Item {} }
    // Hyprland v0.56.2 keeps a held press on the bar while the pointer is
    // outside it only when some surface holds the keyboard; on an empty
    // workspace it sends the bar the release and the leave at its edge
    // (InputManager.cpp mouseMoveUnified, Seat.cpp sendLeave; a
    // WAYLAND_DEBUG trace in the nested sandbox shows both). A grab of the
    // bar window keeps the pointer on the bar, so the drag reads the motion
    // and the release outside: Quickshell 0.3.1 HyprlandFocusGrab, a
    // hyprland_focus_grab_v1 object and no window. It lists the bar's own
    // window, which a reparent of the widget does not empty, and outlives
    // an Escape that cancels the drag, since a grab that ends while the
    // button is held on an empty workspace makes Hyprland release it. A
    // BarItem takes the hold on motion that crosses the old drag distance
    // inside the widget. Its preview waits until the pointer leaves the
    // widget. A popup's existing grab already holds such a press. A single
    // jump across the edge before the hold can still lose the press.
    // The grab hands the bar the keyboard, and with no window to return it
    // to Hyprland leaves it there after the grab ends (trace: no
    // wl_keyboard.leave). So the bar's interactivity is OnDemand from the
    // hold, which keeps the press (trace), until the grab ends,
    // and then None: a focused layer that drops from OnDemand to None loses
    // the keyboard (LayerSurface.cpp onCommit; trace: wl_keyboard.leave
    // right after). OnDemand alone also hands a layer under the pointer the
    // keyboard on its next motion unless input:follow_mouse is 3
    // (mouseMoveUnified), which keeps the press as well; the grab holds it
    // whatever follow_mouse says. After a release that asks to remove the
    // widget the object stays, `asking` and its grab held, until the
    // question closes: None at that release dismissed the question's popup
    // at once in the nested sandbox (placement.sh). The grab stays active
    // until the question's own popup grab replaces it (Hyprland v0.56.2
    // CSeatManager::setGrab ends the grab it replaces, which Quickshell
    // reads as `cleared`), so the keyboard goes from the bar to the
    // question. A grab that ends at the release hands the keyboard to the
    // window under the pointer (setGrab(nullptr), refocus under
    // follow_mouse 1), and Qt 6.12 closes every Qt::Popup, the question
    // among them, on the ApplicationDeactivate that loss sends
    // (QGuiApplication::event, closeAllPopups). With the grab ended there
    // and a window under the release point, the question closed 0 to 34 ms
    // after it opened, and rows/bar.sh found it closed after 9 to 10 of 20
    // drags of the rightmost widget and 19 of 20 of the launcher (nested
    // sandbox on cachy, 2026-10-19, two runs over b206ba82f).
    Component {
        id: pressGrabComponent
        HyprlandFocusGrab {
            id: grab
            property QtObject layer: null
            property QtObject owner: null
            property var token: null
            property bool asking: false
            property bool lost: false
            onCleared: {
                // A lock or another grab can end the press without sending
                // a release. The remove question owns its own handoff.
                if (root.barPressGrab !== grab || asking || token === null) return;
                lost = true;
                if (owner !== null) owner.cancelButtonPress(token);
                else root.endPressGrab();
            }
            function releaseLayer() {
                if (layer === null) return;
                const bar = layer;
                layer = null;
                bar.keyboardFocus = WlrKeyboardFocus.None;
                // Quickshell 0.3.1 WlrLayershell::onStateChanged schedules
                // polish. Request a frame for the surface commit even if
                // the bar has no other change to draw.
                const window = bar.contentItem.Window.window;
                if (window !== null) window.update();
            }
            Component.onDestruction: releaseLayer()
        }
    }

    function endPressGrab() {
        if (barPressGrab === null) return;
        const held = barPressGrab;
        barPressGrab = null;
        const notice = Logic.hasOwn(hosts, "notice") ? hosts.notice.dialog : null;
        if (notice !== null && !held.lost) {
            // The grab focuses the bar even with keyboardFocus None.
            // Hyprland 0.57.1 setGrab(nullptr) does not restore an Exclusive
            // layer, so hand this grab to the notice before releasing it.
            // The remove question's popup may already have cleared it.
            // Quickshell 0.3.1 commits windows synchronously before active=false
            // destroys the grab (focus_grab/qml.cpp setWindows, grab.cpp sync):
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Hyprland/HyprlandFocusGrab/
            held.windows = [notice.QsWindow.window];
            held.active = true;
        }
        held.active = false;
        // A returning press can open a popup in the same release. Qt
        // defers destroy(), so give up the bar's keyboard mode here.
        // Hyprland 0.57.2 LayerSurface::onCommit counts child popups
        // as focused when it applies the drop to None.
        held.releaseLayer();
        held.destroy();
    }

    function ownsPress(item, token) {
        return barPressGrab !== null && barPressGrab.owner === item && barPressGrab.token === token;
    }

    function ownsDrag(item, token) {
        return barDrag !== null && barDrag.item === item && barDrag.token === token;
    }

    // A visible notice owns Exclusive keyboard focus. Keep the pointer
    // grab, but make no bar keyboard-mode commit, including at teardown:
    // Hyprland 0.57.1 LayerSurface.cpp clears focus on a drop to None,
    // then refocusLastWindow refuses while an Exclusive layer exists.
    // https://github.com/hyprwm/Hyprland/blob/v0.57.1/src/desktop/view/LayerSurface.cpp
    function createPressGrab(window, item, token) {
        const layer = Logic.hasOwn(hosts, "notice") && hosts.notice.dialog !== null ? null : window.WlrLayershell;
        const grab = pressGrabComponent.createObject(item, { windows: [window], layer: layer, owner: item });
        // Qt 6.12.1 copies a JS object in createObject's initial property
        // map. A direct var assignment preserves this press's identity.
        grab.token = token;
        return grab;
    }

    function holdBarPress(hostKey, item, token) {
        if (barPressGrab !== null || !Logic.hasOwn(mounts, hostKey)) return;
        barPressGrab = createPressGrab(mounts[hostKey].row.instance.QsWindow.window, item, token);
        const layer = barPressGrab.layer;
        if (layer !== null) layer.keyboardFocus = WlrKeyboardFocus.OnDemand;
        barPressGrab.active = true;
    }

    function dragStart(hostKey, id, locator, item, point, token) {
        if (ownsDrag(item, token)) return;
        cancelBarDrag();
        const row = rowFor(hostKey, item);
        const mount = mounts[hostKey];
        const owner = row.origin === "plugin" ? mount.row : row;
        const ctx = { onDispose: cleanup => owner.lifetime.register(cleanup) };
        const bar = mount.row.instance;
        const origin = item.mapToItem(bar, 0, 0);
        const gap = gapComponent.createObject(bar, { width: item.width, height: item.height });
        if (!ownsPress(item, token)) {
            endPressGrab();
            barPressGrab = createPressGrab(bar.QsWindow.window, item, token);
        }
        const layer = barPressGrab.layer;
        if (layer !== null) layer.keyboardFocus = WlrKeyboardFocus.OnDemand;
        barPressGrab.active = true;
        barDrag = { hostKey: hostKey, id: id, item: item, gap: gap, token: token,
            from: Object.assign({ id: id }, locator), section: locator.section, before: null, index: 0,
            point: point, edge: 0 };
        // Visual parenting keeps the QObject and its pointer grab alive;
        // placement.sh reads that identity and holds the same press across it.
        // The widget stays where it stood, drawing nothing while its frame's
        // drag image follows the pointer (BarWidget).
        item.parent = bar;
        item.z = 1;
        // A new binding, not a write: a write through BarWidget's Behavior
        // on x leaves the slot binding positionBar gave, and a neighbour's
        // width change then writes the section's x onto a widget the bar
        // now holds (qmltestrunner, QtTest 6.12.0: an Item with Behavior on
        // x kept a Qt.binding past a write; one without it lost it).
        item.x = Qt.binding(() => origin.x);
        item.y = origin.y;
        Capabilities.keyCapture.begin(ctx, item, { anyWindow: true });
        dragMove(hostKey, point);
    }

    function barDragSectionGeometry(hostKey, section) {
        const mount = mounts[hostKey];
        const container = sectionContainer(mount.row, section);
        if (container === null) return { x: 0, width: 0, widgets: [] };
        const drawn = container.mapToItem(null, 0, 0);
        // A section its bar scrolls slides to the scroll a step asked for,
        // so its drawn x lags as a sliding neighbour's does. Its widgets
        // stand from the x it settles at (vgs-plugin references/api.md).
        const scrolled = typeof container.viewWidth === "number";
        const sectionPoint = scrolled ? container.parent.mapToItem(null, container.settledX, 0) : drawn;
        const placed = mount.sections[section].placed;
        const widgets = [];
        for (const entry of mount.sections[section].entries) {
            // A temporary mount has no saved locator to drop before. Its
            // prefix stays ahead of every saved widget and preview gap.
            if (entry.widget === null || entry.widget.unplaced || !barItemParticipates(entry.widget) || (barDrag !== null && entry.locator.id === barDrag.id && entry.locator.section === barDrag.from.section && entry.locator.nth === barDrag.from.nth))
                continue;
            // While a drag is on a neighbour slides to its place (BarWidget,
            // Behavior on x), so its drawn x lags the layout. The slot comes
            // from the place it settles at, whatever the slide has reached.
            const x = sectionPoint.x + restX(placed.slice(0, placed.indexOf(entry.widget)), container.spacing);
            widgets.push({ x: x, width: entry.widget.width, locator: entry.locator });
        }
        const geometry = { x: sectionPoint.x, width: container.width, widgets: widgets };
        // A section its bar scrolls names the box it draws in and the part
        // that shows whole widgets (vgs-plugin references/api.md).
        if (scrolled) {
            geometry.view = { x: drawn.x + container.viewX, width: container.viewWidth };
            geometry.shown = { x: drawn.x + container.shownX, width: container.shownWidth };
        }
        return geometry;
    }

    // The end of the widgets CONTAINER shows whole that bar-window X lies
    // past, while widgets lie hidden beyond that end: -1 for the start, 1
    // for the end, else 0. Only a section its bar scrolls hides widgets; at
    // an end that hides some, the part that shows whole widgets is narrower
    // than the box the section draws in.
    function barDragEdge(container, x) {
        if (typeof container.viewWidth !== "number") return 0;
        const start = container.mapToItem(null, container.shownX, 0).x;
        if (container.shownX > container.viewX + 0.5 && x < start) return -1;
        if (container.shownX + container.shownWidth < container.viewX + container.viewWidth - 0.5 && x >= start + container.shownWidth) return 1;
        return 0;
    }

    // A drag held past the widgets its section shows whole scrolls that
    // section one widget every Theme.bar.scroll.hold, through the section's
    // own `step`; the preview gap stands in that section. A held pointer
    // sends no motion (BarWidget's DragHandler calls dragMove on a
    // translation change alone), so each step picks the slot again from the
    // drag's last point. The binding stops the timer with the drag and at
    // the section's end.
    Timer {
        interval: Theme.bar.scroll.hold
        repeat: true
        running: root.barDrag !== null && root.barDrag.edge !== 0
        onTriggered: {
            const drag = root.barDrag;
            drag.gap.parent.step(drag.edge);
            root.dragMove(drag.hostKey, drag.point);
        }
    }

    // A section its bar scrolls shows ITEM, a drag's preview gap or the
    // widget it dropped, through the section's own `reveal`.
    function revealInSection(item) {
        const container = item.parent;
        if (container !== null && typeof container.reveal === "function") container.reveal(item);
    }

    // Outside the bar too the slot is the nearest one along the bar:
    // barDropTarget reads the pointer's x alone.
    function dragMove(hostKey, point) {
        if (barDrag === null || barDrag.hostKey !== hostKey || !Logic.hasOwn(mounts, hostKey)) return;
        const mount = mounts[hostKey];
        const sections = {};
        for (const section of ConfigLogic.SECTIONS)
            sections[section] = barDragSectionGeometry(hostKey, section);
        const target = Logic.barDropTarget(mount.row.instance.width, point.x, sections);
        const index = Logic.barDropIndex(Config.effective, target.section, target.before, barDrag.from, barDrag.id);
        const drag = barDrag;
        if (drag.gap.parent === mount.row.instance || drag.section !== target.section || drag.index !== index) {
            barDrag = Object.assign({}, drag, { section: target.section, before: target.before, index: index });
            positionBar(hostKey, barDrag);
            revealInSection(barDrag.gap);
        }
        // Read after the reveal, whose scroll can hide widgets at an end.
        barDrag = Object.assign({}, barDrag, { point: point, edge: barDragEdge(barDrag.gap.parent, point.x) });
    }

    // The release of a drag: "drop" writes the previewed slot, "ask" puts
    // the widget back in the slot the drag found it in, where the frame
    // asks whether to remove it, and "none" answers a release with no drag
    // on this bar. A release more than one bar height (Theme.bar.height)
    // outside the bar asks; a nearer one drops.
    function dragEnd(hostKey, item, point, token, cancel) {
        if (!ownsPress(item, token)) return "none";
        if (cancel || !ownsDrag(item, token) || !Logic.hasOwn(mounts, hostKey)) {
            if (ownsDrag(item, token)) cancelBarDrag();
            endPressGrab();
            return "none";
        }
        const drag = barDrag;
        Capabilities.keyCapture.end(drag.item, "commit");
        const bar = mounts[hostKey].row.instance;
        const outside = Math.max(0, -point.x, point.x - bar.width, -point.y, point.y - bar.height);
        // The press grab stays until the question closes (cancelRemoveAsk).
        if (outside > Theme.bar.height) {
            if (barPressGrab !== null) barPressGrab.asking = true;
            cancelBarDrag();
            revealInSection(drag.item);
            return "ask";
        }
        endPressGrab();
        // Keep the gap until the synchronous write publishes its order.
        // Reconcile then puts the held instance into that same place.
        barDrag = null;
        drag.gap.destroy();
        drag.item.z = 0;
        const reply = moveWidget(drag.id, drag.section, drag.index, drag.from);
        // An unchanged write publishes no order change. Restore the
        // canonical parents after either result, including that drop.
        positionBar(hostKey, null);
        revealInSection(drag.item);
        if (reply !== "ok") console.warn("plugins: move " + drag.id + " " + reply);
        return "drop";
    }

    // A closed remove question gives back the keyboard, leaving a new
    // drag's press alone. Withdrawing the saved frame also ends its press:
    // reconcileBar has canceled the drag, but retains the widget owner.
    function cancelRemoveAsk(item, frameWithdrawn = false) {
        if (barPressGrab !== null && barPressGrab.owner === item && (barPressGrab.asking || frameWithdrawn)) endPressGrab();
    }

    // What the widget frame's menu and Hide and Remove dialogs say about
    // entry `id`, read when one opens: { name, page, readme, keys, stops,
    // builtin, owner }, `page` the Settings page the menu can open, `readme`
    // the README page the menu can open, `keys` the keys
    // in effect of its bound shortcuts and `stops` true when hiding the
    // widget also turns the plugin off (PluginLogic.enablementRule
    // "widget"). A builtin has no independent settings or enablement; its
    // wrapper supplies its label, and `owner` names the plugin whose page
    // shows it again.
    function frameFacts(id, item) {
        const owner = widgetOwner(id);
        const m = owner === null ? Registry.manifests[id] : owner;
        const keys = [];
        if (owner === null)
            for (const row of Logic.bindRows(Config.effective, m, Capabilities.shortcutDescriptions))
                for (const key of row.keys) keys.push(key);
        return { name: owner === null ? m.name : item.Accessible.name, keys: keys,
            page: Registry.settingsPageOf("bar-widget", owner === null ? id : owner.id),
            readme: Registry.readmeOf(owner === null ? id : owner.id),
            stops: owner === null && Logic.enablementRule(m) === "widget", builtin: owner !== null, owner: m.name };
    }

    // Destroy an instance the core built. A bar's mounted widgets go first,
    // so a bar never outlives the core's record of what it shows.
    function destroyInstance(instance, hostKey) {
        if (instance === null || instance === undefined) return;
        if (Logic.hasOwn(mounts, hostKey) && mounts[hostKey].row.instance === instance) unmountBar(hostKey);
        destroyBuilt(hostKey, instance);
    }

    // Release everything one instance registered, newest first, then forget
    // and destroy it. A disposer that throws is logged and the rest still run.
    function destroyBuilt(hostKey, instance) {
        const row = Logic.hasOwn(built, hostKey) ? rowFor(hostKey, instance) : undefined;
        if (row === undefined) throw new Error("plugins: destroying an instance with no build record under " + hostKey);
        // destroy() deletes later, and a FirstView in the instance could
        // take a deferred step in that gap and register on the drained
        // lifetime. A hidden ancestor reads every descendant hidden, and a
        // FirstView steps only while shown.
        if (barPressGrab !== null && barPressGrab.owner === instance) {
            if (barDrag !== null && barDrag.item === instance) cancelBarDrag();
            endPressGrab();
        }
        if (instance instanceof Item) instance.visible = false;
        row.lifetime.drain();
        forget(hostKey, instance);
        instance.destroy();
    }

    function record(hostKey, row) {
        const next = Object.assign(Object.create(null), built);
        next[hostKey] = (next[hostKey] || []).concat([row]);
        built = next;
        if (hostKey === "service") builtServices = next[hostKey];
    }

    // Record a widget a plugin draws itself (a bar's clock) under the
    // plugin's host key as `<plugin id>/<name>`, origin `plugin` and the
    // registering instance's kind, so the build records list everything on
    // the surface. The core built none of it, so the build counter does not
    // move. Returns the disposer, which the plugin calls when the widget
    // goes and the core calls when the plugin's instance goes.
    function recordBuiltin(ctx, name, item) {
        Capabilities.checkName("builtin", name);
        const id = ctx.id + "/" + name;
        if (Logic.hasOwn(built, ctx.hostKey) && built[ctx.hostKey].some(r => r.id === id))
            throw new Error("refused: builtin=" + id + " held host=" + ctx.hostKey);
        record(ctx.hostKey, { id: id, kind: ctx.kind, origin: "plugin", instance: item, capabilities: [], settingsKey: "", providers: {}, lifetime: null, screen: ctx.screen });
        // Repeater registrations can complete after the bar's first mount.
        // Converge through its existing reconciler, only while that mount lives.
        Qt.callLater(() => { if (Logic.hasOwn(mounts, ctx.hostKey)) root.reconcileBar(ctx.hostKey); });
        return ctx.onDispose(() => root.forget(ctx.hostKey, item));
    }

    function forget(hostKey, instance) {
        if (!Logic.hasOwn(built, hostKey)) return;
        const next = Object.assign(Object.create(null), built);
        next[hostKey] = next[hostKey].filter(row => row.instance !== instance);
        if (next[hostKey].length === 0) delete next[hostKey];
        built = next;
        if (hostKey === "service") builtServices = next[hostKey] || [];
    }

    // The section containers a bar declares: `leftSection`, `centerSection`
    // and `rightSection`, each an Item the core parents widgets into. A bar
    // missing one is logged and that section shows nothing.
    function sectionContainer(row, section) {
        const container = row.instance[section + "Section"];
        if (container === null || container === undefined || typeof container !== "object") {
            console.error("plugins: bar " + row.id + " declares no " + section + "Section");
            return null;
        }
        return container;
    }

    function mountBar(hostKey, row) {
        const sections = {};
        for (const section of ConfigLogic.SECTIONS) sections[section] = { entries: [], placed: [] };
        const next = Object.assign(Object.create(null), mounts);
        next[hostKey] = { row: row, sections: sections };
        mounts = next;
        reconcileBar(hostKey);
    }

    function unmountBar(hostKey) {
        if (barDrag !== null && barDrag.hostKey === hostKey) cancelBarDrag();
        const mount = mounts[hostKey];
        for (const section of ConfigLogic.SECTIONS)
            for (const entry of mount.sections[section].entries)
                if (entry.widget !== null && entry.origin === "core") destroyBuilt(hostKey, entry.widget);
        const next = Object.assign(Object.create(null), mounts);
        delete next[hostKey];
        mounts = next;
    }

    // The section order changes visual parents, never widget lifetime.
    function reconcileBar(hostKey) {
        if (barDrag !== null && barDrag.hostKey === hostKey) cancelBarDrag();
        const mount = mounts[hostKey];
        const manifests = Registry.manifests;
        const names = barBuiltinNames(mount.row);
        const layout = Logic.effectiveLayout(Config.effective, manifests, Registry.defaultBarId, names);
        if (mount.row.instance.widgetLayout !== undefined)
            mount.row.instance.widgetLayout = layout;
        const holders = Capabilities.exclusiveHolders();
        const pool = ConfigLogic.SECTIONS.reduce((entries, section) => entries.concat(mount.sections[section].entries), []);
        for (const section of ConfigLogic.SECTIONS) {
            const wanted = layout[section].filter(e => !Logic.hasOwn(manifests, e.id) || Logic.lendRefusal(holders, manifests[e.id], Registry.sourceOf(manifests[e.id])) === "");
            const container = sectionContainer(mount.row, section);
            const entries = [];
            for (let i = 0; container !== null && i < wanted.length; ++i) {
                const spec = wanted[i];
                const owner = Logic.builtinOwner(Config.effective, manifests, Registry.defaultBarId, names, spec.id);
                const origin = owner === null ? "core" : "plugin";
                const revision = owner === null ? manifests[spec.id].__revision : mount.row.revision;
                const nth = wanted.slice(0, i).filter(e => e.id === spec.id).length;
                const at = pool.findIndex(entry => entry.locator.id === spec.id && entry.revision === revision);
                let entry;
                if (at !== -1) {
                    entry = pool.splice(at, 1)[0];
                    // The frame holds this locator.
                    entry.locator.section = section;
                    entry.locator.nth = nth;
                } else {
                    // A source replacement must release registrations before
                    // its new instance asks for the same capability names.
                    for (let stale = pool.length - 1; stale >= 0; --stale) {
                        if (pool[stale].locator.id !== spec.id || pool[stale].revision === revision) continue;
                        const obsolete = pool.splice(stale, 1)[0];
                        if (obsolete.widget !== null && obsolete.origin === "core") destroyBuilt(hostKey, obsolete.widget);
                    }
                    const locator = { id: spec.id, section: section, nth: nth };
                    const registered = origin === "plugin" ? (built[hostKey] || []).find(row => row.id === spec.id && row.origin === "plugin") : null;
                    entry = { revision: revision, locator: locator, origin: origin,
                        widget: origin === "core" ? createWidget(spec.id, container, mount.row, hostKey, locator, spec.transient === true) : registered ? registered.instance : null };
                }
                if (entry.origin === "plugin") {
                    const registered = (built[hostKey] || []).find(row => row.id === spec.id && row.origin === "plugin");
                    entry.widget = registered ? registered.instance : null;
                }
                if (entry.widget !== null) {
                    const item = entry.widget;
                    if (spec.transient === true && item.frame !== null) cancelRemoveAsk(item, true);
                    item.unplaced = spec.transient === true;
                    // The pooled instance can move between saved and temporary
                    // placement. Only a saved locator may offer Hide or drag.
                    item.frame = item.unplaced ? null : widgetFrame(hostKey, spec.id, entry.locator, item);
                }
                entries.push(entry);
            }
            mount.sections[section].entries = entries;
        }
        for (const entry of pool)
            if (entry.widget !== null && entry.origin === "core") destroyBuilt(hostKey, entry.widget);
        positionBar(hostKey, null);
    }

    // Item.visible is effective visibility, not Qt's private explicitVisible.
    // BarHost hides the window through barShown, leaving the Item tree alive.
    // Shipped Keyboard/Tray can have zero width; Network/Updates can hide
    // with positive width. Neither kind contributes width or a neighbour gap.
    function barItemParticipates(item) {
        return item.visible && item.width > 0 && item.height > 0;
    }

    // The x a section's layout gives the item that follows BEFORE: past
    // each of them that takes room, and the section's spacing after it.
    function restX(before, spacing) {
        return before.filter(item => barItemParticipates(item))
            .reduce((x, item) => x + item.width + spacing, 0);
    }

    // Passive containers keep the centering binding live while BarWidget
    // animates x. Row transition writes remove that y binding, as the
    // cold-transition control in smoke/rows/bar.sh observes.
    function positionBar(hostKey, drag) {
        const mount = mounts[hostKey];
        for (const section of ConfigLogic.SECTIONS) {
            const container = sectionContainer(mount.row, section);
            if (container === null) continue;
            const entries = mount.sections[section].entries.filter(entry => entry.widget !== null && (drag === null || entry.widget !== drag.item));
            const items = entries.map(entry => entry.widget);
            if (drag !== null && drag.section === section) {
                const at = drag.before === null ? items.length : entries.findIndex(entry => Logic.locatorEquals(drag.before, entry.locator.id, entry.locator.section, entry.locator.nth));
                items.splice(at < 0 ? items.length : at, 0, drag.gap);
            }
            mount.sections[section].placed = items;
            container.implicitWidth = Qt.binding(() => {
                const participating = items.filter(item => barItemParticipates(item));
                return participating.reduce((width, item) => width + item.width, 0)
                    + Math.max(0, participating.length - 1) * container.spacing;
            });
            let changed = false;
            const current = container.children.filter(item => items.indexOf(item) !== -1);
            for (let i = 0; i < items.length; ++i) {
                const item = items[i];
                if (item.parent !== container || current[i] !== item) changed = true;
                if (changed) {
                    const point = item.mapToItem(container, 0, 0);
                    item.parent = null;
                    item.parent = container;
                    item.x = point.x;
                }
                item.width = Qt.binding(() => item.implicitWidth || (drag !== null && item === drag.gap ? drag.item.width : 0));
                item.height = Qt.binding(() => item.implicitHeight || (drag !== null && item === drag.gap ? drag.item.height : 0));
                const before = items.slice(0, i);
                item.x = Qt.binding(() => restX(before, container.spacing));
                item.y = Qt.binding(() => (container.height - item.height) / 2);
            }
        }
    }

    function cancelBarDrag() {
        const drag = barDrag;
        if (drag === null) return;
        barDrag = null;
        Capabilities.keyCapture.end(drag.item, "cancel");
        drag.gap.destroy();
        drag.item.z = 0;
        if (Logic.hasOwn(mounts, drag.hostKey)) positionBar(drag.hostKey, null);
    }

    function rowFor(hostKey, instance) {
        return built[hostKey].filter(row => row.instance === instance)[0];
    }

    // Hand one live instance the settings its plugin's plugins[] row now
    // holds, when they changed.
    function refreshRow(row) {
        const manifest = Registry.manifests[row.id];
        const settings = Logic.deliveredSettings(Config.effective, manifest).settings;
        const key = JSON.stringify(settings);
        if (key === row.settingsKey) return;
        row.settingsKey = key;
        row.instance.shell = facadeFor(manifest, settings, row.providers);
        if (row.kind === "bar-widget") row.instance.settings = settings;
    }

    // Bring every live instance to the current configuration: each bar's
    // sections to the effective layout, and every instance's settings to its
    // plugins[] row. The layout is derived here, inside the
    // change handler, because a binding on the same source would still be
    // stale at this point. Instances a slot is about to destroy are
    // refreshed for nothing; the slot forgets them next.
    function reconcile() {
        for (const hostKey of Object.keys(mounts)) {
            try {
                reconcileBar(hostKey);
            } catch (e) {
                console.error("plugins: reconciling " + hostKey + " failed: " + e.message);
            }
        }
        for (const hostKey of Object.keys(built)) {
            for (const row of built[hostKey]) {
                if (row.origin === "plugin" || !Registry.has(row.id)) continue;
                try {
                    refreshRow(row);
                } catch (e) {
                    console.error("plugins: " + row.id + " settings not delivered: " + e.message);
                }
            }
        }
    }

    function builtJson() {
        const out = {};
        for (const key of Object.keys(built))
            out[key] = built[key].map(row => ({ id: row.id, kind: row.kind, origin: row.origin, capabilities: row.capabilities, pendingCleanups: row.lifetime === null ? 0 : row.lifetime.count }));
        return JSON.stringify(out);
    }

    // Kind-generic summon, hide and toggle for the summonable kinds. A host
    // registers itself under its kind on completion. `origin` is null for
    // an IPC call, which opens on the focused screen, or { anchor, screen }
    // for a plugin summoning its own surface. The reply is one keyed line.
    function registerHost(kind, host) {
        const next = Object.assign(Object.create(null), hosts);
        next[kind] = host;
        hosts = next;
    }

    function registerPaneHost(host) {
        paneHost = host;
    }

    function mountPane(ctx, id, container, payloadJson) {
        if (paneHost === null) return "refused: panes=host-missing";
        if (!Registry.has(id)) return "unknown: " + id;
        const refusal = Registry.buildRefusal(id);
        if (refusal !== "") return refusal;
        if (!Registry.paneRows.some(row => row.id === id)) return "unknown: " + id;
        const restart = restartRefusal(id, "pane");
        if (restart !== "") {
            Notices.restartOwed();
            return restart;
        }
        return paneHost.mount(ctx, id, container, payloadJson);
    }

    function currentPaneId() {
        return paneHost === null ? "" : paneHost.currentId;
    }

    function route(verb, kind, id, payloadJson, origin) {
        if (Logic.SUMMONABLE_KINDS.indexOf(kind) === -1) return "refused: not-summonable=" + kind;
        if (!Logic.hasOwn(hosts, kind)) return "refused: no-host=" + kind;
        if (!Registry.has(id)) return "unknown: " + id;
        if (Registry.manifests[id].kinds.indexOf(kind) === -1) return "refused: kind=" + kind + " id=" + id;
        if (verb === "hide") return hosts[kind].hide(id);
        const refusal = Registry.buildRefusal(id);
        if (refusal !== "") return refusal;
        const restart = restartRefusal(id, kind);
        if (restart !== "") {
            Notices.restartOwed();
            return restart;
        }
        return hosts[kind][verb](id, payloadJson, origin || null);
    }

    function yieldToWindow(screen) {
        for (const kind of ["panel", "menu", "overlay"]) {
            if (Logic.hasOwn(hosts, kind)) hosts[kind].yieldToWindow(screen);
        }
    }

    // Summon the manager's window on plugin `page`'s page, on `tab` when
    // one is named; answers the route's reply, `unknown: <page>` for a page
    // no plugin has, or `refused: manager=none` while no manager window is
    // enabled. The panes' gear, a bar widget's Settings entry and capability
    // `surfaces`' openPage all open a page here.
    function openSettingsPage(page, tab, done) {
        if (!Registry.has(page)) return "unknown: " + page;
        if (!Registry.isEnabled(Registry.managerId)) return "refused: manager=none";
        const payload = { plugin: page };
        if (tab) payload.tab = tab;
        return route("summon", "window", Registry.managerId, JSON.stringify(payload), done === undefined ? null : { openDone: done });
    }

    // Open what an activated reference names (PageReference.parse), its
    // PAGE and TAB as LinkText hands them on: a file reference's path
    // through the core edit route (TuiRunner.edit), any other page as
    // openSettingsPage opens it. A bar widget's openPage and capability
    // `surfaces`' openPage open a reference here. Answers the route's reply;
    // DONE, when given, receives the answer the open ends in once the reply
    // is accepted. A Settings summon may ask about unsaved edits first.
    // An immediate refusal ends no DONE.
    function openReference(page, tab, done) {
        const file = PageReference.file(page);
        if (file !== "") return Capabilities.tuis.edit(file, undefined, done);
        return openSettingsPage(page, tab, done);
    }

    function navigateOverlay(direction) {
        if (!Logic.hasOwn(hosts, "overlay")) return "refused: no-host=overlay";
        return hosts.overlay.navigate(direction);
    }

    // Enable or disable one plugin. The reply is one keyed line the CLI
    // prints as is: `ok`, `ok hidden=<a,b>` when disabling the active bar
    // takes those widgets off the screen, `unknown: <id>`, `refused:
    // enabled=<id> reason=always-on` from PluginLogic.enabledRefusal, or a
    // refusal naming why the user file was not written. Enabling a plugin that
    // misses a command it needs raises the requirement notice, whichever
    // caller asked: the IPC function, the CLI or the `manager` capability.
    function setEnabled(id, enabled) {
        if (!Registry.has(id)) return "unknown: " + id;
        const m = Registry.manifests[id];
        const refusal = Logic.enabledRefusal(m, enabled);
        if (refusal !== "") return refusal;
        const hidden = enabled ? [] : Logic.hiddenByDisabling(Registry.manifests, Config.effective, id, Registry.defaultBarId);
        // Read before the write: the write drops the service's slot, which
        // forgets the instance and destroys it once this call returns.
        const services = enabled || !Logic.hasOwn(built, "service") ? []
            : built["service"].filter(row => row.id === id).map(row => row.instance);
        const written = Config.writeUser(Logic.withEnabled(Config.user, m, enabled, Config.effective));
        if (written !== "ok") return written;
        if (enabled) Notices.enabled(id);
        // The one place a plugin learns its user turned it off. A reload, a
        // rescan and a shell exit destroy the service without this call.
        for (const instance of services) {
            if (typeof instance.turnedOff !== "function") continue;
            try { instance.turnedOff(); }
            catch (e) { console.error("plugins: " + id + " turnedOff failed: " + e.message); }
        }
        return hidden.length > 0 ? "ok hidden=" + hidden.join(",") : "ok";
    }

    // Show or hide entry `id` in the bar (PluginLogic.withPlaced).
    // disabledPlugins is never written: a plugin with another kind stays
    // enabled and keeps its service and other kinds built, and a plugin
    // whose only kind is bar-widget reads disabled once unplaced. The reply is one keyed line the CLI prints as is: `ok` (the file
    // holds it), `unknown: <id>`, `refused: placed=<id>
    // reason=no-bar-widget|disabled` from PluginLogic.placedRefusal, or a
    // refusal naming why the user file was not written.
    function setPlaced(id, placed) {
        const owner = widgetOwner(id);
        if (owner === null && !Registry.has(id)) return "unknown: " + id;
        const m = owner === null ? Registry.manifests[id] : owner;
        const refusal = Logic.placedRefusal(Config.effective, m, Registry.defaultBarId, widgetBuiltinNames(), id);
        if (refusal !== "") return refusal;
        return Config.writeUser(Logic.withPlaced(Config.user, m, placed, Config.effective, id, Config.shipped));
    }

    function widgetBuiltinNames() {
        const active = Object.values(mounts).find(mount => mount.row.id === Registry.activeBarId);
        return active === undefined ? [] : barBuiltinNames(active.row);
    }

    // A bar's catalogue: its fixed `builtinNames`, then each placed member
    // of the families it declares in `builtinFamilies`, which it draws once
    // per layout entry.
    function barBuiltinNames(row) {
        const bar = row.instance;
        const families = Array.isArray(bar.builtinFamilies) ? bar.builtinFamilies : [];
        return bar.builtinNames.concat(Logic.placedFamilyNames(Config.effective, row.id, families));
    }

    // Add a new member of the calling bar's builtin family `family` where
    // a drag released at bar-window `x` would drop it, under the next free
    // name (PluginLogic.nextFamilyName). The reply is one keyed line: `ok`
    // (the file holds it) or a refusal.
    function addBuiltin(ctx, family, x) {
        if (!Logic.hasOwn(mounts, ctx.hostKey) || mounts[ctx.hostKey].row.id !== ctx.id)
            return "refused: builtins=" + ctx.id + " reason=unmounted";
        const mount = mounts[ctx.hostKey];
        const families = mount.row.instance.builtinFamilies;
        if (typeof family !== "string" || !Array.isArray(families) || families.indexOf(family) === -1)
            return "refused: family=" + JSON.stringify(family) + " undeclared";
        if (typeof x !== "number" || !isFinite(x)) return "refused: x=" + JSON.stringify(x) + " want=number";
        const name = Logic.nextFamilyName(Config.effective, ctx.id, family);
        const id = ctx.id + "/" + name;
        const refusal = Logic.placedRefusal(Config.effective, Registry.manifests[ctx.id], Registry.defaultBarId, barBuiltinNames(mount.row).concat([name]), id);
        if (refusal !== "") return refusal;
        return insertAtBarPoint(ctx.hostKey, id, x);
    }

    // The chooser keeps the original bar's screen and window-local click,
    // even if the user moves its window to another output before Add.
    // Eligibility stays with placedRefusal; insertion never enables a plugin.
    function insertWidget(id, screen, x) {
        if (!Registry.has(id)) return "unknown: " + id;
        const refusal = Logic.placedRefusal(Config.effective, Registry.manifests[id], Registry.defaultBarId, [], id);
        if (refusal !== "") return refusal;
        if (Logic.layoutPositionOf(Config.effective, id, null) !== null)
            return "refused: placed=" + id + " reason=placed";
        const hostKey = Object.keys(mounts).find(key => mounts[key].row.screen.name === screen);
        if (hostKey === undefined) return "refused: bar-screen=" + JSON.stringify(screen) + " reason=unmounted";
        if (typeof x !== "number" || !isFinite(x)) return "refused: x=" + JSON.stringify(x) + " want=number";
        return insertAtBarPoint(hostKey, id, x);
    }

    function insertAtBarPoint(hostKey, id, x) {
        const mount = mounts[hostKey];
        const sections = {};
        for (const section of ConfigLogic.SECTIONS)
            sections[section] = barDragSectionGeometry(hostKey, section);
        const target = Logic.barDropTarget(mount.row.instance.width, x, sections);
        const index = Logic.barDropIndex(Config.effective, target.section, target.before, null, id);
        return Config.writeUser(Logic.withBuiltinAt(Config.user, id, target.section, index, Config.effective));
    }

    function widgetBuiltinRows(id) {
        const active = Object.values(mounts).find(mount => mount.row.id === id && id === Registry.activeBarId);
        if (active === undefined) return [];
        const bar = active.row.instance;
        if (!Array.isArray(bar.builtinNames)) return [];
        return bar.builtinNames.map(name => ({
            id: id + "/" + name,
            name: bar.builtinLabels[name],
            placed: Logic.layoutPositionOf(Config.effective, id + "/" + name, null) !== null
        }));
    }

    function widgetOwner(id) {
        return Logic.builtinOwner(Config.effective, Registry.manifests, Registry.defaultBarId, widgetBuiltinNames(), id);
    }

    function moveWidget(id, section, index, from) {
        const names = widgetBuiltinNames();
        const owner = widgetOwner(id);
        if (owner === null && !Registry.has(id)) return "unknown: " + id;
        const m = owner === null ? Registry.manifests[id] : owner;
        const refusal = Logic.moveRefusal(Config.effective, m, section, index, Registry.defaultBarId, names, id);
        if (refusal !== "") return refusal;
        return Config.writeUser(Logic.withMoved(Config.user, m, from || null, section, index, Config.effective, id));
    }

    // Write one setting of one plugin into its plugins[] row, which every
    // instance of the plugin reads. settingRefusal judges the value
    // first. The reply is one keyed line: `ok` (the file
    // holds it), `unknown: <id>` or a refusal.
    function writeSetting(id, key, value) {
        if (!Registry.has(id)) return "unknown: " + id;
        const m = Registry.manifests[id];
        const refusal = Logic.settingRefusal(m, key, value);
        if (refusal !== "") return refusal;
        return Config.writeUser(Logic.withSetting(Config.user, m, key, value, Config.effective, !Registry.isEnabled(id)));
    }

    // Startup migrations may supply a value only where the owner saved none.
    // Config compares fresh disk bytes before deciding that absence.
    function writeSettingIfAbsent(id, key, value) {
        if (!Registry.has(id)) return "unknown: " + id;
        const m = Registry.manifests[id];
        const refusal = Logic.settingRefusal(m, key, value);
        if (refusal !== "") return refusal;
        return Config.writeSettingIfAbsent(m, key, value);
    }

    // Remove one schema-declared setting of one plugin from its plugins[]
    // row, so the manifest's default applies again. The reply is one keyed
    // line: `ok` (the file holds no value for it), `unknown: <id>` or a
    // refusal.
    function clearSetting(id, key) {
        if (!Registry.has(id)) return "unknown: " + id;
        const m = Registry.manifests[id];
        if (!Logic.hasOwn(m.schema, key)) return "refused: setting=" + key + " undeclared";
        return Config.writeUser(Logic.withoutSetting(Config.user, m, key));
    }

    // The plugin manager stores preferences even before a plugin starts.
    function setSetting(id, key, value) {
        return writeSetting(id, key, value);
    }

    // A concurrent edit may still be on disk awaiting the watcher. The
    // whole-file comparison protects unrelated settings as well as the
    // choice. Never replay a refused save against a newer configuration.
    function commitAutoChoice(choice) {
        const manifest = Registry.manifests[choice.manifest.id];
        const settings = Logic.deliveredSettings(Config.effective, manifest).settings;
        const before = settings[choice.key];
        settings[choice.key] = choice.value;
        if (manifest !== choice.manifest || Registry.autoChoiceOwner(manifest.id) !== choice.owner ||
                before !== choice.before || Logic.autoRight(settings, Notices.autoSystem) !== choice.wanted ||
                Config.compareUserFile(choice.userText) !== "") return "stale";
        if (choice.repair) return "repaired";
        if (setSetting(manifest.id, choice.key, choice.value) !== "ok") return "unconfirmed";
        if (Config.compareUserFile(Config.userText) !== "" ||
                Logic.deliveredSettings(Config.effective, manifest).settings[choice.key] !== choice.value)
            return "unconfirmed";
        PluginStatus.chosen(manifest.id, choice.key, choice.value, choice.before);
        return "saved";
    }

    // Set, unbind or reset the key of shortcut `shortcut` of plugin `id` in
    // its plugins row, for the plugin manager: a key string or key list
    // rebinds, null unbinds, undefined resets to the manifest's key. The
    // Hyprland layer reads keys only from enabled plugins. The reply is one
    // keyed line: `ok` (the file holds it), `unknown: <id>` or a refusal.
    function setKey(id, shortcut, key) {
        if (!Registry.has(id)) return "unknown: " + id;
        const m = Registry.manifests[id];
        const refusal = Logic.keyRefusal(m, shortcut, key);
        if (refusal !== "") return refusal;
        return Config.writeUser(Logic.withKey(Config.user, m, shortcut, key, Config.effective, !Registry.isEnabled(id)));
    }

    Component.onCompleted: {
        for (const name of Logic.CAPABILITIES)
            if (!Logic.hasOwn(Capabilities.factories, name))
                console.error("plugins: capability " + name + " has no provider in Capabilities.qml");
    }
}
