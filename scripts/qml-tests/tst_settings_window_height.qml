import QtQuick
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.settings"

// The Plugins window's height: the content and chrome of the page it
// shows, up to a cap, the share of the screen's height
// `size.window.tallHeightShare` names, or the room under the window's
// pinned top, `size.window.topShare` of the screen's height, to the screen
// less `size.window.gutter` at its bottom, when that is less. A plugin page
// is measured on the tab it shows, so each tab fits its view with no room
// below and no scroll, and a tab change takes the other tab's height; the
// list is measured with its rows. A page past the cap takes the cap and
// scrolls, and its Pane takes the cap too, so the window host maps it
// there. The Settings smoke row reads the host's resizing effect back
// from Hyprland; this unit test checks the sizes the plugin publishes.
Item {
    id: root
    width: 1200
    height: 1200

    // The screen the window opened on, which Hyprland reserves nothing of,
    // and the screen of the client's monitor, which each window state the
    // test answers sets.
    readonly property var screen: ({ name: "DP-1", x: 0, y: 0, width: 1920, height: 1080 })

    // One manager row, as the manager lists it, with FIELDS over a plugin
    // that has nothing to set, and the rows of its fields as the core
    // judges them with its schema (PluginLogic.fieldRows).
    function pluginRow(fields) {
        const row = Object.assign({
            id: "acme.short",
            name: "Short",
            version: "1",
            description: "Short plugin",
            author: "VGS",
            license: "",
            icon: "package",
            source: "bundled",
            enabled: true,
            alwaysOn: false,
            placed: false,
            kinds: ["service"],
            capabilities: [],
            schema: ({}),
            settings: ({}),
            guide: null,
            settingChoices: ({}),
            status: [],
            secretLabel: "",
            tuis: [],
            builtins: [],
            opens: "",
            paneHolder: "",
            binds: [],
            requirements: [],
            errors: [],
            setupLifecycle: { enabled: true, startState: "running", failureExplanation: "" }
        }, fields);
        row.fieldRows = PluginLogic.fieldRows(row.schema);
        return row;
    }

    // A page like VPN's: two switches.
    readonly property var shortRow: pluginRow({
        id: "acme.short",
        schema: ({
            autoconnect: { type: "boolean", label: "Connect at login" },
            killswitch: { type: "boolean", label: "Block traffic while disconnected" }
        }),
        settings: ({ autoconnect: true, killswitch: false })
    })

    readonly property var longRow: {
        const schema = {};
        const settings = {};
        const setup = {};
        for (let i = 0; i < 40; i++) {
            schema["field" + i] = { type: "boolean", label: "Field " + i };
            settings["field" + i] = false;
            setup["step" + i] = { type: "state", label: "Step " + i, setup: true };
        }
        const manifest = { status: setup };
        return pluginRow({ id: "acme.long", name: "Long", schema: schema, settings: settings, status: PluginLogic.statusRows(manifest, {}) });
    }

    // Nothing to set, and a description that runs over many lines.
    readonly property var detailedRow: pluginRow({
        id: "acme.detailed",
        name: "Detailed",
        description: Array(10).fill("This sentence makes the description of the plugin long enough to wrap over several lines of the Details tab.").join(" ")
    })

    // A second page, with one setup step.
    readonly property var setupRow: pluginRow({ id: "acme.setup", name: "Setup steps",
        status: PluginLogic.statusRows({ status: { step: { type: "state", label: "Step", setup: true } } }, {}) })

    readonly property var fewRows: [shortRow, longRow, detailedRow]
    readonly property var manyRows: {
        const rows = fewRows.slice();
        for (let i = 0; i < 40; i++) rows.push(pluginRow({ id: "acme.row" + i, name: "Row " + i }));
        return rows;
    }

    QtObject {
        id: fakeManager
        property var plugins: root.fewRows
        property var installFailures: ({})
        // The page the window reported shown, and its tab, each report in
        // order.
        property var viewed: []
        property var panes: []
        function rescan() { return "ok"; }
        function viewPage(id, tab) { viewed = viewed.concat([[id, tab]]); }
        function editorOf(id) { return null; }
        function openPane(id) { panes = panes.concat([id]); return "ok"; }
    }

    QtObject {
        id: fakeShell
        readonly property var manager: fakeManager
        readonly property var manifest: ({ id: "vgs.settings", name: "Plugins" })
        readonly property var screens: ({ current: root.screen })
        readonly property var shortcut: ({ capture: null })
    }

    Component {
        id: windowComponent
        Window { shell: fakeShell }
    }

    UnitCase {
        name: "settingsWindowHeight"
        when: windowShown

        // The cap on the screen the window opened on, read from the tokens
        // alone: the share of its height, or the room from the pinned top
        // to its bottom less the gutter.
        function cap() {
            const top = Math.round(Theme.size.window.topShare * root.screen.height);
            return Math.floor(Math.min(Theme.size.window.tallHeightShare * root.screen.height, root.screen.height - Theme.size.window.gutter - top));
        }

        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children || []) found.push(child);
            return found;
        }

        function init() {
            fakeManager.plugins = root.fewRows;
            fakeManager.viewed = [];
            fakeManager.panes = [];
        }

        // The list page and its pane.
        function listParts(window) {
            const page = descendants(window).find(item => item.fitHeight !== undefined && item.query !== undefined);
            const pane = descendants(page).find(item => item.uncappedHeight !== undefined);
            return { page: page, pane: pane };
        }

        // The plugin page's pane, its tab pages and its two pages.
        function parts(window) {
            const page = descendants(window).find(item => item.fitHeight !== undefined && item.row !== undefined);
            const pane = descendants(page).find(item => item.uncappedHeight !== undefined);
            const tabs = descendants(page).find(item => item.currentPage !== undefined && item.tabs !== undefined);
            const pages = tabs.currentPage.parent.children;
            verify(pages.length >= 2, "the plugin page has Settings and Details tabs");
            return { page: page, pane: pane, tabs: tabs, settings: pages[0], setup: pages.length === 3 ? pages[1] : null, details: pages[pages.length - 1] };
        }

        function rendered(item) {
            verify(renderedFrame(item), "the window has rendered the requested state");
        }

        function opened(payload) {
            const window = createTemporaryObject(windowComponent, root);
            verify(window !== null, "the window builds");
            window.open(payload);
            rendered(window);
            return window;
        }

        // Room below the shown tab's content, and none past it.
        function fits(scroll) {
            return scroll.height >= scroll.contentHeight && scroll.height - scroll.contentHeight < 1;
        }

        function test_pane_reference_preserves_explicit_keys_target_data() {
            // Shipped pane plugins with shortcuts can all emit Settings/Keys
            // conflict repairs. Bare references still open their native pane.
            return ["vgs.sound", "vgs.displays", "vgs.power", "vgs.remote-desktop", "vgs.windows"]
                .map(id => ({ tag: id, id: id }));
        }
        function test_pane_reference_preserves_explicit_keys_target(data) {
            const row = root.pluginRow({
                id: data.id, kinds: ["pane"], schema: root.longRow.schema, settings: root.longRow.settings,
                binds: [{ shortcut: "volume-up", key: "SUPER+PERIOD", default: "XF86AudioRaiseVolume", description: "Volume up" }]
            });
            fakeManager.plugins = [row];
            const window = opened(JSON.stringify({ plugin: data.id, tab: "Details" }));
            const p = parts(window);
            compare(window.openPage(data.id, ""), "ok");
            compare(fakeManager.panes, [data.id], "a bare reference keeps the native-pane route");
            compare(p.page.tab, "Details");
            compare(window.openPage(data.id, "Settings/Keys"), "ok");
            rendered(window);
            compare(fakeManager.panes, [data.id], "the explicit repair never opens the native pane");
            compare(window.page, data.id);
            compare(p.page.tab, "Settings");
            tryVerify(() => p.page.revealedRow !== null);
            compare(p.page.revealedRow.fieldKey, "Keys", "the actual Window route reveals the Keys section");
            const keys = p.page.revealedRow;
            const top = keys.mapToItem(p.page.scrollArea, 0, 0).y;
            verify(top >= p.page.stickyTabs.height && top < p.page.scrollArea.height,
                "the requested Keys section is drawn below the pinned tabs in the viewport");
        }

        // The core tells a plugin while its page is shown, and on which tab:
        // the window reports the page and the tab it shows, the list as
        // none, and none as it closes, also after a page shown in the
        // closing turn.
        function test_the_window_reports_the_page_it_shows() {
            const window = opened(JSON.stringify({ plugin: "acme.short" }));
            tryCompare(fakeManager, "viewed", [["acme.short", "Settings"]], 5000, "an opened page is reported with its tab");
            window.showList(Qt.OtherFocusReason);
            tryCompare(fakeManager, "viewed", [["acme.short", "Settings"], ["", ""]], 5000, "the list shows no plugin's page");
            window.show("acme.long", Qt.OtherFocusReason);
            window.close();
            wait(0);
            compare(fakeManager.viewed, [["acme.short", "Settings"], ["", ""], ["", ""]], "a closing window shows none");
        }

        // Each tab the page switches to is reported, so a plugin can read
        // what only its Settings tab shows while that tab shows.
        function test_the_window_reports_each_tab_it_shows() {
            const window = opened(JSON.stringify({ plugin: "acme.long" }));
            const p = parts(window);
            compare(p.tabs.model, ["Settings", "Details"]);
            const last = () => fakeManager.viewed[fakeManager.viewed.length - 1];
            p.tabs.currentIndex = 1;
            tryVerify(() => JSON.stringify(last()) === JSON.stringify(["acme.long", "Details"]), 5000, "the Details tab is reported");
            p.tabs.currentIndex = 0;
            tryVerify(() => JSON.stringify(last()) === JSON.stringify(["acme.long", "Settings"]), 5000, "the Settings tab is reported");
            window.showList(Qt.OtherFocusReason);
            tryVerify(() => JSON.stringify(last()) === JSON.stringify(["", ""]), 5000, "the list reports no tab");
        }

        // A page opens on the tab it names, and the window reports the page
        // with that tab alone, never with the tab the last page showed,
        // which a new page keeps by name until its open moves it: Jarvis
        // reads its package drift on its Settings tab's opening (D126), so a
        // Settings tab the page only passed through would start a check.
        // [the page Details shows first, whether the list shows between,
        // the page then opened on Settings].
        function test_an_opened_page_reports_only_its_settled_tab_data() {
            return [
                { tag: "the same page from the list", target: "acme.long", list: true },
                { tag: "another page from the list", target: "acme.setup", list: true },
                { tag: "another page from a page", target: "acme.setup", list: false }
            ];
        }
        function test_an_opened_page_reports_only_its_settled_tab(data) {
            fakeManager.plugins = root.fewRows.concat([root.setupRow]);
            const window = opened(JSON.stringify({ plugin: "acme.long", tab: "Details" }));
            tryCompare(fakeManager, "viewed", [["acme.long", "Details"]], 5000, "a page opened on Details is reported on Details alone");
            if (data.list) {
                window.showList(Qt.OtherFocusReason);
                tryCompare(fakeManager, "viewed", [["acme.long", "Details"], ["", ""]], 5000, "the list shows no plugin's page");
            }
            fakeManager.viewed = [];
            compare(window.openPlugin(data.target, Qt.OtherFocusReason, "Settings"), "ok");
            tryCompare(fakeManager, "viewed", [[data.target, "Settings"]], 5000, "the page is reported on Settings alone");
            wait(0);
            compare(fakeManager.viewed, [[data.target, "Settings"]], "no later report follows");
        }

        function test_a_short_page_takes_its_content_height() {
            const window = opened('{"plugin":"acme.short"}');
            const p = parts(window);
            compare(p.tabs.currentIndex, 0, "the page opens on Settings");
            verify(window.implicitHeight < cap(), "a short page opens under the cap: " + window.implicitHeight + " < " + cap());
            compare(window.implicitHeight, Math.ceil(p.pane.uncappedHeight), "the window is the pane's content and chrome on Settings");
            verify(fits(p.page.scrollArea), "Settings fills its view: view " + p.page.scrollArea.height + ", content " + p.page.scrollArea.contentHeight);
            verify(!p.page.scrollArea.overflowing, "a short page does not scroll");
        }

        function test_a_long_page_takes_the_cap_and_scrolls() {
            const window = opened('{"plugin":"acme.long"}');
            const p = parts(window);
            compare(window.implicitHeight, cap());
            compare(p.pane.cappedHeight, cap(), "the page's Pane takes the cap, the height the window host maps it at");
            verify(p.page.scrollArea.contentHeight > p.page.scrollArea.height, "the page's content runs past its view");
            verify(p.page.scrollArea.overflowing, "a long page scrolls");
        }

        function test_plugin_tabs_stay_pinned_and_switch_from_the_end() {
            const window = opened('{"plugin":"acme.long"}');
            const p = parts(window);
            compare(p.tabs.model, ["Settings", "Details"]);
            const strip = p.page.stickyTabs;
            const surface = descendants(p.page).find(item => item.objectName === "stickyTabsSurface");
            const scroll = p.page.scrollArea;
            verify(strip !== null && surface !== undefined, "the page has pinned tabs over a masking surface");
            compare(surface.parent, strip.background, "the cover belongs to the tab bar background");
            verify(strip.z > p.tabs.currentPage.parent.z,
                "the tab bar draws above the scrolling page and its cover");

            scroll.contentY = 0;
            rendered(window);
            const restTop = strip.mapToItem(p.page, 0, 0).y;
            const firstRow = descendants(p.settings).find(item => item instanceof NeedsAttention);
            verify(firstRow !== undefined && firstRow.visible, "the Settings page has its first group");
            const track = descendants(strip.background).find(item => item.objectName === "track");
            verify(track !== undefined, "the pinned tab strip has its rule");
            compare(track.mapToItem(p.page, 0, 0).x, p.pane.contentInset,
                "the tab rule starts at the header's inner edge");
            compare(track.mapToItem(p.page, track.width, 0).x, p.page.width - p.pane.contentInset,
                "the tab rule ends at the header's opposite inner edge");
            compare(track.mapToItem(p.page, 0, 0).x, firstRow.mapToItem(p.page, 0, 0).x,
                "the tab rule and the content share their left edge");
            compare(track.width, firstRow.width, "the tab rule and the content span the same width");
            function contentGap() {
                return firstRow.mapToItem(scroll, 0, 0).y + scroll.contentY - strip.mapToItem(scroll, 0, strip.height).y;
            }
            compare(contentGap(), Theme.stack.section, "the first group follows the tab strip by the section spacing token");

            compare(surface.color, Qt.color(Theme.surface.level.raised.background), "the cover matches the application window's raised background");
            compare(surface.mapToItem(scroll, 0, 0).y, scroll.focusInset + scroll.clipPadding,
                "the masking surface covers the clip's top ring room");
            compare(surface.mapToItem(scroll, 0, 0).y + surface.height, strip.mapToItem(scroll, 0, 0).y + strip.height,
                "the fade becomes visible below the pinned tabs");
            compare(scroll.fadeTopInset, surface.mapToItem(scroll, 0, 0).y + surface.height - scroll.focusInset - scroll.clipPadding,
                "the mask keeps the pinned tab band opaque before fading the page");
            const names = ["Settings", "Details"];
            function verifyLabelsDraw() {
                for (const name of names) {
                    const button = descendants(strip).find(item => item.text === name && item.checked !== undefined);
                    verify(button !== undefined && button.visible, "the " + name + " tab button is visible");
                    const label = descendants(button).find(item => item.objectName === "tabLabel");
                    verify(label !== undefined && label.visible && label.opacity > 0, "the " + name + " tab label is visible");
                }
            }
            // QtTest 6.12 grabImage crops the window at the item's local
            // x/y, not its scene position (quicktestresult.cpp). PluginPage
            // sits at x=window.width in a translated parent; capture the
            // containing window at the scene origin and map every sample there.
            // https://github.com/qt/qtdeclarative/blob/v6.12.0/src/qmltest/quicktestresult.cpp
            const frames = [];
            function capture() {
                verify(waitForPolish(window), "the window's layout is ready to capture");
                rendered(window);
                compare(window.mapToItem(null, 0, 0), Qt.point(window.x, window.y), "the capture owner's local and scene origins agree");
                const image = grabImage(window);
                verify(image !== null && image.width > 0 && image.height > 0, "the requested state has a captured image");
                const thumb = scroll.bar.thumb;
                const at = thumb.mapToItem(window, 0, 0);
                const sx = image.width / window.width, sy = image.height / window.height;
                frames.push({ image: image, thumb: scroll.bar.visible ? Qt.rect(Math.floor(at.x * sx), Math.floor(at.y * sy),
                    Math.ceil((at.x + thumb.width) * sx) - Math.floor(at.x * sx),
                    Math.ceil((at.y + thumb.height) * sy) - Math.floor(at.y * sy)) : Qt.rect(0, 0, 0, 0) });
                return image;
            }
            function glyphEdge(color, foreground) {
                const background = Qt.color(Theme.surface.level.raised.background);
                const ink = Qt.color(foreground);
                return !Qt.colorEqual(color, background) && !Qt.colorEqual(color, ink)
                    && ["r", "g", "b"].every(channel => color[channel] >= Math.min(background[channel], ink[channel])
                        && color[channel] <= Math.max(background[channel], ink[channel]));
            }
            function sameRenderedPixels(first, second, item, box) {
                const region = box || Qt.rect(0, 0, item.width, item.height);
                const origin = item.mapToItem(window, region.x, region.y);
                const scaleX = first.width / window.width;
                const scaleY = first.height / window.height;
                const left = Math.floor(origin.x * scaleX);
                const top = Math.floor(origin.y * scaleY);
                const right = Math.ceil((origin.x + region.width) * scaleX);
                const bottom = Math.ceil((origin.y + region.height) * scaleY);
                compare(first.width, second.width, "rest and scrolled captures have the same width");
                compare(first.height, second.height, "rest and scrolled captures have the same height");
                verify(left >= 0 && top >= 0 && right <= first.width && bottom <= first.height,
                    "the tab ink region fits inside the rendered page");
                const labels = names.map(name => {
                    const button = descendants(strip).find(item => item.text === name && item.checked !== undefined);
                    const label = descendants(button).find(item => item.objectName === "tabLabel");
                    const at = label.mapToItem(window, 0, 0);
                    return { x: at.x * scaleX, y: at.y * scaleY, width: label.width * scaleX, height: label.height * scaleY,
                        color: button.checked ? Theme.tabs.active : Theme.tabs.foreground };
                });
                const thumbs = [first, second].map(image => frames.find(frame => frame.image === image).thumb);
                for (let y = top; y < bottom; y++) {
                    for (let x = left; x < right; x++) {
                        const before = first.pixel(x, y), after = second.pixel(x, y);
                        if (Qt.colorEqual(before, after)) continue;
                        // ScrollArea's smooth layer resamples antialiased glyph
                        // edges as its source moves. Keep their ink/background
                        // boundary exact; only intermediate ink in both frames
                        // is outside this surrounding-paint comparison.
                        const label = labels.find(label => x >= label.x && x < label.x + label.width && y >= label.y && y < label.y + label.height);
                        if (label !== undefined && glyphEdge(before, label.color) && glyphEdge(after, label.color)) continue;
                        // The existing scrollbar thumb moves between frames;
                        // tst_scroll owns that behavior. Compare the rest of
                        // the gutter, including the edge to its right, exactly.
                        if (thumbs.some(thumb => x >= thumb.x && x < thumb.x + thumb.width && y >= thumb.y && y < thumb.y + thumb.height)) continue;
                        return false;
                    }
                }
                return true;
            }
            function solidPixels(image, item, box, color) {
                const at = item.mapToItem(window, box.x, box.y);
                const sx = image.width / window.width, sy = image.height / window.height;
                verify(Math.ceil(at.x * sx) < Math.floor((at.x + box.width) * sx)
                    && Math.ceil(at.y * sy) < Math.floor((at.y + box.height) * sy), "the solid paint region contains device pixels");
                for (let y = Math.ceil(at.y * sy); y < Math.floor((at.y + box.height) * sy); y++)
                    for (let x = Math.ceil(at.x * sx); x < Math.floor((at.x + box.width) * sx); x++)
                        compare(image.pixel(x, y), Qt.color(color), "the expected solid paint at " + x + "," + y);
            }
            verifyLabelsDraw();
            for (let i = 0; i < names.length; i++) {
                mouseMove(p.page, p.page.width - 1, p.page.height - 1);
                wait(Theme.motion.duration.fast + 20);
                scroll.contentY = 0;
                rendered(window);
                const atRest = capture();
                scroll.contentY = Math.max(0, scroll.contentHeight - scroll.height);
                rendered(window);
                const atEnd = capture();
                verify(atRest !== null && atEnd !== null, "the page renders at rest and at its scroll end");
                verify(scroll.contentY > 0, "the plugin page is scrolled before choosing " + names[i]);
                compare(strip.mapToItem(p.page, 0, 0).y, restTop, "the tabs keep their resting position at the page end");
                compare(surface.mapToItem(scroll, 0, 0).y, scroll.focusInset + scroll.clipPadding,
                    "the tab cover remains at the clip's top while scrolled");
                compare(scroll.fadeTopInset, surface.mapToItem(scroll, 0, 0).y + surface.height - scroll.focusInset - scroll.clipPadding,
                    "the mask keeps the pinned tab band opaque while scrolled");
                verifyLabelsDraw();
                const bandTop = p.pane.contentInset + p.pane.headerHeight;
                const band = Qt.rect(0, bandTop, p.page.width,
                    strip.mapToItem(p.page, 0, strip.height).y - bandTop);
                verify(sameRenderedPixels(atRest, atEnd, p.page, band),
                    "the whole pinned band and its surrounding edges keep their resting paint at the end");
                scroll.contentY = (scroll.contentHeight - scroll.height) / 2;
                rendered(window);
                verify(sameRenderedPixels(atRest, capture(), p.page, band),
                    "the whole pinned band and its surrounding edges keep their resting paint in the middle");
                scroll.contentY = Math.max(0, scroll.contentHeight - scroll.height);
                if (atRest !== null && atEnd !== null) {
                    for (const name of names) {
                        const button = descendants(strip).find(item => item.text === name && item.checked !== undefined);
                        const label = descendants(button).find(item => item.objectName === "tabLabel");
                        verify(sameRenderedPixels(atRest, atEnd, label),
                            "the " + name + " tab label's rendered pixels stay unchanged while the page scrolls");
                    }
                }
                const activeButton = descendants(strip).find(item => item.checked === true);
                verify(activeButton !== undefined, "the selected tab button is present");
                if (activeButton !== undefined) {
                    const indicator = descendants(activeButton).find(item => item.objectName === "indicator");
                    verify(indicator !== undefined && indicator.visible, "the selected tab draws its indicator");
                    if (indicator !== undefined && atRest !== null && atEnd !== null) {
                        verify(sameRenderedPixels(atRest, atEnd, indicator),
                            "the active tab indicator's rendered pixels stay unchanged while the page scrolls");
                        solidPixels(atEnd, indicator, Qt.rect(0, 0, indicator.width, indicator.height), Theme.tabs.indicatorColor);
                    }
                }
                solidPixels(atEnd, surface, Qt.rect(0, 0, surface.width, strip.mapToItem(surface, 0, 0).y), Theme.surface.level.raised.background);
                compare(contentGap(), Theme.stack.section,
                    "the first row keeps its section spacing while content scrolls");
                const button = descendants(strip).find(item => item.text === names[i] && item.checked !== undefined);
                verify(button !== undefined, "the pinned " + names[i] + " tab can be found");
                // Read the painted fill, not just TabButton.down: the page's
                // opaque cover must leave the shared resting background visible.
                for (const held of [activeButton, button]) {
                    mousePress(held);
                    tryCompare(held, "down", true);
                    rendered(window);
                    const heldPress = capture();
                    solidPixels(heldPress, held, Qt.rect(Theme.border.thin, Theme.border.thin,
                        held.width - 2 * Theme.border.thin, Theme.border.thin), Theme.surface.level.raised.background);
                    mouseRelease(held);
                }
                rendered(window);
                compare(p.tabs.currentIndex, i, "clicking the pinned " + names[i] + " tab switches pages");
            }
        }

        function test_a_tab_change_takes_the_shown_tab_height() {
            const window = opened('{"plugin":"acme.detailed"}');
            const p = parts(window);
            compare(p.tabs.currentIndex, 0, "the page opens on Settings");
            verify(p.details.height > p.settings.height, "Details is the taller tab: " + p.details.height + " > " + p.settings.height);
            const height = window.implicitHeight;
            const settingsChrome = p.pane.uncappedHeight - p.settings.height;
            compare(height, Math.ceil(p.pane.uncappedHeight), "the window is the pane's content and chrome on Settings");
            verify(fits(p.page.scrollArea), "Settings fills its view: view " + p.page.scrollArea.height + ", content " + p.page.scrollArea.contentHeight);
            p.tabs.currentIndex = 1;
            rendered(window);
            tryCompare(window, "implicitHeight", Math.ceil(settingsChrome + p.details.height));
            verify(window.implicitHeight < cap(), "Details fits under the cap: " + window.implicitHeight + " < " + cap());
            verify(fits(p.page.scrollArea), "Details fills its view: view " + p.page.scrollArea.height + ", content " + p.page.scrollArea.contentHeight);
            verify(!p.page.scrollArea.overflowing, "Details that fits does not scroll");
            p.tabs.currentIndex = 0;
            rendered(window);
            tryCompare(window, "implicitHeight", height);
        }

        function test_a_tall_details_tab_takes_the_cap_and_scrolls() {
            const tall = root.pluginRow({ id: "acme.tall", name: "Tall",
                description: Array(3).fill(root.detailedRow.description).join(" ") });
            fakeManager.plugins = [tall];
            const window = opened('{"plugin":"acme.tall"}');
            const p = parts(window);
            const scroll = p.page.scrollArea;
            const height = window.implicitHeight;
            const settingsChrome = p.pane.uncappedHeight - p.settings.height;
            verify(fits(scroll), "Settings fits before the tab change");
            p.tabs.currentIndex = 1;
            rendered(window);
            tryCompare(window, "implicitHeight", cap());
            compare(p.pane.uncappedHeight, settingsChrome + p.details.height, "Details keeps its full height");
            compare(p.pane.cappedHeight, cap(), "the pane takes the cap on Details");
            verify(p.pane.uncappedHeight > cap(), "Details runs past the cap");
            verify(scroll.overflowing, "a tall Details tab scrolls");
            compare(scroll.contentHeight - scroll.height, p.pane.uncappedHeight - cap(), "only the excess height scrolls");
            p.tabs.currentIndex = 0;
            rendered(window);
            tryCompare(window, "implicitHeight", height);
            verify(fits(scroll) && !scroll.overflowing, "Settings fits again");
        }

        function test_a_short_list_takes_its_content_height() {
            const window = opened('{}');
            const p = listParts(window);
            compare(window.page, "");
            verify(window.implicitHeight < cap(), "a short list opens under the cap: " + window.implicitHeight + " < " + cap());
            compare(window.implicitHeight, Math.ceil(p.pane.uncappedHeight), "the window is the list's content and chrome");
            verify(fits(p.page.scrollArea), "the list fills its view: view " + p.page.scrollArea.height + ", content " + p.page.scrollArea.contentHeight);
            verify(!p.page.scrollArea.overflowing, "a short list does not scroll");
        }

        // The search filter never sizes the window: a filtered list keeps
        // the height of the list with every row.
        function test_a_filtered_list_keeps_the_full_list_height() {
            const window = opened('{}');
            const p = listParts(window);
            const full = p.page.fitHeight;
            const drawn = p.pane.uncappedHeight;
            compare(full, drawn, "the unfiltered list's height is its drawn height");
            p.page.query = "short";
            rendered(window);
            verify(p.pane.uncappedHeight < drawn, "the filter draws fewer rows: " + p.pane.uncappedHeight + " < " + drawn);
            compare(p.page.fitHeight, full, "the filtered list keeps the full list's height");
            compare(window.implicitHeight, Math.ceil(full), "the window asks for the full list's height");
            p.page.query = "";
            rendered(window);
            compare(p.page.fitHeight, full);
        }

        function test_a_long_list_takes_the_cap_and_scrolls() {
            fakeManager.plugins = root.manyRows;
            const window = opened('{}');
            const p = listParts(window);
            compare(window.implicitHeight, cap());
            compare(p.pane.cappedHeight, cap(), "the list's Pane takes the cap, the height the window host maps it at");
            verify(p.page.scrollArea.contentHeight > p.page.scrollArea.height, "the list runs past its view");
            verify(p.page.scrollArea.overflowing, "a long list scrolls");
        }
    }
}
