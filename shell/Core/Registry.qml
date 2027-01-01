pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "PluginLogic.js" as Logic
import "../Commons/Reply.js" as Reply

// What is installed and what may be built. Discovers plugin directories
// through bin/vgshell-scan, validates every manifest through PluginLogic.js,
// keeps each plugin's source revision and snapshot URL, and derives from
// Config.effective which plugins are enabled and which may be built now.
// Hosts key their slots on `slotKey`; Plugins builds from `entryUrl` and
// reacts to `changed` and `lendingChanged`. Nothing here builds, destroys
// or writes.
Singleton {
    id: root

    // The shipped configuration names the default bar; the core never does.
    readonly property string defaultBarId: Logic.activeBarId(Config.shipped, "")
    // The plugin whose window is the manager's user interface, read from the
    // shipped layer alone, or "" when it names none.
    readonly property string managerId: Logic.managerId(Config.shipped)
    readonly property string bundledDir: Quickshell.shellDir + "/plugins"
    readonly property string userDir: Config.userDir + "/plugins"
    readonly property string readmeBase: "https://github.com/vanillagreencom/vgshell/blob/main/shell/plugins/"
    // Where the scanner publishes each plugin's source revision for this
    // shell process; the runner removes the roots of earlier shells.
    readonly property string sourceDir: Quickshell.env("XDG_RUNTIME_DIR") + "/vgshell-sources-" + Quickshell.processId
    readonly property string coreRequirementsFile: Quickshell.shellDir + "/../config/requirements.json"

    // QML bindings react to property changes, so related scan inputs must
    // publish in one assignment (Quickshell 0.3.1 QML language guide:
    // https://quickshell.org/docs/v0.3.1/guide/qml-language/).
    property var publishedScan: ({
        manifests: Object.create(null),
        requirementDrivers: Object.create(null)
    })
    // id -> validated manifest, carrying `__revision` and `__loadUrl`.
    // A hardware-only scan keeps this map's identity and rebuilds nothing.
    property var manifests: publishedScan.manifests
    // The enabled manifests' effective Hyprland data, shared by the
    // generated layer and each instance's read-only shortcut provider.
    readonly property var hyprlandSections: {
        const current = manifests;
        const config = Config.effective;
        return Object.keys(current).filter(id => root.isEnabled(id)).map(id => Logic.hyprlandSection(config, current[id], Capabilities.monitors.outputs));
    }
    // The publisher's whole core or admitted plan. Core keys are withheld;
    // readback never advertises a symbolic alternative it merged.
    property var hyprlandBindPlan: null
    property var hyprlandKeyIdentities: null
    readonly property var enabledIds: Object.keys(manifests).filter(id => root.isEnabled(id))
    readonly property string monitorRuleOwnerId: Logic.monitorRuleOwner(manifests, enabledIds, lendSnapshot)
    // The enabled manifests' launcher rows, PluginLogic.menuRows' answer,
    // which the shortcut capability lists and runs; its conflicts are
    // reported beside the Hyprland layer's problems.
    readonly property var menu: {
        const current = manifests;
        return Logic.menuRows(current, Object.keys(current).filter(id => root.isEnabled(id)), Config.effective);
    }
    // id -> the requirement identities the last scan did not find: a
    // command on PATH, a D-Bus name, or a NetworkManager VPN plugin in its
    // .name files. Replaced whole when a scan finds a different set,
    // apart from the manifests, so a package
    // installed or removed rebuilds nothing.
    property var missingCommands: Object.create(null)
    // The core's own requirements, config/requirements.json as
    // PluginLogic.normalRequirements returns it, and the commands of it the
    // last scan did not find on PATH; each replaced only when a scan reads
    // a different one. An unreadable or refused file leaves both empty and
    // is one of `errors`.
    property var coreRequirements: []
    property var coreMissing: []
    // The commands the version reader reads, PluginLogic.versionCommands:
    // those the core and the enabled plugins give a floor and the last scan
    // found on PATH.
    readonly property var versionCommands: Logic.versionCommands(requirementOwners, ownerMissing, enabledIds)
    // command -> the line its `--version` printed at its last read, null
    // for a read that failed; replaced whole on every change. A scan's read
    // returns after the scan has ended, so until then a command holds the
    // reading of the scan before, and one that scan first found holds none.
    // The judge reads a requirement's `outdated` state from it.
    property var commandVersions: ({})
    // The requirementsRevision of the last scan whose version read has
    // returned, or that asked for none. What needs a scan's readings waits
    // for it to reach that scan (Notices.afterVersions).
    property int versionsRevision: 0
    // The scan the version reader's run follows, by its
    // requirementsRevision, or 0 for a run that reads `readerAsked` alone,
    // the commands a plugin enabled between scans gave a floor.
    property int readerScan: 0
    property var readerAsked: []
    // A plugin enabled since the last scan can give a floor to a command
    // that scan read no version of. A scan publishes its manifests before
    // it ends and its own read follows that end, so this one is asked for
    // once the change has settled: Qt.callLater runs when control returns
    // to the event loop, as refreshLending relies on below.
    onVersionCommandsChanged: Qt.callLater(readAdded)
    // The core's source revision, from the watcher that hashes the shell's
    // own files without plugins/: as it armed, and as the later change it
    // saw. An edit between the engine's start and the watch's arming is not
    // seen.
    property string startCoreRevision: ""
    property string coreRevision: ""
    // Whether the shell's own files changed on disk since the watcher armed.
    // The engine keeps the types it read at its start, so a plugin a later
    // scan publishes can name one this process does not have.
    readonly property bool coreChanged: startCoreRevision !== "" && coreRevision !== startCoreRevision
    // Whether the change came while pacman still holds its database lock.
    // The holds apply at once; only the restart notice waits for the
    // transaction to end, since a surface drawn mid-transaction can open a
    // bundled font pacman has not finished writing.
    property bool corePending: false
    // The watcher is the only owner of the core revision. If it cannot
    // judge, builds stay ungated and the listing reports why.
    property string coreWatchError: ""
    // Whose requirements a notice can list, by owner id: every plugin's
    // judged manifest and the core's
    // owner, PluginLogic.coreOwner; and each owner's missing commands.
    readonly property var requirementOwners: {
        const scan = publishedScan;
        const owners = Object.create(null);
        for (const id of Object.keys(scan.manifests))
            owners[id] = Logic.requirementOwner(scan.manifests[id], scan.requirementDrivers[id]);
        owners[Logic.CORE_OWNER] = Logic.coreOwner(coreRequirements);
        return owners;
    }
    readonly property var ownerMissing: Object.assign(Object.create(null), missingCommands, { [Logic.CORE_OWNER]: coreMissing })
    // { dir, error } for every directory whose manifest was refused.
    property var errors: []
    // ids seen in a lower-precedence directory after a higher one claimed them.
    property var collisions: []
    // Why the last scan produced no result, or "" when it did.
    property string scanError: ""
    // { id, dir, error } for every problem the Hyprland layer reports: a
    // bind a conflict skipped, a `keys` name no bind declares (each with the
    // plugin's id) and a failed step (id ""). HyprlandLayer.qml hands them
    // over; listJson and managerListing read them here.
    property var hyprlandProblems: []
    property bool scanned: false
    property bool rescanPending: false
    property var completion: null
    // Raised when each plugin and requirements scan ends, whether or not
    // the manifest set changed. The requirements capability exposes it so
    // a plugin can re-read its own environment after PATH changes.
    property int requirementsRevision: 0

    // The manifest map was replaced: a plugin appeared, went, or changed
    // its source revision.
    signal changed()
    // The settled copy of the exclusive holders moved.
    signal lendingChanged()
    // A scan attempt ended, with a result or with scanError; the first runs
    // at start. The guarded shell follows the applied theme package on it.
    signal scanFinished()

    function has(id) { return Logic.hasOwn(manifests, id); }

    function readmeOf(id) {
        return has(id) && sourceOf(manifests[id]) === "bundled" ? readmeBase + id + "/README.md" : "";
    }

    // Start one scan; a scan asked for while one runs starts when it ends.
    // The scan keeps the revisions of every listed plugin and every live
    // instance, which the build records know, and prunes the rest.
    // Answers { answer, scan }: `answer` is `ok` when this call started the
    // scan, `busy` when one runs and the next is queued; `scan` is the
    // requirementsRevision at which a scan that read the files after this
    // call has ended, the running one's end and then the queued one's.
    function rescan() {
        if (scanner.running) {
            rescanPending = true;
            return { answer: "busy", scan: requirementsRevision + 2 };
        }
        const command = [Quickshell.shellDir + "/../bin/vgshell-scan", "--core", coreRequirementsFile, "--snapshot-dir", sourceDir];
        const keep = Object.create(null);
        for (const id of Object.keys(manifests)) keep[manifests[id].__revision] = true;
        for (const revision of Plugins.liveRevisions()) keep[revision] = true;
        for (const revision of Object.keys(keep)) command.push("--retain", revision);
        scanner.command = command.concat([root.userDir, root.bundledDir]);
        completion = null;
        // Read before the start: a start that fails can end the scan, and
        // raise the revision, inside the assignment.
        const scan = requirementsRevision + 1;
        scanner.running = true;
        return { answer: "ok", scan: scan };
    }

    // The step after a scan's end: the version of each command of
    // versionCommands, read by one `vgshell-scan --versions`, which
    // commandVersions takes when it returns. Nothing that waits for the
    // scan waits for it: scanFinished is raised first, so a program that
    // never answers `--version` holds the reader to the reader's own bound
    // and the scan to nothing. A scan that asks for none starts no process,
    // and one that produced no result keeps the last readings. One reader
    // runs at a time: a scan that ends while it runs is read when it
    // returns, and a scan queued behind this one is read at its own end.
    function readVersions() {
        if (scanner.running || versionReader.running) return;
        const wanted = scanError === "" ? versionCommands : [];
        if (wanted.length === 0) {
            if (scanError === "" && Object.keys(commandVersions).length > 0) commandVersions = ({});
            versionsRevision = requirementsRevision;
            return;
        }
        startReader(requirementsRevision, wanted);
    }

    // Between scans, the version of each command of versionCommands that
    // holds no reading: one reader run and no scan, so nothing that follows
    // a scan runs for it. Every command a run asked for holds a reading or
    // null afterwards, so a read that fails is not asked for again before
    // the next scan. A scan in flight is read at its end.
    function readAdded() {
        if (!scanned || scanner.running || versionReader.running) return;
        const unread = versionCommands.filter(command => !Logic.hasOwn(commandVersions, command));
        if (unread.length > 0) startReader(0, unread);
    }

    function startReader(scan, commands) {
        readerScan = scan;
        readerAsked = commands;
        versionReader.completion = null;
        versionReader.command = [Quickshell.shellDir + "/../bin/vgshell-scan", "--versions"].concat(commands);
        versionReader.running = true;
    }

    // The IPC reply to a scan request, REQUEST being rescan's answer:
    // `ok scan=<N>` or `busy scan=<N>`. A caller that reads the scan's
    // result waits until scanRevision reaches N.
    function scanReply(request) {
        return request.answer + " scan=" + request.scan;
    }

    // The scan's core element: { requirements, error }, the list judged as a
    // manifest's `requirements` is and normalized, or the reason it is not
    // or the element lacks what the scan owes with it.
    function readCore(entry) {
        let list;
        try {
            list = JSON.parse(entry.text);
        } catch (e) {
            return { requirements: [], error: "core requirements do not parse: " + e.message };
        }
        const error = Logic.requirementsError(list);
        if (error !== "") return { requirements: [], error: "core requirements: " + error };
        if (!Array.isArray(entry.missing)) return { requirements: [], error: "core requirements carry no missing list" };
        return { requirements: Logic.normalRequirements(list), error: "" };
    }

    function applyScan(text) {
        let entries;
        try {
            entries = JSON.parse(text);
            if (!Array.isArray(entries)) throw new Error("expected an entry list");
        } catch (e) {
            scanError = "scan output does not parse: " + e.message;
            return;
        }
        const next = Object.create(null);
        const nextMissing = Object.create(null);
        const nextDrivers = Object.create(null);
        const errs = [];
        const cols = [];
        let nextCore = [];
        let nextCoreMissing = [];
        for (const entry of entries) {
            if (entry.error !== undefined) { errs.push({ dir: entry.dir, error: entry.error }); continue; }
            if (entry.core !== undefined) {
                const core = readCore(entry);
                if (core.error !== "") { errs.push({ dir: entry.core, error: core.error }); continue; }
                nextCore = core.requirements;
                nextCoreMissing = entry.missing;
                continue;
            }
            let raw;
            try {
                raw = JSON.parse(entry.text);
            } catch (e) {
                errs.push({ dir: entry.dir, error: "manifest does not parse: " + e.message });
                continue;
            }
            const r = Logic.validateManifest(raw, entry.dir);
            if (!r.ok) { errs.push({ dir: entry.dir, error: r.error }); continue; }
            if (Logic.hasOwn(next, r.manifest.id)) { cols.push(r.manifest.id + " at " + entry.dir); continue; }
            if (!Array.isArray(entry.missing)) {
                scanError = "scan output does not parse: " + entry.dir + " carries no missing list";
                return;
            }
            try {
                Logic.requirementOwner(r.manifest, entry.drmDrivers);
            } catch (e) {
                scanError = "scan output does not parse: " + entry.dir + ": " + e.message;
                return;
            }
            r.manifest.__revision = entry.revision;
            r.manifest.__loadUrl = entry.loadUrl;
            r.manifest.__migrate = entry.migrate === true;
            next[r.manifest.id] = r.manifest;
            nextMissing[r.manifest.id] = entry.missing;
            nextDrivers[r.manifest.id] = entry.drmDrivers;
        }
        const scannedManifests = Object.assign({}, next);
        for (const id of Object.keys(next)) {
            const error = Logic.settingPageError(next[id], scannedManifests);
            if (error === "") continue;
            errs.push({ dir: next[id].__sourceDir, error: error });
            delete next[id];
            delete nextMissing[id];
            delete nextDrivers[id];
        }
        for (const e of errs) console.error("plugins: " + e.dir + ": " + e.error);
        const current = root.publishedScan;
        const mapChanged = JSON.stringify(next) !== JSON.stringify(current.manifests);
        const holdMap = root.scanned && root.coreChanged;
        const isChanged = mapChanged && !holdMap;
        if (JSON.stringify(cols) !== JSON.stringify(root.collisions))
            for (const c of cols) console.warn("plugins: hidden by a higher-precedence plugin with the same id: " + c);
        root.errors = errs;
        root.collisions = cols;
        root.scanError = "";
        // Before the map, so no row reads a new plugin's requirements against
        // the last scan's probe.
        if (JSON.stringify(nextMissing) !== JSON.stringify(root.missingCommands)) root.missingCommands = nextMissing;
        if (JSON.stringify(nextCore) !== JSON.stringify(root.coreRequirements)) root.coreRequirements = nextCore;
        if (JSON.stringify(nextCoreMissing) !== JSON.stringify(root.coreMissing)) root.coreMissing = nextCoreMissing;
        // The user file names each renamed plugin by its new id before the
        // map and `scanned` change: a slot key, the build and first
        // presence read them, and would build a plugin its user disabled
        // under a former id, or place a second widget for it.
        if (isChanged) renameUserFile(next);
        // A held source map must keep its own facts: the next scan may
        // have removed an id or changed its conditional requirements.
        // Equal source maps can take fresh hardware facts without changing
        // the manifest identity that hosts and plugin instances follow.
        if (!holdMap || !mapChanged) {
            if (isChanged || JSON.stringify(nextDrivers) !== JSON.stringify(current.requirementDrivers))
                root.publishedScan = {
                    manifests: isChanged ? next : current.manifests,
                    requirementDrivers: nextDrivers
                };
        }
        // `scanned` gates every slot key, so it moves after the map.
        root.scanned = true;
        Plugins.startMigrations();
        if (isChanged) changed();
        // One line per completed scan, the smoke's readback for a scan that
        // changed nothing and so leaves no other trace.
        console.info("plugins: scan complete changed=" + isChanged);
        if (mapChanged && holdMap) console.info("plugins: scan held reason=core-changed");
    }

    // Hands the rename map of scan NEXT to Config.adoptRenames, and logs
    // each former id claim the map leaves out (PluginLogic.formerIdClaims),
    // an installed plugin's once, as the scan logs a collision.
    function renameUserFile(next) {
        const claims = Logic.formerIdClaims(next, m => root.sourceOf(m));
        for (const entry of claims.ignored) {
            if (entry.formerIds.length > 0)
                console.warn("plugins: former id claim ignored id=" + entry.id + " reason=" + entry.reason + " formerIds=" + entry.formerIds.join(","));
            if (entry.splitFrom !== undefined)
                console.warn("plugins: split claim ignored id=" + entry.id + " reason=" + entry.reason + " splitFrom=" + entry.splitFrom);
        }
        Config.adoptRenames(claims.renames, claims.splits);
    }

    function applyCoreRevision(line) {
        let entry;
        try {
            entry = JSON.parse(line);
        } catch (e) {
            coreWatchFailed("output does not parse: " + e.message);
            return;
        }
        if (typeof entry.revision !== "string" || entry.revision === "") {
            coreWatchFailed("output carries no revision");
            return;
        }
        if (entry.pending !== undefined && entry.pending !== true) {
            coreWatchFailed("output carries pending=" + JSON.stringify(entry.pending));
            return;
        }
        const pending = entry.pending === true;
        // Pending is set before the revision and cleared after it, so the
        // notice never reads a changed core as settled for one binding turn.
        if (pending && !corePending) {
            corePending = true;
            console.info("plugins: core=pending");
        }
        // Set coreRevision first so the initial watch line cannot make
        // coreChanged true for one binding turn.
        coreRevision = entry.revision;
        if (startCoreRevision === "") startCoreRevision = entry.revision;
        if (!pending) corePending = false;
    }

    function coreWatchFailed(error) {
        if (coreWatchError !== "") return;
        coreWatchError = error;
        console.error("plugins: core watch failed: " + error);
    }

    Process {
        id: scanner
        stdout: StdioCollector { id: output }
        onExited: (code, status) => { root.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            if (root.completion === null)
                root.scanError = "vgshell-scan did not start";
            else if (root.completion.code !== 0 || root.completion.status !== 0)
                root.scanError = "vgshell-scan exited " + root.completion.code + " status=" + root.completion.status;
            else root.applyScan(output.text);
            if (root.scanError !== "") console.error("plugins: " + root.scanError);
            root.requirementsRevision += 1;
            root.scanFinished();
            if (root.rescanPending) {
                root.rescanPending = false;
                root.rescan();
            }
            root.readVersions();
        }
    }

    // A command that fails to start emits only runningChanged, so the end
    // is read there: no exit recorded is a failed start.
    Process {
        id: versionReader
        property var completion: null
        stdout: StdioCollector { id: versionLines }
        stderr: StdioCollector { id: versionErrors }
        onExited: (code, status) => { versionReader.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const answer = Logic.versionsRead(versionReader.completion, versionLines.text);
            if (!answer.ok) console.error(answer.line);
            // A program that prints no version is no fault of the shell's:
            // its row stays present, and the log says why at info level.
            for (const line of versionErrors.text.split("\n"))
                if (line !== "") console.info("plugins: " + line);
            const read = {};
            for (const command of root.readerAsked)
                read[command] = answer.ok && typeof answer.versions[command] === "string" ? answer.versions[command] : null;
            const next = root.readerScan > 0 ? read : Object.assign({}, root.commandVersions, read);
            if (JSON.stringify(next) !== JSON.stringify(root.commandVersions)) root.commandVersions = next;
            // After the readings, so what waits for the revision reads them.
            if (root.readerScan > 0) root.versionsRevision = root.readerScan;
            if (root.versionsRevision < root.requirementsRevision) root.readVersions();
            else root.readAdded();
        }
    }

    Process {
        id: coreWatch
        property var completion: null
        stdout: SplitParser { onRead: line => root.applyCoreRevision(line) }
        stderr: StdioCollector { id: coreWatchErrors }
        onExited: (code, status) => { coreWatch.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            // A change reported without reading pacman's lock says why on
            // stderr and exits 0.
            if (root.coreChanged) {
                for (const line of coreWatchErrors.text.split("\n"))
                    if (line !== "") console.warn("plugins: " + line);
                return;
            }
            if (coreWatch.completion === null)
                root.coreWatchFailed("vgshell-scan did not start");
            else if (coreWatch.completion.code !== 0 || coreWatch.completion.status !== 0)
                root.coreWatchFailed("vgshell-scan exited " + coreWatch.completion.code + " status=" + coreWatch.completion.status + (coreWatchErrors.text === "" ? "" : ": " + coreWatchErrors.text.trim()));
            else
                root.coreWatchFailed("vgshell-scan exited before a core change");
        }
    }

    function isEnabled(id) {
        // Read both inputs on every path so the binding's dependency set is
        // the same whichever branch returns.
        const config = Config.effective;
        const bar = defaultBarId;
        return has(id) && Logic.isEnabled(config, manifests[id], bar);
    }

    readonly property string activeBarId: Logic.activeBarId(Config.effective, defaultBarId)

    // The plugin whose Settings page a summoned `kind` of plugin `id`
    // offers through its pane's gear, or whose page a bar widget's shared
    // menu opens: `id` for a panel, menu or bar widget while the manager's
    // window plugin is enabled, else "". The bar widget caller passes the
    // owning plugin id. The enablement is read on every path so a binding
    // on the result follows it whatever the kind.
    function settingsPageOf(kind, id) {
        const managed = isEnabled(managerId);
        return (kind === "panel" || kind === "menu" || kind === "bar-widget") && managed ? id : "";
    }

    // Why plugin `id` is not an enabled plugin, or "": `unknown: <id>` or
    // `refused: disabled=<id>`.
    function enableRefusal(id) {
        if (!has(id)) return "unknown: " + id;
        return isEnabled(id) ? "" : "refused: disabled=" + id;
    }

    // Why plugin `id` cannot be built now, or "": the scan is pending, the
    // configuration is not ready (Config.notReady names why: pending, or
    // the shipped file's failure), the plugin is unknown or disabled, or
    // another plugin holds an exclusive capability it names (from the
    // settled copy of the holders, so a refused plugin builds once the
    // holder lets go). Every input is read on every path so a binding on
    // the result re-evaluates on any of them. slotKey and route consume it.
    function buildRefusal(id) {
        const holders = lendSnapshot;
        const isScanned = scanned;
        const notReady = Config.notReady;
        const enable = enableRefusal(id);
        if (!isScanned) return "refused: scan=pending";
        if (notReady !== "") return "refused: config=" + notReady;
        if (enable !== "") return enable;
        const monitorRefusal = Logic.monitorRuleRefusal(manifests, enabledIds, holders, id);
        if (monitorRefusal !== "") return monitorRefusal;
        return Logic.lendRefusal(holders, manifests[id], sourceOf(manifests[id]));
    }

    // The key a slot loads plugin `id` under: its id and source revision
    // while buildRefusal is empty, "" otherwise. Every slot and every host
    // reads this one derivation.
    function slotKey(id) {
        return buildRefusal(id) === "" ? id + "@" + manifests[id].__revision : "";
    }

    // Who holds each exclusive capability, copied once the change that moved
    // it settled. slotKey reads the copy: a build acquires holds, and a key
    // that read the live record would change inside its own evaluation. A
    // build the stale copy lets through is refused at build time, and the
    // next copy takes its key away.
    property var lendSnapshot: ({})
    readonly property string exclusiveKey: JSON.stringify(Capabilities.exclusiveHolders())
    onExclusiveKeyChanged: Qt.callLater(refreshLending)

    function refreshLending() {
        const now = Capabilities.exclusiveHolders();
        if (JSON.stringify(now) === JSON.stringify(lendSnapshot)) return;
        lendSnapshot = now;
        lendingChanged();
    }

    // Ids of enabled plugins declaring `kind`, sorted.
    function enabledOfKind(kind) {
        return Object.keys(manifests).filter(id => manifests[id].kinds.indexOf(kind) !== -1 && isEnabled(id)).sort();
    }

    // file:// URL of one entry point inside the plugin's published
    // snapshot, or "" when the plugin or kind is absent.
    function entryUrl(id, kind) {
        if (!has(id)) return "";
        const entry = manifests[id].entryPoints[kind];
        if (entry === undefined) return "";
        return manifests[id].__loadUrl + "/" + entry.split("/").map(encodeURIComponent).join("/");
    }

    // The settings plugin `id` receives from its plugins[] row
    // (PluginLogic.deliveredSettings), for a host that reads a plugin's
    // settings for itself.
    function settingsOf(id) {
        return has(id) ? Logic.deliveredSettings(Config.effective, manifests[id]).settings : {};
    }

    // The commands the last scan did not find, by owner: the core's and
    // every enabled plugin's, each list a copy. The `doctor` capability's
    // `missing`; a binding on it follows each scan, enable and disable.
    function enabledOwnerMissing() {
        const out = { [Logic.CORE_OWNER]: coreMissing.slice() };
        for (const id of Object.keys(manifests))
            if (isEnabled(id)) out[id] = Logic.hasOwn(missingCommands, id) ? missingCommands[id].slice() : [];
        return out;
    }


    // Enabled plugins of kind pane, as a panes holder lists them. The pane
    // manifest key supplies grouping and order. A row's `placed` applies
    // the same placement rule the manager uses.
    readonly property var paneRows: Logic.paneRows(Config.effective, manifests, defaultBarId)

    function panesHolderId() {
        return Logic.panesHolderId(Config.effective, manifests, defaultBarId);
    }

    // Plugin `id`'s requirement rows, each with its state from the last
    // scan. A manifest publication may request rows before the derived
    // requirementOwners binding recomputes, so use the same judge directly.
    function requirementsOf(id) {
        const scan = publishedScan;
        return Logic.requirementRows(Logic.requirementOwner(scan.manifests[id], scan.requirementDrivers[id]), Logic.hasOwn(missingCommands, id) ? missingCommands[id] : [], commandVersions, Notices.requirementManagers);
    }

    // Notices needs neither the manager's catalog nor the other plugins'
    // status. A rebuild can briefly expose the previous revision's record.
    function setupStatusOf(id) {
        const manifest = manifests[id];
        const record = PluginStatus.recordOf(id);
        const values = record !== null && record.revision === manifest.__revision ? record.values : {};
        return Logic.statusRows(manifest, values).filter(row => row.setup !== "" || row.placement === "settings" || row.settings);
    }

    function setupLifecycleOf(id, refusal = buildRefusal(id)) {
        const manifest = manifests[id];
        const enabled = isEnabled(id);
        const waiting = { enabled: enabled, startState: "starting", failureExplanation: "" };
        if (!enabled || manifest === undefined) return waiting;
        if (refusal.startsWith("refused: scan=") || refusal.startsWith("refused: config=")) return waiting;
        const running = { enabled: true, startState: "running", failureExplanation: "" };
        const failed = line => ({ enabled: true, startState: "failed", failureExplanation: Reply.line(line) });
        if (refusal !== "") return failed(refusal);
        // Lazy panes and windows are not status-service build evidence.
        if (manifest.kinds.indexOf("service") === -1) return running;
        const hostKey = "service"; // ServiceHost's slot address.
        const failure = Plugins.failedBuilds[JSON.stringify([hostKey, "service", id])];
        if (failure !== undefined && failure.revision === manifest.__revision)
            return failed("build failed: service: " + failure.error);
        // The catalog can bind before the Plugins singleton initializes
        // its service slot. No publication is not proof of a running service.
        const services = Plugins.builtServices;
        if (services === undefined) return waiting;
        if (services.some(row => row.id === id && row.revision === manifest.__revision))
            return running;
        const restart = Plugins.restartRefusal(id, "service");
        return restart === "" ? waiting : failed(restart);
    }

    // Where a plugin was found: `bundled` under the shell's own plugins
    // directory, `installed` under the user's.
    function sourceOf(manifest) {
        return manifest.__sourceDir.indexOf(bundledDir + "/") === 0 ? "bundled" : "installed";
    }

    // A declaration alone is not a live service. Check both the built
    // revision and the exclusive hold again after the terminal closes.
    function autoChoiceOwner(id) {
        if (!has(id) || Capabilities.holderIds("autoUpdate").indexOf(id) === -1) return null;
        const manifest = manifests[id];
        if (sourceOf(manifest) !== "bundled" || setupLifecycleOf(id).startState !== "running") return null;
        const row = Plugins.builtServices.find(service => service.id === id && service.revision === manifest.__revision);
        return row.lifetime.active ? row.lifetime : null;
    }

    // Every discovered plugin as the plugin manager lists it, short of what
    // its published status decides: listing
    // metadata, its icon, capabilities and source, whether it is enabled,
    // whether its widget is placed (PluginLogic.isPlaced), its settings
    // schema and the rows its page draws of it, judged once with the
    // manifest (PluginLogic.fieldRows), the settings every instance of it
    // receives (its plugins[]
    // row's, PluginLogic.deliveredSettings), its Keys rows, the label of its
    // `secrets`, "" without, the guide its
    // Settings page draws (PluginLogic.setupGuideRow), its setup
    // screens (PluginLogic.listedTuis), its Open surface
    // (PluginLogic.openKind), the id of the enabled panes holder that
    // shows its page, "" for a plugin without kind `pane` or while no
    // holder is enabled (PluginLogic.panesHolderId), its
    // requirements with their state and its errors: why an enabled plugin is
    // not built while another plugin holds a capability it needs or the
    // monitor rules (buildRefusal), each failed build of one of its kinds,
    // once per cause, then each problem the Hyprland layer reports for it,
    // then each of its launcher rows another plugin listed first, then each
    // of its idle stages skipped, then each stored setting it does not
    // receive (PluginLogic.deliveredSettings). `idleFields` holds what the editor of each
    // field row with an `idleStage` reads (IdleRegistry.settingFields): a
    // reference row's, another owner's, and an own row's while the stage's
    // resolved owner is this plugin. An own row of a stage another declarer
    // owns has none, so its page draws it from its own settings. It reads no plugin status, since this
    // binding re-runs on every change of an input whether or not anything
    // reads it, and status writes come every few seconds: managerRows
    // joins the status on read.
    readonly property var managerListing: {
        const current = publishedScan.manifests;
        const config = Config.effective;
        const descriptions = Capabilities.shortcutDescriptions;
        const failures = Plugins.failedBuilds;
        const problems = hyprlandProblems;
        const menuConflicts = menu.conflicts;
        const idleProblems = Capabilities.idleProblems;
        const idleFields = Capabilities.idleSettingFields;
        const holder = panesHolderId();
        return Object.keys(current).sort().map(id => {
            const m = current[id];
            const errors = [];
            const refusal = buildRefusal(id);
            if (refusal.startsWith("refused: capability=") || refusal.startsWith("refused: hyprland.monitors=")) errors.push(refusal);
            for (const key of Object.keys(failures)) {
                const failure = failures[key];
                const text = "build failed: " + failure.kind + ": " + failure.error;
                if (failure.id === id && errors.indexOf(text) === -1) errors.push(text);
            }
            for (const problem of problems)
                if (problem.id === id) errors.push(problem.error);
            for (const conflict of menuConflicts)
                if (conflict.plugin === id) errors.push(menuConflictText(conflict));
            for (const problem of idleProblems)
                if (problem.plugin === id) errors.push(problem.error);
            const delivered = Logic.deliveredSettings(config, m);
            for (const line of delivered.withheld) errors.push(line);
            const settings = delivered.settings;
            return {
                id: id,
                name: m.name,
                version: m.version,
                description: m.description,
                author: m.author,
                license: m.license === undefined ? "" : m.license,
                icon: Logic.pluginIcon(m),
                kinds: m.kinds,
                enablement: Logic.enablementRule(m),
                capabilities: m.capabilities,
                source: sourceOf(m),
                readme: readmeOf(id),
                guide: Logic.setupGuideRow(m, readmeOf(id)),
                enabled: isEnabled(id),
                alwaysOn: m.alwaysOn === true,
                placed: Logic.isPlaced(config, m),
                builtins: Plugins.widgetBuiltinRows(id),
                schema: m.schema,
                autoChoiceKeys: Logic.autoChoiceKeys(m),
                fieldRows: m.fieldRows,
                idleFields: m.fieldRows.filter(field => field.idleStage !== "" && (field.reference || idleFields[field.idleStage].plugin === id)).map(field => idleFields[field.idleStage]),
                settings: settings,
                binds: Logic.bindRows(config, m, descriptions),
                secretLabel: m.secrets === undefined ? "" : m.secrets.label,
                tuis: Logic.listedTuis(m),
                opens: Logic.openKind(m),
                paneHolder: m.kinds.indexOf("pane") === -1 ? "" : holder,
                requirements: requirementsOf(id),
                setupLifecycle: setupLifecycleOf(id, refusal),
                errors: errors
            };
        });
    }

    // Every discovered plugin as the plugin manager shows it: its
    // managerListing row joined with what its published status decides,
    // computed for this read: its Status rows (PluginLogic.statusRows over
    // its manifest and the values it published), its setting choices
    // (PluginLogic.settingChoices over those same values), the fields its
    // page withholds (PluginLogic.withheldFields over them and its
    // settings) and the fields' errors (PluginLogic.fieldProblems over
    // them). A binding that calls this re-runs on a status write of any
    // plugin, so a view binds it once, and only while it is shown.
    function managerRows() {
        return managerListing.map(row => {
            const m = manifests[row.id];
            const values = PluginStatus.valuesOf(row.id);
            return Object.assign({}, row, {
                settingChoices: Logic.settingChoices(m, values, row.settings),
                withheldFields: Logic.withheldFields(m, values, row.settings),
                fieldProblems: Logic.fieldProblems(m, values),
                status: Logic.statusRows(m, values)
            });
        });
    }

    function menuConflictText(conflict) {
        return "menu: " + conflict.id + " for " + conflict.plugin + " skipped: already listed by " + conflict.heldBy;
    }

    function listJson() {
        const current = publishedScan.manifests;
        const rows = Object.keys(current).sort().map(id => ({
            id: id,
            version: current[id].version,
            kinds: current[id].kinds,
            enabled: isEnabled(id),
            placed: Logic.isPlaced(Config.effective, current[id]),
            dir: current[id].__sourceDir,
            revision: current[id].__revision,
            requirements: requirementsOf(id)
        }));
        // Before the first scan no id is known, so none is reported unknown.
        const unknown = scanned ? Logic.unknownIds(Config.effective, current) : [];
        const watchError = coreWatchError === "" ? [] : [{ dir: Quickshell.shellDir, error: coreWatchError }];
        const extra = hyprlandProblems.map(p => ({ dir: p.dir, error: p.error }))
            .concat(menu.conflicts.map(c => ({ dir: current[c.plugin].__sourceDir, error: menuConflictText(c) })))
            .concat(Capabilities.idleProblems.map(p => ({ dir: current[p.plugin].__sourceDir, error: p.error })));
        return JSON.stringify({ plugins: rows, errors: errors.concat(extra, watchError), collisions: collisions, unknown: unknown, scanError: scanError, scanned: scanned, config: { ready: Config.ready, shipped: Config.shippedState, user: Config.userState } });
    }

    Component.onCompleted: {
        coreWatch.command = [Quickshell.shellDir + "/../bin/vgshell-scan", "--watch-core", Quickshell.shellDir];
        coreWatch.running = true;
        rescan();
    }
}
