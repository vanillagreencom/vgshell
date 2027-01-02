import QtQuick
import QtTest
import QtQuick.Templates as T
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.settings"
import "../../shell/plugins/vgs.network" as Network
import "../../shell/plugins/vgs.network/NetworkLogic.js" as NetworkLogic

// The space above a Settings section heading, read off the drawn page: from
// the lowest row of ink above the heading to its capitals' top row is
// `stack.heading` on the System monitor, Capture and Displays pages, built
// from their shipped manifests, whatever row ends the section above: a
// switch, a select, a slider or a help line, one
// with descenders or, planted, one without, and after a status hint with
// a link: one inside running text, whose underline, not its glyphs, ends
// the ink, and one that is the whole hint, whose glyphs end it, since its
// underline draws on hover alone; and exactly under a row action's text
// or danger mark, not its box, and under the last row of a passive list
// or of a plain column of rows, not its box. The settings of no group draw no
// heading: they follow the
// last switch at the space rows of one list leave. A
// section spaced by its box, as before `stack.heading`, is the control the
// reading must refuse.
Item {
    id: root
    width: 520
    height: 1800

    // The layout reads a glyph's ink from the font's tight box; its
    // antialiased edge differs from it by up to a pixel.
    readonly property int tolerance: 1
    readonly property var pages: ["vgs.sysmon", "vgs.capture", "vgs.displays"]

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: Theme.color.surface
    }

    Item {
        id: fakePanel
        property var shell: null
        property var plugins: []
        property var installFailures: ({})
        property var capture: null
        property var writing: null
        function writeKey() { return "ok"; }
        function writeSetting() { return "ok"; }
        function writePlacement() { return "ok"; }
        function setEnabled() { return "ok"; }
        function installRequirements() { return "ok"; }
        function openTui() { return "ok"; }
        function act() { return "ok"; }
        function refreshChoices() {}
        function openLink() {}
        function openSurface() {}
        function openPlugin() { return "ok"; }
        function leave(next) { next(); }
        function replyOf() { return ""; }
        function editorOf() { return null; }
        function tuiKey(name) { return "tui:" + name; }
        function sourceKey(account) { return "source:" + account; }
        function stepKey(pluginId, key, account) { return [pluginId, key, account].join(":"); }
        function headReplies() { return []; }
    }

    Component {
        id: overhangingRow
        Row {
            width: 40
            height: 20
            Rectangle { width: 20; height: 40; color: Theme.color.text }
        }
    }

    Component {
        id: wrappedListThenSection
        Column {
            property alias wrapper: wrapper.sourceComponent
            width: 400
            spacing: 0
            Loader { id: wrapper; width: parent.width }
            Section { title: "Problems"; Label { text: "Ready" } }
        }
    }
    Component {
        id: controlList
        T.Control {
            implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
            padding: Theme.stack.row
            contentItem: Column {
                bottomPadding: Theme.stack.row
                Label { text: "First task" }
                Label { text: "Last task" }
            }
        }
    }
    Component {
        id: itemList
        Item {
            // Pane's inline Slot exposes itself as its contentItem.
            property Item contentItem: this
            implicitHeight: list.implicitHeight + list.y + Theme.stack.row
            Column {
                id: list
                y: Theme.stack.row
                width: parent.width
                bottomPadding: Theme.stack.row
                Label { text: "First task" }
                Label { text: "Last task" }
            }
            Item { visible: false; width: parent.width; height: parent.height }
        }
    }
    Component {
        id: paneList
        T.Pane {
            implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
            padding: Theme.stack.row
            contentItem: Column {
                bottomPadding: Theme.stack.row
                Label { text: "First task" }
                Label { text: "Last task" }
            }
        }
    }
    Component {
        id: paintedList
        Rectangle {
            color: Theme.color.text
            implicitHeight: list.implicitHeight + 2 * Theme.stack.row
            Column {
                id: list
                y: Theme.stack.row
                width: parent.width
                bottomPadding: Theme.stack.row
                Label { text: "First task"; color: Theme.color.surface }
                Label { text: "Last task"; color: Theme.color.surface }
            }
        }
    }

    Component {
        id: pageComponent
        PluginPage {
            width: root.width
            height: root.height
            panel: fakePanel
        }
    }

    // A box-spaced section after a drawn row: the gap the reading must
    // not take for the token.
    Column {
        id: boxSpaced
        x: 0
        y: 0
        width: 400
        spacing: Theme.stack.page
        visible: false
        Field { label: "Shown"; inline: true; width: parent.width; Switch { size: "sm"; checked: true } }
        Section {
            title: "Planted"
            spaceAbove: 0
            topPadding: Theme.stack.heading - Theme.stack.page
            Field { label: "One"; inline: true; width: parent.width; Label { role: "item"; text: "Ready" } }
        }
    }

    // A help line whose letters have no descender: its ink ends at the
    // baseline, not the font's descent.
    Column {
        id: flatHint
        x: 0
        y: 0
        width: 400
        // No spacing, so the section's own padding holds the whole space.
        spacing: 0
        visible: false
        Section {
            title: "Recording"
            Field { label: "Trim"; inline: true; hint: "Removes the first tenth"; width: parent.width; Switch { size: "sm" } }
        }
        Section {
            title: "Text"
            Field { label: "One"; inline: true; width: parent.width; Label { role: "item"; text: "Ready" } }
        }
    }

    // A status section as a plugin page draws it: a GroupList of loaded
    // fields, the last ending in a hint of one line or of two, then the
    // next section.
    Component {
        id: statusThenSection
        Column {
            id: statusPage
            property string hint: ""
            property string hintLink: ""
            width: 400
            spacing: 0
            Section {
                title: "Status"
                GroupList {
                    Loader {
                        width: parent.width
                        sourceComponent: Field { label: "Setup"; inline: true; hint: statusPage.hint; hintLink: statusPage.hintLink; Label { role: "item"; text: "Ready" } }
                    }
                }
            }
            Section {
                title: "Setup"
                Field { label: "One"; inline: true; width: parent.width; Label { role: "item"; text: "Ready" } }
            }
        }
    }

    // A section ending in a row action, as Jarvis's key rows draw, then the
    // next section. `holder` "flow" sets
    // it in a Flow, as a plugin page's More setup row does; "boxed" wraps
    // it in a plain Item, whose ink the spacing reads as its box.
    Component {
        id: actionThenSection
        Column {
            id: actionPage
            property string tone: "accent"
            property string label: "Sign in"
            // "plain", "flow", as a plugin page's More setup row holds its
            // actions, or "boxed".
            property string holder: "plain"
            width: 400
            spacing: 0
            Section {
                title: "Sources"
                Field {
                    label: "Account"
                    inline: true
                    width: parent.width
                    RowAction { visible: actionPage.holder === "plain"; text: actionPage.label; tone: actionPage.tone }
                    Flow {
                        visible: actionPage.holder === "flow"
                        width: 200
                        spacing: Theme.rowAction.gap
                        Loader { sourceComponent: RowAction { text: actionPage.label; tone: actionPage.tone } }
                    }
                    Item {
                        visible: actionPage.holder === "boxed"
                        readonly property real inkBelow: 0
                        implicitWidth: boxedAction.implicitWidth
                        implicitHeight: boxedAction.implicitHeight
                        RowAction { id: boxedAction; text: actionPage.label; tone: actionPage.tone }
                    }
                }
            }
            Section {
                title: "Text"
                Field { label: "One"; inline: true; width: parent.width; Label { role: "item"; text: "Ready" } }
            }
        }
    }

    // A section ending in a device list, as Bluetooth's My devices does,
    // or with `plain`, in a column of rows with no cursor, as the Mouse
    // page's devices are, then the next section.
    Component {
        id: devicesThenSection
        Column {
            id: devicesPage
            property bool plain: false
            width: 400
            spacing: 0
            Section {
                title: "My devices"
                DeviceList {
                    visible: !devicesPage.plain
                    width: parent.width
                    rows: [{ key: "mouse", text: "Mouse", secondary: "Connected", iconName: "mouse" }]
                    actionOf: row => ({ text: "Disconnect" })
                }
                Column {
                    visible: devicesPage.plain
                    width: parent.width
                    spacing: Theme.stack.row
                    DeviceRow { width: parent.width; clickable: false; text: "Mouse"; secondary: "Connected"; iconName: "mouse"; badge: "USB" }
                }
            }
            Section {
                title: "Nearby"
                Field { label: "One"; inline: true; width: parent.width; Label { role: "item"; text: "Ready" } }
            }
        }
    }

    Component {
        id: networkPane
        Network.Pane {
            width: root.width
            height: implicitHeight
            shell: ({
                settings: { showDisconnected: true },
                requirements: { missing: [] },
                ipc: { call: () => "ok" },
                status: { values: { network: {
                    state: "connected", text: "Connected", writable: true, action: { kind: "idle" },
                    hasWifi: true, wifiEnabled: true, wifiInterface: "wlan0",
                    wifi: [{ key: "saved", name: "Office", security: "Wpa2Psk", strength: 82, known: true }],
                    ethernet: [{ name: "eth0", state: "connected" }],
                    hotspot: { state: "inactive", pending: "", name: "", saved: false, tools: [],
                        warning: "Starting the hotspot will disconnect Wi-Fi.", problem: "", disabledReason: "" },
                    dns: { kind: "default", provider: "default", hint: "", disabledReason: "" }
                } } }
            })
        }
    }

    UnitCase {
        name: "sectionSpacing"
        when: windowShown

        function init() { UnitTheme.reset(); }

        function test_hotspot_return_writes_once_and_reports_a_failed_save() {
            const page = createTemporaryObject(networkPane, root);
            const body = findChild(page, "network-body");
            const modal = findChild(page, "network-hotspot-dialog");
            page.open('{"hotspot":true}');
            const card = createTemporaryQmlObject("import QtQuick; import qs.Ui; Dialog { width: 500; property alias form: loader.item; Loader { id: loader; width: parent.width } }", root);
            card.content[0].sourceComponent = modal.body;
            const form = card.form;
            const name = findChild(form, "network-hotspot-name");
            const password = findChild(form, "network-hotspot-password");
            card.actions = Qt.binding(() => modal.actions);
            card.initialFocus = name;
            card.tabItems = form.tabItems;
            card.accepted.connect(() => modal.accepted());
            let feed = null;
            let calls = 0;
            function publish(changes) {
                const network = page.shell.status.values.network;
                const hotspot = Object.assign({}, network.hotspot, changes);
                page.shell = Object.assign({}, page.shell, { status: { values: { network: Object.assign({}, network, { hotspot }) } } });
            }
            const service = {
                startHotspot: (kind, owner, write) => {
                    calls++;
                    feed = write;
                    publish({ pending: "checking" });
                    return "ok";
                },
                cancelHotspotInput: () => { feed = null; }
            };
            NetworkLogic.attachService(service);
            try {
                name.forceActiveFocus(Qt.TabFocusReason);
                for (const character of "travel") keyClick(character);
                publish({ name: "" });
                compare(name.text, "travel");
                password.forceActiveFocus(Qt.TabFocusReason);
                for (const character of "fixture-password") keyClick(character);
                keyClick(Qt.Key_Return);
                compare(calls, 1);
                verify(feed !== null);
                compare(name.text, "travel");
                compare(password.length, "fixture-password".length);
                publish({ pending: "configure" });
                const write = feed;
                feed = null;
                let written = false;
                write({ write: value => {
                    const request = JSON.parse(value);
                    written = request.name === "travel" && request.password === "fixture-password";
                } });
                verify(written);
                compare(password.length, 0);
                publish({ pending: "", problem: "NetworkManager refused the hotspot." });
                verify(modal.shown);
                compare(name.text, "travel");
                verify(modal.message.includes("NetworkManager refused the hotspot."));
                password.forceActiveFocus(Qt.TabFocusReason);
                for (const character of "fixture-password") keyClick(character);
                keyClick(Qt.Key_Enter);
                compare(calls, 2);
                const retry = feed;
                feed = null;
                retry({ write: () => {} });
                compare(password.length, 0);
                publish({ pending: "", state: "active", problem: "", saved: true, name: "travel" });
                verify(!modal.shown);
                verify(!body.showHotspot);
            } finally {
                NetworkLogic.releaseService(service);
                page.close();
            }
        }

        function test_hotspot_setup_closes_without_starting() {
            const page = createTemporaryObject(networkPane, root);
            const body = findChild(page, "network-body");
            const toggle = findChild(page, "network-hotspot-action");
            const dialog = findChild(page, "network-hotspot-dialog");
            verify(toggle.enabled && !toggle.checked);
            page.open('{"hotspot":true}');
            compare(dialog.shown, true);
            compare(dialog.actions[1].enabled, false);
            const form = createTemporaryObject(dialog.body, page, { width: page.width });
            const name = findChild(form, "network-hotspot-name");
            const password = findChild(form, "network-hotspot-password");
            const stops = Array.from(form.tabItems);
            compare(form.initialFocus, name);
            compare(stops[1], name);
            compare(stops[3], password);
            for (const help of [stops[0], stops[2]]) {
                verify(help instanceof InfoButton && help.activeFocusOnTab && help.info !== "");
            }
            name.text = "Travel";
            password.insert(0, "fixture-password");
            compare(dialog.actions[1].enabled, true);
            dialog.rejected();
            compare([password.length, dialog.shown, toggle.checked], [0, false, false]);
            page.close();
        }

        function test_page_headings_keep_the_full_space_above_them() {
            const column = createTemporaryQmlObject('import QtQuick; import qs.Ui; Column { width: 400; '
                + 'Label { text: "Introduction"; readonly property real followingHeadingSpace: 40 } '
                + 'SectionHeader { text: "Status" } }', root);
            verify(renderedFrame(column));
            const heading = column.children[1];
            compare(heading.spaceAbove, Theme.stack.heading);
            compare(heading.spaceAbove, 48);
            verify(heading.spaceAbove > heading.spaceBelow);
        }

        function test_tabbed_settings_give_five_pixels_more_room_below_the_tabs() {
            const page = createTemporaryObject(pageComponent, root, { row: rowOf("vgs.notifications") });
            verify(page !== null);
            verify(renderedFrame(page));
            const all = descendants(page);
            const tabs = all.find(item => item instanceof TabPages);
            const first = all.find(item => item instanceof SettingField && item.visible);
            verify(tabs !== undefined && first !== undefined);
            const row = descendants(first).find(item => item instanceof FormRow);
            const label = semanticLabelItems(row).find(item => item.objectName === "fieldLabel");
            // The row takes the list's padding above and below.
            const inset = Theme.groupList.paddingY;
            compare(row.mapToItem(tabs, 0, 0).y - tabs.tabs.height, tabs.topInset + Theme.stack.section + inset + 5);
            compare(label.mapToItem(tabs, 0, label.capTop()).y - tabs.tabs.height,
                tabs.topInset + Theme.stack.section + inset + row.labelTop + label.capTop() + 5);
        }

        function manifest(id) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/" + id + "/manifest.json"), false);
            request.send();
            return JSON.parse(request.responseText);
        }

        function rowOf(id) {
            const m = manifest(id);
            // The fields an idle stage's rows draw with, as the core lends
            // them to the manager row.
            const normal = PluginLogic.validateManifest(m, "").manifest;
            const manifests = {};
            manifests[id] = normal;
            const idle = PluginLogic.idleSettingFields(manifests, [id], { version: 7, plugins: [] }, []);
            const settings = {};
            // A bounded number with no default draws its slider at its minimum.
            for (const key of Object.keys(m.schema)) settings[key] = m.schema[key].default !== undefined ? m.schema[key].default : m.schema[key].min;
            return {
                id: id, name: m.name, version: m.version, description: m.description, author: m.author,
                license: "", icon: m.icon, source: "bundled", enabled: true, alwaysOn: false, placed: true,
                builtins: [], kinds: m.kinds, capabilities: m.capabilities, schema: m.schema, settings: settings,
                settingChoices: ({}), status: [], withheldFields: PluginLogic.withheldFields(m, {}, settings),
                secretLabel: "", guide: null, tuis: [], opens: "", paneHolder: "",
                binds: [], requirements: [], errors: [], fieldRows: normal.fieldRows,
                setupLifecycle: { enabled: true, startState: "running", failureExplanation: "" },
                idleFields: normal.fieldRows.filter(field => field.idleStage !== "").map(field => idle[field.idleStage])
            };
        }

        function descendants(item) {
            let out = [];
            for (const child of item.children) out = out.concat([child], descendants(child));
            return out;
        }

        // The shown headings under `item`, as their semantic label owners.
        function headings(item) {
            return semanticLabelItems(item).filter(child => child.parent instanceof SectionHeader && displayedText(child) !== "");
        }

        function inked(img, x, y) {
            const bg = Qt.color(Theme.color.surface);
            return Math.abs(img.red(x, y) - Math.round(bg.r * 255)) > 8 || Math.abs(img.green(x, y) - Math.round(bg.g * 255)) > 8
                || Math.abs(img.blue(x, y) - Math.round(bg.b * 255)) > 8;
        }

        function rowInked(img, y, left, right) {
            for (let x = Math.max(0, left); x < Math.min(img.width, right); x++) if (inked(img, x, y)) return true;
            return false;
        }

        // The blank rows between the ink above `label` and its first row of
        // ink, -1 when nothing above it draws.
        function gapAbove(img, label) {
            const at = label.mapToItem(root, 0, 0);
            let top = Math.floor(at.y);
            while (top < at.y + label.height && !rowInked(img, top, Math.floor(at.x), Math.ceil(at.x + label.width))) top++;
            verify(top < at.y + label.height, "\"" + label.text + "\" draws");
            for (let y = top - 1; y >= 0; y--) if (rowInked(img, y, 0, img.width)) return top - y - 1;
            return -1;
        }

        // Ungrouped settings stand in one list above every section.
        function test_ungrouped_settings_stand_above_the_sections() {
            // Set after creation, as a JS object, the row keeps its
            // schema's key order; a creation property goes through a
            // QVariantMap, whose keys are sorted.
            const page = createTemporaryObject(pageComponent, root);
            verify(page !== null);
            page.row = rowOf("vgs.notifications");
            const fields = descendants(page);
            const duration = fields.find(item => item instanceof SettingField && item.key === "duration");
            const position = fields.find(item => item instanceof SettingField && item.key === "placement");
            verify(duration !== undefined && position !== undefined, "the page draws the ungrouped settings");
            tryVerify(() => duration.height > 0, 2000);
            verify(renderedFrame(page));
            const list = fields.find(item => item instanceof GroupList && descendants(item).includes(duration));
            verify(descendants(list).includes(position), "one list holds both");
            const head = headings(page)[0];
            verify(list.mapToItem(page, 0, list.height).y <= head.mapToItem(page, 0, 0).y, "the list stands above the first section");
        }

        function test_network_groups_and_headings() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const page = createTemporaryObject(networkPane, root);
            verify(page !== null);
            page.open('{"hotspot":true}');
            verify(renderedFrame(page));
            const img = grabImage(root);
            const titles = headings(page);
            compare(titles.length, 5);
            for (const title of titles) {
                const gap = gapAbove(img, title);
                // A cursor reserves the row's box even when its plate is away.
                const above = title.parent.placement.above;
                const device = above instanceof Section ? descendants(above).find(item => item instanceof Disclosure) : null;
                const expected = Theme.stack.heading + (device ? Math.floor(device.focusItem.contentInkBelow()) : 0);
                verify(Math.abs(gap - expected) <= root.tolerance, title.text + " gap " + gap + " expected " + expected);
            }

            const row = descendants(page).find(item => item instanceof DeviceRow && item.text === "Office");
            const other = findChild(page, "network-other");
            compare(other.mapToItem(page, 0, 0).y - row.mapToItem(page, 0, row.height).y, Theme.stack.group);
            compare(row.badge, "");
            verify(row.stateText.includes("82%"));

            const hotspot = findChild(page, "network-hotspot");
            const fields = hotspot.children.filter(item => item.visible && !(item instanceof ModalDialog));
            compare(fields.length, 2);
            for (let i = 1; i < fields.length; ++i) {
                const previous = fields[i - 1];
                compare(fields[i].y - previous.y - previous.height, Theme.stack.group);
            }
            page.close();
        }

        function test_heading_space_on_plugin_pages_data() {
            return root.pages.map(id => ({ tag: id, id: id }));
        }

        function test_heading_space_on_plugin_pages(data) {
            const page = createTemporaryObject(pageComponent, root, { row: rowOf(data.id) });
            verify(page !== null);
            tryVerify(() => headings(page).length >= 2, 2000, "the page heads two groups or more");
            verify(renderedFrame(page));
            const img = grabImage(root);
            // The first title of a page stands under the tab strip.
            const shown = headings(page).slice(1);
            for (const label of shown) {
                const gap = gapAbove(img, label);
                verify(gap >= 0, "something draws above \"" + label.text + "\"");
                verify(Math.abs(gap - Theme.stack.heading) <= root.tolerance,
                    data.id + ": \"" + label.text + "\" sits " + gap + " px under the ink above, not " + Theme.stack.heading);
            }
        }

        // The first title of a page stands at one distance from the tabs,
        // whichever group it heads: with a missing required tool that is
        // Needs attention, and without one the page's own first group.
        function test_the_first_title_stands_at_one_distance_from_the_tabs_data() {
            return root.pages.concat(["vgs.jarvis"]).map(id => ({ tag: id, id: id }));
        }
        function test_the_first_title_stands_at_one_distance_from_the_tabs(data) {
            const tops = [];
            for (const missing of [false, true]) {
                const row = rowOf(data.id);
                if (missing) row.requirements = PluginLogic.requirementRows({ requirements: PluginLogic.normalRequirements([{ command: "node", purpose: "Reads your usage" }]) }, ["node"], {});
                const page = createTemporaryObject(pageComponent, root, { row: row });
                verify(page !== null);
                tryVerify(() => headings(page).length > 0, 2000);
                verify(renderedFrame(page));
                const tabs = descendants(page).find(item => item instanceof TabPages);
                const first = headings(page).reduce((a, b) => a.mapToItem(tabs, 0, 0).y <= b.mapToItem(tabs, 0, 0).y ? a : b);
                compare(displayedText(first) === "Needs attention", missing, "the group stands first only while something needs the user");
                const font = displayedTextRenderer(first).font;
                compare(font.family, Theme.text.eyebrow.family);
                compare(font.pixelSize, Theme.text.eyebrow.size);
                compare(font.capitalization, Font.AllUppercase);
                tops.push(first.mapToItem(tabs, 0, first.capTop()).y);
                page.visible = false;
            }
            compare(tops[1], tops[0]);
        }

        function test_the_token_moves_the_space() {
            compare(UnitTheme.override({ stack: { heading: 44 } }), "ok");
            const page = createTemporaryObject(pageComponent, root, { row: rowOf("vgs.sysmon") });
            tryVerify(() => headings(page).length >= 2, 2000);
            verify(renderedFrame(page));
            const img = grabImage(root);
            for (const label of headings(page).slice(1)) verify(Math.abs(gapAbove(img, label) - 44) <= root.tolerance, "\"" + label.text + "\" follows the token");
        }

        // At 40 px the font's descent lies 8 px or more under the baseline,
        // past the reading's tolerance.
        function test_a_help_line_without_descenders() {
            compare(UnitTheme.override({ text: { hint: { size: 40 } } }), "ok");
            flatHint.visible = true;
            verify(renderedFrame(flatHint));
            const img = grabImage(root);
            const gap = gapAbove(img, headings(flatHint)[1]);
            flatHint.visible = false;
            verify(Math.abs(gap - Theme.stack.heading) <= root.tolerance, "the heading sits " + gap + " px under the help line, not " + Theme.stack.heading);
        }

        function test_heading_space_after_a_status_hint_data() {
            return [
                { tag: "one line", hint: "Setup copies defaults.", lines: 1 },
                { tag: "two lines", hint: "Setup copies defaults and downloads the speech model the dictation needs.", lines: 2 }
            ];
        }

        function test_heading_space_after_a_status_hint(data) {
            const page = createTemporaryObject(statusThenSection, root, { hint: data.hint });
            verify(page !== null);
            tryVerify(() => headings(page).length === 2, 2000, "the page heads two groups");
            const hints = displayedTextItems(page).filter(child => child.role === "hint" && displayedText(child) === data.hint);
            compare(hints.length, 1);
            compare(hints[0].lineCount, data.lines);
            verify(renderedFrame(page));
            const gap = gapAbove(grabImage(root), headings(page)[1]);
            verify(Math.abs(gap - Theme.stack.heading) <= root.tolerance, "the heading sits " + gap + " px under the hint, not " + Theme.stack.heading);
        }

        // At 40 px a link's underline ends 9 px under the glyphs of a last
        // line with no descender, past the reading's tolerance: with
        // LinkText.inkBelow reading the glyphs alone, "one line" and
        // "last of two" read 23 blank rows, not 32, under scripts/qml-unit.sh
        // on a65ec0a61. "last of two" holds the link on both lines, so it
        // fails when only the first occurrence counts; "first of two" holds
        // it on the first line alone and fails, at 41, when the underline
        // counts there. "whole hint" is a link that stands on its own,
        // underlined on hover alone, so its glyphs end the ink: with its
        // underline counted the heading sits 45 rows under them
        // (scripts/qml-unit.sh, 2026-10-20).
        function test_heading_space_after_an_underlined_link_data() {
            return [
                { tag: "one line", hint: "The manual", link: "manual", lines: 1 },
                { tag: "last of two", hint: "The manual, a manual", link: "manual", lines: 2 },
                { tag: "first of two", hint: "The manual, then a hint", link: "manual", lines: 2 },
                { tag: "whole hint", hint: "The manual", link: "The manual", lines: 1 }
            ];
        }

        function test_heading_space_after_an_underlined_link(data) {
            compare(UnitTheme.override({ text: { hint: { size: 40 } } }), "ok");
            const page = createTemporaryObject(statusThenSection, root, { hint: data.hint, hintLink: data.link });
            verify(page !== null);
            tryVerify(() => headings(page).length === 2, 2000, "the page heads two groups");
            const hints = displayedTextItems(page).filter(child => child.role === "hint" && displayedText(child) === data.hint);
            compare(hints.length, 1);
            verify(hints[0].linked);
            compare(hints[0].lineCount, data.lines);
            verify(renderedFrame(page));
            const gap = gapAbove(grabImage(root), headings(page)[1]);
            verify(Math.abs(gap - Theme.stack.heading) <= root.tolerance, "the heading sits " + gap + " px under the link, not " + Theme.stack.heading);
        }

        // The space under a row action is read from its drawn ink, to the
        // heading's glyph tolerance. With the action
        // read as its box, as before RowAction.inkBelow, or a Flow read
        // as its box, as before Theme.inkBelow read a Flow, the heading sat
        // 33 blank rows under its ink; "boxed" is that
        // control and must not read `stack.heading`.
        function test_heading_space_after_a_row_action_data() {
            return [
                { tag: "accent", tone: "accent", holder: "plain" },
                { tag: "danger", tone: "danger", holder: "plain" },
                { tag: "in a flow", tone: "accent", holder: "flow" },
                { tag: "boxed", tone: "accent", holder: "boxed" }
            ];
        }

        function test_heading_space_after_a_row_action(data) {
            const page = createTemporaryObject(actionThenSection, root, { tone: data.tone, holder: data.holder });
            verify(page !== null);
            tryVerify(() => headings(page).length === 2, 2000, "the page heads two groups");
            verify(renderedFrame(page));
            const gap = gapAbove(grabImage(root), headings(page)[1]);
            if (data.holder === "boxed") verify(Math.abs(gap - Theme.stack.heading) > root.tolerance, "the reading tells an action's box from its ink: " + gap);
            else verify(Math.abs(gap - Theme.stack.heading) <= root.tolerance, "the heading sits " + gap + " px under the action, not " + Theme.stack.heading);
        }

        // A device list clears the plate even while it is idle. A passive
        // row has no plate, so its following heading still measures text.
        function test_heading_space_after_a_device_list_data() {
            return [{ tag: "device list", plain: false }, { tag: "column of rows", plain: true }];
        }

        function test_heading_space_after_a_device_list(data) {
            const page = createTemporaryObject(devicesThenSection, root, { plain: data.plain });
            verify(page !== null);
            tryVerify(() => headings(page).length === 2, 2000, "the page heads two groups");
            // The row draws once its entrance ends (ListEntrance).
            const row = descendants(page).find(child => child instanceof DeviceRow && child.visible);
            verify(row !== undefined, "the list draws its row");
            tryCompare(row, "opacity", 1, 2000);
            verify(renderedFrame(page));
            const gap = gapAbove(grabImage(root), headings(page)[1]);
            const expected = Theme.stack.heading + (data.plain ? 0 : Math.floor(row.contentInkBelow()));
            verify(Math.abs(gap - expected) <= root.tolerance, "the heading clears the last " + (data.plain ? "text" : "plate") + ": got " + gap + " expected " + expected);
        }

        function test_a_row_reports_ink_below_its_box() {
            const row = createTemporaryObject(overhangingRow, root);
            verify(row !== null);
            verify(renderedFrame(row));
            compare(Theme.inkBelow(row), -20);
        }

        function test_heading_space_after_a_wrapped_list_data() {
            return [{ tag: "Control", wrapper: controlList }, { tag: "Item", wrapper: itemList },
                { tag: "Pane", wrapper: paneList }, { tag: "painted box", wrapper: paintedList }];
        }

        function test_heading_space_after_a_wrapped_list(data) {
            const page = createTemporaryObject(wrappedListThenSection, root, { wrapper: data.wrapper });
            verify(page !== null);
            verify(renderedFrame(page));
            const gap = gapAbove(grabImage(root), headings(page)[0]);
            verify(Math.abs(gap - Theme.stack.heading) <= root.tolerance,
                data.tag + ": the heading sits " + gap + " px below the list, not " + Theme.stack.heading);
        }

        // The control: a section spaced by its box under a switch row.
        function test_box_spacing_is_refused() {
            boxSpaced.visible = true;
            verify(renderedFrame(boxSpaced));
            const img = grabImage(root);
            const planted = headings(boxSpaced);
            compare(planted.length, 1);
            const gap = gapAbove(img, planted[0]);
            boxSpaced.visible = false;
            verify(gap >= 0);
            verify(Math.abs(gap - Theme.stack.heading) > root.tolerance, "the reading tells a box-spaced heading from the token: " + gap);
        }
    }
}
