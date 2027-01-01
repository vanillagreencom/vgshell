import QtQuick
import QtQuick.Templates as T
import QtTest
import Quickshell
import qs.Commons
import qs.Ui
import qs.Unit

// A tooltip's page references through the stand-in popup window. A tooltip
// with no link closes when the pointer leaves its item. A `pageLinks`
// tooltip whose line names a page stays open while the pointer goes from
// the item into the popup and closes after it left the popup. Without
// `pageLinks` the line draws the reference's words alone. Opened by
// focus, Tab makes the link current and draws its ring round the words,
// Enter emits `pageActivated` with the page and tab, and Escape closes it
// with the focus still on the item. The crossing waits on `tooltip.delay`
// in real time, so it proves the timer's wiring; the nested sandbox proves
// the real pointer, the real keys and the popup's surface. With the
// user's glass on, the tooltip draws its glass solid. One tooltip shows at
// a time, and the pointer's wins over the focus's. A tooltip closed
// because its item scrolled out of view opens again on the next rest. A
// tooltip owns a popup window only while it shows.
Item {
    id: root
    width: 300
    height: 240

    // A focusable item, as BarItem is: it hands its keys to its tooltip.
    component Anchor: T.Button {
        id: anchor
        property alias tip: tip
        property alias pageLinks: tip.pageLinks
        property alias title: tip.text
        property alias details: tip.details
        width: 60
        height: 26
        focusPolicy: Qt.TabFocus
        Keys.onPressed: event => { event.accepted = tip.takeKey(event); }
        Tooltip { id: tip }
    }

    Anchor { id: bare; title: "Sound" }
    Anchor { id: linked; x: 100; pageLinks: true; title: "Jarvis is not set up"; details: ["Finish in [Setup](page:acme.probe/Details)."] }
    Anchor { id: unrouted; x: 200; title: "Jarvis is not set up"; details: ["Finish in [Setup](page:acme.probe/Details)."] }
    Anchor { id: after; y: 60; title: "Next" }
    // A linked detail line wider than the tooltip wraps, and the line under
    // it starts below its last line.
    Anchor { id: wrapping; y: 120; pageLinks: true; title: "Jarvis heard nothing"
        details: ["Choose a working microphone in [Microphone](page:acme.probe/Settings/microphone), then talk again, and check that the microphone is not muted.", "AI model: Fixture"] }
    // An item in a scrolling view taller than the view.
    Flickable {
        id: scroller
        y: 170
        width: root.width
        height: 60
        contentHeight: 400
        clip: true
        Anchor { id: scrolled; y: 10; title: "Scrolled" }
    }
    SignalSpy { id: activations; target: linked.tip; signalName: "pageActivated" }

    TestCase {
        name: "tooltip"
        when: windowShown

        function init() {
            UnitTheme.reset();
            Theme.appearanceInput = "";
            compare(UnitTheme.override({ tooltip: { delay: 200 } }), "ok");
            activations.clear();
            away();
            root.forceActiveFocus();
        }

        function cleanup() {
            for (const item of [bare, linked, unrouted, after, wrapping, scrolled]) {
                item.tip.shown = false;
                tryCompare(item.tip, "opened", false);
                item.tip.waiting = false;
            }
            scroller.contentY = 0;
        }

        function away() { mouseMove(root, root.width - 1, root.height - 1); }

        function focusTooltip(item) {
            KeyNavLogic.noteNavigation();
            item.forceActiveFocus(Qt.TabFocusReason);
        }

        function descendants(node) {
            let out = [];
            for (const child of node.children) out = out.concat([child], descendants(child));
            return out;
        }

        function named(tip, name) {
            return descendants(tip.tracker.popup.contentItem).filter(child => child.objectName === name);
        }

        // The stand-in popup opens at the screen's origin, where the
        // offscreen platform's cursor rests, so a new popup reads the
        // pointer on it until a move says otherwise.
        function opened(item) {
            tryCompare(item.tip, "opened", true);
            const popup = item.tip.tracker.popup;
            mouseMove(popup.contentItem, -10, -10);
            tryCompare(popup, "pointerOver", false);
        }

        function hoverOpen(item) {
            mouseMove(item, item.width / 2, item.height / 2);
            opened(item);
        }

        // The popup windows NODE owns, through the object lists it holds
        // and the item a loader built, which no list holds.
        function popupWindows(node, seen) {
            if (node === null || node === undefined || seen.indexOf(node) !== -1) return 0;
            seen.push(node);
            const owned = node.data === undefined ? [] : Array.from(node.data);
            if (node.active !== undefined && node.item !== undefined) owned.push(node.item);
            return owned.reduce((count, child) => count + popupWindows(child, seen), node instanceof PopupWindow ? 1 : 0);
        }

        // Key Hints declares one tooltip per bind row, so a window built
        // before its tooltip shows costs every row at the view's first
        // frame.
        function test_a_tooltip_owns_its_window_only_while_it_shows() {
            compare(popupWindows(bare.tip, []), 0, "a tooltip never shown owns no window");
            hoverOpen(bare);
            compare(popupWindows(bare.tip, []), 1, "an open tooltip owns its window");
            away();
            tryCompare(bare.tip, "opened", false);
            compare(popupWindows(bare.tip, []), 0, "a closed tooltip owns no window");
        }

        // The names of the items whose tooltip shows.
        function shownTips() {
            const items = { bare: bare, linked: linked, unrouted: unrouted, after: after, wrapping: wrapping, scrolled: scrolled };
            return Object.keys(items).filter(name => items[name].tip.opened);
        }

        // Opening a tooltip closes the one that shows. One the focus alone
        // opens waits while the pointer's shows, and opens once it closed.
        function test_one_tooltip_shows_and_the_pointer_wins() {
            focusTooltip(after);
            opened(after);
            hoverOpen(bare);
            tryCompare(after.tip, "opened", false);
            compare(shownTips(), ["bare"], "the pointer's tooltip closes the focus's");
            verify(OverlayState.tooltip === bare.tip, "the shared slot holds the pointer's tooltip");
            focusTooltip(linked);
            wait(3 * Theme.tooltip.delay);
            compare(shownTips(), ["bare"], "a focus tooltip waits while the pointer's shows");
            away();
            tryCompare(bare.tip, "opened", false);
            tryCompare(linked.tip, "opened", true);
            compare(shownTips(), ["linked"], "the focus's tooltip opens once the pointer's closed");
        }

        // A tooltip the focus opened and the pointer then came to rest on
        // stays while the focus moves to another item: that item's
        // tooltip waits until the pointer leaves.
        function test_a_tooltip_the_pointer_holds_stays_when_the_focus_moves() {
            focusTooltip(after);
            opened(after);
            mouseMove(after, after.width / 2, after.height / 2);
            compare(after.tip.pointerResting, true);
            focusTooltip(bare);
            wait(3 * Theme.tooltip.delay);
            compare(shownTips(), ["after"], "the tooltip under the pointer stays");
            away();
            tryCompare(after.tip, "opened", false);
            tryCompare(bare.tip, "opened", true);
            compare(shownTips(), ["bare"], "the focus's tooltip opens once the pointer left");
        }

        // A tooltip its item scrolled away from closes, and opens again
        // when the pointer comes to rest on the item, though the focus
        // stayed on it the whole time.
        function test_a_tooltip_a_scroll_closed_opens_again() {
            focusTooltip(scrolled);
            opened(scrolled);
            scroller.contentY = 200;
            tryCompare(scrolled.tip, "opened", false);
            compare(scrolled.activeFocus, true, "the focus stays on the item");
            scroller.contentY = 0;
            hoverOpen(scrolled);
        }

        // The fill the shared pass draws, before compositing.
        function drawnFill(tip) { return named(tip, "tooltipSurface")[0].effectiveFill; }

        // The tooltip row chooses opaque glass even in a transparent popup.
        function test_glass_on_draws_the_tooltip_solid() {
            Theme.appearanceInput = JSON.stringify({ glassSurfaces: { tooltips: "on" } });
            try {
                hoverOpen(bare);
                const surface = named(bare.tip, "tooltipSurface")[0];
                const solid = Theme.glassSolid(surface.fill);
                verify(!Qt.colorEqual(solid, surface.fill), "the solid fill is not the glass fill");
                compare([surface.on, surface.solid], [true, true]);
                verify(Qt.colorEqual(drawnFill(bare.tip), solid), "glass on draws the solid fill: " + drawnFill(bare.tip));
            } finally {
                Theme.appearanceInput = "";
            }
        }

        // A linked detail line that wraps takes the height of its lines, so
        // the next detail line starts under it, not over its second line.
        function test_a_wrapped_link_line_keeps_the_next_line_below_it() {
            compare(UnitTheme.override({ tooltip: { maxWidth: 160 } }), "ok");
            hoverOpen(wrapping);
            const rows = named(wrapping.tip, "tooltipDetailRow");
            compare(rows.length, 2);
            const link = named(wrapping.tip, "tooltipLink").find(item => item.text.indexOf("Microphone") !== -1);
            verify(link !== undefined, "the first detail line draws its link");
            verify(link.lineCount > 1, "the linked line wraps");
            verify(rows[0].height >= link.height, "the row takes the wrapped line's height");
            verify(rows[1].y >= rows[0].y + link.height, "the next line starts below the wrapped line");
        }

        function test_a_tooltip_with_no_link_closes_when_the_pointer_leaves() {
            hoverOpen(bare);
            compare(named(bare.tip, "tooltipLink").length, 0);
            away();
            compare(bare.tip.opened, false);
        }

        function test_the_pointer_crosses_into_a_linked_tooltip() {
            hoverOpen(linked);
            const popup = linked.tip.tracker.popup;
            away();
            compare(linked.tip.opened, true, "the tooltip stays while the pointer crosses the gap");
            mouseMove(popup.contentItem, popup.width / 2, popup.height / 2);
            tryCompare(popup, "pointerOver", true);
            // Longer than the grace: the pointer on the popup holds it open.
            wait(3 * Theme.tooltip.delay);
            compare(linked.tip.opened, true, "the pointer on the popup holds it open");
            mouseMove(popup.contentItem, -10, -10);
            tryCompare(linked.tip, "opened", false);
        }

        function test_an_owner_that_routes_no_link_draws_the_words() {
            compare(UnitTheme.override({ tooltip: { detail: "#4fd1c5" } }), "ok");
            hoverOpen(unrouted);
            compare(named(unrouted.tip, "tooltipLink").length, 0);
            const lines = named(unrouted.tip, "tooltipDetailLine");
            compare(lines.length, 1);
            compare(lines[0].text, "Finish in Setup.");
            compare(lines[0].visible, true);
            // The line draws the tooltip's detail colour, judged on the solid
            // glass fill, not its role's.
            verify(!Qt.colorEqual(Theme.tooltip.detail, Theme.text.itemHint.color), "the theme's detail colour is not the role's");
            verify(Qt.colorEqual(lines[0].color, Theme.tooltip.detail), "the detail line draws tooltip.detail: " + lines[0].color);
            away();
            compare(unrouted.tip.opened, false, "it closes on leave as a tooltip with no link does");
            hoverOpen(linked);
            compare(named(linked.tip, "tooltipLink").length, 1);
            compare(named(linked.tip, "tooltipLink")[0].plain, "Finish in Setup.");
            compare(named(linked.tip, "tooltipDetailLine")[0].visible, false);
        }

        function test_the_keyboard_reaches_and_opens_the_link() {
            focusTooltip(linked);
            opened(linked);
            keyClick(Qt.Key_Return);
            compare(activations.count, 0, "Enter on the item opens no link before Tab");
            compare(linked.activeFocus, true);
            compare(linked.tip.opened, true, "the anchor keeps its keyboard cue");
            compare(linked.tip.currentLine, -1);
            const link = named(linked.tip, "tooltipLink")[0];
            const ring = descendants(link).find(child => child.target === link && child.border !== undefined);
            verify(ring !== undefined, "the link owns its ring");
            compare(ring.visible, false);
            keyClick(Qt.Key_Tab);
            compare(linked.activeFocus, true, "the first Tab stays on the item");
            compare(linked.tip.currentLine, 1);
            compare(ring.visible, true);
            verify(ring.parent.width < link.width, "the ring goes round the words, not the line: " + ring.parent.width + " of " + link.width);
            const popup = linked.tip.tracker.popup;
            const ringBottom = ring.mapToItem(popup.contentItem, 0, ring.height).y;
            compare(popup.height - ringBottom, Theme.focusRing.offset + Theme.surface.border, "the last line's ring stands clear of the tooltip's border");
            keyClick(Qt.Key_Return);
            compare(activations.count, 1);
            compare(activations.signalArguments[0][0], "acme.probe");
            compare(activations.signalArguments[0][1], "Details");
            tryCompare(linked.tip, "opened", false);
            compare(linked.activeFocus, true);

            // Escape closes it with the focus on the item, and it stays
            // closed until the focus left and came back.
            root.forceActiveFocus();
            focusTooltip(linked);
            opened(linked);
            keyClick(Qt.Key_Escape);
            compare(linked.tip.opened, false);
            compare(linked.activeFocus, true);
            wait(3 * Theme.tooltip.delay);
            compare(linked.tip.opened, false);
            // The pointer coming to rest on the item while the focus stays
            // there opens no tooltip Escape closed.
            mouseMove(linked, linked.width / 2, linked.height / 2);
            wait(3 * Theme.tooltip.delay);
            compare(linked.tip.opened, false, "a pointer rest leaves an Escape-closed tooltip closed");
            away();

            // Past the last link, Tab goes on to the next item.
            root.forceActiveFocus();
            focusTooltip(linked);
            opened(linked);
            keyClick(Qt.Key_Tab);
            compare(linked.activeFocus, true);
            keyClick(Qt.Key_Tab);
            compare(linked.activeFocus, false, "the second Tab leaves the item");
            tryCompare(linked.tip, "opened", false);
        }

        // Lines that refresh while the tooltip is open keep the link Tab
        // reached, so Enter opens it, also where a line above it came and
        // moved it down; a refresh whose line links elsewhere or holds no
        // link drops it, and Enter is the item's again.
        function test_a_refresh_keeps_the_link_tab_reached_data() {
            return [
                { tag: "the same lines", details: ["Finish in [Setup](page:acme.probe/Details)."], line: 1, opens: 1 },
                { tag: "a line above it changed", title: "Jarvis is starting", details: ["Finish in [Setup](page:acme.probe/Details)."], line: 1, opens: 1 },
                { tag: "a line came above it", details: ["AI model: Fixture", "Finish in [Setup](page:acme.probe/Details)."], line: 2, opens: 1 },
                { tag: "another target", details: ["Finish in [Setup](page:acme.other/Details)."], line: -1, opens: 0 },
                { tag: "the link is gone", details: ["Jarvis is ready"], line: -1, opens: 0 },
            ];
        }

        function test_a_refresh_keeps_the_link_tab_reached(row) {
            const before = { title: linked.title, details: linked.details };
            focusTooltip(linked);
            opened(linked);
            keyClick(Qt.Key_Tab);
            compare(linked.tip.currentLine, 1);
            if (row.title !== undefined) linked.title = row.title;
            linked.details = row.details;
            compare(linked.tip.currentLine, row.line);
            keyClick(Qt.Key_Return);
            compare(activations.count, row.opens);
            linked.title = before.title;
            linked.details = before.details;
        }
    }
}
