import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// ContentRow and NavigationRow, the two shared row parts. A content row
// takes no click, so it draws no press and shows no hand, while its
// trailing action keeps its own click, and its side room matches a
// navigation row. A navigation row takes the click and shows the hand, and ends in
// its chevron, after its accessories, with no gap before the chevron
// when it has none. A row that takes its stacked lines while hidden lays
// them out, once it shows, as a row that took them while shown. A stacked
// row with a secondary line keeps its row menu and trailing controls on
// its name's line.
Item {
    id: root
    width: 400
    height: 560

    ContentRow {
        id: content
        width: 300
        text: "Clock"
        secondary: "Show the time"
        iconName: "clock"
        trailing: [ Button { id: contentAction; size: "sm"; variant: "secondary"; text: "Add"; anchors.verticalCenter: parent.verticalCenter } ]
    }
    NavigationRow {
        id: bare
        y: 80
        width: 300
        text: "Bluetooth"
        iconName: "bluetooth"
    }
    NavigationRow {
        id: accessorised
        y: 160
        width: 300
        text: "Updates"
        iconName: "package"
        accessories: [ Badge { id: accessory; text: "2"; anchors.verticalCenter: parent.verticalCenter } ]
    }
    ContentRow {
        id: stackedShown
        y: 240
        width: 300
        text: "Backup"
        iconName: "clock"
        status: "Done"
        statusTone: "success"
        detail: "Next Mon 09:00"
    }
    Item {
        id: hider
        y: 360
        width: 300
        ContentRow { id: stackedHidden; width: 300; text: "Backup"; iconName: "clock" }
    }
    ContentRow {
        id: stackedSecondary
        y: 450
        width: 300
        text: "Backup"
        secondary: "Every 10 minutes"
        iconName: "clock"
        status: "Done"
        statusTone: "success"
        menuActions: [{ key: "remove", text: "Remove", iconName: "trash" }]
        trailing: [ Switch { id: secondarySwitch; size: "sm"; anchors.verticalCenter: parent.verticalCenter } ]
    }
    Component { id: contentRowComponent; ContentRow { text: "Backup" } }
    ListCursor { id: rowPlate }
    SignalSpy { id: actionClicks; target: contentAction; signalName: "clicked" }
    SignalSpy { id: rowClicks; target: bare; signalName: "clicked" }

    UnitCase {
        name: "rows"
        when: windowShown

        function init() { UnitTheme.reset(); actionClicks.clear(); rowClicks.clear(); }

        // Qt takes the cursor over an item from a handler of the item that
        // sets a cursor shape and is hovered; with none, the arrow shows.
        function showsHand(item, x) {
            mouseMove(item, x, item.height / 2);
            return item.data.some(child => child instanceof HoverHandler && child.cursorShape === Qt.PointingHandCursor && child.hovered);
        }

        // The rows' trailing items, in the order the row lays them out.
        function trailingOf(row) { return row.contentItem.children[2].children; }

        function test_a_content_row_takes_no_click_and_keeps_its_action() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const at = content.textStart + 1;
            compare(showsHand(content, at), false, "a content row shows no hand");
            mousePress(content, at, content.height / 2);
            compare(content.down, false, "a content row draws no press");
            mouseRelease(content, at, content.height / 2);
            mouseClick(contentAction);
            compare(actionClicks.count, 1, "the trailing action takes its own click");
        }

        function test_content_and_navigation_rows_keep_the_same_side_room() {
            const title = content.contentItem.children[1].children[0];
            compare(title.mapToItem(content, 0, 0).x, bare.textStart);
            compare(content.textStart, bare.textStart);
            compare(content.leftPadding, bare.leftPadding);
            compare(content.rightPadding, bare.rightPadding);
        }

        // A content row with no stacked part builds none: no stacked lines,
        // no row menu button and no menu.
        function test_a_plain_content_row_builds_no_stacked_part() {
            const found = [content];
            for (let i = 0; i < found.length; i++) for (const child of found[i].children || []) found.push(child);
            compare(found.filter(item => item instanceof IconButton || item instanceof Menu).length, 0, "a plain content row builds no row menu");
            compare([content.stacked, content.stackItem, content.menuButton], [false, null, null], "a plain content row builds no stacked lines");
        }

        // A stacked row's name stands level with a plain row's. Between
        // hairlines the row keeps the same room above and below its ink.
        function test_only_a_divided_stacked_row_leaves_a_plain_rows_line_data() {
            return [{ tag: "undivided", divided: false }, { tag: "divided", divided: true }];
        }
        function test_only_a_divided_stacked_row_leaves_a_plain_rows_line(data) {
            const make = more => createTemporaryQmlObject("import qs.Ui\nContentRow { width: 300; text: \"Backup\"; iconName: \"clock\"; " + more + " }", root);
            const plain = make(""), stacked = make("detail: \"Next Mon 09:00\"; divided: " + data.divided);
            tryVerify(() => stacked.headInkAbove > 0 && !stacked.settlePending, 1000);
            const nameTop = row => row.contentItem.children[1].children[0].mapToItem(row, 0, 0).y;
            compare(nameTop(stacked) === nameTop(plain), !data.divided, "the names stand at " + nameTop(stacked) + " and " + nameTop(plain));
            compare(Math.abs(stacked.inkAbove - stacked.inkBelow) <= 1, data.divided, "the room is " + stacked.inkAbove + " above and " + stacked.inkBelow + " below");
        }

        function test_a_row_stacked_while_hidden_lays_out_once_shown() {
            hider.visible = false;
            stackedHidden.status = "Done";
            stackedHidden.statusTone = "success";
            stackedHidden.detail = "Next Mon 09:00";
            tryVerify(() => stackedHidden.stacked && !stackedHidden.settlePending, 1000, "the hidden row took its stacked lines");
            hider.visible = true;
            const layout = row => JSON.stringify([row.topPadding, row.bottomPadding, row.height]);
            tryVerify(() => layout(stackedHidden) === layout(stackedShown), 1000,
                "the row lays out as one stacked while shown: " + layout(stackedHidden) + " against " + layout(stackedShown));
        }

        // A layer surface has no width until the compositor configures it, so
        // a row can be built with none and be widened on a later turn. It
        // then lays out as one built at that width.
        function test_a_stacked_row_built_without_width_lays_out_once_it_has_one_data() {
            return [
                { tag: "a detail of one word", row: { detail: "1.4.2-1" } },
                { tag: "a detail that wraps", row: { detail: "It needs another package first." } },
                { tag: "a status", row: { status: "Done", statusTone: "success" } },
                { tag: "an icon", row: { detail: "1.4.2-1", iconName: "clock" } },
                { tag: "a plate", row: { detail: "1.4.2-1", cursor: rowPlate } }
            ];
        }
        function test_a_stacked_row_built_without_width_lays_out_once_it_has_one(data) {
            const wide = createTemporaryObject(contentRowComponent, root, Object.assign({ width: 300 }, data.row));
            const late = createTemporaryObject(contentRowComponent, root, Object.assign({ width: 0 }, data.row));
            // The turn that measures the row runs before the width comes.
            tryVerify(() => !late.settlePending);
            late.width = 300;
            verify(renderedFrame(late));
            const layout = row => {
                const name = displayedTextItems(row).find(item => displayedText(item) === "Backup");
                return [name.mapToItem(row, 0, 0).y, row.stackItem.mapToItem(row, 0, 0).y, row.height];
            };
            const drawn = layout(late);
            verify(drawn[1] > drawn[0], "the stacked lines stand under the name: " + JSON.stringify(drawn));
            tryVerify(() => JSON.stringify(layout(late)) === JSON.stringify(layout(wide)), 1000,
                "the row lays out as one built wide: " + JSON.stringify(layout(late)) + " against " + JSON.stringify(layout(wide)));
        }

        // The name's line grows by a second line and shrinks again while the
        // row is shown; the row then lays out as one built that way.
        function test_a_stacked_row_measures_its_names_line_again_when_it_changes() {
            const row = createTemporaryObject(contentRowComponent, root, { width: 300, detail: "1.4.2-1", iconName: "clock" });
            const layout = item => JSON.stringify([item.titleCentre, item.stackItem.mapToItem(item, 0, 0).y, item.height, item.headInkAbove, item.headInkBelow]);
            for (const secondary of ["", "Every 10 minutes", ""]) {
                row.secondary = secondary;
                const built = createTemporaryObject(contentRowComponent, root, { width: 300, detail: "1.4.2-1", iconName: "clock", secondary: secondary });
                tryVerify(() => !row.settlePending && !built.settlePending && layout(row) === layout(built), 1000,
                    "with \"" + secondary + "\": " + layout(row) + " against " + layout(built));
            }
        }

        function test_a_stacked_rows_menu_and_controls_stand_on_its_names_line() {
            tryVerify(() => stackedSecondary.menuButton !== null && !stackedSecondary.settlePending, 1000, "the row built its menu and settled");
            const title = stackedSecondary.contentItem.children[1].children[0];
            const centre = item => item.mapToItem(stackedSecondary, 0, item.height / 2).y;
            fuzzyCompare(centre(stackedSecondary.menuButton), centre(title), 1, "the row menu centres on the name's line");
            fuzzyCompare(centre(secondarySwitch), centre(title), 1, "the trailing switch centres on the name's line");
        }

        function test_a_navigation_row_takes_the_click() {
            verify(showsHand(bare, bare.width / 2), "a navigation row shows the hand");
            mouseClick(bare);
            compare(rowClicks.count, 1);
        }

        function test_a_navigation_row_ends_in_its_chevron() {
            const items = trailingOf(accessorised);
            const chevron = items[items.length - 1];
            compare(chevron.name, "chevron-right");
            verify(chevron.visible, "the chevron shows");
            const chevronLeft = chevron.mapToItem(accessorised.contentItem, 0, 0).x;
            const accessoryRight = accessory.mapToItem(accessorised.contentItem, accessory.width, 0).x;
            compare(chevronLeft - accessoryRight, Theme.listItem.gap, "the chevron stands after the accessories");
            compare(chevron.mapToItem(accessorised.contentItem, chevron.width, 0).x, accessorised.contentItem.width, "the chevron ends the row");
        }

        function test_a_navigation_row_without_accessories_puts_no_gap_before_its_chevron() {
            const items = trailingOf(bare);
            const chevron = items[items.length - 1];
            verify(chevron.visible, "the chevron shows");
            compare(bare.contentItem.children[2].width, chevron.width, "the trailing items are the chevron alone");
        }
    }
}
