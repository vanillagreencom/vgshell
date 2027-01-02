import QtQuick
import QtTest
import qs.Unit
import qs.Commons
import qs.Core
import qs.Ui
import "../../shell/plugins/vgs.settings"
import "../../shell/plugins/vgs.settings/Steps.js" as Steps
import "../../shell/Commons/Reply.js" as Reply

// PluginLogic produces the manager rows; the actual page and list consume
// them. Every page has Settings and Details and opens on Settings. What
// needs the user stands first there, with the page's one filled button on
// its first action, and its count stands on the plugin's row of the list;
// a plugin that is off, a done step and an extra not added have neither.
// Every other row stands where the manifest puts it: an extra under its
// setting or in Extras, a stored key list in its group. A chip marks a
// problem alone. Details holds readings, one closed Tools row and About. A
// link to a row that is gone opens its tab at the top.
// The unit model rebuilds delegates; keyed movement and editor retention
// run in the actual settings smoke.
// A page link in a status entry's info, or in one key's, opens that page.
// A stored key list draws its keys alone, as plain text with no chip, each
// with its list's source action, which takes the manager's act for that
// key's account and keeps its refusal apart from the key's write; with no
// key to draw it reads one sentence. A key the keyring cannot read links
// the row that installs the key tool while that tool is missing. A key
// list on Details keeps its head.
// The window's capabilities record each requested action.
Item {
    id: root
    width: 1200
    height: 1200
    readonly property var screen: ({ name: "DP-1", x: 0, y: 0, width: 1920, height: 1080 })
    readonly property var stepped: ({
        requirements: [], tui: { connect: { requires: [] } },
        status: {
            model: { type: "state", label: "Model", setup: true, action: { label: "Sign in", tui: "connect" } },
            home: { type: "state", label: "Home", setup: true },
            health: { type: "state", label: "Health" }
        }
    })
    readonly property var ready: ({ tone: "ok", text: "Ready" })
    // A required step beside an optional one (setup "optional"), a step
    // that adds a feature.
    readonly property var extended: ({
        requirements: [], tui: { connect: { requires: [] } },
        status: {
            model: { type: "state", label: "Model", setup: true },
            extra: { type: "state", label: "Extra", setup: "optional", action: { label: "Add", tui: "connect" } }
        }
    })
    readonly property var todo: ({ model: { tone: "warning", text: "Account missing", action: true }, home: ready, health: ready })
    readonly property var done: ({ model: ready, home: ready, health: ready })
    readonly property var homeOnly: ({ model: ready, home: { tone: "danger", text: "Choose an allowed Home" }, health: ready })
    readonly property var homeUnavailable: ({ model: ready, home: { tone: "warning", text: "No Home on this computer", hint: "Connect a Home to set this up", available: false }, health: ready })
    // stepped with a required tool, whose Home a missing tool blocks.
    readonly property var toolStepped: Object.assign({}, stepped, { requirements: PluginLogic.normalRequirements([{ command: "required-a", purpose: "Basic work" }]) })
    readonly property var homeBlocked: ({ model: ready, home: { tone: "warning", text: "Needs its tool", action: "tools" }, health: ready })
    // An optional step declared before a required one.
    readonly property var optionalStepped: ({
        requirements: [], tui: { connect: { requires: [] } },
        status: {
            extra: { type: "state", label: "Extra", setup: "optional", action: { label: "Connect", tui: "connect" } },
            model: { type: "state", label: "Model", setup: true, action: { label: "Sign in", tui: "connect" } }
        }
    })
    readonly property var extraOpen: ({ tone: "info", text: "Not set up", action: true })
    readonly property var optional: ({
        requirements: PluginLogic.normalRequirements([{ command: "optional-tool", optional: true, setting: "feature", purpose: "Optional work" }]),
        tui: { configure: { requires: [] } },
        status: {
            featureState: { type: "state", label: "Feature state", action: { label: "Configure feature", tui: "configure" } },
            health: { type: "state", label: "Health" }
        }
    })
    readonly property var requiredTools: ({
        requirements: PluginLogic.normalRequirements([{ command: "required-a", packages: { pacman: "required-a-pkg" }, purpose: "Basic work" }, { command: "required-b", purpose: "Basic work" }]),
        tui: {}, status: {}
    })
    // What one key of acme.explained explains in its own info and hint;
    // the other key carries neither.
    readonly property string idInfo: "Make a Desktop app client in your Google Cloud project to get it."
    readonly property string idHint: "Ends in .apps.googleusercontent.com"
    readonly property var keyed: ({ requirements: [], tui: {}, secrets: { service: "acme-unit", label: "Key" },
        status: { connection: { type: "state", label: "Connection", setup: true }, credentials: { type: "presenceList", label: "Credentials", settings: true, group: "Account" } } })
    // keyed, its Connection step's info and its Client ID's each linking
    // another plugin's page.
    readonly property var pagedKeys: ({ requirements: [], tui: { make: { requires: [] } }, secrets: { service: "acme-unit", label: "Key" },
        status: { connection: { type: "state", label: "Connection", setup: true, settings: true, group: "Account", action: { label: "Change", tui: "make" }, info: "Keys are listed on the [Done page](page:acme.done/Details)." },
            credentials: { type: "presenceList", label: "Credentials", settings: true, group: "Account" } } })
    // A stored key list beside the Sync field whose keys offer the script
    // that makes one, and a key list read on Details.
    readonly property string sourcedHint: "No workspace is listed yet"
    readonly property var sourced: ({ requirements: [], tui: { make: { requires: [] } }, secrets: { service: "acme-unit", label: "Key" },
        status: { keys: { type: "presenceList", label: "Workspaces", hint: root.sourcedHint, setting: "sync", sourceAction: { label: "Make key", tui: "make" } },
            wiring: { type: "presenceList", label: "Wiring" } } })
    readonly property var sourcedKeys: [{ label: "Acme", value: "present", hint: "A token for photos.", secret: "acme:a" }, { label: "Globex", value: "absent", hint: "A token for photos.", secret: "acme:g" }]
    readonly property var syncField: ({ schema: { sync: { type: "boolean", label: "Sync" } }, settings: { sync: true } })
    // sourced reading its keys with the core's key tool, declared as the
    // plugin's requirement, and one key the keyring cannot read.
    readonly property var keyTooled: Object.assign({}, sourced, { requirements: PluginLogic.normalRequirements([{ command: Steps.KEY_TOOL, purpose: "Reads the keys" }]) })
    readonly property var unreadKeys: [{ label: "Acme", value: "unavailable", secret: "acme:a" }]
    // The guide a manifest's setupGuide gives its page, and the same
    // guide of a plugin with no README to open.
    readonly property var guide: ({ step: "connection", title: "Acme needs keys from your own account", text: "It takes about 5 minutes.", link: "Open the guide", url: "https://example.com/acme/README.md#get-your-keys" })
    readonly property var guided: Object.assign({}, keyed, { status: Object.assign({}, keyed.status, {
        firstPair: { type: "state", label: "First pair", setup: true }
    }) })
    // The manager row of plugin ID, its MANIFEST's rows for its published
    // VALUES and MISSING commands, with FIELDS over them; its field rows
    // are the core's (PluginLogic.fieldRows) over the schema FIELDS holds.
    function pluginRow(id, manifest, values, missing, fields) {
        const row = Object.assign({ id: id, name: id, version: "1", description: "", author: "VGS", license: "", icon: "package", source: "bundled",
            enabled: true, alwaysOn: false, placed: false, kinds: ["service"], capabilities: [], schema: {}, settings: {}, settingChoices: {},
            status: PluginLogic.statusRows(manifest, values), secretLabel: "", readme: "", guide: null, tuis: [], builtins: [], opens: "", paneHolder: "", binds: [],
            requirements: PluginLogic.requirementRows(manifest, missing, {}), errors: [] }, fields);
        row.fieldRows = PluginLogic.fieldRows(row.schema);
        row.setupLifecycle = fields.setupLifecycle ?? { enabled: row.enabled, startState: "running", failureExplanation: "" };
        return row;
    }
    // Thirty extras and thirty Details facts, each published ready,
    // the last of each far below the window's first screen.
    function longStatus() {
        const status = {}, values = {};
        for (let i = 0; i < 30; i++) {
            status["s" + i] = { type: "state", label: "Step " + i, setup: "optional" };
            status["f" + i] = { type: "state", label: "Fact " + i };
            values["s" + i] = root.ready;
            values["f" + i] = root.ready;
        }
        return { manifest: { requirements: [], tui: {}, status: status }, values: values };
    }
    function listed(settings) { return { tuis: [{ name: "task", label: "Run task", icon: "wrench", settings: settings }] }; }
    // Forty switches, the last far below the window's first screen.
    function longFields() {
        const schema = {}, settings = {};
        for (let i = 0; i < 40; i++) { schema["f" + i] = { type: "boolean", label: "Field " + i }; settings["f" + i] = false; }
        schema.pads = { type: "list", label: "Pads", items: { command: { type: "string", label: "App", presets: [{ label: "Terminal", value: "terminal" }] } }, defaults: { command: "terminal" } };
        settings.pads = [{ name: "1", command: "terminal" }];
        return { schema: schema, settings: settings };
    }
    function rows() {
        return [
            pluginRow("acme.todo", stepped, todo, [], {}),
            pluginRow("acme.done", stepped, done, [], {}),
            pluginRow("acme.home", stepped, homeOnly, [], {}),
            pluginRow("acme.unknown", stepped, {}, [], {}),
            pluginRow("acme.neutral", stepped, homeUnavailable, [], {}),
            pluginRow("acme.failed", stepped, {}, [], { errors: ["build failed: service: file:///fixture/Service.qml:12: No such type"],
                setupLifecycle: { enabled: true, startState: "failed", failureExplanation: Reply.line("build failed: service: fixture") } }),
            pluginRow("acme.refused", stepped, {}, [], { errors: ["refused: capability=acme.audio held-by=acme.other"],
                setupLifecycle: { enabled: true, startState: "failed", failureExplanation: Reply.line("refused: capability=acme.audio held-by=acme.other") } }),
            pluginRow("acme.toolstep", toolStepped, homeBlocked, ["required-a"], {}),
            pluginRow("acme.optstep", optionalStepped, { extra: root.extraOpen, model: ready }, [], {}),
            pluginRow("acme.optreq", optionalStepped, { extra: root.extraOpen, model: { tone: "warning", text: "Account missing", action: true } }, [], {}),
            pluginRow("acme.off", stepped, todo, [], { enabled: false }),
            pluginRow("acme.optional", optional, { featureState: { tone: "warning", text: "Not configured", action: true }, health: ready }, ["optional-tool"],
                { kinds: ["service", "pane"], schema: { feature: { type: "boolean", label: "Feature", blockedBySetup: ["optional-tools"] } }, settings: { feature: false } }),
            pluginRow("acme.required", requiredTools, {}, ["required-a", "required-b"], {}),
            pluginRow("acme.architecture", requiredTools, {}, ["required-a"], {
                requirements: PluginLogic.requirementRows({ requirements: PluginLogic.normalRequirements([
                    { command: "ttfx", packages: { aur: "ttfx" }, purpose: "Animates the screensaver text art" }
                ]) }, ["ttfx"], {}, { primary: { id: "pacman", binary: "pacman" }, overlays: [{ id: "aur", binary: "paru" }], sources: [],
                    aurAvailability: { machine: "aarch64", packages: { ttfx: { arches: ["x86_64"] } } } })
            }),
            pluginRow("acme.extra", extended, { model: ready, extra: { tone: "warning", text: "Not set up", action: true } }, [], {}),
            pluginRow("acme.present", requiredTools, {}, [], {}),
            pluginRow("acme.keys", keyed, { connection: ready, credentials: [{ label: "Client ID", value: "present", secret: "acme:id" }, { label: "Client secret", value: "absent", secret: "acme:secret" }] }, [], {}),
            pluginRow("acme.explained", keyed, { connection: ready, credentials: [{ label: "Client ID", value: "present", hint: root.idHint, info: root.idInfo, secret: "acme:id" }, { label: "Client secret", value: "absent", secret: "acme:secret" }] }, [], {}),
            pluginRow("acme.guided", keyed, { connection: { tone: "warning", text: "Add the keys" }, credentials: [{ label: "Client ID", value: "absent", secret: "acme:id" }] }, [], { guide: root.guide }),
            pluginRow("acme.unlinked", keyed, { connection: { tone: "warning", text: "Add the keys" }, credentials: [{ label: "Client ID", value: "absent", secret: "acme:id" }] }, [], { guide: Object.assign({}, root.guide, { url: "" }) }),
            pluginRow("acme.paged", pagedKeys, { connection: ready, credentials: [{ label: "Client ID", value: "present", info: "Make one on the [Plain page](page:acme.plain).", secret: "acme:id" }] }, [], {}),
            pluginRow("acme.guidedone", keyed, { connection: ready, credentials: [] }, [], { guide: root.guide }),
            pluginRow("acme.guidedother", guided, { connection: ready, credentials: [], firstPair: { tone: "warning", text: "Add a pair" } }, [],
                { guide: root.guide, readme: "https://example.com/acme/README.md" }),
            pluginRow("acme.unlinkedone", keyed, { connection: ready, credentials: [] }, [], { guide: Object.assign({}, root.guide, { url: "" }) }),
            pluginRow("acme.plain", { requirements: [], status: {}, tui: {} }, {}, [], {}),
            pluginRow("acme.tasks", { requirements: [], status: {}, tui: {} }, {}, [], listed(false)),
            pluginRow("acme.held", { requirements: [], status: {}, tui: {} }, {}, [], Object.assign(listed(false), { enabled: false })),
            pluginRow("acme.settings", { requirements: [], status: {}, tui: {} }, {}, [], listed(true)),
            pluginRow("acme.offtools", requiredTools, {}, ["required-a"], { enabled: false }),
            pluginRow("acme.long", { requirements: [], status: {}, tui: {} }, {}, [], longFields()),
            pluginRow("acme.longsteps", longStatus().manifest, longStatus().values, [], {}),
            pluginRow("acme.installed", stepped, done, [], { source: "installed" }),
            pluginRow("acme.loose", { requirements: [], status: {}, tui: {} }, {}, [], { source: "installed" }),
            pluginRow("acme.sourced", sourced, { keys: sourcedKeys, wiring: [{ label: "Bar", value: "present" }] }, [], syncField),
            pluginRow("acme.sourcedempty", sourced, { keys: [] }, [], syncField),
            pluginRow("acme.sourcedwait", sourced, {}, [], syncField),
            pluginRow("acme.sourcedoff", sourced, {}, [], Object.assign({ enabled: false }, syncField)),
            pluginRow("acme.keytoolmissing", keyTooled, { keys: unreadKeys }, [Steps.KEY_TOOL], syncField),
            pluginRow("acme.keytoolpresent", keyTooled, { keys: unreadKeys }, [], syncField)
        ];
    }
    QtObject {
        id: fakeManager
        property var plugins: root.rows()
        property var installs: []
        property var updates: []
        property var opens: []
        property var enables: []
        property var acts: []
        property var chosen: []
        property string actionReply: "ok"
        property string enableReply: "ok"
        property string installReply: "ok"
        property var installFailures: ({})
        property var retries: []
        // Each clear asked for, with the callback its write ends through.
        property var clears: []
        function clearSecret(id, key, account, done) { clears = clears.concat([{ step: [id, key, account], done: done }]); return "ok"; }
        function retryInstall(id) { retries = retries.concat([id]); return "ok"; }
        function rescan() { return "ok"; }
        function setEnabled(id, enabled) { enables = enables.concat([[id, enabled]]); return enableReply; }
        function viewPage(id) {}
        function editorOf(id) { return null; }
        function installRequirements(id, commands) { installs = installs.concat([[id, commands]]); return installReply; }
        function update(id) { updates = updates.concat([id]); return "ok"; }
        function openTui(id, name) { opens = opens.concat([[id, name]]); return "ok"; }
        function act(id, key, row, rowAction) { acts = acts.concat([[id, key].concat(row === undefined ? [] : [row, rowAction])]); return actionReply; }
        function setSetting(id, key, value) { chosen = chosen.concat([[id, key, value]]); return "ok"; }
    }
    QtObject { id: fakeCompositor; function readWindows(done) {} }
    QtObject {
        id: fakeShell
        readonly property var manager: fakeManager
        readonly property var compositor: fakeCompositor
        readonly property var manifest: ({ id: "vgs.settings", name: "Plugins" })
        readonly property var screens: ({ current: root.screen, all: [root.screen] })
        readonly property var shortcut: ({ capture: null })
        readonly property var run: fakeRun
    }
    QtObject {
        id: fakeRun
        property var launched: []
        function detached(argv) { launched = launched.concat([argv]); return "ok"; }
    }
    Component { id: windowComponent; Window { shell: fakeShell } }
    UnitCase {
        name: "settingsSetup"
        when: windowShown
        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++) for (const child of found[i].children || []) found.push(child);
            return found;
        }
        function init() { fakeManager.plugins = root.rows(); fakeManager.installs = []; fakeManager.updates = []; fakeManager.opens = []; fakeManager.enables = []; fakeManager.acts = []; fakeManager.chosen = []; fakeManager.actionReply = "ok"; fakeManager.enableReply = "ok"; fakeManager.installReply = "ok"; fakeManager.installFailures = {}; fakeManager.retries = []; fakeManager.clears = []; }
        function opened() {
            const window = createTemporaryObject(windowComponent, root);
            verify(window !== null, "the window builds");
            window.width = window.implicitWidth; window.height = 900; window.open("{}"); renderedFrame(window);
            return window;
        }
        function pageOf(window) { return descendants(window).find(item => item.fitHeight !== undefined && item.row !== undefined); }
        function tabsOf(window) { return descendants(pageOf(window)).find(item => item instanceof TabPages); }
        function shown(window, type) { return descendants(pageOf(window)).filter(item => item instanceof type && item.visible); }
        function onTab(window, type) {
            const body = tabsOf(window).currentPage;
            verify(body !== null, "the shown tab has its body");
            return descendants(body).filter(item => item instanceof type && item.visible);
        }
        function listRow(window, id) { return descendants(window).find(item => item instanceof NavigationRow && item.text === id); }
        function count(window, id) {
            const badge = descendants(listRow(window, id)).find(item => item instanceof Badge && item.visible && item.iconName === "");
            return badge === undefined ? [] : [badge.text, badge.tone];
        }
        function attention(window) { return onTab(window, NeedsAttention)[0]; }
        function buttons(item) { return descendants(item).filter(child => child instanceof Button && child.visible); }
        function badges(item) { return descendants(item).filter(child => child instanceof Badge && child.visible).map(chip => [chip.text, chip.tone]); }
        function fieldOf(window, label) { return onTab(window, Field).find(field => semanticLabelText(field) === label); }
        function titleSwitch(window, name) { return descendants(pageOf(window)).find(item => item instanceof Switch && item.visible && item.Accessible.name === name); }
        function test_every_page_has_two_tabs_and_opens_on_settings_data() {
            return [
                { tag: "open steps", id: "acme.todo", asked: "", tab: "Settings" },
                { tag: "missing tools", id: "acme.required", asked: "", tab: "Settings" },
                { tag: "nothing to set up", id: "acme.plain", asked: "", tab: "Settings" },
                { tag: "Details asked", id: "acme.todo", asked: "Details", tab: "Details" },
                { tag: "a tab no page has", id: "acme.todo", asked: "Setup", tab: "Settings" },
                { tag: "a row of a tab no page has", id: "acme.longsteps", asked: "Setup/s29", tab: "Settings" }
            ];
        }
        function test_every_page_has_two_tabs_and_opens_on_settings(data) {
            const window = opened();
            if (data.asked === "") window.openRow(data.id, Qt.OtherFocusReason); else window.openPlugin(data.id, Qt.OtherFocusReason, data.asked);
            compare(tabsOf(window).model, ["Settings", "Details"]);
            compare(pageOf(window).tab, data.tab);
            compare(pageOf(window).scrollArea.contentY, 0, "the page opens at its top");
        }
        // The list's count and the page's group read one judge: [the count
        // and its tone, the group's rows as label, tag and actions].
        function test_the_list_counts_what_the_page_lists_first_data() {
            return [
                { tag: "open", id: "acme.todo", count: ["1", "warning"], rows: [["Model", [], ["Sign in"]]] },
                { tag: "done", id: "acme.done", count: [], rows: [] },
                { tag: "failed", id: "acme.home", count: ["1", "danger"], rows: [["Home", [["Failed", "danger"]], []]] },
                { tag: "not published yet", id: "acme.unknown", count: [], rows: [["Model", [], []], ["Home", [], []]] },
                { tag: "nothing the user can do", id: "acme.neutral", count: [], rows: [["Home", [], []]] },
                { tag: "a failed build", id: "acme.failed", count: [], rows: [["Model", [], ["Sign in"]], ["Home", [], []]] },
                { tag: "a step that waits for a missing tool", id: "acme.toolstep", count: ["1", "warning"], rows: [["required-a", [], ["Install"]], ["Home", [], []]] },
                { tag: "an extra not added", id: "acme.optstep", count: [], rows: [] },
                { tag: "an extra beside an open step", id: "acme.optreq", count: ["1", "warning"], rows: [["Model", [], ["Sign in"]]] },
                { tag: "missing required tools", id: "acme.required", count: ["2", "warning"], rows: [["required-a", [], ["Install"]], ["required-b", [], ["Install"]]] },
                { tag: "tools present", id: "acme.present", count: [], rows: [] },
                { tag: "a missing optional tool", id: "acme.optional", count: [], rows: [] },
                { tag: "a tool this computer cannot have", id: "acme.architecture", count: [], rows: [["ttfx", [], []]] },
                { tag: "off", id: "acme.off", count: [], rows: [] }
            ];
        }
        function test_the_list_counts_what_the_page_lists_first(data) {
            const window = opened();
            compare(count(window, data.id), data.count);
            window.openPlugin(data.id, Qt.OtherFocusReason);
            const group = attention(window);
            compare(group !== undefined, data.rows.length > 0, "the group draws nothing when it is empty");
            if (group === undefined) return;
            const rows = descendants(group).filter(item => item instanceof Field);
            compare(rows.map(row => [semanticLabelText(row), badges(row), buttons(row).map(button => button.text)]), data.rows);
            const live = buttons(group).filter(button => button.enabled);
            compare(live.map(button => button.variant), live.map((button, i) => i === 0 ? "primary" : "secondary"), "the first action alone is the filled button");
            compare(descendants(group).filter(item => item instanceof InfoButton && item.info !== "").length, 0, "no row draws a help mark");
            const above = onTab(window, Section).filter(section => section !== group).every(section => section.mapToItem(null, 0, 0).y >= group.mapToItem(null, 0, group.height).y);
            verify(above, "the group stands first on the page");
        }
        function test_a_checked_row_draws_a_spinner_and_an_offered_action_waits_greyed() {
            const window = opened(); window.openPlugin("acme.unknown", Qt.OtherFocusReason);
            compare(descendants(attention(window)).filter(item => item instanceof Spinner && item.visible).length, 2, "each checked row draws a spinner in place of its button");
            window.openPlugin("acme.failed", Qt.OtherFocusReason);
            compare(buttons(attention(window)).map(button => [button.text, button.enabled]), [["Sign in", false]], "a waiting row greys the action it offers later");
        }
        function test_a_done_step_leaves_the_group() {
            const window = opened(); window.openPlugin("acme.todo", Qt.OtherFocusReason);
            fakeManager.plugins = root.rows().map(row => row.id === "acme.todo" ? Object.assign({}, row, { status: PluginLogic.statusRows(root.stepped, root.done) }) : row);
            compare(attention(window), undefined);
            compare(pageOf(window).tab, "Settings");
        }
        // The title row holds the switches and Open on every tab.
        function test_the_list_count_follows_the_plugin_name() {
            const window = opened();
            const entry = listRow(window, "acme.todo");
            const name = descendants(entry).find(item => item instanceof Label && item.text === entry.text);
            const count = descendants(entry).find(item => item instanceof Badge && item.visible && item.text === "1");
            verify(name !== undefined && count !== undefined);
            compare(count.mapToItem(name, 0, 0).x, Math.min(name.opticalWidth, name.width) + Theme.stack.inline);
            fuzzyCompare(count.mapToItem(name, 0, count.height / 2).y, name.height / 2, 1);
        }
        function test_open_and_the_switches_share_the_title_row() {
            fakeManager.plugins = root.rows().map(row => row.id !== "acme.done" ? row : Object.assign({}, row, {
                opens: "window", kinds: ["window", "bar-widget"]
            }));
            const window = opened();
            window.openPlugin("acme.done", Qt.OtherFocusReason);
            const page = pageOf(window);
            const open = shown(window, RowAction).find(item => item.text === "Open");
            const enabled = titleSwitch(window, "Enabled");
            const placed = titleSwitch(window, "Show in bar");
            verify(open !== undefined && enabled !== undefined && placed !== undefined);
            tryVerify(() => open.width > 0 && placed.width > 0 && page.parent.x === -window.width);
            const label = control => control.parent.children.find(item => item instanceof Label);
            const openLabel = displayedTextItems(open).find(item => displayedText(item) === "Open");
            compare(displayedTextRenderer(openLabel).font.pixelSize, 15);
            for (const control of [enabled, placed]) {
                const name = label(control);
                compare(name.font.pixelSize, displayedTextRenderer(openLabel).font.pixelSize);
                compare(control.mapToItem(name, 0, 0).x, name.implicitWidth + Theme.stack.inline);
            }
            compare(label(placed).mapToItem(enabled, 0, 0).x, enabled.width + Theme.stack.page);
            verify(open.mapToItem(label(enabled), open.width, 0).x <= -Theme.stack.page);
            tabsOf(window).currentIndex = 1;
            verify(open.visible && enabled.visible && placed.visible);
        }
        function test_the_title_row_turns_a_plugin_on() {
            const window = opened(); window.openPlugin("acme.off", Qt.OtherFocusReason, "Details");
            const enabled = titleSwitch(window, "Enabled");
            verify(enabled !== undefined && !enabled.checked, "the switch stands on Details too");
            tryVerify(() => enabled.height > 0 && pageOf(window).parent.x === -window.width, 2000, "the page has slid in");
            mouseClick(enabled);
            compare(fakeManager.enables, [["acme.off", true]]);
            verify(!enabled.checked, "the switch follows the manager's row, not the press");
            compare(onTab(window, Switch).length, 0, "the page itself draws no switch of the plugin");
        }
        // An extra has a row of its own whatever it reads: its state in plain
        // text, a chip only for a problem, and its action.
        function test_an_extra_stands_in_extras_with_its_action_data() {
            return [{ tag: "not added", id: "acme.optstep", chips: [], actions: ["Connect"] },
                { tag: "a problem", id: "acme.extra", chips: [["Not set up", "warning"]], actions: ["Add"] }];
        }
        function test_an_extra_stands_in_extras_with_its_action(data) {
            const window = opened(); window.openPlugin(data.id, Qt.OtherFocusReason);
            const extras = onTab(window, Section).find(section => descendants(section).includes(fieldOf(window, "Extra")));
            verify(extras !== undefined);
            compare(extras.title, "", "one extra needs no group title");
            compare(descendants(extras).filter(item => item instanceof Field && item.visible).map(field => semanticLabelText(field)), ["Extra"]);
            compare(badges(extras), data.chips);
            const line = descendants(extras).find(item => item instanceof StatusLine && item.visible);
            if (!data.chips.length) compare(line.text, "", "the optional action stands alone");
            else {
                const label = semanticLabelItems(line)[0];
                const tag = descendants(line).find(item => item instanceof Badge && item.visible);
                compare(tag.mapToItem(label, 0, 0).x, Math.min(label.width, label.implicitWidth) + Theme.stack.inline);
            }
            compare(buttons(extras).map(button => [button.text, button.variant]), data.actions.map(text => [text, "secondary"]));
        }
        // An optional tool stands under its setting, installs alone and says
        // there when its install failed. A refused install reads at the page
        // head, once.
        function test_an_optional_tool_installs_from_under_its_setting() {
            const window = opened(); window.openPlugin("acme.optional", Qt.OtherFocusReason);
            const setting = onTab(window, SettingField).find(item => item.key === "feature");
            const tool = fieldOf(window, "optional-tool");
            verify(setting !== undefined && tool !== undefined);
            compare(onTab(window, Badge).length, 0, "a missing extra draws no chip");
            tryVerify(() => tool.height > 0 && pageOf(window).parent.x === -window.width, 2000, "the page has slid in");
            verify(tool.mapToItem(null, 0, 0).y >= setting.mapToItem(null, 0, setting.height).y, "the tool stands under its setting");
            const list = onTab(window, GroupList).find(item => item.hairlines.length === 1 && descendants(item).includes(tool) && descendants(item).includes(setting));
            verify(list !== undefined, "one divider separates the optional tool from its setting");
            const preceding = Array.from(list.groups).filter(item => item.visible && item.height > 0);
            const before = preceding[0], after = preceding[1];
            const below = Math.floor(Theme.inkBelow(before));
            const above = Math.floor(Theme.inkAbove(after));
            const bottom = before.mapToItem(list, 0, before.height - below).y;
            const top = after.mapToItem(list, 0, above).y;
            const room = Math.max(Theme.groupList.dividerRoom, below + Theme.groupList.paddingY, above + Theme.groupList.paddingY);
            compare(list.hairlines[0] - bottom, room);
            compare(top - list.hairlines[0] - Theme.divider.thickness, room);
            const install = buttons(tool)[0];
            compare(install.text, "Install");
            mouseClick(install);
            compare(fakeManager.installs, [["acme.optional", ["optional-tool"]]]);
            const refused = "refused: requirements=none-missing";
            fakeManager.installReply = refused;
            ignoreWarning(new RegExp("^settings: acme\\.optional/\\S+ " + refused + "$"));
            mouseClick(install);
            const head = descendants(pageOf(window)).filter(item => item instanceof Callout && item.visible);
            compare(head.map(item => item.tone), ["danger"], "the page head draws the refusal");
            fakeManager.plugins = fakeManager.plugins.map(row => row.id === "acme.optional" ? Object.assign({}, row, { requirements: PluginLogic.requirementRows(root.optional, [], {}) }) : row);
            compare(fieldOf(window, "optional-tool"), undefined, "an installed tool leaves Settings");
        }
        // Details: the readings with an installed plugin's own actions, and
        // one closed row for the tools.
        function test_details_holds_readings_and_one_closed_tools_row() {
            const window = opened(); window.openPlugin("acme.optional", Qt.OtherFocusReason, "Details");
            compare(onTab(window, StatusRow).map(row => row.entry.label), ["Feature state", "Health"]);
            const fact = onTab(window, StatusRow).find(row => row.entry.key === "featureState");
            tryVerify(() => buttons(fact)[0].height > 0 && pageOf(window).parent.x === -window.width, 2000, "the page has slid in");
            mouseClick(buttons(fact)[0]);
            compare(fakeManager.acts, [["acme.optional", "featureState"]], "the action takes its status entry's route");
            const tools = onTab(window, Disclosure)[0];
            compare([tools.text, displayedTextItems(tools).some(item => displayedText(item) === "0 of 1 installed")], ["Tools", true]);
            compare(onTab(window, RequirementRow).length, 0, "the tools stay closed until asked for");
            tools.expanded = true;
            compare(onTab(window, RequirementRow).map(row => [semanticLabelText(row), row.hint, buttons(row).length]), [["optional-tool", "Optional work", 0]], "each tool names its use and offers no install here");
            window.openPlugin("acme.plain", Qt.OtherFocusReason, "Details");
            compare(onTab(window, Disclosure).length, 0, "a plugin with no tool draws no Tools row");
        }
        // A reading its plugin has not published reads nothing at all.
        function test_details_hides_what_is_not_published() {
            const window = opened(); window.openPlugin("acme.unknown", Qt.OtherFocusReason, "Details");
            compare(onTab(window, StatusRow).length, 0);
            compare(onTab(window, Section).filter(section => section.title === "Status").length, 0);
        }
        // A failed install of required tools: each row reads Failed with
        // what failed, the first alone the install's last lines, receding in
        // the code role and the muted tone, and Try again runs the install
        // again through the manager, never the question.
        function test_a_failed_install_reads_failed_and_tries_again() {
            const failure = { action: "install", manager: "pacman", packages: ["required-a-pkg"], lines: ["error: failed retrieving file", "error: failed to commit transaction"], run: "1-1", key: "core/requirements-install", path: "/run/r.json" };
            fakeManager.installFailures = { "acme.required": failure };
            const window = opened();
            compare(count(window, "acme.required"), ["2", "danger"]);
            window.openPlugin("acme.required", Qt.OtherFocusReason);
            const tool = fieldOf(window, "required-a");
            compare([badges(tool), badges(fieldOf(window, "required-b"))], [[["Failed", "danger"]], []]);
            const labels = displayedTextItems(tool);
            const output = labels.filter(label => displayedText(label) === failure.lines.join("\n"));
            compare(output.map(label => [label.role, Qt.colorEqual(label.color, Theme.color.textMuted)]), [["code", true]]);
            const sentence = labels.filter(label => label.role === "hint" && failure.packages.every(name => displayedText(label).indexOf(name) !== -1));
            compare(sentence.length, 1);
            tryVerify(() => sentence[0].mapToItem(tool, 0, 0).y < output[0].mapToItem(tool, 0, 0).y, 2000, "the last lines stand under what failed");
            const retry = buttons(tool)[0];
            compare(retry.text, "Try again");
            tryVerify(() => retry.height > 0 && pageOf(window).parent.x === -window.width, 2000, "the page has slid in");
            mouseClick(retry);
            compare([fakeManager.retries, fakeManager.installs], [["acme.required"], []]);
            fakeManager.installFailures = {};
            tryVerify(() => badges(attention(window)).length === 0);
        }
        function test_status_reply_stays_with_its_entry_data() {
            return [{ tag: "a step that needs attention", id: "acme.todo", key: "model", label: "Model", tab: "Settings" },
                { tag: "an extra", id: "acme.optstep", key: "extra", label: "Extra", tab: "Settings" },
                { tag: "a fact of Details", id: "acme.optional", key: "featureState", label: "Feature state", tab: "Details" }];
        }
        function test_status_reply_stays_with_its_entry(data) {
            const window = opened(); window.openPlugin(data.id, Qt.OtherFocusReason, data.tab);
            const failure = "refused: action=" + data.key + " reason=not-offered";
            ignoreWarning("settings: " + data.id + "/" + data.key + " " + failure);
            window.keep(window.stepKey(data.id, data.key), failure);
            compare(fieldOf(window, data.label).error, window.replyOf(data.id, data.key), "a refusal reads under its entry");
            buttons(fieldOf(window, data.label))[0].clicked();
            compare(fakeManager.acts, [[data.id, data.key]], "the primary action uses its status entry's manager route");
            compare(fakeManager.opens, [], "the primary status action keeps its own reply owner");
            compare(fieldOf(window, data.label).error, "", "a successful retry clears the same entry's refusal");
        }
        // A stored key list in a group draws its keys alone: the group names
        // it.
        function test_a_grouped_key_list_draws_its_keys_alone() {
            const window = opened(); window.openPlugin("acme.keys", Qt.OtherFocusReason);
            const group = onTab(window, Section).find(section => section.title === "Account");
            verify(group !== undefined);
            compare(descendants(group).filter(item => item instanceof StatusLine && item.visible).map(line => semanticLabelText(line)), ["Client ID", "Client secret"]);
        }
        // The guide follows its own step. An unrelated step can still need
        // attention while the guide's link stands in About.
        function test_the_guide_heads_the_open_steps_data() {
            return [{ tag: "a guide with its README section", id: "acme.guided", callout: true, link: true },
                { tag: "a guide with no README to open", id: "acme.unlinked", callout: true, link: false },
                { tag: "the guided step is done", id: "acme.guidedone", callout: false, link: true },
                { tag: "another step is open", id: "acme.guidedother", callout: false, link: true },
                { tag: "done with no README", id: "acme.unlinkedone", callout: false, link: false },
                { tag: "no guide", id: "acme.keys", callout: false, link: false }];
        }
        function test_the_guide_heads_the_open_steps(data) {
            fakeRun.launched = [];
            const window = opened(); window.openPlugin(data.id, Qt.OtherFocusReason);
            const callouts = onTab(window, Callout);
            compare(callouts.length, data.callout ? 1 : 0);
            if (data.callout) {
                compare([callouts[0].title, callouts[0].text], [root.guide.title, root.guide.text]);
                tryVerify(() => callouts[0].height > 0 && callouts[0].mapToItem(null, 0, callouts[0].height).y <= attention(window).mapToItem(null, 0, 0).y, 2000, "the guide stands above the steps");
                const links = descendants(callouts[0]).filter(item => item instanceof RowAction && item.visible);
                compare(links.map(link => link.text), data.link ? [root.guide.link] : [], "the guide links its README section only where one opens");
                if (data.link) {
                    tryVerify(() => links[0].height > 0 && pageOf(window).parent.x === -window.width, 2000, "the page has slid in");
                    mouseClick(links[0]);
                }
            }
            tabsOf(window).currentIndex = 1;
            verify(renderedFrame(window));
            const about = onTab(window, Section).find(section => descendants(section).includes(fieldOf(window, "Version")));
            const guides = buttons(about).filter(button => button.text === root.guide.link);
            compare(guides.length, data.link && !data.callout ? 1 : 0);
            if (guides.length) {
                compare(buttons(fieldOf(window, "Connection")), guides);
                guides[0].clicked();
            }
            compare(fakeRun.launched, data.link ? [DesktopLaunch.open(root.guide.url)] : [], "the link opens the README section once");
        }
        function test_a_grouped_key_has_its_masked_field() {
            const window = opened(); window.openPlugin("acme.keys", Qt.OtherFocusReason);
            compare(onTab(window, Badge).length, 0, "a stored key draws no chip");
            const add = () => shown(window, RowAction).find(action => action.text === "Add key");
            verify(add() !== undefined, "a missing credential has its masked-field path");
            add().clicked();
            tryVerify(() => onTab(window, TextField).length > 0);
            compare(descendants(onTab(window, TextField)[0].parent).filter(item => item instanceof RowAction && item.visible).length, 2, "the masked editor draws its two action links");
        }
        // A key's info makes its label open the explanation in a dialog;
        // a key without info keeps a plain label.
        function test_a_key_with_info_draws_its_own_label_and_dialog() {
            const window = opened(); window.openPlugin("acme.explained", Qt.OtherFocusReason);
            const line = label => onTab(window, StatusLine).find(item => semanticLabelText(item) === label);
            const marks = item => semanticLabelItems(item).filter(child => child.info !== "");
            compare(marks(line("Client secret")).length, 0, "a key without info draws no help target");
            const mark = marks(line("Client ID"));
            compare(mark.length, 1, "a key with info draws its own help label");
            compare(mark[0].info, root.idInfo);
            // The list page hides once the page has slid in, where the
            // pointer reaches the label.
            tryVerify(() => !descendants(window).find(item => item instanceof ListPage).visible);
            const box = mark[0].linkBox;
            mouseClick(mark[0], box.x + box.width / 2, box.y + box.height / 2);
            tryVerify(() => mark[0].infoOpen, 1000, "the key's help label opens its dialog");
            mark[0].closeInfo();
            tryVerify(() => !mark[0].infoOpen);
            verify(displayedTextItems(line("Client ID")).some(item => displayedText(item) === root.idHint), "the key's hint draws");
        }
        // A page link in the info of a status entry, or of one of its keys,
        // closes the dialog and opens the page it names, on its tab.
        function test_an_info_page_link_opens_its_page_data() {
            return [{ tag: "step info", label: "Connection", page: "acme.done", tab: "Details" },
                { tag: "key info", label: "Client ID", page: "acme.plain", tab: "Settings" }];
        }
        function test_an_info_page_link_opens_its_page(data) {
            const window = opened(); window.openPlugin("acme.paged", Qt.OtherFocusReason);
            const line = onTab(window, StatusLine).find(item => semanticLabelText(item) === data.label);
            verify(line !== undefined, "the line draws");
            const mark = semanticLabelItems(line).filter(child => child.info !== "");
            compare(mark.length, 1, "the line draws its help label");
            tryVerify(() => !descendants(window).find(item => item instanceof ListPage).visible);
            const box = mark[0].linkBox;
            mouseClick(mark[0], box.x + box.width / 2, box.y + box.height / 2);
            tryVerify(() => mark[0].infoOpen, 1000, "the label opens its dialog");
            const link = helpParagraphs(mark[0], root).find(item => item.linked);
            verify(link !== undefined, "the dialog draws the page reference as a link");
            link.clicked();
            tryVerify(() => pageOf(window).row !== null && pageOf(window).row.id === data.page, 2000, "the link opens the page it names");
            compare(pageOf(window).tab, data.tab);
        }
        function keyLines(window) {
            const row = onTab(window, StatusRow).find(item => item.entry !== null && item.entry.key === "keys");
            return row === undefined ? [] : descendants(row).filter(item => item instanceof StatusLine && item.visible);
        }
        function settled(window, item) {
            let last = null;
            tryVerify(() => {
                const at = item.mapToItem(null, 0, 0), still = last !== null && at.x === last.x && at.y === last.y;
                last = at;
                return item.height > 0 && still && pageOf(window).parent.x === -window.width;
            }, 3000, "the page has settled");
        }
        function test_a_settings_key_list_draws_its_keys_as_the_fields_own() {
            const window = opened(); window.openPlugin("acme.sourced", Qt.OtherFocusReason);
            compare(pageOf(window).tab, "Settings");
            compare(keyLines(window).map(line => semanticLabelText(line)), ["Acme", "Globex"], "the list draws its keys alone, with no head");
            compare(onTab(window, Badge).length, 0, "a stored key draws no chip on Settings");
            const acme = keyLines(window)[0];
            verify(acme.text !== "" && acme.tone === "", "a stored key reads plain text");
            compare(acme.hint, "", "a saved key keeps the guide without its input hint");
            compare(keyLines(window)[1].hint, root.sourcedKeys[1].hint, "the missing key explains what to enter");
            for (const line of keyLines(window))
                verify(descendants(line).some(item => item instanceof RowAction && item.visible && item.text === "Make key"), line.label + " offers its source");
            // A key's own write reads in its value's place and holds its
            // source; the other key reads as it did.
            const acmeText = acme.text;
            window.writing = { step: window.stepKey("acme.sourced", "keys", "acme:g"), verb: "store" };
            const globex = keyLines(window).find(line => semanticLabelText(line) === "Globex");
            compare([globex.text, globex.tone], [Steps.WRITE_WORDS.store, ""], "Globex reads its write");
            verify(!descendants(globex).find(item => item instanceof RowAction && item.visible && item.text === "Make key").enabled, "Globex's source takes no press while its write runs");
            compare(keyLines(window)[0].text, acmeText, "Acme reads as it did");
            window.writing = { step: window.stepKey("acme.sourced", "keys", "acme:g"), verb: "clear" };
            compare(globex.text, Steps.WRITE_WORDS.clear, "a removal reads its own write");
            window.writing = null;
            compare(globex.text, "", "the write's words go once it ends");
            window.openPlugin("acme.sourced", Qt.OtherFocusReason, "Details");
            const wiring = onTab(window, StatusRow).find(item => item.entry !== null && item.entry.key === "wiring");
            verify(wiring !== undefined, "Details draws its key list");
            compare(descendants(wiring).filter(item => item instanceof StatusLine && item.visible).map(line => semanticLabelText(line)), ["Wiring", "Bar"], "a Details key list keeps its head");
        }
        // A stored key's cross asks in the window's prompt and clears after
        // yes; the keyboard stays with the key while the write runs and ends
        // on the action the key then offers. A key nothing is stored for has
        // no cross.
        function test_a_stored_keys_cross_asks_then_clears() {
            const window = opened(); window.openPlugin("acme.sourced", Qt.OtherFocusReason);
            const [acme, globex] = keyLines(window);
            const crosses = () => onTab(window, IconButton).filter(item => item.iconName === "x");
            compare(crosses().map(item => item.label), ["Remove Acme"]);
            settled(window, acme);
            const cross = crosses()[0], list = descendants(window).find(item => item instanceof EntryList && KeyNavLogic.contains(item, cross));
            compare(cross.mapToItem(list, cross.width - cross.glyphEnd, 0).x, list.width - Theme.listItem.paddingX, "the cross stands in every list's column");
            const name = displayedTextItems(acme).find(item => displayedText(item) === "Acme");
            fuzzyCompare(cross.mapToItem(acme, 0, cross.height / 2).y, name.mapToItem(acme, 0, name.height / 2).y, 3, "the cross stands on the key's name");
            mouseClick(cross);
            const prompt = descendants(window).find(item => item instanceof Dialog && item.visible);
            verify(prompt !== undefined && prompt.message !== "", "the prompt says what goes");
            compare([prompt.title, fakeManager.clears.length], ["Remove Acme?", 0]);
            prompt.accepted();
            compare(fakeManager.clears.map(clear => clear.step), [["acme.sourced", "keys", "acme:a"]]);
            compare(acme.text, Steps.WRITE_WORDS.clear);
            verify(acme.activeFocus, "the key's line holds the keyboard while its write runs");
            fakeManager.clears[0].done({ ok: true, reason: "" });
            const action = descendants(acme).find(item => item instanceof RowAction && item.visible && item.text === "Replace");
            verify(action.activeFocus, "the keyboard lands on the key's own action");
        }
        // A question goes with the page's list and never stands over a page
        // that was summoned again: the keyboard is on the page.
        function test_a_question_goes_with_its_list_data() {
            return [
                { tag: "the plugin goes off elsewhere", act: window => fakeManager.plugins = fakeManager.plugins.map(row => row.id === "acme.sourced"
                    ? root.pluginRow("acme.sourced", root.sourced, {}, [], Object.assign({ enabled: false }, root.syncField)) : row) },
                { tag: "the shown page is summoned", act: window => window.open('{"plugin":"acme.sourced"}') }
            ];
        }
        function test_a_question_goes_with_its_list(data) {
            const window = opened(); window.openPlugin("acme.sourced", Qt.OtherFocusReason);
            settled(window, keyLines(window)[0]);
            mouseClick(onTab(window, IconButton).find(item => item.iconName === "x"));
            const prompt = descendants(window).find(item => item instanceof Dialog);
            verify(prompt.visible);
            data.act(window);
            wait(0);
            const held = root.Window.activeFocusItem;
            compare([prompt.visible, window.question, KeyNavLogic.contains(pageOf(window), held), fakeManager.clears.length], [false, null, true, 0]);
        }
        // expected-log: settings: acme.sourced/keys/source acme:g refused: tui=make reason=busy-other -- the refused source the case plants
        // expected-log: settings: acme.sourced/keys/acme:g refused: secret write failed locked -- the failed write the case plants
        function test_a_key_source_takes_the_manager_route_and_keeps_its_own_reply() {
            const window = opened(); window.openPlugin("acme.sourced", Qt.OtherFocusReason);
            const globex = () => keyLines(window).find(line => semanticLabelText(line) === "Globex");
            const source = () => descendants(globex()).find(item => item instanceof RowAction && item.visible && item.text === "Make key");
            settled(window, source());
            mouseClick(source());
            compare(fakeManager.acts, [["acme.sourced", "keys", "acme:g", "source"]], "the source asks the manager for that key's account");
            const input = descendants(globex()).find(item => item instanceof TextField);
            verify(input !== undefined && input.activeFocus, "the key's field opened and holds the keyboard");
            const busy = "refused: tui=make reason=busy-other";
            fakeManager.actionReply = busy;
            source().clicked();
            compare(globex().error, Reply.line(busy), "the refused source reads under its key, translated");
            const failed = "refused: secret write failed locked";
            window.keep(window.stepKey("acme.sourced", "keys", "acme:g"), failed);
            verify(globex().error.indexOf(Reply.line(failed)) !== -1 && globex().error.indexOf(Reply.line(busy)) !== -1, "the write's failure and the source's refusal read side by side");
            fakeManager.actionReply = "ok";
            source().clicked();
            compare(globex().error, Reply.line(failed), "a source that opens clears its own refusal alone");
            const typed = descendants(globex()).find(item => item instanceof TextField);
            typed.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            tryVerify(() => descendants(globex()).find(item => item instanceof TextField) === undefined, 1000, "Escape closes the field");
            const add = descendants(globex()).find(item => item instanceof RowAction && item.visible && item.text === "Add key");
            verify(add !== undefined && add.activeFocus, "Escape hands the keyboard back to Add key");
        }
        function test_a_disabled_switch_with_its_own_help_hides_the_empty_key_note() {
            const description = "Needs a workspace key";
            fakeManager.plugins = root.rows().map(row => row.id !== "acme.sourcedempty" ? row : Object.assign({}, row, {
                schema: { sync: { type: "boolean", label: "Sync", description: description } }, settings: { sync: false }
            }));
            const window = opened();
            window.openPlugin("acme.sourcedempty", Qt.OtherFocusReason);
            const setting = onTab(window, SettingField).find(item => item.key === "sync");
            verify(setting !== undefined);
            compare(displayedTextItems(setting).filter(item => displayedText(item) === description).length, 1);
            compare(keyLines(window).length, 0);
            fakeManager.plugins = fakeManager.plugins.map(row => row.id !== "acme.sourcedempty" ? row : Object.assign({}, row, { settings: { sync: true } }));
            tryCompare(keyLines(window), "length", 1);
            compare(keyLines(window)[0].hint, root.sourcedHint);
        }
        function test_a_settings_key_list_with_no_key_reads_one_sentence_data() {
            return [{ tag: "listed none", id: "acme.sourcedempty", hint: true }, { tag: "not yet reported", id: "acme.sourcedwait", hint: false }, { tag: "plugin off", id: "acme.sourcedoff", hint: false }];
        }
        function test_a_settings_key_list_with_no_key_reads_one_sentence(data) {
            const window = opened(); window.openPlugin(data.id, Qt.OtherFocusReason);
            const lines = keyLines(window);
            compare(lines.length, 1, "the list draws one line");
            compare(lines[0].label, "", "with no label of its own: the field names what it is for");
            verify(lines[0].hint !== "", "it reads a sentence under the field");
            compare(lines[0].hint === root.sourcedHint, data.hint, "an empty list reads its hint, any other state its own sentence");
            compare(descendants(lines[0]).filter(item => item instanceof RowAction && item.visible).length, 0, "with no key it offers no action");
        }
        // A key the keyring cannot read links the row that installs the key
        // tool while that tool is missing, and nothing while it is present.
        function test_an_unavailable_key_links_its_missing_tool_data() {
            return [{ tag: "tool missing", id: "acme.keytoolmissing", links: [["acme.keytoolmissing", "Settings/tool:" + Steps.KEY_TOOL]] },
                { tag: "tool present", id: "acme.keytoolpresent", links: [] }];
        }
        function test_an_unavailable_key_links_its_missing_tool(data) {
            const window = opened(); window.openPlugin(data.id, Qt.OtherFocusReason);
            compare(pageOf(window).tab, "Settings");
            const line = keyLines(window).find(item => semanticLabelText(item) === "Acme");
            verify(line !== undefined, "the unavailable key draws its line");
            const hint = displayedTextItems(line).find(item => item.role === "hint" && displayedText(item) !== "");
            verify(hint !== undefined, "the key reads a sentence under its value");
            compare(hint.links.map(link => [link.page, link.tab]), data.links, "the sentence links the tool's row only while it is missing");
        }
        function test_list_click_and_keyboard_open_a_page_on_settings() {
            const window = opened(); mouseClick(listRow(window, "acme.todo"));
            compare(window.shownPage, "acme.todo/Settings"); window.back();
            const list = descendants(window).find(item => item.openCurrent !== undefined);
            window.openPage("acme.longsteps", "Settings/s29");
            tryVerify(() => pageOf(window).revealedRow !== null);
            window.back();
            list.initialFocus.text = "acme.longsteps";
            compare(list.shown.map(plugin => plugin.id), ["acme.longsteps"]);
            list.openCurrent(Qt.TabFocusReason);
            compare(window.shownPage, "acme.longsteps/Settings");
            compare(pageOf(window).revealedRow, null, "a search result names no row");
            compare(pageOf(window).revealing, "");
        }
        function test_a_row_summon_waits_for_the_edit_decision_data() {
            return [{ tag: "cancel", choice: "cancel", reply: "refused: page-open=cancelled", destination: "acme.optional/Settings" },
                { tag: "discard", choice: "discard", reply: "ok", destination: "acme.todo/Settings" }];
        }
        function test_a_row_summon_waits_for_the_edit_decision(data) {
            fakeManager.plugins = root.rows().map(row => row.id !== "acme.optional" ? row : Object.assign({}, row, {
                schema: { count: { type: "number", label: "Count" } }, settings: { count: 10 },
                fieldRows: PluginLogic.fieldRows({ count: { type: "number", label: "Count" } })
            }));
            const window = opened();
            window.openPlugin("acme.optional", Qt.OtherFocusReason);
            const edit = onTab(window, TextField).find(item => item.visible);
            verify(edit !== undefined);
            edit.text = "20";
            tryCompare(pageOf(window), "dirty", true);
            const answers = [];
            compare(window.open('{"plugin":"acme.todo","tab":"Settings/model"}', reply => answers.push(reply)), "ok");
            compare(answers, []);
            compare(window.shownPage, "acme.optional/Settings");
            window.answer(data.choice);
            compare(answers, [data.reply]);
            compare(window.shownPage, data.destination);
            if (data.choice === "discard") {
                tryVerify(() => pageOf(window).revealedRow !== null);
                compare(semanticLabelText(pageOf(window).revealedRow), "Model");
                tryCompare(window, "sliding", true);
            }
        }
        // A value the user picks on the page goes through the manager's
        // choice route once, with its plugin, key and value, which tells the
        // plugin of it (PluginStatus.handleChoice).
        function test_a_page_choice_takes_the_choice_route() {
            const window = opened(); window.openPlugin("acme.optional", Qt.OtherFocusReason, "Settings");
            const field = descendants(tabsOf(window).currentPage).find(item => item instanceof SettingField && item.key === "feature");
            verify(field !== undefined, "the page draws the feature field");
            const toggle = descendants(field).find(item => item instanceof Switch && item.visible);
            tryVerify(() => toggle.height > 0 && pageOf(window).parent.x === -window.width, 2000, "the page has slid in");
            mouseClick(toggle);
            compare(fakeManager.chosen, [["acme.optional", "feature", true]]);
        }
        function referencedLabels(window) {
            return onTab(window, InfoButton).filter(item => item.referenced);
        }
        // A link names a row by its key, wherever the row stands, and only a
        // schema field of a pane plugin opens the Settings app page.
        function test_a_link_reveals_its_row_wherever_it_stands_data() {
            return [
                { tag: "a step that needs attention", id: "acme.todo", key: "model", label: "Model" },
                { tag: "a required tool", id: "acme.required", key: "tool:required-b", label: "required-b" },
                { tag: "an optional tool of a pane plugin", id: "acme.optional", key: "tool:optional-tool", label: "optional-tool" },
                { tag: "an extra", id: "acme.optstep", key: "extra", label: "Extra" },
                { tag: "a choice in its group", id: "acme.paged", key: "connection", label: "Connection" },
                { tag: "the problems", id: "acme.todo", key: "Attention", label: "Needs attention" }
            ];
        }
        function test_a_link_reveals_its_row_wherever_it_stands(data) {
            const window = opened();
            compare(window.openPage(data.id, "Settings/" + data.key, Qt.TabFocusReason), "ok");
            tryVerify(() => pageOf(window).revealedRow !== null);
            compare(referencedLabels(window).map(item => item.text), [data.label], "the link marks the one label it names");
        }
        function test_a_disabled_plugin_locks_named_actions_data() {
            return [
                { tag: "grouped choice", id: "acme.paged", key: "connection", label: "Connection" },
                { tag: "extra", id: "acme.optstep", key: "extra", label: "Extra" }
            ];
        }
        function test_a_disabled_plugin_locks_named_actions(data) {
            const window = opened();
            const original = fakeManager.plugins;
            fakeManager.plugins = original.map(row => row.id === data.id ? Object.assign({}, row, {
                enabled: false, setupLifecycle: { enabled: false, startState: "starting", failureExplanation: "" }
            }) : row);
            compare(window.openPage(data.id, "Settings/" + data.key, Qt.TabFocusReason), "ok");
            renderedFrame(window);
            const page = pageOf(window);
            compare(page.tab, "Settings");
            tryVerify(() => page.revealedRow !== null);
            const action = buttons(fieldOf(window, data.label)).find(button => button.lock.locked);
            verify(action !== undefined);
            compare(action.disabledReason, Reply.line("refused: disabled=" + data.id));
            verify(!page.bare);
            fakeManager.plugins = original;
            compare(window.openPage(data.id, "Settings/" + data.key, Qt.TabFocusReason), "ok");
            tryVerify(() => page.revealedRow !== null);
            compare(referencedLabels(window).map(item => item.text), [data.label]);
        }
        // The reveal scrolls to the row and marks only its label until the
        // user scrolls. Compare the row and label before and after clearing.
        function test_a_row_reference_scrolls_to_it_and_marks_it_data() {
            return [{ tag: "a Settings field", id: "acme.long", tab: "Settings", key: "f39", label: "Field 39" },
                { tag: "a Settings list", id: "acme.long", tab: "Settings", key: "pads", label: "Pads" },
                { tag: "an extra", id: "acme.longsteps", tab: "Settings", key: "s29", label: "Step 29" },
                { tag: "a Details fact", id: "acme.longsteps", tab: "Details", key: "f29", label: "Fact 29" }];
        }
        function test_a_row_reference_scrolls_to_it_and_marks_it(data) {
            const window = opened(); window.openPlugin(data.id, Qt.TabFocusReason, data.tab + "/" + data.key);
            const area = pageOf(window).scrollArea;
            compare(pageOf(window).tab, data.tab);
            tryVerify(() => area.contentY > 0, 2000, "the page scrolls to the far row");
            const back = pageOf(window).initialFocus;
            tryCompare(back, "visualFocus", true);
            const far = descendants(tabsOf(window).currentPage).find(item => item.visible && (item.fieldKey === data.key || item.statusKey === data.key));
            verify(far !== undefined, "the tab draws the row");
            const top = far.mapToItem(area, 0, 0).y;
            verify(top >= 0 && top + far.height <= area.height, "the far row is in view: " + top);
            const labels = referencedLabels(window);
            compare(labels.map(item => item.text), [data.label], "only the destination label is marked");
            const label = labels[0];
            verify(Qt.colorEqual(label.color, Theme.color.accent), "the destination label uses the accent");
            compare(label.labelItem.font.weight, Math.max(Theme.text.bodyStrong.weight, Theme.text[label.role].weight));
            const position = label.mapToItem(far, 0, 0);
            const geometry = [far.height, label.height, position.x, position.y];
            area.contentY = 0;
            compare(referencedLabels(window).length, 0, "a scroll the reveal did not make clears the mark");
            verify(Qt.colorEqual(label.color, Theme.text[label.role].color), "the label returns to its resting color");
            compare(label.labelItem.font.weight, Theme.text[label.role].weight);
            renderedFrame(window);
            const resting = label.mapToItem(far, 0, 0);
            compare([far.height, label.height, resting.x, resting.y], geometry, "marking a row keeps label and row geometry");
            verify(back.visualFocus, "the reveal and its clearance keep the keyboard focus ring");
            compare(fakeManager.chosen, [], "the reveal writes no value");
        }
        function test_a_link_keeps_its_field_in_view_as_attention_changes_data() {
            return [{ tag: "grows", grows: true }, { tag: "shrinks", grows: false }];
        }
        function test_a_link_keeps_its_field_in_view_as_attention_changes(data) {
            const fields = root.longFields();
            const done = root.pluginRow("acme.long", root.stepped, root.done, [], fields);
            const pending = root.pluginRow("acme.long", root.stepped, root.todo, [], fields);
            fakeManager.plugins = [data.grows ? done : pending];
            const window = opened();
            compare(window.openPage("acme.long", "Settings/f30"), "ok");
            const page = pageOf(window);
            const view = page.scrollArea;
            const check = () => {
                verify(renderedFrame(window));
                const field = page.revealedRow;
                verify(field !== null && field.fieldKey === "f30");
                const top = field.mapToItem(view, 0, 0).y;
                const pinned = page.stickyTabsSurface.mapToItem(view, 0, page.stickyTabsSurface.height).y;
                verify(top >= pinned && top + field.height <= view.height,
                    "the linked field clears the pinned tabs: " + [top, field.height, pinned, view.height, view.contentY]);
            };
            check();
            const before = view.contentHeight;
            compare(attention(window) !== undefined, !data.grows);
            fakeManager.plugins = [data.grows ? pending : done];
            tryVerify(() => data.grows ? view.contentHeight > before : view.contentHeight < before);
            check();
            compare(attention(window) !== undefined, data.grows);
            view.contentY = 0;
            compare(page.revealedRow, null);
            fakeManager.plugins = [data.grows ? done : pending];
            verify(renderedFrame(window));
            compare(view.contentY, 0, "a later change respects the user's scroll");
        }
        // The area settling back inside its end after a reveal, as the
        // window takes the page's height, keeps the label marked.
        function test_a_settle_inside_the_end_keeps_the_mark() {
            const window = opened(); window.openPlugin("acme.longsteps", Qt.OtherFocusReason, "Details/f29");
            const area = pageOf(window).scrollArea;
            tryVerify(() => area.contentY > 0, 2000, "the page scrolls to the far row");
            compare(referencedLabels(window).map(item => item.text), ["Fact 29"]);
            const scrolled = area.contentY;
            const height = area.height;
            area.height = area.contentHeight;
            tryVerify(() => area.contentY < scrolled, 2000, "the area settles inside its end: " + area.contentY);
            compare(pageOf(window).revealing, "f29", "the settle keeps the row shown");
            compare(referencedLabels(window).map(item => item.text), ["Fact 29"], "the settle keeps the mark");
            area.height = height;
            area.contentY = 10;
            compare(referencedLabels(window).length, 0, "a scroll the user makes clears the mark");
        }
        function test_the_next_reference_moves_the_mark_and_navigation_clears_it() {
            const window = opened(); window.openPlugin("acme.long", Qt.OtherFocusReason, "Settings/f39");
            compare(referencedLabels(window).map(item => item.text), ["Field 39"]);
            window.openPlugin("acme.long", Qt.OtherFocusReason, "Settings/f38");
            compare(referencedLabels(window).map(item => item.text), ["Field 38"], "a new reference on the same tab moves the mark");
            window.openPlugin("acme.sourced", Qt.OtherFocusReason, "Settings/sync");
            compare(referencedLabels(window).map(item => item.text), ["Sync"], "the stored-key field's children stay unmarked");
            window.openPlugin("acme.sourced", Qt.OtherFocusReason, "Details/wiring");
            compare(referencedLabels(window).map(item => item.text), ["Wiring"], "the Details group marks only its heading");
            tabsOf(window).currentIndex = 0;
            compare(referencedLabels(window).length, 0, "the tab change clears the mark");
            window.openPlugin("acme.sourced", Qt.OtherFocusReason, "Settings/sync");
            window.openPlugin("acme.sourced", Qt.OtherFocusReason, "Settings");
            compare(referencedLabels(window).length, 0, "a tab-only reference clears the mark");
            window.openPlugin("acme.sourced", Qt.OtherFocusReason, "Settings/sync");
            window.back();
            tryCompare(pageOf(window), "revealedRow", null, 2000, "leaving the page clears the mark");
        }
        // A link to a row that is gone, or that never was, opens Settings at
        // its top and refuses nothing.
        function test_a_reference_to_a_gone_row_opens_the_top_data() {
            return [{ tag: "a done step", id: "acme.done", key: "model" }, { tag: "an installed tool", id: "acme.present", key: "tool:required-a" },
                { tag: "no problem left", id: "acme.done", key: "Attention" }, { tag: "a fact of Details", id: "acme.longsteps", key: "f29" }];
        }
        function test_a_reference_to_a_gone_row_opens_the_top(data) {
            const window = opened(); window.openPlugin(data.id, Qt.OtherFocusReason, "Settings/" + data.key);
            compare(pageOf(window).tab, "Settings");
            renderedFrame(window);
            compare(pageOf(window).scrollArea.contentY, 0);
            compare(pageOf(window).panel.headReplies(data.id), [], "no link is refused for it");
            compare(referencedLabels(window).length, 0, "a gone row marks nothing");
        }
        function test_more_settings_and_task_screens_have_one_home() {
            const window = opened(); window.openPlugin("acme.settings", Qt.OtherFocusReason);
            const action = () => shown(window, Button).concat(shown(window, RowAction)).find(item => item.text === "Run task");
            const fieldOf = link => shown(window, Field).find(field => descendants(field).indexOf(link) !== -1);
            verify(action() !== undefined); compare(semanticLabelText(fieldOf(action())), "More settings");
            tabsOf(window).currentIndex = 1; compare(action(), undefined, "Details does not repeat More settings");
            window.openPlugin("acme.tasks", Qt.OtherFocusReason, "Details");
            verify(action() !== undefined); compare(semanticLabelText(fieldOf(action())), "Actions");
            tryVerify(() => action().height > 0 && pageOf(window).parent.x === -window.width, 2000);
            mouseClick(action()); compare(fakeManager.opens, [["acme.tasks", "task"]]);
            window.openPlugin("acme.held", Qt.OtherFocusReason, "Details");
            verify(action() !== undefined && action().lock.locked);
            compare(action().disabledReason, Reply.line("refused: disabled=acme.held"), "the screen names why");
        }
        function test_an_added_plugin_is_updated_from_details() {
            const window = opened(); window.openPlugin("acme.installed", Qt.OtherFocusReason, "Details");
            const update = () => shown(window, RowAction).find(item => item.text === "Update");
            tryVerify(() => update() !== undefined && update().height > 0 && pageOf(window).parent.x === -window.width, 2000);
            mouseClick(update()); compare(fakeManager.updates, ["acme.installed"]);
            compare(onTab(window, Field).map(field => semanticLabelText(field)).filter(label => ["Version", "Author", "Manage"].indexOf(label) !== -1), ["Version", "Author", "Manage"]);
            window.openPlugin("acme.done", Qt.OtherFocusReason, "Details");
            compare(onTab(window, Field).map(field => semanticLabelText(field)).filter(label => ["Version", "Author", "Manage"].indexOf(label) !== -1), ["Version"], "an included plugin names its version alone");
        }
    }
}
