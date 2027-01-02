import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// BarItem: every bar widget's one item. It is `bar.item.height` tall and
// never narrower; its content sits `bar.item.paddingX` in; the icon is
// `bar.item.icon` wide at full opacity; a detail draws in the bar role in
// the item's tone; a value draws its level's colour and the icon or its
// caption the most severe level shown; the separator draws its own token;
// the item is as wide as its padding and what it draws, with no room
// after the reading; an item whose readings hold samples is as wide as its
// samples shown and draws right aligned in that width, so its glyphs end
// where the same item without held room ends, the item keeps its right
// padding, and the icon or caption stays as far from its value as with no
// held room; a stacked item draws text over detail in `bar.stacked.size`,
// both lines inside the item at every item height, left aligned in a
// block whose held width is its wider line's sample, in mixed case under
// an uppercase bar role; with an icon each line draws its own,
// `bar.stacked.icon` at `bar.stacked.iconStroke` in that line's colour,
// centred in the line and `bar.item.gap` before its value at a short
// reading as at the widest, in place of the one icon; with a caption
// each line draws its own label there instead, in that line's colour, in
// one column so both readings start at one edge, and no single caption
// stands before the block; a spinner stays the item gap before the
// block; with one reading shown it stays one line; `active` fills it with `bar.active`; hover draws no fill and a
// press fills it with `bar.item.pressed`; a click emits `clicked`; a page
// reference in its tooltip is a link its keys reach: Tab makes it
// current, and Enter, Return or Space on it emits `tooltipPageActivated`
// with the page and tab and clicks nothing; while the link is current it
// draws the one focus ring and the item draws none. The corner count
// is Badge's unread count at its corner size, at the item's top-right
// corner, `badge.unread.corner.height` tall and round, a pill for "9+",
// which it reads above 9 while its name keeps the count, with no badge
// for ""; it takes no room, so an icon-only item stays square as it
// comes and goes; its fill and figures follow its level, its ring is the corner
// border in the bar's background, and the icon takes its level colour.
Item {
    id: root
    width: 300
    height: 260

    BarItem { id: icon; iconName: "settings"; label: "Settings"; onClicked: root.clicks += 1 }
    BarItem { id: detailed; iconName: "shield"; detail: "12"; tone: "#ff0000"; y: 40 }
    BarItem { id: pill; text: "1"; active: true; y: 80 }
    BarItem { id: spinner; iconName: "refresh-cw"; spinning: true; y: 120; onClicked: root.clicks += 1 }
    BarItem { id: tooltipItem; iconName: "settings"; label: "Settings"; tooltip: "Open settings"; tooltipDetails: ["Pinned in the bar"]; x: 80 }
    BarItem { id: linkedItem; iconName: "settings"; label: "Probe"; tooltip: "Probe is not set up"; tooltipDetails: ["Finish in [Setup](page:acme.probe/Details)."]; x: 120; y: 40; onClicked: root.clicks += 1 }
    SignalSpy { id: pages; target: linkedItem; signalName: "tooltipPageActivated" }
    property int clicks: 0
    // The held readings draw red on black here, below every other item.
    Rectangle { id: canvas; y: 160; width: root.width; height: 100; color: "black" }
    Component { id: heldCase; BarItem { tone: "#ff0000" } }
    Component { id: readingCase; BarItem { x: 150 } }
    Component { id: stackedCase; BarItem { tone: "#ff0000"; stacked: true; x: 8; y: 16 } }
    Component {
        id: tooltipCase
        BarItem {
            property bool hasDetails: false
            tooltipDetails: hasDetails ? ["Focused workspace"] : []
            x: 180
            y: 80
        }
    }

    UnitCase {
        name: "baritem"
        when: windowShown

        function init() { UnitTheme.reset(); root.clicks = 0; }

        function labels(item) {
            return displayedTextItems(item.contentItem).filter(child => child.role !== undefined);
        }
        function firstIcon(item) {
            const walk = node => { for (const child of node.children) { if (child.name !== undefined && child.paths !== undefined) return child; const found = walk(child); if (found) return found; } return null; };
            return walk(item.contentItem);
        }
        // The icons the stacked lines draw, the text line's first: every
        // shown icon but the item's one icon.
        function lineIcons(item) {
            const glyph = firstIcon(item), out = [];
            const walk = node => { for (const child of node.children) { if (child.paths !== undefined && child !== glyph && child.visible) out.push(child); walk(child); } };
            walk(item.contentItem);
            return out;
        }

        function test_geometry_follows_the_bar_item_tokens() {
            compare(icon.height, Theme.bar.item.height);
            compare(icon.width, Theme.bar.item.height, "an icon-only item is square");
            compare(detailed.leftPadding, Theme.bar.item.paddingX);
            compare(detailed.width, Math.ceil(detailed.implicitContentWidth) + 2 * Theme.bar.item.paddingX);
            compare(firstIcon(icon).size, Theme.bar.item.icon);
            compare(firstIcon(icon).opacity, 1);
            const glyph = firstIcon(icon);
            fuzzyCompare(glyph.mapToItem(icon, 0, 0).y + glyph.height / 2, icon.height / 2, 0.5);
        }

        function test_detail_draws_in_the_bar_role_and_the_tone() {
            const found = labels(detailed);
            compare(found.length, 1);
            compare(found[0].role, "bar");
            compare(found[0].text, "12");
            compare(String(found[0].color), "#ff0000");
            compare(String(firstIcon(detailed).color), "#ff0000");
        }

        // The item's corner count, null while its Loader builds none.
        function badgeOf(item) {
            return item.children.find(child => child.objectName === "bar-item-count").item;
        }
        function figuresOf(badge) {
            return badge.children.find(child => child.role !== undefined);
        }

        function test_live_state_dot_data() {
            return [
                { tag: "none", level: "", count: "", shown: false },
                { tag: "count-only", level: "", count: "12", shown: false },
                { tag: "listening", level: "success", count: "", shown: true },
                { tag: "working", level: "info", count: "", shown: true },
                { tag: "problem", level: "danger", count: "", shown: true },
                { tag: "setup", level: "warning", count: "", shown: true },
                { tag: "beside-count", level: "info", count: "12", shown: true }
            ];
        }

        function test_live_state_dot(data) {
            const item = createTemporaryObject(readingCase, root, { iconName: "bot", label: "Jarvis", stateDot: data.level, count: data.count, tone: "#123456" });
            verify(item !== null);
            compare(item.width, item.height, "the state dot takes no room in the row");
            compare(String(firstIcon(item).color), "#123456", "the live state leaves the icon's tone alone");
            const dot = item.children.find(child => child.objectName === "bar-item-state-dot").item;
            compare(dot !== null, data.shown);
            if (!data.shown) return;
            compare(String(dot.color), String(Qt.color(Theme.color[data.level])));
            compare(figuresOf(dot).text, "", "the state dot has no count");
            compare(dot.width, dot.height);
            verify(dot.radius >= dot.height / 2);
            compare(dot.border.width, Theme.badge.unread.corner.border);
            compare(String(dot.border.color), String(Qt.color(Theme.bar.background)));
            const count = badgeOf(item);
            tryVerify(() => Math.abs(dot.mapToItem(item, 0, 0).x + dot.width - (count ? count.mapToItem(item, 0, 0).x : item.width)) < 0.01, 1000, "the dot ends at the count's start or the item's corner");
            compare(dot.mapToItem(item, 0, 0).y, 0);
            if (count) compare(figuresOf(count).text, "9+", "the count keeps its figures beside the dot");
            item.stateDot = "";
            compare(item.children.find(child => child.objectName === "bar-item-state-dot").active, false);
        }

        function test_badges_share_the_ink_corners_without_moving_the_letter() {
            const item = createTemporaryObject(readingCase, root, { iconName: "vgs-letter-j", label: "Jarvis" });
            const route = createTemporaryObject(readingCase, root, { iconName: "route", label: "Tailscale", y: 40 });
            verify(item !== null && route !== null);
            const glyph = firstIcon(item);
            const start = glyph.mapToItem(item, 0, 0);
            const right = start.x + glyph.painted[2];
            const bottom = start.y + glyph.painted[3];
            for (const [form, motion] of [["full", "none"], ["ring", "none"], ["line", "none"],
                    ["arc", "turning"], ["full", "beating"]]) {
                item.stateDotForm = form;
                item.stateDotMotion = motion;
                for (const role of ["", "success"]) {
                    item.stateDot = role;
                    const dot = item.stateDotItem;
                    compare(dot !== null, role !== "");
                    if (dot) {
                        const mark = dot.mapToItem(item, 0, 0);
                        verify(right - mark.x >= 1 && right - mark.x <= 3);
                        fuzzyCompare(mark.y + dot.height / 2, bottom, 0.5);
                        verify(mark.x >= 0 && mark.y >= 0 && mark.x + dot.width <= item.width && mark.y + dot.height <= item.height);
                        compare([dot.opacity, dot.scale, dot.rotation], [1, 1, 0], "the host observes a fixed badge");
                    }
                    for (const count of ["", "3", "13"]) {
                        item.count = count;
                        route.count = count;
                        compare(route.width, route.height);
                        compare(glyph.mapToItem(item, 0, 0), start, form);
                        const badge = badgeOf(item);
                        compare(badge !== null, count !== "");
                        if (!badge) {
                            compare(item.width, item.height);
                            continue;
                        }
                        const at = badge.mapToItem(item, 0, 0);
                        const peer = badgeOf(route);
                        compare(peer.mapToItem(route, 0, 0), Qt.point(route.width - peer.width, 0));
                        compare(at.y, 0);
                        verify(right - at.x >= 1 && right - at.x <= 3);
                        compare(item.width, Math.max(item.height, Math.ceil(at.x + badge.width)));
                        if (dot) {
                            const mark = dot.mapToItem(item, 0, 0);
                            compare(at.x, mark.x);
                            verify(at.y + badge.height < mark.y);
                        }
                        compare(badge.displayedText, count === "13" ? "9+" : count);
                    }
                }
            }
        }

        // Each count, at each width it takes: the badge's figures, whether
        // it shows, and whether it is a pill wider than tall.
        function test_the_corner_count_data() {
            return [
                { tag: "none", count: "", shown: false, figures: "", pill: false },
                { tag: "one", count: "1", shown: true, figures: "1", pill: false },
                { tag: "nine", count: "9", shown: true, figures: "9", pill: false },
                { tag: "ten", count: "10", shown: true, figures: "9+", pill: true },
                { tag: "many", count: "1234", shown: true, figures: "9+", pill: true }
            ];
        }

        function test_the_corner_count(data) {
            const bare = createTemporaryObject(readingCase, root, { iconName: "route", label: "Tailscale" });
            const item = createTemporaryObject(readingCase, root, { iconName: "route", label: "Tailscale", count: data.count, y: 40 });
            verify(bare !== null && item !== null);
            compare(item.width, item.height, "an icon-only item with a count stays square");
            compare(item.width, bare.width);
            compare(labels(item).length, 0, "the count takes no place in the row");
            const glyph = firstIcon(item), bareGlyph = firstIcon(bare);
            compare(glyph.mapToItem(item, 0, 0).x, bareGlyph.mapToItem(bare, 0, 0).x, "the icon keeps its place");
            const badge = badgeOf(item);
            compare(badge !== null, data.shown, "the item builds its corner count only for a count");
            if (!data.shown) return;
            compare(badge.children.some(child => child.item !== undefined && child.item !== null), false, "the count builds no icon");
            compare([badge.variant, badge.size], ["unread", "corner"], "the count is Badge's unread count at its corner size");
            const figures = figuresOf(badge);
            compare(figures.text, data.figures);
            compare(badge.Accessible.name, data.count, "the badge's name keeps the whole count");
            compare(badge.height, Theme.badge.unread.corner.height);
            verify(badge.radius >= badge.height / 2, "the badge is round");
            compare(badge.width > badge.height, data.pill);
            verify(figures.opticalWidth <= badge.width - 2 * (Theme.badge.unread.corner.border + Theme.space.xxs), "the figures keep space.xxs inside the ring");
            tryVerify(() => Math.abs(badge.mapToItem(item, 0, 0).x + badge.width - item.width) < 0.01, 1000, "the badge ends at the item's right edge");
            compare(badge.mapToItem(item, 0, 0).y, 0, "the badge starts at the item's top");
            compare(badge.border.width, Theme.badge.unread.corner.border);
            compare(String(badge.border.color), String(Qt.color(Theme.bar.background)));
            compare(figures.font.pixelSize, Theme.bar.stacked.size);
            compare(figures.role, "bar");
        }

        // The count comes and goes on one item: its width holds.
        function test_the_corner_count_keeps_the_width() {
            const item = createTemporaryObject(readingCase, root, { iconName: "route", label: "Tailscale" });
            verify(item !== null);
            const width = item.width;
            for (const count of ["1", "12", "", "3"]) {
                item.count = count;
                compare(item.width, width, "the width holds at count \"" + count + "\"");
                compare(badgeOf(item) !== null, count !== "");
            }
        }

        // Each level's fill and figures, and the icon in the level's colour.
        function test_the_corner_count_follows_its_level_data() {
            return [
                { tag: "normal", level: "normal", fill: "color.accent", figures: "color.onAccent", icon: "tone" },
                { tag: "warning", level: "warning", fill: "color.warning", figures: "color.onWarning", icon: "color.warning" },
                { tag: "danger", level: "danger", fill: "color.danger", figures: "color.onDanger", icon: "color.danger" }
            ];
        }

        function test_the_corner_count_follows_its_level(data) {
            const tone = "#123456";
            const token = path => path === "tone" ? tone : path.split(".").reduce((node, key) => node[key], Theme);
            const item = createTemporaryObject(readingCase, root, { iconName: "shield", label: "Agent Warden", count: "2", countLevel: data.level, tone: tone });
            verify(item !== null);
            const badge = badgeOf(item);
            compare(String(badge.color), String(Qt.color(token(data.fill))));
            compare(String(figuresOf(badge).color), String(Qt.color(token(data.figures))));
            compare(String(firstIcon(item).color), String(Qt.color(token(data.icon))));
        }

        function test_active_fills_and_states_move_the_fill() {
            compare(String(pill.background.color), String(Qt.color(Theme.bar.active)));
            compare(String(labels(pill)[0].color), String(Qt.color(Theme.bar.onActive)));
            mouseMove(icon, icon.width / 2, icon.height / 2);
            tryCompare(icon, "hovered", true);
            // Past the fill's colour animation, so a hover fill has landed.
            wait(Theme.motion.duration.fast + 50);
            compare(String(icon.background.color), String(Qt.color("transparent")), "hover draws no fill");
            mousePress(icon, icon.width / 2, icon.height / 2);
            tryCompare(icon.background, "color", Qt.color(Theme.bar.item.pressed));
            mouseRelease(icon, icon.width / 2, icon.height / 2);
            compare(root.clicks, 1);
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(icon.background, "color", Qt.color("transparent"));
        }

        function test_a_click_on_the_turning_icon_reaches_the_button() {
            const turning = firstIcon(spinner).parent.children.find(child => child instanceof Spinner);
            verify(turning.visible && turning.running);
            mouseClick(turning, turning.width / 2, turning.height / 2);
            compare(root.clicks, 1);
            verify(!turning.children.some(child => child instanceof Tooltip), "only the button owns a tooltip");
        }

        function test_a_spinner_takes_the_icon_place() {
            const overridden = createTemporaryObject(readingCase, root, {
                iconName: "refresh-cw", spinning: true, spinnerColor: "#123456"
            });
            verify(overridden !== null);
            for (const row of [
                { item: spinner, color: Qt.color(Theme.spinner.color) },
                { item: overridden, color: Qt.color("#123456") }
            ]) {
                const glyph = firstIcon(row.item);
                compare(glyph.visible, false);
                compare(row.item.width, row.item.height);
                const busy = glyph.parent.children.find(child => child.running !== undefined);
                verify(busy !== undefined);
                const shape = busy.children.find(child => String(child).startsWith("QQuickShape"));
                verify(shape !== undefined);
                // Shape.data includes its ShapePaths (Qt Quick Shape data
                // reference: https://doc.qt.io/qt-6/qml-qtquick-shapes-shape.html#data-prop).
                const paths = shape.data.filter(child => String(child).startsWith("QQuickShapePath"));
                compare(paths.length, 2);
                compare(paths[0].strokeColor, Qt.color(Theme.spinner.track));
                compare(paths[1].strokeColor, row.color);
            }
        }

        function test_a_tooltip_link_opens_its_page_from_the_keys_data() {
            return [
                { tag: "return", key: Qt.Key_Return },
                { tag: "enter", key: Qt.Key_Enter },
                { tag: "space", key: Qt.Key_Space }
            ];
        }

        function test_a_tooltip_link_opens_its_page_from_the_keys(data) {
            compare(UnitTheme.override({ tooltip: { delay: 20 } }), "ok");
            pages.clear();
            const tip = linkedItem.children.find(child => child.details !== undefined);
            linkedItem.nextItemInFocusChain(false).forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(linkedItem.activeFocus, true);
            tryCompare(tip, "opened", true);
            keyClick(Qt.Key_Tab);
            compare(linkedItem.activeFocus, true, "Tab stays on the item and takes the link");
            keyClick(data.key);
            compare(pages.count, 1);
            compare(pages.signalArguments[0][0], "acme.probe");
            compare(pages.signalArguments[0][1], "Details");
            compare(root.clicks, 0, "the key on the link clicks nothing");
            tryCompare(tip, "opened", false);
            // With no link current the key is the item's own again.
            keyClick(data.key);
            compare(root.clicks, 1);
            compare(pages.count, 1);
            root.forceActiveFocus();
        }

        function test_one_focus_ring_draws_while_the_tooltip_link_is_current() {
            compare(UnitTheme.override({ tooltip: { delay: 20 } }), "ok");
            const tip = linkedItem.children.find(child => child.details !== undefined);
            const itemRing = linkedItem.background.children.find(child => child.target !== undefined && child.border !== undefined);
            verify(itemRing !== undefined, "the item owns its ring");
            linkedItem.nextItemInFocusChain(false).forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(linkedItem.activeFocus, true);
            tryCompare(tip, "opened", true);
            const descendants = node => { let out = []; for (const child of node.children) out = out.concat([child], descendants(child)); return out; };
            const link = descendants(tip.tracker.popup.contentItem).find(child => child.objectName === "tooltipLink");
            const linkRing = descendants(link).find(child => child.target === link && child.border !== undefined);
            verify(linkRing !== undefined, "the link owns its ring");
            compare(itemRing.visible, true, "the focused item draws its ring before Tab");
            compare(linkRing.visible, false);
            keyClick(Qt.Key_Tab);
            compare(linkedItem.activeFocus, true, "the item keeps the keyboard");
            compare(linkRing.visible, true, "the current link draws the ring");
            compare(itemRing.visible, false, "the item draws none while its link is current");
            keyClick(Qt.Key_Escape);
            tryCompare(tip, "opened", false);
            compare(linkedItem.activeFocus, true);
            compare(itemRing.visible, true, "Escape gives the item its ring back");
            root.forceActiveFocus();
        }

        function test_tooltip_is_anchored_to_the_item() {
            const tip = tooltipItem.children.find(child => child.details !== undefined);
            verify(tip !== undefined, "the bar item has one tooltip");
            compare(tip.anchorItem, tooltipItem);
            compare(tip.text, "Open settings");
            compare(JSON.stringify(tip.details), JSON.stringify(["Pinned in the bar"]));
        }

        // Workspaces supplies text alone; a counted Agent Warden supplies a
        // distinct label, and its corner count stays out of the title. Explicit titles and details stay owned
        // by their caller, even when the title repeats the visible text.
        function test_tooltip_presence_data() {
            return [
                { tag: "workspace", properties: { text: "1" }, title: "", present: false },
                { tag: "icon-only", properties: { iconName: "settings", label: "Settings" }, title: "Settings", present: true },
                { tag: "explicit", properties: { text: "1", tooltip: "Workspace one" }, title: "Workspace one", present: true },
                { tag: "explicit-repeat", properties: { text: "1", tooltip: "1" }, title: "1", present: true },
                { tag: "details", properties: { text: "1", hasDetails: true }, title: "1", present: true },
                { tag: "count-name", properties: { iconName: "shield", count: "2", label: "Agent Warden" }, title: "Agent Warden", present: true },
                { tag: "detail-repeat", properties: { detail: "2", label: "2" }, title: "", present: false }
            ];
        }

        function test_tooltip_presence(data) {
            const item = createTemporaryObject(tooltipCase, root, data.properties);
            verify(item !== null);
            const tip = item.children.find(child => child.details !== undefined);
            verify(tip !== undefined);
            compare(typeof tip.text, "string");
            compare(tip.text, data.title);
            mouseMove(item, item.width / 2, item.height / 2);
            tryCompare(tip.hover, "hovered", true);
            compare(tip.resting, data.present);
            if (data.present) tryCompare(tip, "shown", true);
            else compare(tip.shown, false);
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(tip, "shown", false);
        }

        // The expected width adds the padding to the drawn labels' own
        // widths, so any room the item keeps beyond them turns this red.
        function test_the_width_ends_at_the_reading_data() {
            return [
                { tag: "text", properties: { text: "5%" } },
                { tag: "icon-text", properties: { iconName: "cpu", text: "100%" } },
                { tag: "icon-separated-detail", properties: { iconName: "cpu", text: "5%", detail: "54°", separator: "/" } },
                { tag: "icon-spaced-detail", properties: { iconName: "cpu", text: "5%", detail: "54°" } },
                { tag: "caption-long-reading", properties: { caption: "RAM", text: "999.9 GB", detail: "100%", separator: "/" } }
            ];
        }

        function test_the_width_ends_at_the_reading(data) {
            const item = createTemporaryObject(readingCase, root, data.properties);
            verify(item !== null);
            const found = labels(item);
            const shown = [data.properties.caption, data.properties.text, data.properties.separator, data.properties.detail]
                .filter(value => value !== undefined && value !== "");
            compare(JSON.stringify(found.map(label => label.text)), JSON.stringify(shown));
            let content = data.properties.iconName === undefined ? 0 : Theme.bar.item.icon;
            if (data.properties.iconName !== undefined || data.properties.caption !== undefined) content += Theme.bar.item.iconGap;
            for (const label of found) content += label.implicitWidth;
            if (data.properties.detail !== undefined && data.properties.separator === undefined) content += Theme.bar.item.iconGap;
            // The content row lays out at its next polish.
            tryCompare(item, "implicitWidth", Theme.bar.item.paddingX + Math.ceil(content) + Theme.bar.item.paddingX);
            compare(item.width, item.implicitWidth);
            const last = found[found.length - 1];
            tryVerify(() => item.width - item.rightPadding - last.mapToItem(item, last.width, 0).x < 1, 1000, "the reading ends at the right padding");
        }

        // The rightmost column of `img`, a grab of the root, holding ink
        // inside `item`'s box, -1 when none does.
        function inkRight(img, item) {
            const at = item.mapToItem(root, 0, 0);
            for (let x = Math.min(img.width, Math.ceil(at.x + item.width)) - 1; x >= Math.max(0, Math.floor(at.x)); x--)
                for (let y = Math.max(0, Math.floor(at.y)); y < Math.min(img.height, Math.ceil(at.y + item.height)); y++)
                    if (img.red(x, y) > 64) return x;
            return -1;
        }
        // The blank between the last ink inside `item` and its box's right
        // edge.
        function trailing(img, item) {
            const ink = inkRight(img, item);
            verify(ink >= 0, "\"" + item.text + "\" draws");
            return item.mapToItem(root, item.width, 0).x - (ink + 1);
        }

        // `held` holds a sample, `wide` shows the sample's text with no
        // sample, and `bare` shows the held reading with no sample: the
        // held item is as wide as `wide`, and each held value and the item
        // end their ink where `bare` ends it.
        function test_a_held_reading_draws_right_aligned_data() {
            return [
                { tag: "text", held: { text: "5%", textSample: "100%" }, wide: { text: "100%" }, bare: { text: "5%" } },
                { tag: "detail", held: { iconName: "cpu", text: "5%", detail: "9°", detailSample: "100°", separator: "/" },
                    wide: { iconName: "cpu", text: "5%", detail: "100°", separator: "/" }, bare: { iconName: "cpu", text: "5%", detail: "9°", separator: "/" } },
                { tag: "both", held: { iconName: "cpu", text: "5%", textSample: "100%", detail: "9°", detailSample: "100°", separator: "/" },
                    wide: { iconName: "cpu", text: "100%", detail: "100°", separator: "/" }, bare: { iconName: "cpu", text: "5%", detail: "9°", separator: "/" } },
                { tag: "spaced-detail", held: { caption: "RAM", text: "1.0 GB", textSample: "12.0 GB", detail: "9%", detailSample: "100%" },
                    wide: { caption: "RAM", text: "12.0 GB", detail: "100%" }, bare: { caption: "RAM", text: "1.0 GB", detail: "9%" } }
            ];
        }

        function test_a_held_reading_draws_right_aligned(data) {
            mouseMove(root, root.width - 1, 0);
            const step = Theme.bar.item.height + 4;
            const held = createTemporaryObject(heldCase, canvas, data.held);
            const bare = createTemporaryObject(heldCase, canvas, Object.assign({ y: step }, data.bare));
            const wide = createTemporaryObject(heldCase, canvas, Object.assign({ y: 2 * step }, data.wide));
            verify(held !== null && bare !== null && wide !== null);
            verify(3 * step <= canvas.height, "the three items fit the canvas");
            tryVerify(() => wide.implicitWidth > bare.implicitWidth, 1000, "the wide reading lays out");
            tryCompare(held, "width", wide.width, 1000, "the held item is as wide as its sample shown");
            verify(renderedFrame(canvas));
            const img = grabImage(root);
            compare(img.width, root.width, "the root grabs at one pixel a point");
            const values = item => labels(item).filter(label => label.text === data.held.text || label.text === data.held.detail);
            const heldValues = values(held), bareValues = values(bare);
            compare(heldValues.length, [data.held.text, data.held.detail].filter(value => value !== undefined).length);
            compare(bareValues.length, heldValues.length);
            for (let index = 0; index < heldValues.length; index++)
                verify(Math.abs(trailing(img, heldValues[index]) - trailing(img, bareValues[index])) <= 1,
                    "\"" + heldValues[index].text + "\" ends at the right of its held width");
            verify(Math.abs(trailing(img, held) - trailing(img, bare)) <= 1, "the held reading ends at the right padding");
        }

        // The leftmost column of `img` holding ink inside `item`'s box, -1
        // when none does.
        function inkLeft(img, item) {
            const at = item.mapToItem(root, 0, 0);
            for (let x = Math.max(0, Math.floor(at.x)); x < Math.min(img.width, Math.ceil(at.x + item.width)); x++)
                for (let y = Math.max(0, Math.floor(at.y)); y < Math.min(img.height, Math.ceil(at.y + item.height)); y++)
                    if (img.red(x, y) > 64) return x;
            return -1;
        }
        // The values that start a line beside the icon or caption: the
        // text, and stacked, the detail too.
        function lineStarts(item) {
            return labels(item).filter(label => label.text === item.text || (item.stackedShown && label.text === item.detail));
        }
        // The mark before each value that starts a line: stacked, that
        // line's own icon or label; otherwise the icon or caption.
        function marks(item) {
            const glyph = firstIcon(item);
            return lineStarts(item).map(value => item.lineIcons || item.lineCaptions
                ? value.parent.children.find(child => child !== value && child.visible && (child.paths !== undefined || child.role !== undefined))
                : glyph.parent.visible ? glyph : labels(item)[0]);
        }
        // The blank between each mark's ink and the ink of its value.
        function markGaps(img, item) {
            const found = marks(item);
            return lineStarts(item).map((value, index) => {
                verify(found[index] !== undefined, "\"" + value.text + "\" has its mark");
                const markInk = inkRight(img, found[index]);
                verify(markInk >= 0, "the mark draws");
                const valueInk = inkLeft(img, value);
                verify(valueInk >= 0, "\"" + value.text + "\" draws");
                return valueInk - (markInk + 1);
            });
        }

        // A short and the widest value held at the same sample, on one line
        // and stacked: the held room sits before the icon or caption, so the
        // blank between it and each line's value is the one the same item
        // with no held room draws. Stacked, each line's value starts
        // `bar.item.gap` after its own icon's or label's box, and both
        // marks start at one left edge.
        function test_the_mark_stays_beside_its_value_data() {
            return [
                { tag: "short", held: { iconName: "cpu", text: "9%", textSample: "100%" } },
                { tag: "widest", held: { iconName: "cpu", text: "100%", textSample: "100%" } },
                { tag: "short-detail", held: { iconName: "cpu", text: "9%", textSample: "100%", detail: "9°", detailSample: "100°", separator: "/" } },
                { tag: "short-caption", held: { caption: "RAM", text: "1.0 GB", textSample: "12.0 GB", detail: "9%", detailSample: "100%" } },
                { tag: "stacked-short", held: { iconName: "cpu", detailIconName: "thermometer", text: "3%", textSample: "100%", detail: "41°", detailSample: "100°", stacked: true } },
                { tag: "stacked-widest", held: { iconName: "cpu", detailIconName: "thermometer", text: "100%", textSample: "100%", detail: "100°", detailSample: "100°", stacked: true } },
                { tag: "stacked-caption", held: { caption: "RAM", detailCaption: "SWP", text: "1.0 GB", textSample: "12.0 GB", detail: "9%", detailSample: "100%", stacked: true } }
            ];
        }

        function test_the_mark_stays_beside_its_value(data) {
            mouseMove(root, root.width - 1, 0);
            const bareProperties = Object.assign({}, data.held, { textSample: "", detailSample: "", y: Theme.bar.item.height + 4 });
            const held = createTemporaryObject(heldCase, canvas, data.held);
            const bare = createTemporaryObject(heldCase, canvas, bareProperties);
            verify(held !== null && bare !== null);
            tryVerify(() => held.width >= bare.width && bare.width > bare.height, 1000, "both items lay out");
            verify(renderedFrame(canvas));
            const img = grabImage(root);
            const heldGaps = markGaps(img, held), bareGaps = markGaps(img, bare);
            compare(heldGaps.length, data.held.stacked ? 2 : 1);
            for (let index = 0; index < heldGaps.length; index++)
                verify(Math.abs(heldGaps[index] - bareGaps[index]) <= 1, "the held item keeps its mark beside its value: held " + heldGaps[index] + ", bare " + bareGaps[index]);
            if (data.held.stacked) {
                verify(held.lineIcons || held.lineCaptions, "each stacked line draws its own mark");
                const lineMarks = marks(held);
                for (const [index, value] of lineStarts(held).entries())
                    tryVerify(() => Math.abs(value.mapToItem(held, 0, 0).x - lineMarks[index].mapToItem(held, lineMarks[index].width, 0).x - Theme.bar.item.gap) <= 0.5, 1000,
                        "\"" + value.text + "\" starts the stacked gap after its mark");
                compare(lineMarks[0].mapToItem(held, 0, 0).x, lineMarks[1].mapToItem(held, 0, 0).x, "both line marks start at one left edge");
            }
        }

        function test_the_separated_reading_follows_the_icon() {
            const item = createTemporaryObject(readingCase, root, { iconName: "cpu", text: "5%", detail: "9°", separator: "/" });
            const found = labels(item), glyph = firstIcon(item);
            compare(found.length, 3);
            compare(found[1].text, "/");
            tryVerify(() => Math.abs(found[0].mapToItem(item, 0, 0).x - glyph.mapToItem(item, glyph.width, 0).x - Theme.bar.item.iconGap) <= 0.5, 1000, "the drawn reading follows the icon after layout");
            fuzzyCompare(found[1].mapToItem(item, 0, 0).x, found[0].mapToItem(item, found[0].width, 0).x, 0.5);
            fuzzyCompare(found[2].mapToItem(item, 0, 0).x, found[1].mapToItem(item, found[1].width, 0).x, 0.5);
        }

        // Each (text, detail) level pair, with and without a detail shown: the
        // values draw their own level, the separator draws its own token,
        // and the icon draws the most severe level of the values shown, in
        // its own `iconTone` at the normal level while the values keep `tone`.
        function test_the_icon_draws_the_most_severe_value_data() {
            const order = ["normal", "warning", "danger"];
            const cases = [];
            for (const textLevel of order)
                for (const detailLevel of order) {
                    cases.push({ tag: textLevel + "-" + detailLevel, textLevel: textLevel, detailLevel: detailLevel, detail: "9°",
                        icon: order[Math.max(order.indexOf(textLevel), order.indexOf(detailLevel))] });
                    cases.push({ tag: textLevel + "-" + detailLevel + "-hidden-detail", textLevel: textLevel, detailLevel: detailLevel, detail: "",
                        icon: textLevel });
                }
            return cases;
        }

        function test_the_icon_draws_the_most_severe_value(data) {
            const tone = "#123456";
            const iconTone = "#654321";
            const colours = { normal: Qt.color(tone), warning: Qt.color(Theme.color.warning), danger: Qt.color(Theme.color.danger) };
            const item = createTemporaryObject(readingCase, root, { iconName: "cpu", text: "5%", detail: data.detail, separator: "/",
                tone: tone, iconTone: iconTone, textLevel: data.textLevel, detailLevel: data.detailLevel });
            verify(item !== null);
            const found = labels(item);
            compare(found[0].color, colours[data.textLevel]);
            if (data.detail !== "") {
                compare(found.length, 3);
                compare(found[1].color, Qt.color(Theme.bar.item.separator), "the separator takes no level or tone");
                compare(found[2].color, colours[data.detailLevel]);
            } else {
                compare(found.length, 1);
            }
            compare(firstIcon(item).color, data.icon === "normal" ? Qt.color(iconTone) : colours[data.icon]);
        }

        function test_a_caption_takes_the_icon_place_and_colour() {
            const item = createTemporaryObject(readingCase, root, { iconName: "gpu", caption: "GPU", label: "GPU",
                text: "5%", detail: "88°", separator: "/", detailLevel: "danger" });
            verify(item !== null);
            const glyph = firstIcon(item);
            compare(glyph.parent.visible, false, "the caption replaces the icon");
            const found = labels(item);
            compare(found[0].text, "GPU");
            compare(found[0].role, "bar");
            compare(found[0].color, Qt.color(Theme.color.danger));
            // anchors.centerIn rounds the row to a whole pixel, so the
            // caption may start up to one pixel past the padding.
            tryVerify(() => Math.abs(found[0].mapToItem(item, 0, 0).x - item.leftPadding) <= 1, 1000, "the caption starts at the padding");
            fuzzyCompare(found[1].mapToItem(item, 0, 0).x - found[0].mapToItem(item, found[0].width, 0).x, Theme.bar.item.iconGap, 0.5);
            const alone = createTemporaryObject(readingCase, root, { caption: "GPU", label: "GPU graphics" });
            compare(alone.iconOnly, false);
            compare(alone.leftPadding, Theme.bar.item.paddingX);
            compare(alone.Accessible.name, "GPU graphics");
            compare(labels(alone)[0].color, Qt.color(Theme.bar.foreground));
        }

        // Stacked readings at item heights around the shipped 24 and an odd
        // one: test-theme-logic.js walks the judge's whole length range for
        // the token arithmetic; this draws the lines. Each line's box and
        // its ink stay inside the item, and the detail's line is below the
        // text's. The stacked text follows the item's height, so only the
        // shipped item draws it smaller than the bar text.
        function test_stacked_lines_fit_the_item_data() {
            return [16, 24, 25, 40, 64].map(height => ({ tag: String(height), height: height }));
        }

        function test_stacked_lines_fit_the_item(data) {
            mouseMove(root, root.width - 1, 0);
            compare(UnitTheme.override({ bar: { item: { height: data.height } } }), "ok");
            const item = createTemporaryObject(stackedCase, canvas, { text: "100%", detail: "100°", separator: "/" });
            verify(item !== null);
            compare(item.height, data.height);
            verify(item.y + item.height + 16 <= canvas.height, "the canvas holds the item and a margin under it");
            const found = labels(item);
            compare(JSON.stringify(found.map(label => label.text)), JSON.stringify(["100%", "100°"]), "the stacked lines draw no separator");
            for (const label of found) {
                compare(label.font.pixelSize, Theme.bar.stacked.size);
                compare(label.height, Theme.bar.stacked.lineHeight);
            }
            if (data.height === 24) verify(Theme.bar.stacked.size < Theme.text.bar.size, "the shipped stacked text is smaller than the bar text");
            tryVerify(() => found[1].mapToItem(item, 0, 0).y >= found[0].mapToItem(item, 0, found[0].height).y, 1000, "the detail's line is under the text's");
            for (const label of found) {
                const top = label.mapToItem(item, 0, 0).y;
                verify(top >= 0 && top + label.height <= item.height, "\"" + label.text + "\" lies inside the item: top " + top + ", height " + label.height);
            }
            verify(renderedFrame(canvas));
            const img = grabImage(root);
            const box = item.mapToItem(root, 0, 0);
            const inkRows = [];
            for (let y = Math.floor(box.y) - 16; y < Math.ceil(box.y + item.height) + 16; y++)
                for (let x = Math.floor(box.x); x < Math.ceil(box.x + item.width); x++)
                    if (img.red(x, y) > 64) { inkRows.push(y); break; }
            verify(inkRows.length > 0, "the stacked lines draw");
            verify(inkRows[0] >= box.y && inkRows[inkRows.length - 1] < box.y + item.height,
                "the ink lies inside the item: rows " + inkRows[0] + " to " + inkRows[inkRows.length - 1] + ", item " + box.y + " to " + (box.y + item.height));
        }

        // The block holds its wider line's sample and the lines left align
        // in it: a value change keeps the item's width, and both lines start
        // at one left edge.
        function test_stacked_lines_hold_their_samples() {
            const item = createTemporaryObject(stackedCase, canvas, { caption: "RAM", detailCaption: "SWP", text: "1.0 GB", textSample: "12.0 GB", detail: "9%", detailSample: "100%" });
            verify(item !== null);
            const found = labels(item).filter(label => label.text === item.text || label.text === item.detail);
            compare(found.length, 2);
            tryVerify(() => item.width > item.height, 1000, "the item lays out");
            const width = item.width;
            const starts = () => found.map(label => Math.round(label.mapToItem(item, 0, 0).x));
            compare(starts()[0], starts()[1], "both lines start at one left edge");
            verify(found[1].width < found[0].width, "the detail's line is the narrower");
            item.text = "12.0 GB";
            item.detail = "100%";
            verify(renderedFrame(canvas));
            compare(item.width, width, "the item keeps its width as its readings change");
            compare(starts()[0], starts()[1]);
        }

        // Each stacked line draws its own icon from the shipped set at the
        // stacked size and stroke, in its own line's level colour, centred
        // in its line and the stacked gap before its value; the one icon is
        // gone, and a line with no icon name draws no icon box, its value
        // starting at the block's left edge.
        function test_stacked_lines_draw_their_own_icons_data() {
            return [
                { tag: "levels", properties: { iconName: "cpu", detailIconName: "thermometer", textLevel: "warning", detailLevel: "danger" },
                    icons: ["cpu", "thermometer"], colours: ["warning", "danger"] },
                { tag: "normal", properties: { iconName: "memory-stick", detailIconName: "hard-drive" },
                    icons: ["memory-stick", "hard-drive"], colours: ["normal", "normal"] },
                { tag: "detail-without-icon", properties: { iconName: "cpu", detailLevel: "danger" },
                    icons: ["cpu"], colours: ["normal"] }
            ];
        }

        function test_stacked_lines_draw_their_own_icons(data) {
            const tone = "#123456";
            const colours = { normal: Qt.color(tone), warning: Qt.color(Theme.color.warning), danger: Qt.color(Theme.color.danger) };
            const item = createTemporaryObject(readingCase, root, Object.assign({ stacked: true, tone: tone, text: "5%", detail: "41°" }, data.properties));
            verify(item !== null);
            compare(firstIcon(item).parent.visible, false, "the one icon is gone");
            const values = labels(item);
            compare(JSON.stringify(values.map(label => label.text)), JSON.stringify(["5%", "41°"]));
            const icons = lineIcons(item);
            compare(JSON.stringify(icons.map(icon => icon.name)), JSON.stringify(data.icons));
            for (const [index, icon] of icons.entries()) {
                const value = values[index];
                compare(icon.size, Theme.bar.stacked.icon);
                compare(icon.width, Theme.bar.stacked.icon);
                compare(icon.stroke, Theme.bar.stacked.iconStroke);
                compare(icon.color, colours[data.colours[index]], icon.name + " draws its line's colour");
                compare(icon.parent, value.parent, icon.name + " draws on its value's line");
                tryVerify(() => Math.abs(value.mapToItem(item, 0, 0).x - icon.mapToItem(item, icon.width, 0).x - Theme.bar.item.gap) <= 0.5, 1000,
                    icon.name + " stands the stacked gap before \"" + value.text + "\"");
                const top = icon.mapToItem(value, 0, 0).y;
                verify(top >= 0 && top + icon.height <= value.height, icon.name + " lies inside its line: top " + top);
                fuzzyCompare(top + icon.height / 2, value.height / 2, 0.5);
            }
            if (icons.length === 1)
                compare(values[1].mapToItem(item, 0, 0).x, icons[0].mapToItem(item, 0, 0).x, "a line with no icon starts at the block's left edge");
        }

        // The block holds its wider line, icon and value at its sample:
        // the item is as wide as the same item showing its samples, and
        // keeps that width as its readings change.
        function test_stacked_icons_hold_the_block_width() {
            const icons = { iconName: "cpu", detailIconName: "thermometer", stacked: true };
            const held = createTemporaryObject(readingCase, root, Object.assign({ text: "3%", textSample: "100%", detail: "41°", detailSample: "100°" }, icons));
            const wide = createTemporaryObject(readingCase, root, Object.assign({ text: "100%", detail: "100°", y: 40 }, icons));
            verify(held !== null && wide !== null);
            tryVerify(() => wide.width > wide.height, 1000, "the wide item lays out");
            tryCompare(held, "width", wide.width, 1000, "the held item is as wide as its samples shown");
            held.text = "100%";
            held.detail = "100°";
            verify(renderedFrame(held));
            compare(held.width, wide.width, "the item keeps its width as its readings change");
        }

        // The stacked lines draw mixed case under a bar role that
        // uppercases, so a unit such as "MB/s" keeps its letters.
        function test_stacked_lines_keep_their_case() {
            compare(UnitTheme.override({ text: { bar: { uppercase: true } } }), "ok");
            const one = createTemporaryObject(readingCase, root, { text: "1 MB/s" });
            const item = createTemporaryObject(readingCase, root, { stacked: true, iconName: "arrow-up", detailIconName: "arrow-down", text: "1 MB/s", detail: "2 KB/s", y: 40 });
            verify(one !== null && item !== null);
            compare(labels(one)[0].font.capitalization, Font.AllUppercase, "the theme uppercases the bar role");
            const found = labels(item);
            compare(found.length, 2);
            for (const label of found) compare(label.font.capitalization, Font.MixedCase, "\"" + label.text + "\" keeps its case");
        }

        // One line, a spinner or one reading shown: the item keeps its one
        // mark and its lines draw no icons. One line, a caption draws once
        // and the detail's label not at all.
        function test_the_one_mark_stays_data() {
            return [
                { tag: "one-line", properties: { iconName: "cpu", detailIconName: "thermometer", text: "5%", detail: "41°", separator: "/" }, glyph: true },
                { tag: "one-reading", properties: { iconName: "cpu", detailIconName: "thermometer", text: "5%", stacked: true }, glyph: true },
                { tag: "spinner", properties: { iconName: "cpu", detailIconName: "thermometer", text: "5%", detail: "41°", stacked: true, spinning: true }, glyph: true },
                { tag: "one-line-caption", properties: { iconName: "cpu", detailIconName: "thermometer", caption: "CPU", detailCaption: "TMP", text: "5%", detail: "41°", separator: "/" }, glyph: false }
            ];
        }

        function test_the_one_mark_stays(data) {
            const item = createTemporaryObject(readingCase, root, data.properties);
            verify(item !== null);
            compare(firstIcon(item).parent.visible, data.glyph);
            compare(lineIcons(item).length, 0, "no line draws an icon");
            if (data.properties.caption !== undefined)
                compare(JSON.stringify(labels(item).map(label => label.text)), JSON.stringify(["CPU", "5%", "/", "41°"]));
        }

        // Stacked with a caption, each line draws its own label at the
        // stacked size in its own line's level colour, the stacked gap
        // before its value, in place of the one caption; the labels share
        // one column as wide as the wider, so both values start at one x.
        function test_stacked_lines_draw_their_own_labels_data() {
            return [
                { tag: "levels", properties: { caption: "CPU", detailCaption: "TMP", textLevel: "warning", detailLevel: "danger" }, colours: ["warning", "danger"] },
                { tag: "unequal", properties: { caption: "GPU", detailCaption: "T" }, colours: ["normal", "normal"] },
                { tag: "unequal-text-shorter", properties: { caption: "M", detailCaption: "SWP", detailLevel: "warning" }, colours: ["normal", "warning"] }
            ];
        }

        function test_stacked_lines_draw_their_own_labels(data) {
            const tone = "#123456";
            const colours = { normal: Qt.color(tone), warning: Qt.color(Theme.color.warning), danger: Qt.color(Theme.color.danger) };
            const item = createTemporaryObject(readingCase, root, Object.assign({ stacked: true, tone: tone, iconName: "cpu", text: "5%", detail: "41°" }, data.properties));
            verify(item !== null);
            const found = labels(item);
            compare(JSON.stringify(found.map(label => label.text)), JSON.stringify([data.properties.caption, "5%", data.properties.detailCaption, "41°"]),
                "each line draws its label and value, and no single caption stands before them");
            compare(firstIcon(item).parent.visible, false);
            compare(lineIcons(item).length, 0);
            const captions = [found[0], found[2]], values = [found[1], found[3]];
            const column = Math.max(captions[0].implicitWidth, captions[1].implicitWidth);
            for (const [index, caption] of captions.entries()) {
                compare(caption.font.pixelSize, Theme.bar.stacked.size);
                compare(caption.color, colours[data.colours[index]], "\"" + caption.text + "\" draws its line's colour");
                compare(caption.parent, values[index].parent, "\"" + caption.text + "\" draws on its value's line");
                compare(caption.width, column, "\"" + caption.text + "\" spans the label column");
            }
            tryVerify(() => Math.abs(values[0].mapToItem(item, 0, 0).x - values[1].mapToItem(item, 0, 0).x) < 0.5, 1000, "both values start at one x");
            for (const [index, value] of values.entries())
                fuzzyCompare(value.mapToItem(item, 0, 0).x - captions[index].mapToItem(item, captions[index].width, 0).x, Theme.bar.item.gap, 0.5);
            compare(captions[0].mapToItem(item, 0, 0).x, captions[1].mapToItem(item, 0, 0).x, "both labels start at one left edge");
        }

        // A spinner stays left of the stacked block: each line's box starts
        // the item gap after it, the shorter line too, with held room.
        function test_a_stacked_spinner_stands_the_item_gap_before_the_lines() {
            const item = createTemporaryObject(readingCase, root, { stacked: true, spinning: true, iconName: "cpu", detailIconName: "thermometer",
                text: "3%", textSample: "100%", detail: "41°", detailSample: "100°" });
            verify(item !== null);
            const spinnerBox = firstIcon(item).parent;
            compare(spinnerBox.visible, true);
            const values = labels(item);
            compare(values.length, 2);
            for (const value of values)
                tryVerify(() => Math.abs(value.mapToItem(item, 0, 0).x - spinnerBox.mapToItem(item, spinnerBox.width, 0).x - item.spacing) <= 0.5, 1000,
                    "\"" + value.text + "\" starts the item gap after the spinner");
        }

        function test_one_reading_stays_one_line_data() {
            return [
                { tag: "text", properties: { text: "5%", stacked: true } },
                { tag: "detail", properties: { iconName: "shield", detail: "12", stacked: true } },
                { tag: "one-line", properties: { text: "5%", detail: "9°", separator: "/" } }
            ];
        }

        function test_one_reading_stays_one_line(data) {
            const item = createTemporaryObject(readingCase, root, data.properties);
            verify(item !== null);
            const found = labels(item);
            verify(found.length > 0);
            const top = found[0].mapToItem(item, 0, 0).y;
            for (const label of found) {
                compare(label.font.pixelSize, Theme.text.bar.size);
                compare(label.mapToItem(item, 0, 0).y, top, "\"" + label.text + "\" draws on the one line");
            }
        }

        function test_theme_moves_the_item() {
            compare(UnitTheme.override({ bar: { item: { height: 30, paddingX: 9, icon: 20 } } }), "ok");
            compare(icon.height, 30);
            compare(detailed.leftPadding, 9);
            compare(icon.width, 30);
            compare(firstIcon(icon).size, 20);
        }
    }
}
