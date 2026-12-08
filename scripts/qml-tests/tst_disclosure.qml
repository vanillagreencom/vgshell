import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// Disclosure: it starts with its content hidden and adds no height for it;
// a click on its row, or Space on the focused row, shows the content under
// the row and turns the chevron up, and a second click hides it again; a
// click on a control among its trailing items reaches that control and
// toggles nothing. Links below the secondary line remain available with
// the details closed and have their own pointer and keyboard paths.
// A row that cannot expand draws no chevron, keeps no
// chevron room, and a click on it shows nothing. A row with `chevron`
// false draws none and keeps no room, and still toggles on a click or a
// key.
Item {
    id: root
    width: 400
    height: 400

    Item {
        id: listArea
        width: 300
        height: 300
        ListCursor { id: cursor }
    }

    Disclosure {
        id: disclosure
        parent: listArea
        cursor: cursor
        width: 300
        text: "System"
        secondary: "2 updates"
        iconName: "package"
        trailing: [
            Button { id: action; text: "Update"; size: "sm"; anchors.verticalCenter: parent.verticalCenter }
        ]
        secondaryActions: [
            RowAction { id: link; text: "Review"; size: "sm"; visible: false }
        ]
        Label { id: line; role: "code"; text: "linux 6.1 → 6.2" }
        DeviceList {
            id: nested
            width: parent.width
            visible: false
            rows: [{ key: "package", text: "Package", secondary: "Available" }]
        }
    }
    SignalSpy { id: actions; target: action; signalName: "clicked" }
    SignalSpy { id: links; target: link; signalName: "clicked" }

    UnitCase {
        name: "disclosure"
        when: windowShown

        // The row is the first child; the chevron is the last item its
        // trailing row holds.
        function row() { return disclosure.children[0]; }
        function chevron() {
            const items = row().contentItem.children[2].children;
            return items[items.length - 1];
        }

        function init() {
            UnitTheme.reset();
            disclosure.expanded = false;
            disclosure.expandable = true;
            disclosure.chevron = true;
            nested.visible = false;
            link.visible = false;
            cursor.disarm();
            mouseMove(root, 390, 390);
            actions.clear();
            links.clear();
        }

        function test_starts_hidden() {
            compare(disclosure.expanded, false);
            verify(!line.visible, "the content shows before a click");
            tryCompare(disclosure, "height", row().height);
            compare(chevron().name, "chevron-down");
        }

        function test_content_releases_the_header_plate_and_keeps_its_accent() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            disclosure.expanded = true;
            nested.visible = true;
            renderedFrame(disclosure);
            cursor.arm();
            mouseMove(row(), 20, 10);
            compare(cursor.hovered, row());
            mouseMove(line, 20, line.height / 2);
            compare(cursor.hovered, null, "plain content releases the header plate");
            compare(cursor.shown, false);
            compare(row().active, true);
            compare(row().lit, true);
            mouseMove(nested.rowAt(0), 20, 10);
            mouseMove(nested.rowAt(0), 22, 10);
            compare(nested.rowAt(0).cursor.hovered, nested.rowAt(0));
            compare(cursor.shown, false, "only the child row draws a plate");
            compare(row().active, true, "the header keeps its accent over a child row");
            mouseMove(row(), 22, 10);
            compare(cursor.hovered, row());
            compare(row().active, false);
            compare(nested.rowAt(0).cursor.hovered, null);
            mouseMove(root, 390, 390);
            compare(row().active, false);
            compare(row().lit, false);
        }

        function test_a_click_on_the_row_toggles_the_content() {
            mouseClick(row(), 20, row().height / 2);
            compare(disclosure.expanded, true);
            verify(line.visible, "the content is hidden after a click");
            tryCompare(disclosure, "height", row().height + line.height);
            compare(chevron().name, "chevron-up");
            verify(line.mapToItem(disclosure, 0, 0).y >= row().height, "the content sits over the row");
            mouseClick(row(), 20, row().height / 2);
            compare(disclosure.expanded, false);
            tryCompare(disclosure, "height", row().height);
        }

        function test_space_toggles_the_content() {
            row().forceActiveFocus();
            keyClick(Qt.Key_Space);
            compare(disclosure.expanded, true);
        }

        function test_return_enter_and_arrows_drive_the_disclosure() {
            compare(disclosure.focusItem, row());
            row().forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(disclosure.expanded, true);
            keyClick(Qt.Key_Left);
            compare(disclosure.expanded, false);
            keyClick(Qt.Key_Right);
            compare(disclosure.expanded, true);
            disclosure.expanded = false;
            keyClick(Qt.Key_Enter);
            compare(disclosure.expanded, true);
        }

        function test_a_row_that_cannot_expand_stays_closed() {
            disclosure.expandable = false;
            compare(chevron().visible, false, "a row that cannot expand draws its chevron");
            mouseClick(row(), 20, row().height / 2);
            compare(disclosure.expanded, false);
            verify(!line.visible, "a row that cannot expand shows its content");
        }

        function test_a_row_without_its_chevron_still_toggles() {
            disclosure.chevron = false;
            compare(chevron().visible, false, "a row with chevron false draws its chevron");
            // The row's trailing Row lays its children out at the next
            // polish (Qt positioners), so read the edge after it.
            verify(waitForPolish(row().Window.window), "the row lays out without its chevron");
            compare(action.mapToItem(row(), action.width, 0).x, row().width - row().rightPadding,
                "the trailing action ends on the row's content edge");
            mouseClick(row(), 20, row().height / 2);
            compare(disclosure.expanded, true);
            verify(line.visible, "the content is hidden after a click");
            row().forceActiveFocus();
            keyClick(Qt.Key_Space);
            compare(disclosure.expanded, false);
        }

        function test_non_expandable_trailing_item_ends_on_the_row_edge() {
            const closed = Qt.createQmlObject('import QtQuick\nimport qs.Ui\nDisclosure { width: 300; text: "Status"; expandable: false; trailing: [ Badge { text: "ready"; anchors.verticalCenter: parent.verticalCenter } ] }', root, "closedDisclosure");
            const open = Qt.createQmlObject('import QtQuick\nimport qs.Ui\nDisclosure { width: 300; text: "Status"; trailing: [ Badge { text: "ready"; anchors.verticalCenter: parent.verticalCenter } ] }', root, "openDisclosure");
            const closedRow = closed.children[0];
            const openRow = open.children[0];
            const closedBadge = closedRow.contentItem.children[2].children[0];
            const openChevron = openRow.contentItem.children[2].children[1];
            compare(closedBadge.mapToItem(closedRow, closedBadge.width, 0).x, closedRow.width - closedRow.rightPadding);
            compare(openChevron.mapToItem(openRow, openChevron.width, 0).x, openRow.width - openRow.rightPadding);
            closed.destroy();
            open.destroy();
        }

        function test_list_item_ignores_a_hidden_trailing_button() {
            const item = Qt.createQmlObject('import QtQuick\nimport qs.Ui\nContentRow { width: 300; text: "Status"; trailing: [ Badge { text: "ready"; anchors.verticalCenter: parent.verticalCenter }, Button { text: "Hidden"; visible: false; anchors.verticalCenter: parent.verticalCenter } ] }', root, "hiddenButtonRow");
            const badge = item.contentItem.children[2].children[0];
            compare(badge.mapToItem(item, badge.width, 0).x, item.width - item.rightPadding);
            item.destroy();
        }

        function test_a_trailing_control_takes_its_own_click() {
            mouseClick(action);
            compare(actions.count, 1);
            compare(disclosure.expanded, false);
        }

        function test_secondary_link_draws_under_the_text_and_acts_with_details_closed() {
            const header = row();
            const restingHeight = header.height;
            link.visible = true;
            verify(renderedFrame(disclosure));
            verify(header.height > restingHeight, "the link has space in the header");
            compare(disclosure.height, header.height);
            const secondaryLine = header.contentItem.children[1].children.find(child => child.role === "itemHint");
            compare(link.mapToItem(header, 0, 0).x, header.textStart);
            verify(link.mapToItem(secondaryLine, 0, 0).y >= secondaryLine.height, "the link is below the secondary line");
            link.nextItemInFocusChain(false).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            verify(link.activeFocus, "Tab reaches the link in the header");
            keyClick(Qt.Key_Return);
            compare(links.count, 1);
            compare(disclosure.expanded, false);
            mouseClick(link);
            compare(links.count, 2);
            compare(disclosure.expanded, false);
        }
    }
}
