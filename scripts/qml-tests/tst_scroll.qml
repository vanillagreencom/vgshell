import QtQuick
import QtQuick.Window
import QtQuick.Templates as T
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// The embedded scroll bar ScrollArea and Select draw: it shows only while
// the content overflows, in a gutter a scroll area's content always leaves
// free; its thumb is
// never shorter than `scrollArea.minThumb` and otherwise the view's share
// of the track; dragging the thumb scrolls the content with it and a press
// on the track pages; it shows while hovered or scrolling and fades to
// `scrollArea.idleOpacity` after `scrollArea.fadeDelay`. A select's long
// list keeps the gutter clear at each entry's end, under the bar. An
// overflowing area fades its content toward what lies behind it at each
// edge with content beyond and shows it in full at an end it rests at;
// the band holds only that content faded toward the page, with no line or
// tint of its own, over a dark page and a light one alike; content that
// fits shows no fade.
Item {
    id: root
    width: 400
    height: 400
    property real singleFixedHeight: Theme.size.control.lg
    property real brimHeight: 100.3
    property bool narrowKeyboardBody: false

    ScrollArea { id: area; width: 100; height: 100; Column { width: parent.width; Repeater { model: 10; Rectangle { width: parent.width; height: 20; color: "transparent" } } } }
    ScrollArea { id: short; x: 120; width: 100; height: 100; Column { width: parent.width; Rectangle { width: parent.width; height: 40; color: "transparent" } } }
    ScrollArea { id: brim; x: 360; width: 30; height: 100; Item { width: parent.width; height: root.brimHeight } }
    ScrollArea { id: tall; x: 240; width: 100; height: 100; Column { width: parent.width; Rectangle { width: parent.width; height: 100000; color: "transparent" } } }
    ScrollArea { id: inset; y: 140; width: 120; height: 100; rightInset: Theme.inset.window; Column { width: parent.width; Repeater { model: 10; Rectangle { width: parent.width; height: 20; color: "transparent" } } } }
    ScrollArea { id: singleFixed; x: 140; y: 140; width: 120; height: 100; Item { y: Theme.space.sm; width: parent.width; implicitHeight: root.singleFixedHeight } }
    Button { id: beforeKeyboard; x: 260; y: 230; text: "Before" }
    ScrollArea {
        id: keyboard
        x: 260; y: 260; width: 100; height: 80
        keyboardScroll: true
        contentPadding: Theme.focusRing.width + Theme.focusRing.offset
        Item {
            width: parent.width
            height: keyboardBody.height + 2 * keyboard.contentPadding
            Column {
                id: keyboardBody
                x: keyboard.contentPadding
                y: keyboard.contentPadding
                width: parent.width - 2 * keyboard.contentPadding
                Repeater {
                    id: keyboardRows
                    model: 8
                    T.Control {
                        activeFocusOnTab: root.narrowKeyboardBody
                        width: root.narrowKeyboardBody ? keyboardBody.width : keyboard.width
                        height: 24
                        background: Rectangle { color: "#ff00ff" }
                        FocusRing { target: parent; outside: true }
                    }
                }
            }
        }
    }
    Flickable {
        id: keyNavView
        x: 140; y: 350; width: 100; height: 60
        clip: true
        contentWidth: width
        contentHeight: 160

        Column {
            width: keyNavView.contentWidth
            Item { width: parent.width; height: 100 }
            Item {
                id: keyNavSection
                width: parent.width
                height: 40
                Rectangle { id: keyNavRow; y: 20; width: parent.width; height: 20; color: "transparent" }
            }
        }
    }
    KeyNav {
        id: keyNav
        count: 1
        flickable: keyNavView
        itemAt: index => keyNavRow
    }
    Button { id: afterKeyboard; y: 350; text: "After" }
    Item {
        id: hideParent
        x: 280
        y: 140
        width: 100
        height: 100

        ScrollArea {
            id: hiddenArea
            anchors.fill: parent

            Column {
                width: parent.width
                Repeater { model: 10; Rectangle { width: parent.width; height: 20; color: "transparent" } }
            }
        }
    }
    // Opaque rows of `rowColor` over a background of another colour, `rows`
    // rows of 20 px in a 100 px view.
    Component {
        id: fadeCase
        Rectangle {
            property alias area: fadeArea
            property alias rowItems: fadeRows
            property int rows: 10
            property color rowColor: "#ff00ff"
            z: 10
            width: 120
            height: 100
            color: "#00ff00"
            ScrollArea {
                id: fadeArea
                anchors.fill: parent
                Column { width: parent.width; Repeater { id: fadeRows; model: fadeArea.parent.rows; Rectangle { width: parent.width; height: 20; color: fadeArea.parent.rowColor } } }
            }
        }
    }
    // Rows at fractional positions, as text of a fractional line height
    // lays them out: a 30.4 px head, then ten rows of 20.3 px.
    Component {
        id: fractionCase
        ScrollArea {
            property alias rowItems: fractionRows
            width: 100
            height: 100
            Column {
                width: parent.width
                Item { width: parent.width; height: 30.4 }
                Repeater { id: fractionRows; model: 10; Rectangle { width: parent.width; height: 20.3; color: "transparent" } }
            }
        }
    }
    Select { id: long; y: 300; model: ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p"] }

    // A flyout initially focuses its list's scope, whose box contains all
    // rows, rather than an individual row, as NetworkBody does.
    Component {
        id: focusedListCase
        ScrollArea {
            property alias list: listScope
            width: 180
            height: 100
            Column {
                width: parent.width
                Item { width: parent.width; height: 40 }
                FocusScope {
                    id: listScope
                    width: parent.width
                    height: 600
                }
            }
        }
    }

    // AutomationEditorPage's command editor grows with its text and can
    // exceed the viewport; it remains an editable field, not a list scope.
    Component {
        id: oversizedFieldCase
        ScrollArea {
            property alias field: commandField
            width: 300
            height: 100
            Column {
                width: parent.width
                Item { width: parent.width; height: 160 }
                TextArea {
                    id: commandField
                    width: parent.width
                    text: "A long command line\n".repeat(30)
                }
            }
        }
    }

    UnitCase {
        name: "scroll"
        when: windowShown

        function init() {
            UnitTheme.reset();
            // Give up child focus before removing its Tab stop.
            if (root.narrowKeyboardBody) beforeKeyboard.forceActiveFocus();
            area.contentY = 0;
            area.bar.hovered = false;
            keyboard.contentY = 0;
            keyboard.contentPadding = Theme.focusRing.width + Theme.focusRing.offset;
            root.narrowKeyboardBody = false;
            root.singleFixedHeight = Theme.size.control.lg;
            hideParent.visible = true;
            hiddenArea.contentY = 0;
            long.choose(0);
            root.brimHeight = 100.3;
        }

        // Content 0.3 px past the view is float noise of a layout that fits
        // exactly: no bar, no press taken. 0.5 px past it overflows.
        function test_less_than_half_a_pixel_past_the_view_is_no_overflow() {
            compare(brim.overflowing, false);
            compare(brim.bar.visible, false);
            compare(brim.interactive, false);
            root.brimHeight = 100.5;
            compare(brim.overflowing, true);
            compare(brim.bar.visible, true);
            compare(brim.interactive, true);
            compare(area.interactive, true);
            compare(short.interactive, false);
        }

        function test_the_bar_sits_in_a_gutter_the_content_leaves_free() {
            compare(area.overflowing, true);
            compare(area.contentWidth, area.width - Theme.scrollArea.gutter);
            compare(area.bar.visible, true);
            compare(area.bar.x, area.width - Theme.scrollArea.barWidth - Theme.scrollArea.barInset);
            verify(area.bar.x >= area.contentWidth, "the bar starts at " + area.bar.x + ", past the content's " + area.contentWidth);
            compare(short.overflowing, false);
            compare(short.contentWidth, short.width - Theme.scrollArea.gutter, "the gutter stays free without an overflow, so the layout does not move when one starts");
            compare(short.bar.visible, false);
        }

        function test_a_single_direct_child_sets_the_content_height_without_childrenrect() {
            compare(singleFixed.contentWidth, singleFixed.width - Theme.scrollArea.gutter);
            compare(singleFixed.contentHeight, Theme.space.sm + Theme.size.control.lg);
            root.singleFixedHeight = Theme.size.panel.sm;
            compare(singleFixed.contentHeight, Theme.space.sm + Theme.size.panel.sm);
            root.singleFixedHeight = Theme.size.control.md;
            compare(singleFixed.contentHeight, Theme.space.sm + Theme.size.control.md);
        }

        function test_hiding_an_ancestor_keeps_scroll_position_and_content_height() {
            hiddenArea.contentY = 60;
            const beforeY = hiddenArea.contentY;
            const beforeHeight = hiddenArea.contentHeight;
            verify(beforeHeight > hiddenArea.height, "the area overflows before it is hidden");
            hideParent.visible = false;
            compare(hiddenArea.visible, false);
            compare(hiddenArea.contentHeight, beforeHeight);
            compare(hiddenArea.contentY, beforeY);
            hideParent.visible = true;
            compare(hiddenArea.contentHeight, beforeHeight);
            compare(hiddenArea.contentY, beforeY);
        }

        function test_initial_focus_on_a_long_list_keeps_the_scroll_at_the_top_data() {
            return [
                { tag: "new list", from: 0 },
                { tag: "retained list on a close-cancel reopen", from: 60 }
            ];
        }

        function test_initial_focus_on_a_long_list_keeps_the_scroll_at_the_top(data) {
            const view = createTemporaryObject(focusedListCase, root);
            tryVerify(() => view.contentHeight > view.height);
            verify(view.list instanceof FocusScope);
            compare(view.contentY, 0);
            view.contentY = data.from;
            view.list.forceActiveFocus(Qt.OtherFocusReason);
            tryCompare(view.list, "activeFocus", true);
            compare(view.contentY, 0, "focusing the list does not reveal its bottom");
            view.contentY = 60;
            view.height -= 20;
            compare(view.contentY, 60, "a shrink keeps an oversized focused list where the user scrolled it");
        }

        function test_an_oversized_editable_field_keeps_its_focus_reveal() {
            const view = createTemporaryObject(oversizedFieldCase, root);
            tryVerify(() => view.field.height > view.height);
            verify(!(view.field instanceof FocusScope));
            verify(renderedFrame(view));
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            view.field.forceActiveFocus(Qt.OtherFocusReason);
            tryCompare(view.field, "activeFocus", true);
            const top = view.field.mapToItem(view, 0, 0).y;
            verify(top < view.height && top + view.field.height > 0,
                "the focused field intersects the viewport rather than being hidden below it");
        }

        function test_the_bar_can_sit_inside_a_container_inset() {
            compare(inset.contentWidth, inset.width - Theme.inset.window);
            verify(Theme.scrollArea.gutter <= Theme.inset.window, "the default gutter fits in the window inset");
            verify(inset.bar.x >= inset.contentWidth, "bar starts at " + inset.bar.x + ", content ends at " + inset.contentWidth);
            verify(inset.bar.x + inset.bar.width <= inset.width, "bar ends inside the scroll area");
        }

        // The colour of HOLDER's pixel on row Y, mid-row, as drawn.
        function drawn(holder, y) {
            verify(renderedFrame(holder));
            return grabImage(holder).pixel(20, y);
        }

        function near(actual, expected) {
            const want = Qt.color(expected);
            return Math.abs(actual.r - want.r) + Math.abs(actual.g - want.g) + Math.abs(actual.b - want.b) < 0.1;
        }

        // The first, middle and last pixel rows of the view.
        function edges(holder) {
            return { top: drawn(holder, 0), middle: drawn(holder, holder.height / 2), bottom: drawn(holder, holder.height - 1) };
        }

        function test_the_content_fades_at_each_edge_with_content_beyond() {
            const holder = createTemporaryObject(fadeCase, root);
            const view = holder.area;
            const row = "#ff00ff", back = holder.color;
            tryVerify(() => view.overflowing, 1000, "ten rows overflow the view");

            let seen = edges(holder);
            verify(near(seen.top, row), "at the top the top edge shows its row in full: " + seen.top);
            verify(near(seen.middle, row), "mid-view shows the row: " + seen.middle);
            verify(near(seen.bottom, back), "at the top the bottom edge fades to the background: " + seen.bottom);
            compare([view.fadeAbove, view.fadeBelow], [0, 1], "at the top only the bottom band fades");

            view.contentY = 50;
            seen = edges(holder);
            verify(near(seen.top, back) && near(seen.bottom, back), "midway both edges fade to the background: " + seen.top + " " + seen.bottom);
            verify(near(seen.middle, row), "mid-view shows the row: " + seen.middle);
            compare([view.fadeAbove, view.fadeBelow], [1, 1], "midway both bands fade in full");

            view.contentY = view.contentHeight - view.height;
            seen = edges(holder);
            verify(near(seen.top, back), "at the end the top edge fades to the background: " + seen.top);
            verify(near(seen.bottom, row), "at the end the bottom edge shows its row in full: " + seen.bottom);
            compare([view.fadeAbove, view.fadeBelow], [1, 0], "at the end only the top band fades");

            holder.rows = 5;
            view.contentY = 0;
            tryVerify(() => !view.overflowing, 1000, "five rows fill the view exactly");
            seen = edges(holder);
            for (const edge of ["top", "middle", "bottom"])
                verify(near(seen[edge], row), "content that fits shows its " + edge + " row in full: " + seen[edge]);
            compare([view.fadeAbove, view.fadeBelow], [0, 0], "content that fits has no band");
        }

        // Rows a shade off the page, as a card is, and rows the page's own
        // colour, as a field crossing the edge is, on a dark page and a
        // light one. Scrolled midway, every pixel of each band lies between
        // the row's colour and the page's: no line or tint draws a colour
        // lighter than both on the dark page or darker than both on the
        // light one.
        function test_the_edge_band_holds_only_the_content_faded_toward_the_page_data() {
            return [
                { tag: "dark page, lighter rows", page: "#101010", row: "#202020" },
                { tag: "dark page, page-coloured rows", page: "#101010", row: "#101010" },
                { tag: "light page, darker rows", page: "#f8f8f8", row: "#e8e8e8" },
                { tag: "light page, page-coloured rows", page: "#f8f8f8", row: "#f8f8f8" }
            ];
        }

        function test_the_edge_band_holds_only_the_content_faded_toward_the_page(data) {
            const holder = createTemporaryObject(fadeCase, root, { color: data.page, rowColor: data.row });
            const view = holder.area;
            tryVerify(() => view.overflowing, 1000, "ten rows overflow the view");
            view.contentY = 50;
            compare([view.fadeAbove, view.fadeBelow], [1, 1], "midway both bands fade in full");
            verify(renderedFrame(holder));
            const image = grabImage(holder);
            const page = Qt.color(data.page), row = Qt.color(data.row);
            // One 8-bit step of rounding either way.
            const step = 1 / 255;
            const band = Math.ceil(view.fadeExtent);
            for (let i = 0; i < band; ++i) {
                for (const y of [i, holder.height - 1 - i]) {
                    const seen = image.pixel(20, y);
                    for (const channel of ["r", "g", "b"]) {
                        const low = Math.min(page[channel], row[channel]) - step;
                        const high = Math.max(page[channel], row[channel]) + step;
                        verify(seen[channel] >= low && seen[channel] <= high, "pixel row " + y + " holds only the row faded toward the page: " + seen);
                    }
                }
            }
        }

        // A row revealed below the view lands clear of the bottom band, so
        // its centre draws in full while content remains beyond it.
        function test_a_revealed_row_lands_clear_of_the_fade() {
            const holder = createTemporaryObject(fadeCase, root, { rows: 20, height: 200 });
            const view = holder.area;
            tryVerify(() => view.overflowing, 1000, "twenty rows overflow the view");
            tryCompare(holder.rowItems, "count", 20);
            const row = holder.rowItems.itemAt(12);
            view.reveal(row);
            const centre = row.mapToItem(holder, 0, 0).y + row.height / 2;
            verify(centre > 0 && centre < holder.height, "the row lies in the view at " + centre);
            const seen = drawn(holder, centre);
            verify(near(seen, "#ff00ff"), "the revealed row draws in full at its centre: " + seen);
            verify(view.fadeBelow > 0, "content remains beyond the bottom edge");
        }

        // A reveal rests where Flickable keeps it, so the view moves once:
        // a fixup after it, as a resize or a content change starts, leaves
        // the position. Row 6 is revealed from the top, then row 1 back up.
        function test_a_reveal_rests_where_the_view_keeps_it() {
            const view = createTemporaryObject(fractionCase, root);
            tryVerify(() => view.overflowing && view.rowItems.count === 10, 1000, "the rows overflow the view");
            const maxY = view.contentHeight - view.height;
            for (const index of [6, 1]) {
                const before = view.contentY;
                view.reveal(view.rowItems.itemAt(index));
                verify(view.contentY !== before && view.contentY > 0 && view.contentY < maxY,
                    "row " + index + " moves the view inside its range: " + [before, view.contentY, maxY]);
                const revealed = view.contentY;
                view.returnToBounds();
                compare(view.contentY, revealed, "a fixup after revealing row " + index + " leaves the view where the reveal put it");
            }
        }

        function test_the_thumb_is_the_view_share_and_never_below_the_minimum() {
            // A 100 px view of 200 px content: half the track.
            compare(area.bar.thumb.height, 50);
            compare(tall.bar.thumb.height, Theme.scrollArea.minThumb);
            tall.contentY = tall.contentHeight - tall.height;
            compare(tall.bar.thumb.y + tall.bar.thumb.height, tall.bar.height);
            tall.contentY = 0;
        }

        function test_dragging_the_thumb_scrolls_the_content() {
            const thumb = area.bar.thumb;
            mousePress(thumb, thumb.width / 2, 5);
            // 25 px of the 50 px travel is half the 100 px the content moves.
            mouseMove(thumb, thumb.width / 2, 30);
            mouseRelease(thumb, thumb.width / 2, 30);
            compare(area.contentY, 50);
            compare(thumb.y, 25);
        }

        function test_a_press_on_the_track_pages() {
            mouseClick(area.bar, area.bar.width / 2, 90);
            compare(area.contentY, 100, "a press under the thumb pages one view down, held at the end");
            mouseClick(area.bar, area.bar.width / 2, 5);
            compare(area.contentY, 0, "a press above the thumb pages one view up");
        }

        function test_keyboard_scroll_takes_tab_focus_and_draws_keyboard_ring_only() {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            wait(0);
            const ring = keyboard.children.find(child => child.target === keyboard.focusProxy);
            verify(ring !== undefined, "the keyboard focus ring is present");
            beforeKeyboard.forceActiveFocus(Qt.TabFocusReason);
            compare(beforeKeyboard.activeFocus, true);
            compare(ring.visible, false);
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, true);
            compare(keyboard.activeFocus, false);
            tryCompare(ring, "visible", true);
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, false);
            compare(afterKeyboard.activeFocus, true);
            compare(ring.visible, false);
            beforeKeyboard.forceActiveFocus(Qt.TabFocusReason);
            compare(beforeKeyboard.activeFocus, true);
            keyboard.focusProxy.forceActiveFocus(Qt.ShortcutFocusReason);
            compare(ring.visible, true);
            afterKeyboard.forceActiveFocus(Qt.MouseFocusReason);
            compare(ring.visible, false);
            keyboard.focusProxy.forceActiveFocus(Qt.MouseFocusReason);
            compare(keyboard.focusProxy.visualFocus, false);
            compare(ring.visible, false);
        }

        function test_keyboard_ring_stays_inside_the_viewport_clip_data() {
            const rows = [];
            for (const position of ["top", "middle", "end"]) {
                rows.push({ tag: position + "-plain", position, padding: 0 });
                rows.push({ tag: position + "-padded", position, padding: Theme.focusRing.width + Theme.focusRing.offset });
            }
            return rows;
        }

        function test_keyboard_ring_stays_inside_the_viewport_clip(data) {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            wait(0);
            beforeKeyboard.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, true);
            keyboard.contentPadding = data.padding;
            const lastY = keyboard.contentHeight - keyboard.height;
            keyboard.contentY = data.position === "end" ? lastY : data.position === "middle" ? lastY / 2 : 0;
            const ring = keyboard.children.find(child => child.target === keyboard.focusProxy);
            verify(ring !== undefined);
            tryCompare(ring, "visible", true);
            compare(keyboard.clip, true);
            verify(ring.width > 0 && ring.height > 0);
            const topLeft = ring.mapToItem(keyboard, 0, 0);
            const bottomRight = ring.mapToItem(keyboard, ring.width, ring.height);
            verify(topLeft.x >= 0, "the left edge stays inside the clip");
            verify(topLeft.y >= 0, "the top edge stays inside the clip");
            verify(bottomRight.x <= keyboard.width, "the right edge stays inside the clip");
            verify(bottomRight.y <= keyboard.height, "the bottom edge stays inside the clip");

            const viewport = keyboard.contentItem.parent.parent;
            compare(viewport.clip, true);
            const contentTopLeft = viewport.mapToItem(keyboard, 0, 0);
            const contentBottomRight = viewport.mapToItem(keyboard, viewport.width, viewport.height);
            const clearance = ring.border.width + Theme.focusRing.offset + keyboard.contentPadding;
            verify(contentTopLeft.x - topLeft.x >= clearance, "content clears the ring's inner left edge by its gap");
            verify(contentTopLeft.y - topLeft.y >= clearance, "content clears the ring's inner top edge by its gap");
            verify(bottomRight.x - contentBottomRight.x >= clearance, "content clears the ring's inner right edge by its gap");
            verify(bottomRight.y - contentBottomRight.y >= clearance, "content clears the ring's inner bottom edge by its gap");

            const body = keyboardBody;
            const bodyTop = body.mapToItem(viewport, 0, 0).y;
            if (data.position === "end")
                compare(bodyTop + body.height, viewport.height, "the end scroll reaches the last row above the ring");
            else if (data.position === "top")
                compare(bodyTop, 0, "the first row starts below the ring");
        }

        function test_scrolled_content_leaves_the_ring_gap_unpainted_data() {
            return test_keyboard_ring_stays_inside_the_viewport_clip_data();
        }

        function test_scrolled_content_leaves_the_ring_gap_unpainted(data) {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            wait(0);
            beforeKeyboard.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, true);
            tryCompare(keyboard.focusProxy, "visualFocus", true);
            keyboard.contentPadding = data.padding;
            const lastY = keyboard.contentHeight - keyboard.height;
            keyboard.contentY = data.position === "end" ? lastY : data.position === "middle" ? lastY / 2 : 0;
            const clearance = Theme.focusRing.width + Theme.focusRing.offset + keyboard.contentPadding;
            wait(0);
            verify(renderedFrame(keyboard));
            const painted = grabImage(keyboard);
            verify(Qt.colorEqual(painted.pixel(keyboard.width / 2, keyboard.height / 2), "#ff00ff"), "the body paints inside the clip");
            for (let gap = Theme.focusRing.width; gap < clearance; gap++) {
                for (const point of [[gap, keyboard.height / 2], [keyboard.width - 1 - gap, keyboard.height / 2], [keyboard.width / 2, gap], [keyboard.width / 2, keyboard.height - 1 - gap]])
                    verify(!Qt.colorEqual(painted.pixel(point[0], point[1]), "#ff00ff"), "painted content leaves the ring gap clear at " + point);
            }
        }

        function test_keyboard_scroll_keys_move_the_body() {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            wait(0);
            beforeKeyboard.forceActiveFocus(Qt.TabFocusReason);
            compare(beforeKeyboard.activeFocus, true);
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, true);
            compare(keyboard.contentY, 0);
            keyClick(Qt.Key_Down);
            compare(keyboard.contentY, Theme.row.height);
            keyClick(Qt.Key_PageDown);
            compare(keyboard.contentY, Math.min(keyboard.contentHeight - keyboard.height, Theme.row.height + keyboard.bar.height));
            keyClick(Qt.Key_Home);
            compare(keyboard.contentY, 0);
        }

        function test_keynav_reveals_a_section_row_in_the_flickable() {
            keyNavView.contentY = 0;
            compare(keyNavRow.y, 20);
            compare(keyNavRow.parent, keyNavSection);
            verify(keyNavRow.mapToItem(keyNavView, 0, 0).y > keyNavView.height, "the row starts below the viewport");

            keyNav.moveTo(0, false);

            const top = keyNavRow.mapToItem(keyNavView, 0, 0).y;
            verify(top >= 0, "the revealed row starts inside the viewport");
            verify(top + keyNavRow.height <= keyNavView.height, "the revealed row ends inside the viewport");
        }

        function test_reveal_uses_the_content_clip_and_stays_in_scroll_range_data() {
            return [
                { tag: "first-plain", index: 0, padding: 0 },
                { tag: "last-plain", index: keyboardRows.count - 1, padding: 0 },
                { tag: "first-padded", index: 0, padding: Theme.focusRing.width + Theme.focusRing.offset },
                { tag: "last-padded", index: keyboardRows.count - 1, padding: Theme.focusRing.width + Theme.focusRing.offset },
                { tag: "middle-plain", index: 4, padding: 0 },
                { tag: "middle-padded", index: 4, padding: Theme.focusRing.width + Theme.focusRing.offset }
            ];
        }

        // A middle row lies past the scroll range's clamp, so only the
        // content clip's height places it clear of the band it entered by.
        function test_reveal_uses_the_content_clip_and_stays_in_scroll_range(data) {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            wait(0);
            beforeKeyboard.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, true);
            keyboard.contentPadding = data.padding;
            keyboard.contentY = data.index === 0 ? keyboard.contentHeight - keyboard.height : 0;
            const item = keyboardRows.itemAt(data.index);
            compare(keyboard.focusProxy.visualFocus, true);
            keyboard.reveal(item);
            const viewport = keyboard.contentItem.parent.parent;
            const top = item.mapToItem(viewport, 0, 0).y;
            verify(top >= 0, "the revealed item's top clears the content clip");
            verify(top + item.height <= viewport.height, "the revealed item's bottom clears the content clip");
            verify(keyboard.contentY >= 0 && keyboard.contentY <= keyboard.contentHeight - keyboard.height, "reveal stays in the scroll range");
            if (data.index === 0 && keyboard.fadeAbove > 0)
                verify(top >= keyboard.fadeExtent - 0.5, "the revealed item's top clears the top band: " + top);
            if (data.index !== 0 && keyboard.fadeBelow > 0)
                verify(top + item.height <= viewport.height - keyboard.fadeExtent + 0.5, "the revealed item's bottom clears the bottom band: " + (top + item.height));
        }

        function test_child_keyboard_focus_keeps_its_ring_inside_the_clip_data() {
            return [{ tag: "first", index: 0 }, { tag: "last", index: keyboardRows.count - 1 }];
        }

        function test_child_keyboard_focus_keeps_its_ring_inside_the_clip(data) {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            wait(0);
            beforeKeyboard.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(keyboard.focusProxy.activeFocus, true);
            root.narrowKeyboardBody = true;
            keyboard.contentY = data.index === 0 ? keyboard.contentHeight - keyboard.height : 0;
            const item = keyboardRows.itemAt(data.index);
            item.nextItemInFocusChain(false).forceActiveFocus();
            keyClick(Qt.Key_Tab);
            tryCompare(item, "activeFocus", true);
            compare(keyboard.focusProxy.visualFocus, false);
            const ring = item.children.find(child => child.target === item);
            compare(ring.visible, true);
            const viewport = keyboard.contentItem.parent.parent;
            const topLeft = ring.mapToItem(viewport, 0, 0);
            const bottomRight = ring.mapToItem(viewport, ring.width, ring.height);
            verify(topLeft.x >= 0 && topLeft.y >= 0, "the child's ring starts inside the clip");
            verify(bottomRight.x <= viewport.width && bottomRight.y <= viewport.height, "the child's ring ends inside the clip");
        }

        function test_the_bar_shows_while_scrolling_or_hovered_and_fades_after() {
            compare(UnitTheme.override({ scrollArea: { fadeDelay: 200, fade: 0, idleOpacity: 0.25 } }), "ok");
            // The pointer rests away from the bar, so only these inputs move it.
            mouseMove(area.bar, area.bar.width / 2, 10);
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(area.bar, "opacity", 0.25);
            area.contentY = 10;
            tryCompare(area.bar, "opacity", 1);
            tryCompare(area.bar, "opacity", 0.25, 2000);
            area.bar.hovered = true;
            tryCompare(area.bar, "opacity", 1);
            area.bar.hovered = false;
            tryCompare(area.bar, "opacity", 0.25);
        }

        function test_a_long_select_list_leaves_the_gutter() {
            long.openList();
            let list = null;
            for (const child of long.resources) if (child.anchor !== undefined) list = child;
            verify(list !== null, "the select holds its list window");
            const view = long.frame.view;
            compare(view.overflowing, true);
            tryCompare(view, "width", list.width - 2 * Theme.border.thin);
            // The entries span the list inside its inset, and each keeps the
            // bar's strip clear at its end: the bar lies in that strip or the
            // inset past it, over no text. The second entry is not the
            // choice, which draws no check mark.
            const inset = long.frame.rowInset;
            const entry = view.itemAtIndex(1);
            compare(entry.width, view.width - 2 * inset);
            compare(entry.rightPadding, entry.sidePadding + Theme.scrollArea.gutter);
            const bar = view.children.find(child => child.thumb !== undefined);
            verify(bar !== undefined, "the list holds its bar");
            verify(bar.x >= inset + entry.width - Theme.scrollArea.gutter && bar.x + bar.width <= view.width, "the bar lies in the entry's end strip: " + bar.x);
            long.choose(0);
        }
    }
}
