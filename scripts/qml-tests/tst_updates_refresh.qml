import QtQuick
import QtTest
import Quickshell.Io
import qs.Core
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.updates" as Updates
import "../../shell/plugins/vgs.updates/UpdatesLogic.js" as Logic

// Drive the production service, window and each separately observed status
// write. Processes and startup reads finish only when the case answers them.
// inputs: shell/plugins/vgs.updates/* shell/Hosts/SummonHost.qml shell/Core/Dispatch.js scripts/qml-tests/stand-ins/Process.qml scripts/qml-tests/stand-ins/SplitParser.qml scripts/qml-tests/stand-ins/FileView.qml
Item {
    id: root
    width: 900
    height: 900
    property var values: ({})
    property var handlers: ({})
    property var observed: []
    property string refuseKey: ""
    property var facade: ({
        settings: {}, screens: { current: null }, system: { state: {} }, tui: { state: {} },
        requirements: { missing: [] },
        shortcut: { register: () => "ok" }, surfaces: { hide: () => "ok" },
        ipc: { handle: (name, run) => { root.handlers[name] = run; return "ok"; },
            call: (name, arg) => root.handlers[name] === undefined ? "unknown: " + name : root.handlers[name](arg) },
        status: { viewed: false, handleChoice: () => "ok", handleActions: handler => { root.handlers.setup = handler; return "ok"; }, isOk: PluginLogic.statusReplyOk,
            get values() { return root.values; },
            set: (key, value) => {
                if (key === root.refuseKey) return "refused: status=test-unavailable";
                root.values = Object.assign({}, root.values, { [key]: value });
                root.observed = root.observed.concat([JSON.parse(JSON.stringify(root.values))]);
                return "ok";
            } }
    })
    Component { id: serviceComponent; Updates.Service {} }
    Component { id: windowComponent; Updates.Window {} }
    Component { id: questionComponent; Updates.Question {} }
    Component { id: settingComponent; SettingField { width: 480 } }
    UnitCase {
        id: tests
        name: "updates_refresh"
        when: windowShown
        property var service: null
        property var view: null
        readonly property string fixtureBootId: "11111111-1111-4111-8111-111111111111"
        function snapshot(count) {
            return JSON.stringify({ checkedAt: Date.now(), error: null,
                sources: [{ source: "pacman", label: "System", count: count, error: null,
                    packages: [{ name: "old-package", old: "1", new: "2" }], checkedAt: Date.now() }] });
        }
        function reader(path) {
            const found = Array.from(service.data).filter(row => row.path === path);
            compare(found.length, 1);
            return found[0];
        }
        function process(name) {
            const found = ProcessRegistry.processes.filter(row => row.running && row.command.some(arg => String(arg).endsWith(name)));
            compare(found.length, 1, name + " has one owner");
            return found[0];
        }
        function checks() {
            return ProcessRegistry.processes.filter(row => row.running && row.command[0].endsWith("bin/check"));
        }
        // SplitParser's stand-in receives the same complete lines as the
        // check process writes, independently of the exit signal.
        function checkStart(check, sources) {
            check.stdout.read(JSON.stringify({ kind: "start", sources: sources }));
        }
        function checkSource(check, row) {
            check.stdout.read(JSON.stringify({ kind: "source", source: row.source, row: row }));
        }
        function checkComplete(check, result) {
            check.stdout.read(JSON.stringify({ kind: "snapshot", snapshot: result }));
            check.finish(0, 0, "", "");
        }
        function finishCheck(count) {
            const check = process("bin/check");
            const result = JSON.parse(snapshot(count));
            checkStart(check, result.sources.map(row => row.source));
            for (const row of result.sources) checkSource(check, row);
            checkComplete(check, result);
        }
        // The shared reader's one-shot result carries its online rule's
        // state (bin/lib/connectivity.js connectivityState); null answers
        // no state.
        function admission(state) { process("connectivity.js").finish(0, 0, JSON.stringify(state === null ? { connectivity: null } : { state: state }), ""); }
        function startup(bootSeconds, bootId, savedRestart, cached) {
            reader(service.statusPath).finishRead(cached ?? snapshot(97));
            reader(service.bootPath).finishRead("btime " + (bootSeconds ?? 1) + "\n");
            reader(service.bootIdPath).finishRead((bootId ?? fixtureBootId) + "\n");
            const marker = reader(service.restartMarkerPath);
            if (savedRestart === undefined) marker.failRead(FileViewError.FileNotFound);
            else marker.finishRead(savedRestart);
            process("outcome").finish(0, 0, "null", "");
        }
        function init() {
            ProcessRegistry.clear(); root.values = {}; root.observed = []; root.handlers = {}; root.refuseKey = "";
            service = createTemporaryObject(serviceComponent, root);
            service.shell = root.facade;
            view = createTemporaryObject(windowComponent, root);
            // Match the core's post-creation facade assignment: the
            // constructor map turns arrays into QVariant sequences
            // (tst_settingfield's constructor fixture), not native arrays.
            view.shell = root.facade;
        }
        function cleanup() { view.destroy(); service.destroy(); wait(0); }
        function descendants(item) {
            let found = [];
            for (const child of item.children) found = found.concat([child], descendants(child));
            return found;
        }
        function sourceRows() {
            return descendants(view).filter(item => item.expandable !== undefined && item.focusItem !== undefined);
        }
        // The production host's read-then-act phase over Hyprland client
        // fixtures: Updates floats; another floating window above it covers
        // it, a workspace the monitor does not show hides it, and a tiled
        // one holding the keyboard does not. The control judges by keyboard
        // activation, which a tiled window's focus leaves false, so it
        // raises where one click must close.
        function test_toggle_raises_only_a_window_out_of_view_data() {
            const updates = (focus, workspace) => ({ address: "0xa1", mapped: true, hidden: false, floating: true, pinned: false, at: [400, 200], size: [800, 600], workspace: workspace || { id: 1, name: "1" }, monitor: 0, focusHistoryID: focus });
            const terminal = { address: "0xb2", mapped: true, hidden: false, floating: true, pinned: false, at: [500, 300], size: [600, 400], workspace: { id: 1, name: "1" }, focusHistoryID: 0 };
            const tiled = { address: "0xc3", mapped: true, hidden: false, floating: false, pinned: false, at: [0, 40], size: [1920, 1040], workspace: { id: 1, name: "1" }, focusHistoryID: 0 };
            return [
                { tag: "held task terminal above", clients: [updates(1), terminal], raised: true, control: false },
                { tag: "left open on another workspace", clients: [updates(0, { id: 2, name: "2" })], raised: true, control: false },
                { tag: "tiled window holds the keyboard", clients: [tiled, updates(1)], raised: false, control: false },
                { tag: "focus-check-control", clients: [tiled, updates(1)], raised: false, control: true }
            ];
        }
        function test_toggle_raises_only_a_window_out_of_view(data) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/Hosts/SummonHost.qml"), false);
            request.send();
            verify(request.responseText.length > 0, "read the production host");
            // Mount the shipped owner methods, as tst_polkit_prompt does;
            // the live stacking read is covered by the Updates smoke row.
            const parts = request.responseText.split("\n    Variants {");
            compare(parts.length, 2);
            let methods = parts[0];
            const registration = "    Component.onCompleted: Plugins.registerHost(kind, host)";
            compare(methods.split(registration).length, 2);
            methods = methods.replace(registration, "");
            const judge = "const view = state.ok ? Dispatch.windowInFront(state.clients, state.monitors, address) : state;";
            compare(methods.split(judge).length, 2, "the control reaches the stacking judge");
            if (data.control) methods = methods.replace(judge, "const view = { ok: true, front: instance.Window.window.active };");
            const host = Qt.createQmlObject(methods.replace("required property string kind", 'property string kind: "window"') + "\n}", root,
                Qt.resolvedUrl("../../shell/Hosts/SummonHost.qml"));
            // A hidden native window supplies Qt's real inactive attached
            // Window, as a tiled window's keyboard focus leaves Updates.
            // https://doc.qt.io/qt-6/qml-qtquick-window.html#active-prop
            const inactive = createTemporaryQmlObject('import QtQuick; import QtQuick.Window; Window { visible: false }', root);
            try {
                view.parent = inactive.contentItem;
                compare(view.Window.window.active, false);
                view.problem = "Keep the current refusal visible.";
                host.requests = { "vgs.updates": { payloadJson: "{}", anchored: false } };
                host.instances = { "vgs.updates": view };
                host.openIds = ["vgs.updates"];
                let focused = 0;
                host.rememberFocuser("vgs.updates", () => { focused += 1; });
                host.toggleRead("vgs.updates", view, "0xa1", { ok: true, clients: data.clients,
                    monitors: [{ id: 0, activeWorkspace: { id: 1, name: "1" }, specialWorkspace: { id: 0, name: "" } }] });
                if (data.control) expectFailContinue("", "a focus-only judge raises a window no floating window covers");
                compare([focused, host.openIds.indexOf("vgs.updates") !== -1], data.raised ? [1, true] : [0, false],
                    data.raised ? "a window out of view is raised and kept" : "a window in front closes");
                if (data.raised) {
                    compare(host.instances["vgs.updates"], view);
                    compare([view.problem, view.requestState], ["Keep the current refusal visible.", "idle"], "raising keeps the open page's state");
                }
            } finally {
                host.destroy();
                view.parent = root;
            }
        }
        // Restart-only expiry through the production service: UnitEnv.js
        // sets VGSHELL_STARTED_AT to 5000 ms, the case reads the outcome
        // before the boot time and boots at 9000 ms. The control publishes
        // the outcome it read unfiltered.
        function test_restart_only_outcome_expires_after_start_or_boot_data() {
            const outcome = (remedy, endedAt) => ({ version: 1, ended: "failed", title: "VGS could not restart",
                text: "Restart the computer when you are ready.", remedy: remedy, endedAt: endedAt });
            return [
                { tag: "ended before this shell started", outcome: outcome("computer-restart", 3000), shown: [false, false], control: false },
                { tag: "ended before this boot", outcome: outcome("shell-restart", 7000), shown: [true, false], control: false },
                { tag: "ended after this boot", outcome: outcome("computer-restart", 12000), shown: [true, true], control: false },
                { tag: "a failure no restart resolves", outcome: outcome("", 3000), shown: [true, true], control: false },
                { tag: "unfiltered-control", outcome: outcome("computer-restart", 3000), shown: [false, false], control: true }
            ];
        }
        function test_restart_only_outcome_expires_after_start_or_boot(data) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.updates/Service.qml"), false);
            request.send();
            let source = request.responseText;
            const filter = "lastRun: Logic.pendingOutcome(lastRun, shellStartedAt, bootedAt)";
            compare(source.split(filter).length, 2, "the control reaches the published outcome");
            if (data.control) source = source.replace(filter, "lastRun: lastRun");
            service.destroy();
            wait(0);
            root.values = {}; root.observed = []; root.handlers = {};
            service = Qt.createQmlObject(source, root, Qt.resolvedUrl("../../shell/plugins/vgs.updates/Service.qml"));
            service.shell = root.facade;
            compare(service.shellStartedAt, 5000, "the service reads the shell's start time");
            reader(service.statusPath).finishRead(snapshot(97));
            process("outcome").finish(0, 0, JSON.stringify(data.outcome), "");
            const beforeBoot = root.values.lastRun ?? null;
            reader(service.bootPath).finishRead("btime 9\n");
            const afterBoot = root.values.lastRun ?? null;
            if (data.control) expectFailContinue("", "an unfiltered outcome outlives its restart");
            compare([beforeBoot, afterBoot], data.shown.map(shown => shown ? data.outcome : null),
                "a restart-only outcome hides once a newer shell start or boot is read; others stay");
        }
        function test_last_run_keeps_title_and_sentence_apart() {
            root.values = { pending: 1, checking: false, lastCheck: Date.now(),
                checkState: { tone: "ok", text: "Updates available" },
                sources: [{ source: "pacman", label: "System", count: 1, error: null, packages: [] }],
                lastRun: { version: 1, ended: "failed", title: "VGS could not restart",
                    text: "Restart the computer when you are ready.", remedy: "computer-restart", endedAt: Date.now() } };
            // Columns apply child visibility and size changes during polish.
            // Wait for all nested positioners before measuring their gap:
            // https://doc.qt.io/qt-6/qml-qttest-testcase.html#waitForPolish-method
            verify(waitForPolish(view.Window.window));
            const labels = displayedTextItems(view);
            const title = labels.find(item => displayedText(item) === root.values.lastRun.title);
            const sentence = labels.find(item => displayedText(item) === root.values.lastRun.text);
            verify(title !== undefined && sentence !== undefined, "the banner renders both stored fields");
            compare(title.role, "bodyStrong");
            compare(sentence.role, "body");
            compare(sentence.textFormat, Text.PlainText);
            verify(title.mapToItem(view, 0, 0).y < sentence.mapToItem(view, 0, 0).y, "the title stands above its sentence");
            const banner = descendants(view).find(item => item.title === root.values.lastRun.title && item.plain === true);
            verify(banner !== undefined);
            const count = labels.find(item => displayedText(item) === "1 update");
            verify(count !== undefined);
            const countBottom = count.mapToItem(banner.parent, 0, count.height).y;
            compare(banner.mapToItem(banner.parent, 0, 0).y - countBottom, Theme.stack.titleSpace, "the banner stands the title's space under the summary");
        }
        // A failed check keeps the last known total beside an upright time
        // in the shared muted ink, and the notice banner counts the failed
        // checks.
        function test_failed_check_summary_data() {
            return [{ tag: "one", count: 1, summary: "1 check failed" },
                { tag: "several", count: 2, summary: "2 checks failed" }];
        }
        function test_failed_check_summary(data) {
            const now = Time.now.getTime();
            root.values = { lastCheck: now, checking: false, admission: "online",
                checkState: { tone: "warning", text: "Check failed" },
                sources: Array.from({ length: data.count }, (unused, index) =>
                    ({ source: "source-" + index, count: null, error: "exit=1", packages: [] })) };
            const labels = displayedTextItems(view).filter(item => item.role === "hint");
            const time = labels.find(item => displayedText(item).startsWith(" · "));
            verify(time !== undefined, "the summary keeps its time beside it");
            compare(time.text, " · just now");
            verify(Qt.colorEqual(time.color, Theme.color.textMuted));
            compare(time.font.italic, false);
            const summary = labels.find(item => item !== time && item.parent === time.parent);
            compare(displayedText(summary), "0 updates");
            compare(summary.lineCount, 1);
            verify(Qt.colorEqual(summary.color, Theme.color.text), "the heading takes no warning tint");
            const banner = descendants(view).find(item => item.objectName === "updates-check");
            compare([banner.visible, banner.tone, banner.title], [true, "warning", data.summary]);
        }
        // The footer stays one keyboard path, and the ongoing check adds
        // its spinner beside the source's existing result.
        function test_flyout_footer_and_checking_row() {
            startup();
            view.width = 700; view.height = 700;
            view.forceActiveFocus();
            wait(0);
            const controls = descendants(view);
            const all = controls.find(item => item.text === "Update all" && item.iconName === "download");
            const refresh = controls.find(item => item.label === "Refresh" && item.iconName === "refresh-cw");
            const log = controls.find(item => item.label === "Open last log" && item.iconName === "scroll-text");
            verify(all !== undefined && refresh !== undefined && log !== undefined);
            compare(all.parent, refresh.parent); compare(refresh.parent, log.parent);
            compare(Math.round(all.y + all.height / 2), Math.round(refresh.y + refresh.height / 2));
            compare(Math.round(refresh.y + refresh.height / 2), Math.round(log.y + log.height / 2));
            compare(refresh.tooltip, "Refresh"); compare(log.tooltip, "Open last log");
            compare(refresh.text, ""); compare(log.text, "");
            verify(all.width > refresh.width);
            let reachedRefresh = false, reachedLog = false;
            for (let step = 0; step < 24 && !(reachedRefresh && reachedLog); step++) {
                keyClick(Qt.Key_Tab);
                reachedRefresh = reachedRefresh || refresh.activeFocus;
                reachedLog = reachedLog || log.activeFocus;
            }
            verify(reachedRefresh && reachedLog, "both icon actions take keyboard focus");
            view.open("{}"); admission("online");
            checkStart(process("bin/check"), ["pacman"]);
            compare(refresh.lock.locked, true);
            verify(refresh.disabledReason !== "");
            wait(0);
            tryVerify(() => view.rows.length === 1 && sourceRows().length === 1, 1000,
                "the checking view constructs its one cached source row");
            const source = sourceRows()[0];
            const accessories = descendants(source.focusItem);
            const badge = accessories.find(item => item.displayedText !== undefined && item.tone !== undefined);
            const spinner = accessories.find(item => item.running !== undefined && item.size !== undefined);
            verify(badge !== undefined && spinner !== undefined);
            compare(badge.visible, true); compare(spinner.visible, true);
            compare(spinner.parent, badge.parent);
            const tip = spinner.children.find(child => child instanceof Tooltip);
            verify(tip !== undefined);
            compare(tip.anchorItem, source.focusItem);
            compare(tip.text, "Checking this source");
            const header = controls.find(item => item instanceof Spinner && item.description === "Checking for updates");
            verify(header !== undefined);
            compare(header.children.find(child => child instanceof Tooltip).text, "Checking for updates");
        }
        // Source diagnostics come from bin/check. Their rendered detail
        // adds a known cause alone, or stays absent when none is known.
        function test_failed_source_detail_data() {
            return [
                { tag: "unknown", error: "exit=1 network down", detail: "" },
                { tag: "absent", error: null, detail: "" },
                { tag: "timeout", error: "timeout=120", detail: "System packages did not answer within 2 minutes." },
                { tag: "missing tool", error: "helper-missing=checkupdates", detail: "To check system updates, VGS needs checkupdates." }
            ];
        }
        function test_failed_source_detail(data) {
            view.width = 700;
            root.values = { checking: false, checkState: { tone: "warning", text: "System failed" },
                sources: [{ source: "pacman", label: "System", count: null, error: data.error, packages: [] }] };
            tryVerify(() => view.rows.length === 1 && sourceRows().length === 1, 1000);
            const row = sourceRows()[0];
            compare(view.rows[0].detail, data.detail);
            compare(row.expandable, data.detail !== "");
            const details = () => displayedTextItems(row).filter(item => item.role === "hint").map(item => displayedText(item));
            compare(row.expanded, false);
            compare(details(), []);
            if (data.detail !== "") {
                row.expanded = true;
                tryVerify(() => details().includes(data.detail));
                compare(details(), [data.detail]);
            }
        }
        function test_source_rows_start_closed_and_open_without_a_chevron() {
            view.width = 700;
            const now = Date.now();
            const sources = [
                Logic.sourceRow("aur", 1, [{ name: "sample-package", old: "1", new: "2" }], now, null),
                Logic.sourceRow("vgs", 0, [{ name: "vgshell-git", old: "1", new: "2" }], now, null, { kind: "aurUpgrade" })
            ];
            root.values = Logic.publishValues({ checkedAt: now, error: null, sources: sources }, false, now, 0, "", "", "online");
            tryVerify(() => sourceRows().length === sources.length);
            const rows = sourceRows();
            const noteCount = () => displayedTextItems(view).filter(item => displayedText(item) === Logic.SYSTEM_FIRST_TEXT).length;
            compare(rows.map(row => row.expanded), [false, false]);
            compare(rows.map(row => row.chevron), [false, false]);
            compare(noteCount(), 0, "the window draws no system-first note");
            // The sources' Column places its rows at the next polish; until
            // then every row stands at its top and the click lands on the
            // last one built.
            verify(waitForPolish(view.Window.window), "the sources are laid out");
            mouseClick(rows[0].focusItem, 20, rows[0].focusItem.height / 2);
            compare(rows[0].expanded, true, "a click still opens a row with no chevron");
            tryVerify(() => displayedTextItems(view).some(item => displayedText(item) === "sample-package 1 → 2"));
            compare(noteCount(), 0);
        }
        function test_flyout_fits_content_up_to_cap() {
            startup();
            view.width = 700;
            view.height = Qt.binding(() => view.implicitHeight);
            tryVerify(() => sourceRows().length === 1, 1000);
            verify(waitForPolish(view.Window.window), "the collapsed window is laid out");
            const cap = Math.floor(Math.min(Theme.size.panel.maxHeight, OverlayState.windowRoom(view.screen).height));
            const footer = descendants(view).find(item => item.text === "Update all" && item.iconName === "download").parent;
            const compact = view.implicitHeight;
            verify(compact > 0 && compact < cap, "one collapsed source fits below the cap");
            compare(view.view.spinning, false, "no check runs, so the window keeps no notice room");
            verify(sourceRows()[0].expandable, "the package source can expand");
            sourceRows()[0].expanded = true;
            tryVerify(() => displayedTextItems(view).some(item => displayedText(item) === "old-package 1 → 2"), 1000,
                "the expanded source shows its package");
            tryVerify(() => view.implicitHeight > compact, 1000, "expanded package content grows the fitted window");
            const packages = Array.from({ length: 100 }, (unused, index) => ({ name: "package-" + index, old: "1", new: "2" }));
            // The service limits each published package list. Several
            // expanded package sources reach the real overflowing state.
            const now = Date.now();
            const sources = ["pacman", "aur", "flatpak"].map(source => Logic.sourceRow(source, packages.length, packages, now, null));
            root.values = Logic.publishValues({ checkedAt: now, error: null, sources: sources }, false, now, 0, "", "", "online");
            tryVerify(() => sourceRows().length === sources.length && view.rows.every(row => row.lines.length > 0), 1000);
            for (const row of sourceRows()) row.expanded = true;
            tryCompare(view, "implicitHeight", cap);
            const pane = descendants(view).find(item => item.scrollArea !== undefined && item.footerHeight !== undefined);
            verify(pane.scrollArea.contentHeight > pane.scrollArea.height, "overflow stays scrollable");
            const footerTop = footer.mapToItem(view, 0, 0).y;
            verify(footerTop >= 0 && footerTop + footer.height <= view.height, "the footer stays inside the capped window");
        }
        // The window maps once, at the height it asks for while the check
        // its opening starts runs; AppWindow requests no other. A check that
        // then fails draws its notice, and with room on screen every one of
        // seven sources, as the shots' fixture holds, still shows without
        // scrolling.
        function test_a_failed_check_keeps_every_source_in_the_opened_window() {
            const now = Date.now();
            const sources = ["pacman", "aur", "flatpak", "mise", "vgs", "plugins", "themes"].map(id => Logic.sourceRow(id, 1, [], now, null));
            startup(undefined, undefined, undefined, JSON.stringify({ checkedAt: now, error: null, sources: sources }));
            view.width = 700;
            view.open("{}");
            admission("online");
            const check = process("bin/check");
            compare(view.view.spinning, true, "the window opens while its check runs");
            view.height = view.implicitHeight;
            check.finish(1, 0, "", "updates-check: refused: pkg=exit=1\n");
            tryVerify(() => !view.view.spinning, 1000);
            const notice = descendants(view).find(item => item.objectName === "updates-check");
            verify(notice.visible, "the failed check draws its notice");
            tryVerify(() => sourceRows().length === sources.length, 1000);
            const pane = descendants(view).find(item => item.scrollArea !== undefined && item.footerHeight !== undefined);
            verify(pane.scrollArea.contentHeight <= pane.scrollArea.height + 0.5,
                "every source shows without scrolling: content " + pane.scrollArea.contentHeight + ", room " + pane.scrollArea.height);
        }
        function test_open_waits_for_startup_and_shows_each_source_as_it_answers() {
            view.open("{}");
            compare(view.view.state, "checking", "the opening frame is masked before startup reads answer");
            // The independent last-run read may run while refresh admission waits.
            compare(checks().length, 0, "startup reads precede every check");
            compare(ProcessRegistry.processes.filter(row => row.running && row.command.some(arg => String(arg).endsWith("connectivity.js"))).length,
                0, "startup reads precede connectivity admission");
            startup();
            compare(checks().length, 0, "admission precedes every check");
            admission("online");
            compare(service.requestCheck("ipc"), "queued", "open/manual requests join this refresh");
            const check = process("bin/check");
            checkStart(check, ["pacman", "aur"]);
            const during = Logic.windowRows(root.values)[0];
            compare([during.spinning, during.badge, during.lines.length, during.updatable], [true, "97", 1, false]);
            compare(Logic.widgetView(root.values, false).badge, "");
            const result = JSON.parse(snapshot(3));
            const aur = { source: "aur", count: 1, packages: [{ name: "new-tool", old: "2", new: "3" }], checkedAt: result.checkedAt, error: null };
            result.sources.push(aur);
            checkSource(check, aur);
            compare(view.rows.map(row => [row.source, row.spinning, row.badge, row.updatable]),
                [["pacman", true, "97", false], ["aur", false, "1", true]], "only the unfinished source spins");
            compare(view.rows[1].lines, ["new-tool 2 → 3"]);
            compare(check.running, true);
            checkSource(check, result.sources[0]);
            checkComplete(check, result);
            compare(service.checking, false);
            compare(root.values.pending, 4);
            compare(Logic.windowRows(root.values)[0].badge, "3");
            for (const values of root.observed) {
                if (values.checking === true) {
                    compare(Logic.widgetView(values, false).badge, "");
                } else if (values.admission === "online") {
                    compare(values.pending, 4, "the widget's next count belongs to the completed check");
                    compare(values.sources[0].count, 3);
                }
            }
            compare(checks().length, 0, "joining did not queue a duplicate");
        }
        function test_retry_requires_a_committed_timeout() {
            startup();
            view.open("{}");
            admission("online");
            const timedOut = { source: "pacman", count: null, packages: [], checkedAt: Date.now(), error: "timeout=120" };
            let check = process("bin/check");
            checkStart(check, ["pacman", "aur"]);
            checkSource(check, timedOut);
            check.finish(1, 0, "", "");
            compare(view.rows[0].detail, "System packages did not answer within 2 minutes.");
            compare(view.rows[0].retryable, false, "the timeout was published but the check never committed it");
            compare(root.facade.ipc.call("retry", "pacman"), "refused: check=source");
            compare(requests(), 0);

            view.refresh();
            admission("online");
            check = process("bin/check");
            checkStart(check, ["pacman"]);
            checkSource(check, timedOut);
            checkComplete(check, { checkedAt: Date.now(), sources: [timedOut], error: null });
            compare(view.rows[0].retryable, true);
            compare(root.facade.ipc.call("retry", "pacman"), "started");
            admission("online");
            compare(process("bin/check").command.slice(-2), ["--source", "pacman"]);
        }
        function test_failed_retry_keeps_the_committed_result_data() {
            return [
                { tag: "missing executable", state: "online", diagnostic: "reason=absent", detail: "A tool needed for this check is missing." },
                { tag: "command failure", state: "online", diagnostic: "unexpected", detail: "The retry failed." },
                { tag: "offline", state: "offline", detail: "The retry could not start without an internet connection." },
                { tag: "unreadable connectivity", state: "unavailable", detail: "VGS could not check internet access for the retry." }
            ];
        }
        function test_failed_retry_keeps_the_committed_result(data) {
            startup();
            view.open("{}");
            admission("online");
            const result = JSON.parse(snapshot(3));
            const timedOut = { source: "flatpak", count: null, packages: [], checkedAt: result.checkedAt, error: "timeout=120" };
            result.sources.push(timedOut);
            let check = process("bin/check");
            checkStart(check, ["pacman", "flatpak"]);
            for (const row of result.sources) checkSource(check, row);
            checkComplete(check, result);
            const state = root.values.checkState;
            const oldSystem = root.values.sources[0];
            const oldCadence = service.failedAt;

            compare(root.facade.ipc.call("retry", "flatpak"), "started");
            compare(view.rows[0].updatable, true, "retry admission keeps System available");
            admission(data.state);
            if (data.state === "online") {
                check = process("bin/check");
                checkStart(check, ["flatpak"]);
                checkSource(check, Object.assign({}, timedOut, { error: data.diagnostic }));
                compare(view.rows[1].retryable, true, "an uncommitted result cannot displace the original timeout");
                check.finish(2, 0, "", data.diagnostic);
            } else {
                compare(checks().length, 0);
            }
            compare(service.checking, false);
            compare(service.failedAt, oldCadence);
            compare(root.values.admission, "online");
            compare(root.values.checkState, state);
            compare(root.values.sources[0], oldSystem);
            compare(root.values.sources[1].error, "timeout=120");
            compare(view.rows[0].updatable, true);
            compare(view.rows[1].retryable, true);
            compare(view.rows[1].detail, "Flatpak did not answer within 2 minutes. " + data.detail);

            compare(root.facade.ipc.call("retry", "flatpak"), "started");
            admission("online");
            check = process("bin/check");
            const repeated = Object.assign({}, timedOut, { error: "timeout=60" });
            checkStart(check, ["flatpak"]);
            checkSource(check, repeated);
            checkComplete(check, Object.assign({}, result, { sources: [result.sources[0], repeated] }));
            compare(view.rows[1].detail, "Flatpak did not answer within 1 minute.");
            compare(view.rows[1].retryable, true);
            compare(view.rows[0].updatable, true);
        }
        function test_offline_and_unavailable_never_start_a_check_data() {
            return [{ tag: "offline", reader: "offline", state: "offline" }, { tag: "unavailable", reader: "unavailable", state: "unavailable" },
                { tag: "no state", reader: null, state: "unavailable" }];
        }
        function test_offline_and_unavailable_never_start_a_check(data) {
            startup(); view.open("{}"); admission(data.reader);
            compare(root.values.admission, data.state);
            compare(service.checking, false); compare(checks().length, 0);
            compare(root.values.pending, 97);
            verify(Logic.lastKnown(root.values));
            compare(Logic.windowRows(root.values)[0].updatable, false);
            verify(Logic.updateDisabledReason(root.values) !== "");
            view.refresh(); admission("online");
            compare(checks().length, 1, "Refresh retries the same admission path");
        }
        // A whole check that reached none of its sources, as under a real
        // outage that NetworkManager read LIMITED, is refused by bin/check
        // before it replaces status.json; the service keeps the last counts
        // over the failed rows it streamed and takes the short retry. One
        // source that answers commits the check.
        function test_a_check_that_reached_no_source_keeps_the_results_data() {
            return [{ tag: "every source unreachable", answered: false }, { tag: "one source answered", answered: true }];
        }
        function test_a_check_that_reached_no_source_keeps_the_results(data) {
            startup(); view.open("{}"); admission("online");
            finishCheck(3);
            compare([root.values.pending, service.failedAt], [3, -1]);
            compare(root.facade.ipc.call("check", ""), "started");
            admission("online");
            const check = process("bin/check");
            const result = JSON.parse(snapshot(5));
            result.sources = [Object.assign({}, result.sources[0], { count: data.answered ? 5 : null, packages: [], error: data.answered ? null : "fetch=failed" }),
                { source: "aur", label: "AUR", count: null, packages: [], checkedAt: result.checkedAt, error: "exit=1 stderr=error: error sending request for url (https://aur.archlinux.org/rpc)" }];
            checkStart(check, result.sources.map(row => row.source));
            for (const row of result.sources) checkSource(check, row);
            const before = Date.now();
            if (data.answered) checkComplete(check, result);
            else check.finish(1, 0, "", "updates-check: refused: check=unreachable\n");
            compare(service.checking, false);
            if (data.answered) {
                compare([root.values.pending, service.failedAt], [5, -1], "a check that reached a source commits");
            } else {
                compare(root.values.pending, 3, "the last counts stay");
                verify(service.failedAt >= before, "the short retry is scheduled");
                compare(root.values.checkState.tone, "danger");
            }
        }
        // A TUI run ends: the service reads its outcome, and starts the
        // run's check unless the run asked it.
        function endRun(endedAt) {
            service.shell = Object.assign({}, root.facade, { tui: { state: { update: { running: false, endedAt: endedAt } } } });
        }
        function test_a_run_that_checked_starts_no_second_check() {
            startup(); view.open("{}"); admission("online");
            compare(root.facade.ipc.call("check", "run"), "queued", "the run's own check joins the open's refresh");
            finishCheck(3);
            compare(root.values.checking, true);
            compare(root.values.pending, 97, "a refresh the run's check joined is replaced, never published");
            admission("online"); finishCheck(2);
            compare(root.values.pending, 2);
            endRun(1);
            compare(service.checking, false, "the run's end starts no third check");
            compare(checks().length, 0);
            const outcome = { version: 1, ended: "failed", title: "Flatpak failed", text: "Update again.", remedy: "", endedAt: 1000 };
            process("outcome").finish(0, 0, JSON.stringify(outcome), "");
            compare(root.values.lastRun, outcome, "the run's outcome is published");
            endRun(2);
            admission("online");
            compare(checks().length, 1, "a run that asked no check gets one at its end");
        }
        // The package log's two views: the watch keeps its path, and the
        // reader holds it only while a read is out.
        function packageLogView(watching) {
            const found = Array.from(service.data).filter(row => row.path === service.packageLogPath && row.watchChanges === watching);
            compare(found.length, 1);
            return found[0];
        }
        function readPackageLog(text) {
            const file = packageLogView(false);
            if (text === null) file.failRead(FileViewError.FileNotFound);
            else file.finishRead(text);
        }
        // The settle wait ends at once; `changed` requires a change to have
        // started it.
        function settle(changed) {
            const timer = Array.from(service.data).find(row => row.objectName === "packageLogSettle");
            if (changed) verify(timer.running, "a log change waits for the log to settle");
            timer.stop();
            timer.triggered();
        }
        function requests() {
            return ProcessRegistry.processes.filter(row => row.running && row.command.some(arg => String(arg).endsWith("connectivity.js"))).length;
        }
        function completed(second) { return "[2026-11-21T05:50:" + second + "-0800] [ALPM] transaction completed\n"; }
        function mesaUpgrade() {
            return "[2026-11-21T05:50:20-0800] [ALPM] transaction started\n"
                + "[2026-11-21T05:50:21-0800] [ALPM] upgraded mesa (24.1-1 -> 24.1-2)\n" + completed(22);
        }
        function finishRestartJudge(input, output, code) {
            const judge = process("reboot");
            const writes = judge.written.length;
            verify(judge.stdinEnabled);
            judge.started();
            compare(judge.written.slice(writes), [input]);
            compare(judge.stdinEnabled, false, "the facts reader can finish its read");
            judge.finish(code ?? 0, 0, output, "");
        }
        function compareRestart(owed, unread) {
            const reading = root.values.restartReading;
            compare([reading.owed, reading.unread], [owed, unread]);
            const callout = findChild(view, "updates-run");
            verify(callout !== null);
            compare(callout.visible, owed || unread);
            if (owed) verify(callout.text.includes("Restart the computer to finish installing"));
        }

        function test_package_log_restart_reading_data() {
            const oldBoot = Date.UTC(2026, 10, 21, 13, 50, 20) / 1000;
            return [
                { tag: "upgrade after this boot", boot: oldBoot, log: mesaUpgrade(), judge: true, owed: true, unread: false },
                { tag: "no package changed", boot: oldBoot, log: completed(22), owed: false, unread: false },
                { tag: "boot after the upgrade", boot: oldBoot + 3, log: mesaUpgrade(), owed: false, unread: false },
                { tag: "unreadable log", boot: oldBoot, error: FileViewError.PermissionDenied, owed: false, unread: true },
                { tag: "log missing on Arch", boot: oldBoot, error: FileViewError.FileNotFound, owed: false, unread: true },
                { tag: "no pacman on this host", boot: oldBoot, error: FileViewError.FileNotFound, nonArch: true, owed: false, unread: false },
                { tag: "missing-history-reading-control", boot: oldBoot, log: mesaUpgrade(), control: true, owed: true, unread: false }
            ];
        }
        // expected-log: updates: package log unreadable: -- the permission-denied case
        function test_package_log_restart_reading(data) {
            if (data.control) {
                const url = Qt.resolvedUrl("../../shell/plugins/vgs.updates/Service.qml");
                const request = new XMLHttpRequest();
                request.open("GET", url, false);
                request.send();
                const judgement = "judgeRestart(reading === null ? null : reading.changes);";
                const source = request.responseText;
                compare(source.split(judgement).length, 2, "the control reaches the package-log judgement");
                service.destroy();
                wait(0);
                service = Qt.createQmlObject(source.replace(judgement, ""), root, url);
                service.shell = root.facade;
            }
            if (data.nonArch) service.shell = Object.assign({}, root.facade, { requirements: { missing: ["pacman-conf"] } });
            startup(data.boot);
            if (data.error === undefined) readPackageLog(data.log);
            else packageLogView(false).failRead(data.error);
            if (data.judge) finishRestartJudge("upgrade mesa\n", "reboot mesa\n");
            else verify(!ProcessRegistry.processes.some(row => row.running && row.command.includes("reboot")));
            compare(requests(), 0, "the first read still starts no update check");
            if (data.control) {
                expectFailContinue("", "the original refresh-only read shows no owed restart");
                compare(root.values.restartReading.owed, data.owed);
                return;
            }
            compareRestart(data.owed, data.unread);
        }
        function rebuildService() {
            service.destroy();
            wait(0);
            root.values = {}; root.handlers = {};
            service = createTemporaryObject(serviceComponent, root);
            service.shell = root.facade;
        }

        // An outside update reaches the existing watch. The log rotates
        // before the shell restarts, so only the boot's saved result survives.
        function test_package_log_restart_survives_shell_restart() {
            const boot = Date.UTC(2026, 10, 21, 13, 50, 20) / 1000;
            startup(boot);
            readPackageLog("");
            compareRestart(false, false);
            packageLogView(true).change();
            settle(true);
            readPackageLog(mesaUpgrade());
            finishRestartJudge("upgrade mesa\n", "reboot mesa\n");
            compareRestart(true, false);
            const saved = reader(service.restartMarkerPath).disk;
            packageLogView(true).change();
            settle(true);
            readPackageLog("");
            compareRestart(true, false);
            rebuildService();
            startup(boot, fixtureBootId, saved);
            readPackageLog("");
            compareRestart(true, false);
            rebuildService();
            startup(boot + 3, "22222222-2222-4222-8222-222222222222", saved);
            readPackageLog("");
            compareRestart(false, false);
        }
        function test_engine_repair_defers_owed_restart() {
            startup(10, fixtureBootId, fixtureBootId + "\n");
            compareRestart(true, false);
            const pending = { version: 1, ended: "failed", title: "Quickshell engine needs attention",
                text: "VGS could not build vgshell-quickshell. Run Update all and wait for it to succeed before you restart the shell.",
                remedy: "update-all", endedAt: 3000 };
            service.readOutcome();
            process("outcome").finish(0, 0, JSON.stringify(pending), "");
            compare(root.values.lastRun, pending, "engine repair remains due across shell and boot changes");
            verify(root.values.restartReading.owed, "the reboot debt is retained");
            const callout = findChild(view, "updates-run");
            verify(callout !== null && callout.visible);
            compare(callout.title, pending.title);
            verify(!callout.text.includes("Restart the computer to finish installing"), "the window withholds the reboot advice during engine repair");

            const repaired = { version: 1, ended: "finished", title: "", text: "", remedy: "", endedAt: 12000 };
            service.readOutcome();
            process("outcome").finish(0, 0, JSON.stringify(repaired), "");
            compare(root.values.lastRun, repaired);
            compareRestart(true, false);
        }
        function test_daily_repair_defers_owed_restart() {
            startup(10, fixtureBootId, fixtureBootId + "\n");
            compareRestart(true, false);
            const daily = { status: "failed", cause: "Quickshell was built for another Qt version.",
                endedAt: 12000, logRun: "7-1", restartHeld: true };
            service.readAutoOutcome();
            process("auto-outcome").finish(0, 0, JSON.stringify(daily), "");
            const notice = findChild(view, "updates-auto");
            const reboot = findChild(view, "updates-run");
            const warning = "Choose Update all before you restart VGS.";
            verify(notice.visible && notice.text.includes(warning));
            verify(root.values.restartReading.owed && !reboot.visible, "the hold starts before the probe returns");
            process("engine-qt").finish(0, 0, "state mismatch\n", "");
            verify(!reboot.visible);

            const finished = { version: 1, ended: "finished", title: "", text: "", remedy: "", endedAt: 15000 };
            service.shell = Object.assign({}, root.facade, { tui: { state: {
                "update-source": { running: false, code: 0, endedAt: new Date(16000).toISOString() }
            } } });
            process("outcome").finish(0, 0, JSON.stringify(finished), "");
            process("engine-qt").finish(0, 0, "state mismatch\n", "");
            verify(root.values.restartReading.owed && !reboot.visible, "a source run alone cannot release the hold");

            service.readOutcome();
            process("outcome").finish(0, 0, JSON.stringify(finished), "");
            const stale = process("engine-qt");
            startTui("update");
            stale.finish(0, 0, "state match\n", "");
            verify(!reboot.visible, "an older probe cannot release advice during Update all");
            endRun(new Date(19000).toISOString());
            process("outcome").finish(0, 0, JSON.stringify(Object.assign({}, finished, { endedAt: 18000 })), "");
            verify(!reboot.visible);
            process("engine-qt").finish(0, 0, "state match\n", "");
            compareRestart(true, false);
            const kept = root.values.lastAuto;
            compare([kept.status, kept.cause, kept.logRun, kept.restartHeld], [daily.status, daily.cause, daily.logRun, true]);
            verify(notice.visible && !notice.text.includes(warning));
            compare(notice.linkText, "See log");
        }
        // expected-log: updates: reboot-packages=unread exit=1 -- the facts reader is refused
        function test_reboot_read_failure_keeps_an_owed_restart() {
            startup();
            readPackageLog(mesaUpgrade());
            finishRestartJudge("upgrade mesa\n", "reboot mesa\n");
            packageLogView(true).change();
            settle(true);
            readPackageLog(mesaUpgrade());
            finishRestartJudge("upgrade mesa\n", "", 1);
            compareRestart(true, true);
        }

        function startTui(name) {
            service.shell = Object.assign({}, root.facade, { tui: { state: { [name]: { running: true, endedAt: null } } } });
        }
        function test_daily_schedule_data() {
            return [{ tag: "shipped fields", control: false }, { tag: "without Auto update", control: true }];
        }
        function test_daily_schedule(data) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.updates/manifest.json"), false);
            request.send();
            const raw = JSON.parse(request.responseText);
            if (data.control) {
                delete raw.schema.autoUpdate;
                delete raw.schema.autoTime;
                delete raw.settings.autoUpdate;
                delete raw.settings.autoTime;
                delete raw.status.accessState.setting;
                delete raw.status.autoSupport.setting;
                for (const key of ["autoSystem", "autoMise", "autoAur", "autoVgs"]) {
                    delete raw.schema[key];
                    delete raw.settings[key];
                }
                for (const requirement of raw.requirements)
                    if (requirement.setting === "autoUpdate") delete requirement.setting;
            }
            const judged = PluginLogic.validateManifest(raw, "/updates");
            verify(judged.ok, judged.error);
            const manifest = judged.manifest;
            if (data.control) expectFailContinue("", "the previous Schedule has no switch or time");
            compare([manifest.schema.autoUpdate?.type, manifest.schema.autoTime?.type], ["boolean", "enum"]);
            if (data.control) return;
            let user = {};
            let runs = 0;
            const grants = [];
            const facade = Object.assign({}, root.facade, {
                autoUpdate: { run: () => { runs += 1; return "ok"; },
                    autoGrantReport: PluginLogic.autoGrantReport, systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true),
                    access: { pending: false, result: "idle" },
                    retryAccess: () => { grants.push("retry"); return "ok"; } }
            });
            const toggle = createTemporaryObject(settingComponent, root, { key: "autoUpdate" });
            const time = createTemporaryObject(settingComponent, root, { key: "autoTime" });
            toggle.spec = manifest.schema.autoUpdate;
            time.spec = manifest.schema.autoTime;
            function deliver() {
                const settings = PluginLogic.deliveredSettings(user, manifest).settings;
                service.shell = Object.assign({}, facade, { settings: settings });
                toggle.value = settings.autoUpdate;
                time.value = settings.autoTime;
                time.visible = !PluginLogic.withheldFields(manifest, root.values, settings).includes(time.key);
            }
            function save(key, value) {
                compare(PluginLogic.settingRefusal(manifest, key, value), "");
                user = PluginLogic.withSetting(user, manifest, key, value, {});
                deliver();
            }
            // The manager retains the previous value while the terminal
            // runs. Only the fixture's explicit confirmation writes it.
            function pressSwitch(value) {
                facade.autoUpdate.access = { pending: true, result: "pending", wanted: value };
                deliver();
            }
            function confirmSwitch() {
                const wanted = facade.autoUpdate.access.wanted;
                save(toggle.key, wanted);
                facade.autoUpdate.access = { pending: false, result: "saved", wanted: wanted };
                deliver();
                process("auto-status").finish(0, 0, "auto-access=inactive\n", "");
            }
            // What the page draws of the access in each of its two places.
            function attention() {
                return SetupState.setupProblems(PluginLogic.statusRows(manifest, root.values), [], { enabled: true, startState: "running", failureExplanation: "" })
                    .map(row => [row.key, row.kind, row.text, row.buttons.map(button => button.label)]);
            }
            function underSwitch() {
                return PluginLogic.statusRows(manifest, root.values).filter(row => row.setup === "optional" && row.setting === "autoUpdate").map(row => row.key);
            }
            // The source switches the page draws now, with their values.
            function sources() {
                const settings = PluginLogic.deliveredSettings(user, manifest).settings;
                const withheld = PluginLogic.withheldFields(manifest, root.values, settings);
                return ["autoSystem", "autoMise", "autoAur", "autoVgs"].filter(key => !withheld.includes(key)).map(key => settings[key]);
            }
            toggle.apply.connect(pressSwitch);
            time.apply.connect(value => save(time.key, value));
            deliver();
            const control = descendants(toggle).find(item => item instanceof Switch);
            const selector = descendants(time).find(item => item instanceof Select);
            compare([control.checked, time.visible, service.autoDue], [false, false, 0]);
            compare([attention(), underSwitch(), sources()], [[], [], []]);
            control.click();
            compare([control.checked, time.visible, root.values.accessState.pending], [false, false, true]);
            compare(attention(), []);
            confirmSwitch();
            compare([control.checked, time.visible, time.value, runs], [true, true, "03:00", 0]);
            compare(sources(), [true, true, true, true]);
            compare(selector.model[selector.currentIndex].value, "03:00");
            verify(service.autoDue > Date.now());
            compare(grants, []);
            // Access not given yet is one step to do, with no Failed tag.
            const access = PluginLogic.statusRows(manifest, root.values).find(row => row.key === "autoAccess");
            compare([access.setup, access.action.offered], ["required", true]);
            compare(attention(), [["autoAccess", "todo", "System packages wait for your permission. Developer tools can still update.", ["Allow"]]]);
            compare(underSwitch(), []);
            const press = PluginLogic.statusActionRequest(manifest, manifest.id, true, root.values, access.key);
            compare(press.kind, "handler");
            compare(root.handlers.setup(press), "ok");
            compare(grants, ["retry"]);
            selector.activated(selector.model.findIndex(row => row.value === "16:00"));
            compare([time.value, runs, new Date(service.autoDue).getHours()], ["16:00", 0, 16]);
            // A setup that failed says so. Given access leaves Needs attention.
            facade.autoUpdate.access = { pending: false, result: "failed", wanted: true };
            deliver();
            process("auto-status").finish(0, 0, "auto-access=inactive\n", "");
            compare(attention(), [["autoAccess", "failed", "Needs your permission. The change did not finish. Choose Allow to try again.", ["Allow"]]]);
            facade.autoUpdate.access = { pending: false, result: "repaired", wanted: true };
            deliver();
            process("auto-status").finish(0, 0, "auto-access=active\n", "");
            compare([attention(), underSwitch(), root.values.accessState.text], [[], ["accessState"], "Allowed"]);
            const due = service.autoDue;
            control.click();
            compare([control.checked, time.visible], [true, true]);
            confirmSwitch();
            compare([control.checked, time.visible, service.autoDue], [false, false, 0]);
            compare([attention(), underSwitch()], [[], []]);
            const originalClock = Time.now;
            Time.now = new Date(due);
            compare(runs, 0);
            control.click();
            confirmSwitch();
            compare([time.value, runs], ["16:00", 0]);
            const first = service.autoDue;
            Time.now = new Date(first - 60000);
            compare(runs, 0);
            Time.now = new Date(first);
            Time.now = new Date(first + 1000);
            compare(runs, 1);
            const missed = service.autoDue;
            Time.now = new Date(missed + 60000);
            compare(runs, 1);
            verify(service.autoDue > Time.now.getTime());
            Time.now = originalClock;
        }
        function test_non_arch_schedule_data() {
            return [{ tag: "Fedora" }, { tag: "Debian" }, { tag: "NixOS" }];
        }
        function test_non_arch_schedule(data) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.updates/manifest.json"), false);
            request.send();
            const manifest = PluginLogic.validateManifest(JSON.parse(request.responseText), "/updates").manifest;
            let runs = 0;
            const facade = Object.assign({}, root.facade, {
                requirements: { missing: ["checkupdates", "pacman-conf"] },
                status: Object.assign({}, root.facade.status, { viewed: true }),
                autoUpdate: { systemAvailable: false, systemUpgrade: true, autoRight: settings => PluginLogic.autoRight(settings, false),
                    access: { pending: false, result: "idle" }, run: () => { runs += 1; return "ok"; } }
            });
            for (const enabled of [false, true]) {
                const settings = Object.assign({}, manifest.settings, { autoUpdate: enabled, autoSystem: true });
                service.shell = Object.assign({}, facade, { settings });
                verify(service.registered, data.tag);
                const hidden = PluginLogic.withheldFields(manifest, root.values, settings);
                verify(hidden.includes("autoSystem"));
                compare(hidden.includes("autoMise"), !enabled);
                compare(service.rightDue, false);
                compare(root.values.autoAccess.action, undefined);
                verify(hidden.includes("aurCommand"));
                verify(!hidden.includes("snapshot"));
                compare(root.values.autoSupport.available, false);
                compare(root.values.autoSupport.hint, "Auto update can install system packages only on Arch. On this computer, it updates only developer tools.");
                compare(ProcessRegistry.processes.filter(row => row.running && row.command.includes("auto-status")).length, 0);
            }
            service.shell = Object.assign({}, service.shell, { autoUpdate: Object.assign({}, service.shell.autoUpdate, { systemUpgrade: false }) });
            compare(root.values.snapshotOptions, "absent");
            service.autoTick(service.autoDue);
            compare(runs, 1);
        }
        function test_manager_detection_loses_and_recovers_access() {
            const settings = { autoUpdate: true, autoSystem: true, autoTime: "03:00" };
            const calls = [];
            function deliver(available) {
                service.shell = Object.assign({}, root.facade, { settings, autoUpdate: {
                    systemAvailable: available, autoRight: value => PluginLogic.autoRight(value, available),
                    autoGrantReport: PluginLogic.autoGrantReport, access: { pending: false, result: "idle" },
                    retryAccess: () => { calls.push("repair"); return "ok"; }
                } });
            }
            function finish(grant) {
                while (service.grantState === "checking") process("auto-status").finish(0, 0, "auto-access=" + grant + "\n", "");
            }
            deliver(true);
            finish("active");
            compare(root.values.accessState.text, "Allowed");
            deliver(null);
            finish("active");
            compare([root.values.systemSchedule, root.values.autoAccess.action], ["absent", "remove"]);
            compare(root.handlers.setup({ key: "autoAccess", action: "retry" }), "refused: action=autoAccess reason=unavailable");
            compare(root.handlers.setup({ key: "autoAccess", action: "remove" }), "ok");
            compare(calls, ["repair"]);
            deliver(false);
            compare(root.values.autoAccess.action, undefined);
            deliver(true);
            finish("inactive");
            compare([root.values.systemSchedule, root.values.autoAccess.action], ["present", "retry"]);
        }
        function test_auto_access_reads_only_when_needed_and_discards_old_answers() {
            const access = { pending: false, result: "idle" };
            const facade = Object.assign({}, root.facade, { settings: { autoUpdate: false },
                autoUpdate: { access: access, autoGrantReport: PluginLogic.autoGrantReport, systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), retryAccess: () => "ok" } });
            service.shell = facade;
            compare(service.grantState, "unread");
            compare(ProcessRegistry.processes.filter(row => row.running && row.command.includes("auto-status")).length, 0);
            service.shell = Object.assign({}, facade, { status: Object.assign({}, facade.status, { viewed: true }) });
            const reader = process("auto-status");
            compare(reader.command, [service.vgshellPath, "sudo", "auto-status"]);
            compare(reader.stdinEnabled, false);
            reader.finish(1, 0, "", "sudo: a password is required");
            compare([service.grantState, root.values.accessState.tone, root.values.autoAccess.action], ["unknown", "info", undefined]);
            service.readAutoAccess();
            service.shell = Object.assign({}, facade, { autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), access: { pending: true, result: "pending" } } });
            reader.finish(0, 0, "auto-access=inactive\n", "");
            compare([reader.running, root.values.accessState.pending], [false, true]);
            service.shell = Object.assign({}, facade, { autoUpdate: { access: { pending: false, result: "unconfirmed" },
                autoGrantReport: PluginLogic.autoGrantReport, systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), retryAccess: () => "ok" } });
            compare(reader.running, true);
            reader.failStart();
            compare([service.grantState, root.values.autoAccess.action], ["unknown", "remove"]);
            service.readAutoAccess();
            reader.finish(0, 0, "auto-access=active\n", "");
            compare([root.values.autoAccess.tone, root.values.accessState.hidden, root.values.autoAccess.action], ["danger", true, "remove"]);
            compare(root.handlers.setup({ key: "autoAccess", action: "retry" }), "refused: action=autoAccess reason=unavailable");
            compare(root.handlers.setup({ key: "autoAccess", action: "remove" }), "ok");
            service.readAutoAccess();
            reader.finish(0, 0, "auto-access=inactive\n", "");
            compare(root.values.autoAccess.action, undefined);
        }
        // The right belongs to System packages. The daily run itself keeps
        // its slot for the other sources.
        function test_access_follows_the_system_switch_data() {
            return [
                { tag: "both on", settings: { autoUpdate: true, autoSystem: true }, grant: "inactive", action: "retry" },
                { tag: "System packages off", settings: { autoUpdate: true, autoSystem: false }, grant: "inactive", action: undefined },
                { tag: "System packages off, right left over", settings: { autoUpdate: true, autoSystem: false }, grant: "active", action: "remove" }
            ];
        }
        function test_access_follows_the_system_switch(data) {
            service.shell = Object.assign({}, root.facade, { settings: Object.assign({ autoTime: "03:00" }, data.settings),
                status: Object.assign({}, root.facade.status, { viewed: true }),
                autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), autoGrantReport: PluginLogic.autoGrantReport,
                    access: { pending: false, result: "idle" }, retryAccess: () => "ok" } });
            // A later read replaces one that is still in flight.
            while (service.grantState === "checking") process("auto-status").finish(0, 0, "auto-access=" + data.grant + "\n", "");
            compare(root.values.autoAccess.action, data.action);
            compare(root.values.accessState.hidden, true);
            verify(service.autoDue > Date.now());
            if (data.action !== undefined) compare(root.handlers.setup({ key: "autoAccess", action: data.action }), "ok");
        }

        // A host for the plugin's one panel, with SummonHost's order: a
        // summon of an open panel hands it the new payload, and every way
        // out calls close() once.
        property var panel: null
        property var opened: []
        // A layer surface is one pixel wide until the compositor configures it.
        property real panelWidth: 480
        function dropPanel() {
            const gone = panel;
            panel = null;
            gone.close();
            gone.destroy();
        }
        function promptShell(extra) {
            return Object.assign({}, root.facade, {
                surfaces: {
                    summon: (kind, payload) => {
                        if (panel === null) {
                            panel = questionComponent.createObject(root, { width: panelWidth, height: 600 });
                            panel.shell = service.shell;
                        }
                        panel.open(payload);
                        return "ok";
                    },
                    hide: kind => {
                        if (kind !== "panel" || panel === null) return "ok";
                        if (panel.holdsHide()) return "refused: held=vgs.updates";
                        dropPanel();
                        return "ok";
                    }
                },
                tui: { state: {}, run: (name, args) => { opened.push([name, args]); return "ok"; } },
                autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: { running: false, endedRun: "7-1", endedAt: "2026-11-21T12:00:00.000Z" } }
            }, extra);
        }
        function record(lists) {
            return Object.assign({ run: "7-1", open: true, reviewed: true, ready: [], flagged: [], waiting: [] }, lists);
        }
        readonly property var clean: ({ base: "one", tree: "aa", names: ["one"], version: "2", reviewed: true })
        readonly property var flagged: ({ base: "two", tree: "bb", names: ["two", "two-docs"], version: "3", reviewed: true, concerns: ["It downloads a program."], brings: ["helper"] })
        // A later read replaces one that is still in flight.
        function answerRecord(reading) {
            verify(writer("prepared") !== undefined, "the service reads the record");
            while (writer("prepared") !== undefined) writer("prepared").finish(0, 0, JSON.stringify(reading), "");
        }
        function button(text) { return descendants(panel).find(item => item.text === text && typeof item.clicked === "function" && item.visible); }
        function writer(word) { return ProcessRegistry.processes.find(row => row.running && row.command[2] === word); }
        function pending(word) { return ProcessRegistry.processes.filter(row => row.running && row.command[1] === "pkg" && row.command[2] === word).map(row => row.command.slice(3)); }
        // A shell start: the service reads the record and asks what is owed.
        function startPrompt(reading, extra) {
            opened = [];
            panel = null;
            service.destroy();
            wait(0);
            ProcessRegistry.clear();
            service = createTemporaryObject(serviceComponent, root);
            service.shell = promptShell(extra);
            answerRecord(reading);
        }
        function endPrompt() { if (panel !== null) dropPanel(); wait(0); }

        function test_prompt_opens_only_while_it_is_owed_data() {
            return [{ tag: "owed", open: true }, { tag: "closed before", open: false }];
        }
        function test_prompt_opens_only_while_it_is_owed(data) {
            startPrompt(record({ open: data.open, ready: [clean] }));
            compare(panel !== null, data.open);
            endPrompt();
        }
        function test_prompt_opens_at_the_end_of_the_run() {
            startPrompt(record({ run: null, open: false }), { autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: { running: true, startedAt: "2026-11-21T12:00:00.000Z", endedRun: null } } });
            compare([panel, pending("prepared").length], [null, 0]);
            service.shell = promptShell();
            answerRecord(record({ ready: [clean] }));
            compare(panel.question, "prepared");
            endPrompt();
        }
        function test_prompt_shows_every_state_and_starts_away_from_the_buttons() {
            startPrompt(record({ ready: [clean], flagged: [flagged], waiting: [{ names: ["three"], reason: "It needs four first." }] }));
            verify(waitForPolish(panel.Window.window));
            const lines = displayedTextItems(panel).map(item => displayedText(item));
            for (const line of ["one", "2", "two, two-docs", "3\nIt downloads a program.\nAlso installs helper.", "three", "It needs four first."])
                verify(lines.includes(line), "the prompt shows " + line);
            // Each group's first package stands as far under its heading.
            const topOf = text => displayedTextItems(panel).find(item => displayedText(item) === text).mapToItem(panel, 0, 0).y;
            const gaps = [["Ready", "one"], ["The AI found a concern", "two, two-docs"], ["Waiting", "three"]].map(pair => topOf(pair[1]) - topOf(pair[0]));
            compare(gaps, [gaps[0], gaps[0], gaps[0]]);
            compare([button("Install") !== undefined, button("Update anyway") !== undefined, button("Leave it out") !== undefined], [true, true, true]);
            panel.initialFocus.forceActiveFocus(Qt.OtherFocusReason);
            for (const key of [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space]) keyClick(key);
            compare(opened, []);
            keyClick(Qt.Key_Tab);
            verify(!panel.initialFocus.activeFocus, "Tab leaves the body");
            endPrompt();
        }
        function test_prompt_says_when_nothing_was_reviewed_data() {
            return [{ tag: "all reviewed", reviewed: [true, true], notices: 0, rows: 0 },
                { tag: "one not reviewed", reviewed: [true, false], notices: 0, rows: 1 },
                { tag: "none reviewed", reviewed: [false, false], notices: 1, rows: 0 }];
        }
        function test_prompt_says_when_nothing_was_reviewed(data) {
            const other = Object.assign({}, clean, { names: ["five"], reviewed: data.reviewed[1] });
            startPrompt(record({ ready: [Object.assign({}, clean, { reviewed: data.reviewed[0] }), other], reviewed: data.reviewed.includes(true) }));
            compare(descendants(panel).filter(item => item.tone === "warning" && item.visible && item.linkText !== undefined).length, data.notices);
            // Only the package itself carries the line.
            const said = descendants(panel).filter(item => item.detail !== undefined && item.detail.includes("\n"));
            compare(said.map(item => item.text), data.rows === 0 ? [] : ["five"]);
            endPrompt();
        }
        function test_prompt_closing_installs_nothing() {
            startPrompt(record({ ready: [clean] }));
            button("Close").clicked();
            tryVerify(() => pending("prepared-close").length === 1);
            compare([panel, pending("prepared-close"), opened], [null, [["7-1"]], []]);
            writer("prepared-close").finish(0, 0, "ok\n", "");
            answerRecord(record({ open: false, ready: [clean] }));
            compare(panel, null);
            // Updates keeps the names and the way back.
            compare(root.handlers["prepared-show"](""), "ok");
            compare(panel.question, "prepared");
            endPrompt();
        }
        // expected-log: updates: prepared-close refused: prepared=run -- the runner refuses the close
        function test_prompt_stays_closed_when_the_close_is_not_saved() {
            startPrompt(record({ ready: [clean] }));
            button("Close").clicked();
            tryVerify(() => pending("prepared-close").length === 1);
            writer("prepared-close").finish(1, 0, "", "refused: prepared=run");
            answerRecord(record({ ready: [clean] }));
            compare(panel, null);
        }
        function test_prompt_install_and_update_anyway_open_the_terminal_data() {
            return [
                { tag: "Install", args: [] },
                { tag: "Update anyway", args: ["--anyway", "two", "bb"] }
            ];
        }
        function test_prompt_install_and_update_anyway_open_the_terminal(data) {
            startPrompt(record({ ready: [clean], flagged: [flagged] }));
            button(data.tag).clicked();
            wait(0);
            compare([panel, opened, pending("prepared-close")], [null, [["prepared", data.args]], []]);
            service.shell = promptShell({ tui: { state: { prepared: { running: true, endedAt: null } } } });
            service.shell = promptShell({ tui: { state: { prepared: { running: false, code: 0, endedAt: "2026-11-21T13:00:00.000Z" } } } });
            // The terminal's end asks about what is still open.
            answerRecord(record({ flagged: [flagged] }));
            compare([panel.question, button("Install")], ["prepared", undefined]);
            endPrompt();
        }
        function test_prompt_leaves_a_package_out() {
            startPrompt(record({ ready: [clean], flagged: [flagged] }));
            button("Leave it out").clicked();
            compare(pending("prepared-leave"), [["two", "bb"]]);
            compare(button("Leave it out").lock.locked, true);
            writer("prepared-leave").finish(0, 0, "ok\n", "");
            answerRecord(record({ ready: [clean] }));
            compare([button("Leave it out"), button("Install") !== undefined], [undefined, true]);
            endPrompt();
            // Leaving out the last one ends the question without a close.
            startPromptAgain(record({ flagged: [flagged] }));
            button("Leave it out").clicked();
            writer("prepared-leave").finish(0, 0, "ok\n", "");
            answerRecord(record({ open: false }));
            wait(0);
            compare([panel, pending("prepared-close")], [null, []]);
        }
        function startPromptAgain(reading) {
            writer("prepared-close").finish(0, 0, "ok\n", "");
            answerRecord(reading);
        }
        // expected-log: updates: prepared-leave refused: prepared=recipe -- the runner refuses the answer
        function test_prompt_says_when_an_answer_is_not_saved() {
            startPrompt(record({ flagged: [flagged] }));
            button("Leave it out").clicked();
            writer("prepared-leave").finish(1, 0, "", "refused: prepared=recipe");
            answerRecord(record({ flagged: [flagged] }));
            verify(panel.problem !== "");
            compare(button("Leave it out").lock.locked, false);
            endPrompt();
        }
        // expected-log: updates: prepared refused: prepared=unreadable -- the runner cannot read its record
        function test_unread_record_is_not_an_empty_one() {
            service.lastAuto = { status: "finished", unchanged: 0, updated: 0, endedAt: 1, logRun: null };
            opened = [];
            panel = null;
            service.shell = promptShell();
            process("auto-outcome").finish(0, 0, JSON.stringify(service.lastAuto), "");
            process("prepared").finish(1, 0, "", "refused: prepared=unreadable");
            compare([panel, root.values.lastAuto.unread], [null, true]);
        }
        // One panel, two questions: the later one waits, and leaving the
        // Settings page hides only the restart question.
        function test_one_question_waits_for_the_other_data() {
            return [{ tag: "prepared first", first: "prepared", second: "restart" }, { tag: "restart first", first: "restart", second: "prepared" }];
        }
        function test_one_question_waits_for_the_other(data) {
            const viewed = Object.assign({}, root.facade.status, { viewed: true });
            const needed = { system: { state: { "reboot-notice": { state: "needed" } } }, status: viewed,
                settings: { rebootNoticeAnswered: false, rebootNotice: "" } };
            startPrompt(record({ open: data.first === "prepared", ready: [clean] }), data.first === "restart" ? needed : {});
            compare(panel.question, data.first);
            if (data.first === "prepared") {
                service.shell = promptShell(needed);
                compare(panel.question, "prepared");
                service.shell = promptShell({ system: needed.system });
                compare(panel.question, "prepared", "leaving the page hides only the restart question");
                service.shell = promptShell(needed);
            } else {
                service.shell = promptShell(Object.assign({ tui: { state: { log: { running: false, endedAt: "2026-11-21T14:00:00.000Z" } } } }, needed));
                answerRecord(record({ ready: [clean] }));
                compare(panel.question, "restart");
            }
            dropPanel();
            tryVerify(() => panel !== null && panel.question === data.second);
            endPrompt();
        }
        // Every package's name with the lines under it, in the order drawn.
        function linesInOrder(names) {
            const texts = displayedTextItems(panel);
            const at = names.map(name => texts.findIndex(item => displayedText(item) === name));
            compare(at.includes(-1), false, "each package is drawn");
            for (const index of at) {
                const name = texts[index], detail = texts[index + 1];
                const bottom = name.mapToItem(panel, 0, name.height).y;
                verify(detail.mapToItem(panel, 0, 0).y >= bottom, displayedText(name) + ": " + displayedText(detail) + " stands under its name");
            }
        }
        function test_prompt_draws_each_name_over_its_lines_data() {
            const other = Object.assign({}, clean, { names: ["five"] });
            const waiting = [{ names: ["three"], reason: "It needs four first." }];
            return [
                { tag: "every state", first: { ready: [clean], flagged: [flagged], waiting: waiting }, names: ["one", "two, two-docs", "three"],
                    next: { ready: [other, clean], waiting: waiting }, nextNames: ["five", "one", "three"] },
                { tag: "one package, none reviewed", first: { ready: [Object.assign({}, clean, { reviewed: false })], reviewed: false }, names: ["one"],
                    next: { ready: [other] }, nextNames: ["five"] }
            ];
        }
        function test_prompt_draws_each_name_over_its_lines(data) {
            panelWidth = 1;
            startPrompt(record(data.first));
            panelWidth = 480;
            wait(0);
            panel.width = panelWidth;
            verify(renderedFrame(panel));
            linesInOrder(data.names);
            // A new reading replaces the packages of the open prompt.
            service.takePrepared(record(data.next));
            verify(renderedFrame(panel));
            linesInOrder(data.nextNames);
            endPrompt();
        }
        // One answer for every payload: the prepared question with something
        // to decide shows the prompt, anything else the restart notices.
        function test_every_payload_shows_one_question_data() {
            const lists = { ready: [clean], flagged: [], waiting: [] };
            return [
                { tag: "empty", payload: "{}", shown: "restart" },
                { tag: "an unknown name", payload: JSON.stringify({ question: "other", prepared: lists }), shown: "restart" },
                { tag: "prepared without a reading", payload: JSON.stringify({ question: "prepared" }), shown: "restart" },
                { tag: "prepared with a list missing", payload: JSON.stringify({ question: "prepared", prepared: { ready: [clean] } }), shown: "restart" },
                { tag: "prepared with nothing to decide", payload: JSON.stringify({ question: "prepared", prepared: { ready: [], flagged: [], waiting: [] } }), shown: "restart" },
                { tag: "no object", payload: "null", shown: "restart" },
                { tag: "no JSON", payload: "", shown: "restart" },
                { tag: "the restart question", payload: JSON.stringify({ question: "restart" }), shown: "restart" },
                { tag: "the prepared question", payload: JSON.stringify({ question: "prepared", prepared: lists }), shown: "prepared" }
            ];
        }
        function test_every_payload_shows_one_question(data) {
            startPrompt(record({ open: false }));
            // Before a payload the panel has no view, and can still go.
            const bare = createTemporaryObject(questionComponent, root);
            bare.shell = service.shell;
            compare(bare.holdsHide(), false);
            bare.close();
            compare(service.shell.surfaces.summon("panel", data.payload), "ok");
            compare([panel.question, service.question, panel.problem], [data.shown, data.shown, ""]);
            compare([button("CachyOS and VGS") !== undefined, button("Install") !== undefined], [data.shown === "restart", data.shown === "prepared"]);
            verify(panel.initialFocus !== null && panel.implicitHeight > 0, "the panel is not empty");
            compare(service.shell.surfaces.hide("panel"), "ok");
            wait(0);
            compare([panel, service.question, opened], [null, "", []]);
        }
        // An answer that is no reading is an unread record, and no prompt
        // is shown for it, also when the notice's link asks.
        function test_an_answer_without_a_reading_is_unread_data() {
            return [{ tag: "no JSON", text: "" }, { tag: "a list missing", text: JSON.stringify({ run: "7-1", open: true, ready: [] }) }, { tag: "a row without names", text: JSON.stringify(record({ ready: [{ base: "one" }] })) }];
        }
        function test_an_answer_without_a_reading_is_unread(data) {
            startPrompt(record({ open: false }));
            service.prepared = null;
            preparedReader().send(["prepared"]);
            writer("prepared").finish(0, 0, data.text, "");
            compare([panel, service.preparedUnread, service.prepared], [null, true, null]);
            verify(root.handlers["prepared-show"]("") !== "ok");
            compare([panel, writer("prepared")], [null, undefined], "the next request can still run");
        }
        function preparedReader() { return Array.from(service.data).find(item => typeof item.send === "function"); }

        // The shell's own summon names no question. It shows the restart
        // notices, whatever the panel showed before, and its closing answers
        // no other question.
        function test_a_summon_without_a_question_data() {
            return [{ tag: "nothing open", open: "" }, { tag: "over the prompt", open: "prepared" }, { tag: "over the restart question", open: "restart" }];
        }
        function test_a_summon_without_a_question(data) {
            const needed = { system: { state: { "reboot-notice": { state: "needed" } } }, status: Object.assign({}, root.facade.status, { viewed: true }),
                settings: { rebootNoticeAnswered: false, rebootNotice: "" } };
            startPrompt(record({ open: data.open === "prepared", ready: [clean] }), data.open === "restart" ? needed : {});
            compare(service.question, data.open);
            compare(service.shell.surfaces.summon("panel", "{}"), "ok");
            verify(button("CachyOS and VGS") !== undefined, "the restart notices are drawn");
            compare([service.question, button("Install"), panel.problem], ["restart", undefined, ""]);
            if (data.open === "restart") service.shell = promptShell({ system: needed.system });
            else compare(service.shell.surfaces.hide("panel"), "ok");
            compare(panel, null, "the panel closes");
            wait(0);
            compare([pending("prepared-close"), opened], [[], []], "no other question is answered and nothing starts");
            compare([service.question, panel === null ? "" : panel.question], data.open === "prepared" ? ["prepared", "prepared"] : ["", ""]);
            endPrompt();
        }
        function test_long_prompt_scrolls_inside_its_height() {
            startPrompt(record({ ready: Array.from({ length: 60 }, (unused, index) => Object.assign({}, clean, { names: ["package-" + index] })) }));
            verify(waitForPolish(panel.Window.window));
            verify(panel.implicitHeight <= Theme.size.panel.maxHeight);
            panel.height = panel.implicitHeight;
            verify(waitForPolish(panel.Window.window));
            const install = button("Install");
            verify(install.mapToItem(panel, 0, install.height).y <= panel.height, "the actions stay inside");
            const area = descendants(panel).find(item => item.contentHeight > item.height && item.contentY !== undefined);
            verify(area !== undefined, "the packages scroll");
            endPrompt();
        }
        // The first thing under the heading, a notice or a source, stands the
        // title's space under it, two notices one block apart, and the first
        // source the title's space under the last notice.
        function test_the_window_keeps_its_gaps_data() {
            return [{ tag: "no notice", notices: 0 }, { tag: "one notice", notices: 1 }, { tag: "two notices", notices: 2 }];
        }
        function test_the_window_keeps_its_gaps(data) {
            const source = { source: "pacman", label: "System", count: 1, error: null, packages: [] };
            root.values = Object.assign({ pending: 1, checking: false, lastCheck: Time.now.getTime(), checkState: { tone: "ok", text: "Updates available" }, sources: [source] },
                data.notices > 0 ? { lastRun: { version: 1, ended: "failed", title: "Update failed", text: "Try again.", remedy: "", endedAt: 10 } } : {},
                data.notices > 1 ? { lastAuto: { status: "finished", unchanged: 0, updated: 1, endedAt: 10, logRun: null, packages: { rows: [], more: 0 }, links: [] } } : {});
            view.width = view.implicitWidth;
            verify(waitForPolish(view.Window.window));
            view.height = view.implicitHeight;
            verify(renderedFrame(view));
            const span = item => [item.mapToItem(view, 0, 0).y, item.mapToItem(view, 0, item.height).y];
            const summary = displayedTextItems(view).find(item => item.role === "hint" && displayedText(item) === "1 update");
            const blocks = [summary].concat(["updates-auto", "updates-run"].map(name => findChild(view, name)).filter(item => item.visible), [sourceRows()[0]]).map(span);
            const gaps = blocks.slice(1).map((block, index) => block[0] - blocks[index][1]);
            const title = Theme.stack.titleSpace, block = Theme.stack.page;
            compare(gaps, [[title], [title, title], [title, block, title]][data.notices]);
        }

        // The notices scroll with the sources: whatever their length, the
        // footer stays whole and the window opens at its top. The first key
        // brings the focused source into view between the summary and the
        // footer, and the keys reach a notice's link.
        function test_long_notices_leave_the_footer_whole_data() {
            return [{ tag: "seven packages and a failed check", all: false }, { tag: "every notice long", all: true }];
        }
        function test_long_notices_leave_the_footer_whole(data) {
            const long = "This sentence stands for a long cause that a program reported and that takes many lines in the window. ".repeat(3);
            const auto = { status: "finished", unchanged: 7, endedAt: Time.now.getTime(), logRun: "7-1", mise: { tone: "danger", text: "The update failed. The download timed out." },
                packages: { rows: ["one", "two", "three", "four", "five"].map(name => name + ": AUR packages install only when you press Install or Update all."), more: 2 } };
            const source = { source: "pacman", label: "System", count: 1, error: null, packages: [{ name: "a", old: "1", new: "2" }] };
            const failed = Object.assign({}, source, { source: "aur", label: "AUR", error: "exit=1", count: null, packages: [] });
            root.values = Object.assign({ pending: 1, checking: false, lastCheck: Time.now.getTime(), checkState: { tone: "warning", text: "Check failed" },
                sources: [source, failed], lastAuto: auto }, data.all ? {
                lastRun: { version: 1, ended: "failed", title: "Update failed", text: long, remedy: "", endedAt: 10 } } : {});
            view.width = view.implicitWidth;
            verify(waitForPolish(view.Window.window));
            view.height = view.implicitHeight;
            const reading = root.values;
            // The window's host opens it and then focuses its first item.
            view.open("{}");
            const first = view.initialFocus;
            first.forceActiveFocus(Qt.OtherFocusReason);
            verify(renderedFrame(view));
            const body = descendants(view).find(item => item.contentY !== undefined && item.contentHeight !== undefined);
            compare([body.contentY, first.activeFocus], [0, true], "the first frame shows the top, with the focus on the first source");
            // The check that opening started ends with the same reading.
            root.values = Object.assign({}, reading, { checking: true });
            verify(renderedFrame(view));
            root.values = reading;
            verify(renderedFrame(view));
            compare(body.contentY, 0, "the end of the check keeps the top");
            verify(body.contentHeight > body.height, "the notices need the scrolling");
            for (const name of data.all ? ["updates-auto", "updates-check", "updates-run"] : ["updates-auto", "updates-check"]) verify(findChild(view, name).visible, name);
            const span = item => [item.mapToItem(view, 0, 0).y, item.mapToItem(view, 0, item.height).y];
            const all = descendants(view).find(item => item.text === "Update all" && item.iconName === "download");
            verify(span(all)[1] < view.height, "the footer ends at " + span(all)[1] + " in a window of " + view.height);
            const summary = displayedTextItems(view).find(item => item.role === "hint" && displayedText(item) === "1 update");
            const inView = item => span(item)[0] >= span(summary)[1] && span(item)[1] <= span(all)[0];
            keyClick(Qt.Key_Down);
            verify(renderedFrame(view));
            verify(first.activeFocus && inView(first), "the first key brings the focused source into view");
            const link = descendants(findChild(view, "updates-auto")).find(item => item.text === "See log" && typeof item.clicked === "function");
            for (let step = 0; step < 4 && !link.activeFocus; step++) keyClick(Qt.Key_Backtab);
            verify(link.activeFocus, "the keys reach the notice's link");
            tryVerify(() => inView(link), 1000, "the focused link is in view");
        }
        function test_auto_notice_keeps_its_own_log() {
            const opened = [];
            const facade = Object.assign({}, root.facade, {
                tui: { state: {}, run: (name, args) => { opened.push([name, args]); return "ok"; } },
                autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: { running: false, endedRun: "7-1", endedAt: "2026-11-21T12:00:00.000Z" } }
            });
            service.shell = facade;
            view.shell = facade;
            const reader = process("auto-outcome");
            compare(reader.command.slice(-2), ["7-1", "2026-11-21T12:00:00.000Z"]);
            const summary = { status: "finished", unchanged: 3, endedAt: Time.now.getTime(), logRun: "7-1",
                packages: ["one", "two", "three"].map(name => ({ name: name, cause: "Waits." })) };
            reader.finish(0, 0, JSON.stringify(summary), "");
            const banner = findChild(view, "updates-auto");
            compare([banner.visible, banner.tone, banner.linkText], [true, "warning", "See log"]);
            verify(banner.title.includes("3 packages"));
            verify(banner.text.includes(Timestamp.text(summary.endedAt, Time.now.getTime())));
            process("outcome").finish(0, 0, JSON.stringify({ version: 1, ended: "failed", title: "Update failed", text: "Try again.", remedy: "", endedAt: 10 }), "");
            compare(findChild(view, "updates-run").visible, true);
            banner.activated();
            view.run("log");
            compare(opened, [["log", ["auto", "7-1"]], ["log", []]]);
            service.readAutoOutcome();
            process("auto-outcome").finish(0, 0, "null", "");
            compare(banner.visible, false);
        }
        // Today's run published its outcome and still builds, while the last
        // ended record is yesterday's. The reader's answer comes from the
        // shipped judge with the run the service names.
        function test_running_build_keeps_the_published_outcome_data() {
            return [{ tag: "shell starts during the builds", restored: false }, { tag: "yesterday's record arrives first", restored: true }];
        }
        function test_running_build_keeps_the_published_outcome(data) {
            const yesterday = { running: false, startedAt: null, endedRun: "7-1", endedAt: "2026-11-20T12:00:00.000Z" };
            const today = { run: "8-1", endedAt: 20, status: "failed", cause: "Quickshell needs a rebuild.", incomplete: false, unchanged: 0,
                log: "8-1/update.log", packages: [], engine: { state: "mismatch", cause: "Quickshell needs a rebuild." } };
            const deliver = state => { service.shell = Object.assign({}, root.facade, { autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: state } }); };
            const answer = () => {
                let named = null;
                while (ProcessRegistry.processes.some(row => row.running && row.command.includes("auto-outcome"))) {
                    const reader = process("auto-outcome");
                    named = reader.command.slice(-2);
                    reader.finish(0, 0, JSON.stringify(Logic.autoOutcome(today, named[0], Date.parse(named[1]) || null, named[0] || today.run)), "");
                }
                return named;
            };
            service.destroy();
            wait(0);
            ProcessRegistry.clear();
            service = createTemporaryObject(serviceComponent, root);
            if (data.restored) {
                deliver(yesterday);
                compare(answer(), ["7-1", yesterday.endedAt]);
            }
            deliver(Object.assign({}, yesterday, { running: true, startedAt: "2026-11-21T12:00:00.000Z" }));
            compare(answer(), ["", ""]);
            const shown = root.values.lastAuto;
            compare([shown.status, shown.cause, shown.logRun, shown.restartHeld], ["failed", today.cause, "8-1", true]);
            compare(root.values.restartReading.held, true);
            // The end of the run reads the outcome again, as that run's.
            const ended = { running: false, startedAt: null, endedRun: "8-1", endedAt: "2026-11-21T14:00:00.000Z" };
            deliver(ended);
            compare(answer(), ["8-1", ended.endedAt]);
            compare(root.values.lastAuto.status, "failed");
        }
        function test_auto_update_holds_checks_through_its_last_transaction() {
            startup();
            let log = completed(21);
            readPackageLog(log);
            const started = new Date(2026, 10, 21, 3, 0).toISOString();
            const auto = { running: true, startedAt: started, endedAt: null, code: null };
            service.shell = Object.assign({}, root.facade, { autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: auto } });
            compare(service.installing, true);
            const prior = Object.assign({}, auto, { endedAt: "2026-11-20T12:00:00.000Z", code: 0 });
            service.shell = Object.assign({}, service.shell, { autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: prior } });
            compare(requests(), 0, "a previous day's ended record cannot release the live run");
            const refusal = service.updateAll();
            compare(refusal, "refused: auto-update=running since=" + Timestamp.clock(Date.parse(started)));
            verify(Logic.replyLine(refusal).includes(Timestamp.clock(Date.parse(started))));
            for (const second of [30, 40]) {
                log += completed(second);
                packageLogView(true).change();
                settle(false);
                readPackageLog(log);
                compare(requests(), 0);
            }
            const ended = { running: false, startedAt: null, endedAt: "2026-11-21T12:00:00.000Z", code: 0 };
            service.shell = Object.assign({}, root.facade, { autoUpdate: { systemAvailable: true, autoRight: settings => PluginLogic.autoRight(settings, true), state: ended } });
            compare(service.installing, false);
            readPackageLog(log);
            compare(requests(), 1);
            admission("online");
            finishCheck(1);
            service.shell = Object.assign({}, service.shell);
            compare(requests(), 0);
        }
        // Later leaves the completed run to send its normal end-of-run
        // check. That read must also carry the restart into the window.
        function test_restart_reading_survives_the_runs_own_check() {
            startup();
            readPackageLog("");
            startTui("update");
            compare(root.facade.ipc.call("check", "run"), "started");
            readPackageLog(mesaUpgrade());
            finishRestartJudge("upgrade mesa\n", "reboot mesa\n");
            admission("online");
            finishCheck(1);
            endRun(1);
            const outcome = { version: 1, ended: "finished", title: "", text: "", remedy: "", endedAt: 1000 };
            process("outcome").finish(0, 0, JSON.stringify(outcome), "");
            compare(root.values.lastRun, outcome);
            compareRestart(true, false);
        }

        // An install outside the window reaches the count; the log's
        // content at the first read is history and starts nothing.
        function test_package_log_transaction_requests_one_check_data() {
            const history = "[2026-11-21T05:50:20-0800] [ALPM] transaction started\n" + completed(21)
                + "[2026-11-21T05:50:22-0800] [ALPM] running 'a.hook'...\n";
            return [
                { tag: "completed line appended", first: history, next: history + "[2026-11-21T05:50:30-0800] [ALPM] transaction started\n" + completed(31), checks: 1 },
                { tag: "other lines appended", first: history, next: history + "[2026-11-21T05:50:30-0800] [PACMAN] synchronizing package lists\n", checks: 0 },
                { tag: "second commit in the same second", first: history, next: history + completed(21), checks: 1 },
                { tag: "log replaced", first: history, next: completed(40), checks: 1 },
                { tag: "log emptied", first: history, next: "", checks: 0 },
                { tag: "log created", first: null, next: completed(40), checks: 1 }
            ];
        }
        function test_package_log_transaction_requests_one_check(data) {
            startup();
            readPackageLog(data.first);
            compare(requests(), 0, "the log's history starts no check");
            packageLogView(true).change();
            settle(true);
            readPackageLog(data.next);
            compare(requests(), data.checks);
        }
        // An update run's own check covers its transactions: they start no
        // other check, before it or after it, and a burst after the run is
        // one check.
        function test_package_log_window_job_and_burst() {
            startup();
            let log = completed(21);
            readPackageLog(log);
            startTui("update");
            log += completed(30);
            packageLogView(true).change();
            settle(false);
            readPackageLog(log);
            compare(requests(), 0, "a transaction before the run's check starts no check");
            log += completed(31);
            compare(root.facade.ipc.call("check", "run"), "started");
            readPackageLog(log);
            admission("online"); finishCheck(1);
            compare(service.checking, false, "the run's transactions start no second check");
            endRun(1);
            compare(requests(), 0, "the run's end starts no check");
            for (const second of [40, 41, 42]) {
                log += completed(second);
                packageLogView(true).change();
            }
            settle(true);
            readPackageLog(log);
            compare(requests(), 1, "a burst of transactions is one check");
        }
        // A run stopped before its own check gets one at its TUI's end, which
        // covers the run's transactions.
        function test_package_log_run_stopped_before_its_check() {
            startup();
            let log = completed(21);
            readPackageLog(log);
            startTui("update");
            log += completed(30);
            endRun(1);
            readPackageLog(log);
            compare(requests(), 1, "the TUI's end checks once");
            admission("online"); finishCheck(1);
            log += "[2026-11-21T05:50:40-0800] [PACMAN] synchronizing package lists\n";
            packageLogView(true).change();
            settle(true);
            readPackageLog(log);
            compare(requests(), 0, "the run's transactions start no second check");
        }
        // An outside install while a TUI stays open is checked: after the
        // run's own check, at its close prompt, or while the log viewer is
        // open.
        function test_package_log_outside_transaction_while_a_tui_is_open_data() {
            return [
                { tag: "after the run's own check", tui: "update", ranCheck: true },
                { tag: "after a source run's own check", tui: "update-source", ranCheck: true },
                { tag: "log viewer open", tui: "log", ranCheck: false }
            ];
        }
        function test_package_log_outside_transaction_while_a_tui_is_open(data) {
            startup();
            let log = completed(21);
            readPackageLog(log);
            startTui(data.tui);
            if (data.ranCheck) {
                compare(root.facade.ipc.call("check", "run"), "started");
                readPackageLog(log);
                admission("online"); finishCheck(1);
                compare(service.checking, false);
            }
            log += completed(40);
            packageLogView(true).change();
            settle(true);
            readPackageLog(log);
            compare(requests(), 1);
        }
        // A check already out may have read the packages before the
        // transaction: it is replaced once.
        function test_package_log_transaction_during_a_check_replaces_it() {
            startup();
            let log = completed(21);
            readPackageLog(log);
            compare(root.facade.ipc.call("check", ""), "started");
            log += completed(30);
            packageLogView(true).change();
            settle(true);
            readPackageLog(log);
            admission("online"); finishCheck(3);
            compare(root.values.pending, 97, "the replaced result is never published");
            compare(requests(), 1, "the replacement starts");
        }
        // expected-log: updates: refused: status=test-unavailable -- planted publication failure
        function test_refused_publication_never_clears_the_mask() {
            startup(); view.open("{}"); admission("online");
            const check = process("bin/check");
            const result = JSON.parse(snapshot(3));
            checkStart(check, ["pacman"]);
            checkSource(check, result.sources[0]);
            root.refuseKey = "sources";
            checkComplete(check, result);
            compare(root.values.checking, true); compare(service.checking, true);
            compare(Logic.widgetView(root.values, false).badge, "");
            compare(Logic.windowRows(root.values)[0].badge, "3");
        }
    }
}
