import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// MessageRow's reply-card inputs (VGS-2339): its avatar and text stand
// `messageRow.paddingX` and `messageRow.paddingY`, 8 each, in from every
// edge, marked or not; `bodyLines`
// cuts the body at that many lines and `bodyTruncated` says so, and only a
// cut body shows `cutHint`, in the text column under the body;
// `bodyComponent` draws its item in the body's place; `marked` stands the
// row on `messageRow.mark` over its whole box and moves no text; a source
// link ends the buttons' line while it fits there `stack.page` clear of
// them, goes under them when it does not, and answers its own keys. An
// action with `iconName` draws as an IconButton, muted at rest and lit for
// the pointer and the keyboard focus, and `places` puts one icon per place
// at the end of the sender's line.
// Expected values are worked by hand from the defaults in Tokens.js: a
// 24 px avatar and a 12 px group gap.
Item {
    id: scene
    width: 640
    height: 700

    MessageRow {
        id: row
        width: 300
        sender: "Jarvis"
        timeText: "just now"
        avatarIcon: "vgs-letter-j"
        bodyText: "A short answer."
        cutHint: "Click to read the full answer"
    }
    MessageRow {
        id: slotted
        y: 300
        width: 300
        sender: "Jarvis"
        avatarIcon: "vgs-letter-j"
        bodyComponent: Component { Rectangle { objectName: "slotItem"; width: parent ? parent.width : 0; height: 40 } }
    }

    MessageRow {
        id: asked
        y: 440
        width: 600
        sender: "Jarvis"
        title: "Choose the voice for tomorrow's briefing"
        linkText: "Slack thread"
        actions: [{ id: "reply", label: "Reply" }, { id: "done", label: "Done" }, { id: "later", label: "Later" }]
    }
    SignalSpy { id: sourceSpy; target: asked; signalName: "sourceActivated" }
    MessageRow {
        id: iconed
        y: 580
        width: 600
        sender: "Jarvis"
        title: "Choose the cover"
        places: [{ iconName: "vgs-slack", label: "Open in Slack" }, { iconName: "vgs-linear", label: "Open in Linear" }]
        actions: [{ id: "reply", iconName: "reply", label: "Reply", tooltip: "Send your answer." },
            { id: "later", iconName: "clock", label: "Snooze", tooltip: "Hide this question." }]
    }
    SignalSpy { id: placeSpy; target: iconed; signalName: "placeActivated" }

    UnitCase {
        name: "message_row"
        when: windowShown

        function init() {
            UnitTheme.reset();
            row.bodyLines = 0;
            row.marked = false;
            row.bodyText = "A short answer.";
            asked.width = 600;
            sourceSpy.clear();
            placeSpy.clear();
            // Resetting a long body leaves the content Column's layout pending.
            // https://doc.qt.io/qt-6/qml-qttest-testcase.html#waitForPolish-method
            verify(waitForPolish(scene.Window.window));
        }

        function allChildren(item) {
            let found = [];
            for (const child of item.children) found = found.concat([child], allChildren(child));
            return found;
        }
        function labelOf(item, text) {
            return displayedTextItems(item).find(child => displayedText(child) === text);
        }
        function plateOf(item) {
            return item.children.find(child => child.color !== undefined && child.anchors !== undefined && child.anchors.fill === item);
        }

        function test_the_avatar_and_text_stand_in_from_each_side() {
            const avatar = allChildren(row).find(child => child.people !== undefined);
            compare(avatar.x, 8);
            const body = labelOf(row, "A short answer.");
            compare(body.mapToItem(row, 0, 0).x, 8 + 24 + 12);
            compare(body.mapToItem(row, 0, 0).x + body.width, 300 - 8);
        }

        function test_the_avatar_and_text_stand_in_from_top_and_bottom() {
            const avatar = allChildren(row).find(child => child.people !== undefined);
            const body = labelOf(row, "A short answer.");
            compare(avatar.y, 8);
            compare(row.height - body.mapToItem(row, 0, body.height).y, 8, "the body ends paddingY above the row's bottom");
            compare(UnitTheme.override({ messageRow: { paddingY: 12 } }), "ok");
            compare(avatar.y, 12, "the top padding is the messageRow token's");
            compare(row.height - body.mapToItem(row, 0, body.height).y, 12, "the bottom padding is the messageRow token's");
        }

        function test_a_cut_body_says_so_under_it() {
            row.bodyText = Array(40).fill("word").join(" ");
            row.bodyLines = 2;
            tryCompare(row, "bodyTruncated", true);
            const body = displayedTextItems(row).find(child => displayedText(child) === row.bodyText);
            compare(body.lineCount, 2);
            const hint = labelOf(row, "Click to read the full answer");
            verify(hint !== undefined, "the cut body shows its hint");
            compare(hint.mapToItem(row, 0, 0).x, body.mapToItem(row, 0, 0).x, "the hint stands in the body's column");
            // The column lays out the newly shown hint on its next polish.
            tryVerify(() => hint.mapToItem(row, 0, 0).y >= body.mapToItem(row, 0, body.height).y, 1000, "the hint stands under the body");
        }

        function test_a_whole_body_shows_no_hint() {
            row.bodyLines = 4;
            compare(row.bodyTruncated, false);
            compare(labelOf(row, "Click to read the full answer"), undefined);
            row.bodyLines = 0;
            row.bodyText = Array(40).fill("word").join(" ");
            compare(row.bodyTruncated, false, "no cap keeps every line");
        }

        function test_a_body_component_draws_in_the_bodys_place() {
            const item = allChildren(slotted).find(child => child.objectName === "slotItem");
            verify(item !== undefined, "the row builds its body item");
            compare(item.mapToItem(slotted, 0, 0).x, 8 + 24 + 12);
            verify(slotted.implicitHeight >= 40, "the row's height holds its body item");
        }

        function test_a_mark_covers_the_row_and_moves_no_text() {
            const body = labelOf(row, "A short answer.");
            const before = body.mapToItem(row, 0, 0);
            const plate = plateOf(row);
            compare(plate.visible, false, "an unmarked row draws no plate");
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            row.marked = true;
            tryCompare(plate, "opacity", 1);
            compare(String(plate.color), String(Qt.color(Theme.listItem.selected)));
            compare([plate.x, plate.y, plate.width, plate.height], [0, 0, row.width, row.height], "the plate is the row's whole box");
            const after = body.mapToItem(row, 0, 0);
            compare([after.x, after.y], [before.x, before.y], "the mark moves no text");
            row.marked = false;
            tryCompare(plate, "opacity", 0);
        }

        function placeIcons(item) {
            return allChildren(item).filter(child => child instanceof IconButton && child.actionData === undefined);
        }

        function test_icon_actions_draw_icon_buttons_named_by_their_labels() {
            const icons = [0, 1].map(index => iconed.actionAt(index));
            verify(icons.every(button => button instanceof IconButton), "an entry with iconName draws an IconButton");
            compare(icons.map(button => button.label), ["Reply", "Snooze"]);
            compare(icons.map(button => button.tooltip), ["Send your answer.", "Hide this question."]);
            compare(icons.map(button => button.Accessible.description), ["Send your answer.", "Hide this question."]);
            compare(icons[1].mapToItem(iconed, 0, 0).x - icons[0].mapToItem(iconed, icons[0].width, 0).x, Theme.stack.inline,
                "icons alone stand stack.inline apart");
            const text = asked.actionAt(0);
            verify(!(text instanceof IconButton) && text.text === "Reply", "an entry without iconName keeps its text button");
            asked.linkControl.forceActiveFocus(Qt.TabFocusReason);
            // The places stand on the first line, over the actions.
            for (const control of placeIcons(iconed).concat(icons)) {
                keyClick(Qt.Key_Tab);
                verify(control.activeFocus, "Tab reaches " + control.label + " in order");
            }
        }

        function test_icon_actions_rest_muted_and_light_for_pointer_and_focus() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const button = iconed.actionAt(0);
            const glyph = button.contentItem;
            const rest = () => {
                mouseMove(scene, 1, 1);
                scene.forceActiveFocus();
                tryVerify(() => Qt.colorEqual(glyph.color, Theme.color.textMuted), 1000, "the icon rests muted");
            };
            verify(!Qt.colorEqual(button.activeColor, Theme.color.textMuted), "the lit colour differs from the rest colour");
            rest();
            mouseMove(button, button.width / 2, button.height / 2);
            tryVerify(() => Qt.colorEqual(glyph.color, button.activeColor), 1000, "the pointer lights the icon");
            rest();
            button.forceActiveFocus(Qt.TabFocusReason);
            tryVerify(() => Qt.colorEqual(glyph.color, button.activeColor), 1000, "the keyboard focus lights the icon");
            rest();
        }

        function test_each_place_has_an_icon_at_the_end_of_the_first_line() {
            const icons = placeIcons(iconed);
            compare(icons.map(icon => [icon.iconName, icon.label, icon.tooltip]), [["vgs-slack", "Open in Slack", "Open in Slack"], ["vgs-linear", "Open in Linear", "Open in Linear"]]);
            compare(placeIcons(asked).length, 0, "a row with no places draws no icon");
            const last = icons[1].mapToItem(iconed, 0, 0);
            compare(last.x + icons[1].width, iconed.width - iconed.paddingX, "the last icon ends at the text's end edge");
            compare(last.x - icons[0].mapToItem(iconed, icons[0].width, 0).x, Theme.stack.inline);
            verify(last.y + icons[1].height <= iconed.actionAt(0).mapToItem(iconed, 0, 0).y, "they stand over the actions");
            for (const index of [0, 1]) {
                icons[index].forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
                compare(placeSpy.signalArguments[index][0], index, "each icon names its own place");
            }
        }

        function buttonsBottom(item) {
            let bottom = 0;
            for (let i = 0; i < item.actions.length; i++) {
                const button = item.actionAt(i);
                bottom = Math.max(bottom, button.mapToItem(item, 0, button.height).y);
            }
            return bottom;
        }

        function test_the_source_link_ends_the_buttons_line_while_it_fits() {
            const link = asked.linkControl;
            const last = asked.actionAt(asked.actions.length - 1);
            const at = link.mapToItem(asked, 0, 0);
            const lastAt = last.mapToItem(asked, 0, 0);
            compare(at.x + link.width, asked.width - asked.paddingX, "the link ends at the text's end edge");
            verify(at.x >= lastAt.x + last.width + Theme.stack.page, "the link stands stack.page clear of the last button");
            fuzzyCompare(at.y + link.height / 2, lastAt.y + last.height / 2, 1, "the link centres on the buttons' line");
            verify(asked.height - Math.max(buttonsBottom(asked), at.y + link.height) >= asked.paddingY - 0.5, "the row holds the line and its padding");
        }

        function test_the_source_link_goes_under_the_buttons_when_the_line_is_full() {
            asked.width = 260;
            verify(waitForPolish(scene.Window.window));
            const link = asked.linkControl;
            const first = asked.actionAt(0);
            tryVerify(() => link.mapToItem(asked, 0, 0).y >= buttonsBottom(asked) + Theme.row.lineGap - 0.5, 1000, "the link stands under the buttons");
            compare(link.mapToItem(asked, 0, 0).x, first.mapToItem(asked, 0, 0).x, "the link starts at the buttons' start edge");
            verify(asked.height - link.mapToItem(asked, 0, link.height).y >= asked.paddingY - 0.5, "the row holds the link and its padding");
        }

        function test_the_source_link_answers_its_own_keys() {
            asked.linkControl.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(sourceSpy.count, 1, "Return on the link opens the source");
            asked.actionAt(0).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(sourceSpy.count, 1, "a button answers without opening the source");
        }
    }
}
