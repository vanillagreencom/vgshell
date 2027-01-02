import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Ui
import qs.Unit

// FormRow: the label stands at the left edge and the control at the right.
// A control that takes the row's allocation shares one column, up to
// `field.maxWidth` wide, with every other row; one that takes less ends on
// the same edge and leaves the label the rest. The row
// box is `row.height` tall unless its control is taller; the label sits by
// capital height and the control by its box; beside a control that wraps
// into lines, a RowActions, a one-line label sits on
// the first line, where it sits in a one-line row, and that line's
// actions sit where a one-line row's do, while beside a control that is
// one taller box it centres on the box; a message draws as hint text
// under the label, wrapped to the label's room, in its tone's colour, and the two stand centred on the row as one
// block beside the centred control; an action draws on
// the message's line, at the end of its room, the message wrapping before
// it, only while the row has a message and the action shows, at the
// message's height so it moves no row below it, and goes on a
// line of its own under the message where it would leave the message less
// than `field.labelWidth`; without a label
// column the control takes the full width at its own height; the smoke's
// `fieldRow` hook names the row. A row with a message is followed by a group
// space, `stack.group`, before the next item of its column that is no
// key/value row, unless it is the last; the rows of the first column sit
// 0 apart, so each with a message there grows by
// the group space under its message. A page reference in the message or in
// the info dialog's text asks for its page and tab through
// `warningPageActivated` or `infoPageActivated`. Help belongs to the
// dotted label, with an independent focus target and no hover tooltip.

Item {
    id: root
    width: 480
    height: 1300

    // A Flow, which no key/value row stands in by ink, so each row's box
    // starts at the row's top: rows of a Column stand `stack.page` apart
    // by ink (FormRow `inkTop`), which tst_settingfield.qml reads.
    Flow {
        width: 420
        FormRow { id: plain; width: parent.width; label: "Clock"; Switch { id: toggle; size: "sm" } }
        FormRow { id: filled; width: parent.width; label: "Format"; Select { id: choice; width: parent.width; model: ["HH:mm", "hh:mm ap"] } }
        FormRow { id: tall; width: parent.width; label: "Preview"; Rectangle { id: block; width: 40; height: Theme.row.height + 24; color: "transparent" } }
        FormRow { id: warned; width: parent.width; label: "Speed"; warning: "Overridden"; Slider { id: speed; width: parent.width; from: 0; to: 1; value: 0.5 } }
        FormRow { id: wrapped; width: parent.width; label: "Scroll"; warning: "A message too long for one line of the row wraps in the room its label has and never runs under the control"; Switch { id: wrappedToggle; size: "sm" } }
        FormRow { id: bare; width: parent.width; label: "Hidden"; labelColumn: false; Rectangle { id: thin; width: parent.width; height: 8; color: "transparent" } }
        FormRow { id: bareWarned; width: parent.width; labelColumn: false; warning: "Refused"; Rectangle { id: thinWarned; width: parent.width; height: 8; color: "transparent" } }
        FormRow { id: acted; width: 700; label: "Speed"; warning: "Set elsewhere"; action: Rectangle { id: undo; width: 90; height: 30; color: "transparent" } Switch { id: actedToggle; size: "sm" } }
        FormRow { id: actedQuiet; width: parent.width; label: "Speed"; action: Rectangle { id: quietUndo; width: 90; height: 30; color: "transparent" } Switch { size: "sm" } }
        FormRow { id: cramped; width: Theme.field.labelWidth + Theme.stack.inline + crampedUndo.width + Theme.field.labelGap + crampedToggle.width - 1; label: "Speed"; warning: "Set elsewhere"; action: Rectangle { id: crampedUndo; width: 110; height: 30; color: "transparent" } Switch { id: crampedToggle; size: "sm" } }
        FormRow { id: roomy; width: cramped.width + 1; label: "Speed"; warning: "Set elsewhere"; action: Rectangle { id: roomyUndo; width: 110; height: 30; color: "transparent" } Switch { id: roomyToggle; size: "sm" } }
        Badge { id: chip; text: "Chip" }
    }

    Column {
        id: spaced
        y: 640
        width: 420
        spacing: Theme.stack.row
        // Rows with no label column are no key/value rows, so they keep the
        // column's spacing and a message's group space.
        FormRow { id: warnedFirst; width: parent.width; labelColumn: false; warning: "Overridden"; Rectangle { width: 40; height: Theme.row.height; color: "transparent" } }
        FormRow { id: afterWarning; width: parent.width; labelColumn: false; Rectangle { width: 40; height: Theme.row.height; color: "transparent" } }
        FormRow { id: plainNext; width: parent.width; labelColumn: false; Rectangle { width: 40; height: Theme.row.height; color: "transparent" } }
        FormRow { id: warnedLast; width: parent.width; labelColumn: false; warning: "Overridden"; Rectangle { width: 40; height: Theme.row.height; color: "transparent" } }
    }

    FormRow {
        id: explainedLabel
        y: 860
        width: 420
        label: "Shortcut"
        labelTooltip: "Change its keyboard shortcut."
        info: "See [its settings](page:acme.keys/Settings)."
        Label { role: "value"; text: "Available" }
    }

    // Room for two of the three actions.
    FormRow {
        id: lined
        y: 900
        width: 420
        label: "Actions"
        info: "Each opens a screen."
        RowActions {
            id: steps
            width: stepOne.width + Theme.rowAction.gap + stepTwo.width
            RowAction { id: stepOne; text: "Install" }
            RowAction { id: stepTwo; text: "Update" }
            RowAction { id: stepThree; text: "Remove" }
        }
    }
    FormRow {
        id: single
        y: 1000
        width: 420
        label: "Manage"
        info: "Each opens a screen."
        RowActions {
            RowAction { id: lone; text: "Install" }
            RowAction { text: "Update" }
        }
    }

    FormRow {
        id: paged
        y: 1540
        width: 420
        label: "Voice"
        warning: "Set it up on the [Voice page](page:acme.voice/Details)."
        info: "Keys are on the [Models page](page:acme.models/Keys)."
        Switch { size: "sm" }
    }
    SignalSpy { id: warningPages; target: paged; signalName: "warningPageActivated" }
    SignalSpy { id: infoPages; target: paged; signalName: "infoPageActivated" }

    UnitCase {
        name: "formrow"
        when: windowShown

        function labelOf(row) { return semanticLabelItems(row, true)[0]; }
        function messageOf(row) { return displayedTextItems(row, true).find(child => child.role === "hint"); }
        function xIn(item, row) { return item.mapToItem(row, 0, 0).x; }
        function centreIn(item, row) { return item.mapToItem(row, 0, item.height / 2).y; }
        function typesUnder(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children) found.push(child);
            return found.map(child => String(child).split("_QMLTYPE_")[0]);
        }

        function init() { UnitTheme.reset(); }

        // The room a row with a message takes under it in the first
        // column, whose spacing is 0.
        function room() { return Theme.stack.group; }
        // Where the row's message starts: right under the label's lines.
        function messageTop(row) { return labelOf(row).y + labelOf(row).height; }
        // The label and the message are one block, whose drawn lines leave
        // the same room above and below in the row box.
        function blockIsCentred(row) {
            const label = labelOf(row), message = messageOf(row);
            const above = label.y + row.fontAbove(label.labelItem);
            const below = row.boxHeight - (message.y + message.height - row.fontBelow(message.labelItem));
            fuzzyCompare(above, below, 1.5, "the label and its message leave the row's centre");
        }
        function rightIn(item, row) { return xIn(item, row) + item.width; }
        function messageBottom(row, item) {
            const message = messageOf(row);
            return message.mapToItem(item, 0, message.height).y;
        }

        function test_a_save_refusal_leaves_no_room_after_success() {
            const sourced = createTemporaryQmlObject(
                "import QtQuick; import qs.Ui; ValueSourceRow { width: 420; label: 'Speed'; source: 'user'; themeOffered: true; themeValue: 3; userValue: 4; Switch { size: 'sm' } }", root);
            const hinted = createTemporaryQmlObject(
                "import QtQuick; import qs.Ui; FormRow { width: 420; label: 'Speed'; warning: 'The theme sets 3. Use theme value'; warningLink: ['Use theme value']; Switch { size: 'sm' } }", root);
            const geometry = row => {
                const label = labelOf(row).labelItem;
                const message = row.messageItem;
                return [row.height, row.boxHeight, label.mapToItem(row, 0, label.baselineOffset).y,
                    message.visible ? message.labelItem.mapToItem(row, 0, message.labelItem.baselineOffset).y : null];
            };
            for (const row of [plain, sourced]) {
                verify(renderedFrame(row));
                const before = geometry(row);
                const original = row.warning;
                compare(original, row === plain ? "" : "The theme sets 3. Use theme value");
                if (row === plain) {
                    compare(row.height, Theme.row.height);
                    compare(labelOf(row).y, labelOf(row).topForCapCenter(Theme.row.height));
                    verify(!row.messageItem.visible);
                } else {
                    verify(renderedFrame(hinted));
                    verify(row.messageItem.visible);
                    compare(before, geometry(hinted), "the source hint fits the original message slot");
                }
                let opened = 0;
                row.refusalActivated.connect(() => opened++);
                row.refusal = Reply.saveRefusal("fixture", "refused: user-config=malformed path=/fixture");
                verify(renderedFrame(row));
                verify(row.height > before[0], "the refusal takes room while it is visible");
                verify(row.warning.includes(Reply.settingsFile.message));
                verify(row.messageItem.links.some(link => link.words === "Open settings file"));
                row.messageItem.activated("Open settings file");
                compare(opened, 1);
                if (row === sourced) {
                    verify(row.warning.includes(original));
                    verify(row.messageItem.links.some(link => link.words === "Use theme value"));
                    let usedTheme = 0;
                    row.useThemeValue.connect(() => usedTheme++);
                    row.messageItem.activated("Use theme value");
                    compare(usedTheme, 1);
                }
                row.refusal = null;
                verify(renderedFrame(row));
                compare(row.warning, original);
                compare(geometry(row), before, "clearing a refusal restores the row's height and baselines");
            }
        }

        function test_label_help_is_one_independent_target() {
            const help = labelOf(explainedLabel);
            verify(help instanceof InfoButton);
            compare(help.info, explainedLabel.labelTooltip + "\n" + explainedLabel.info);
            compare(help.activeFocusOnTab, true);
            help.forceActiveFocus(Qt.TabFocusReason);
            compare(help.visualFocus, true);
            compare(help.helpMark, true, "a setting's help is marked");
            explainedLabel.marksHelp = false;
            compare([help.helpMark, help.dottedUnderline, help.underlineAtRest], [false, false, false], "a fact's help is not");
            compare(help.activeFocusOnTab, true, "it still opens");
            explainedLabel.marksHelp = true;
        }

        // A row whose help goes keeps its plain label: no dots, no Tab stop
        // and nothing to open.
        function test_only_a_label_with_help_is_dotted_and_opens_data() {
            return [
                { tag: "with help", info: "A condition for this setting.", dotted: true },
                { tag: "without help", info: "", dotted: false }
            ];
        }
        function test_only_a_label_with_help_is_dotted_and_opens(data) {
            const row = createTemporaryQmlObject("import qs.Ui; FormRow { y: 860; width: 420; label: 'Sensitivity'; info: 'Help that goes.'; Switch { size: 'sm' } }", root);
            const help = labelOf(row);
            tryVerify(() => help.underlined.length > 0, 1000, "the label starts with its dots");
            row.info = data.info;
            tryCompare(help.underlined, "length", data.dotted ? 1 : 0, 1000, "the dotted underline");
            compare(help.activeFocusOnTab, data.dotted, "the Tab stop");
            mouseClick(help, Theme.space.xs, help.height / 2);
            compare(help.infoOpen, data.dotted, "a click opens the help");
        }

        function test_the_label_stands_left_and_the_control_right() {
            for (const row of [plain, filled])
                compare(row.height, Theme.row.height);
            compare(xIn(labelOf(plain), plain), 0);
            compare(rightIn(toggle, plain), plain.width, "a switch ends on the row's right edge");
            compare(xIn(toggle, plain), plain.valueX);
            compare(labelOf(plain).width, plain.width - toggle.width - Theme.field.labelGap, "the label takes the rest");
            compare(rightIn(choice, filled), filled.width, "a list ends on the same edge");
            compare(choice.width, Math.min(Theme.field.maxWidth, filled.width - Theme.field.labelWidth - Theme.field.labelGap));
            compare(labelOf(filled).width, filled.width - choice.width - Theme.field.labelGap);
            compare(labelOf(plain).y, labelOf(plain).topForCapCenter(plain.height), "the label sits by capital height");
            fuzzyCompare(centreIn(toggle, plain), plain.height / 2, 1);
            verify(!messageOf(plain).visible, "a row without a message draws one");
        }

        // A reading is the row's own text: it ends on the controls' edge,
        // whatever width its caller gives it, and starts under its label
        // while the row is too narrow for both.
        function test_a_reading_ends_on_the_controls_edge() {
            const row = createTemporaryQmlObject("import QtQuick; import qs.Ui; FormRow { width: 420; label: 'Owner'; Label { role: 'value'; width: parent.width; text: 'You' } }", root);
            const reading = displayedTextItems(row).find(item => item.role === "value");
            compare(rightIn(reading, row), row.width);
            compare(reading.horizontalAlignment, Text.AlignRight);
            row.width = Theme.field.labelWidth + Theme.field.labelGap + Theme.field.minWidth - 1;
            compare(reading.horizontalAlignment, Text.AlignLeft);
            compare(xIn(reading, row), 0);
            verify(reading.mapToItem(row, 0, 0).y >= labelOf(row).height, "the reading goes under its label");
        }

        function test_a_taller_control_grows_the_row() {
            compare(tall.height, block.height);
            compare(block.mapToItem(tall, 0, 0).y, 0);
        }

        // A one-box control keeps the label and the info button on the
        // centre of its box.
        function test_a_taller_box_keeps_the_label_on_its_centre() {
            verify(tall.height > Theme.row.height, "the control is no taller than a row");
            compare(labelOf(tall).y, labelOf(tall).topForCapCenter(tall.height));
        }

        function test_a_wrapped_control_keeps_the_row_pitch_and_the_label_on_its_first_line() {
            compare(rightIn(steps, lined), lined.width, "the actions end on the row's right edge");
            verify(Theme.stack.row > 0, "the rows of a page stand no gap apart, so a dropped line gap reads alike");
            compare(lined.height, 2 * Theme.row.height + Theme.stack.row);
            compare(single.height, Theme.row.height);
            const firstLine = stepOne.mapToItem(lined, 0, stepOne.height / 2).y;
            fuzzyCompare(firstLine, Theme.row.height / 2, 0.5, "the first line leaves a row's centre");
            compare(stepOne.mapToItem(lined, 0, 0).y, lone.mapToItem(single, 0, 0).y, "the first line leaves a one-line row's place");
            compare(stepThree.mapToItem(lined, 0, 0).y - stepOne.mapToItem(lined, 0, 0).y, Theme.row.height + Theme.stack.row, "the lines leave the pitch of a page's rows");
            // A RowAction's box centres on its text's capital centre.
            fuzzyCompare(labelOf(lined).y + labelOf(lined).capCentre, firstLine, 1, "the label's capitals leave the first line's");
            compare(labelOf(lined).y, labelOf(single).y, "the label leaves a one-line row's place");
            verify(labelOf(lined).height > 0, "the row draws no help label");
            compare(labelOf(lined).y, labelOf(single).y, "the help label leaves a one-line row's place");
            compare(lined.inkBelow, lined.height - stepThree.mapToItem(lined, 0, stepThree.height).y + stepThree.inkBelow);
            compare(lined.inkAbove, Math.min(labelOf(lined).y + labelOf(lined).inkAbove, stepOne.mapToItem(lined, 0, 0).y + stepOne.inkAbove));
        }

        function test_a_message_sits_under_the_label() {
            const message = messageOf(warned);
            verify(message.visible, "the row draws no message");
            compare(message.role, "hint");
            compare(xIn(message, warned), 0);
            compare(message.width, labelOf(warned).width, "the message has the label's room");
            compare(message.y, messageTop(warned));
            verify(message.height > 0);
            blockIsCentred(warned);
            fuzzyCompare(centreIn(speed, warned), warned.boxHeight / 2, 1, "the control leaves the row's centre");
            compare(warned.implicitHeight, warned.boxHeight + room(), "the row ends with its box");
            compare(warned.height, warned.implicitHeight);
            compare(typesUnder(chip)[0], "Badge", "the reader names no chip");
            verify(typesUnder(warned).indexOf("Badge") === -1, "the row draws a chip");
        }
        function test_a_message_takes_no_room_from_the_control() {
            const placed = () => [xIn(speed, warned), speed.width];
            const withMessage = placed();
            compare(withMessage, [xIn(choice, filled), choice.width], "a message moves the control off a plain row's column");
            warned.warning = "";
            compare(warned.height, Theme.row.height);
            compare(labelOf(warned).y, labelOf(warned).topForCapCenter(Theme.row.height));
            verify(!messageOf(warned).visible, "an empty message still draws");
            compare(placed(), withMessage);
            warned.warning = "Overridden";
        }

        function test_an_action_sits_on_the_message_line_at_its_end() {
            const message = messageOf(acted);
            verify(undo.height > message.height, "the action is no taller than the message");
            compare(rightIn(undo, acted), labelOf(acted).width, "the action ends with the message's room");
            compare(message.width, labelOf(acted).width - undo.width - Theme.stack.inline, "the message runs up to the action");
            compare(message.y, messageTop(acted));
            compare(acted.height, acted.boxHeight + room());
            fuzzyCompare(centreIn(message, acted), centreIn(undo, acted), 1, "the message leaves the action's line");
            fuzzyCompare(centreIn(actedToggle, acted), acted.boxHeight / 2, 1, "the control leaves the row box's centre");
        }

        // The message's room in `cramped` is one pixel short of
        // `field.labelWidth` beside the action; `roomy` has that pixel.
        function test_an_action_with_no_room_beside_the_message_goes_under_it() {
            const message = messageOf(cramped);
            compare(message.width, labelOf(cramped).width, "the message gives room to an action that left its line");
            compare(message.y, messageTop(cramped));
            compare(xIn(crampedUndo, cramped), 0, "the action leaves the message's start");
            compare(crampedUndo.mapToItem(cramped, 0, 0).y, message.y + message.height + Theme.field.gap, "the action is not the field gap under the message");
            verify(crampedUndo.mapToItem(cramped, 0, crampedUndo.height).y <= cramped.boxHeight);
            const beside = messageOf(roomy);
            compare(beside.width, Theme.field.labelWidth, "one more pixel keeps the action beside the message");
            compare(rightIn(roomyUndo, roomy), labelOf(roomy).width);
            compare(beside.y, messageTop(roomy));
        }

        function test_a_hidden_action_takes_no_room() {
            const message = messageOf(acted);
            undo.visible = false;
            compare(message.width, labelOf(acted).width);
            undo.visible = true;
            compare(message.width, labelOf(acted).width - undo.width - Theme.stack.inline);
        }

        // An action taller than the message, such as a RowAction in the
        // shell's font beside a hint, keeps the message's height, so
        // showing or hiding it moves no row below and no heading spaced
        // from the row's ink.
        function test_an_action_keeps_the_rows_height() {
            const message = messageOf(acted);
            verify(undo.visible && undo.height > message.height, "the action is no taller than the message");
            const shown = [acted.height, acted.inkBelow, message.y];
            undo.visible = false;
            compare([acted.height, acted.inkBelow, message.y], shown, "hiding the action moves the row's end, its ink or its message");
            undo.visible = true;
        }

        function test_a_row_without_a_message_draws_no_action() {
            verify(!quietUndo.visible, "an action draws with no message");
            compare(actedQuiet.height, Theme.row.height);
            actedQuiet.warning = "Set elsewhere";
            verify(quietUndo.visible, "the action stays hidden beside a message");
            actedQuiet.warning = "";
        }

        function test_a_long_message_wraps_in_the_labels_room() {
            const message = messageOf(wrapped);
            verify(message.lineCount > 1, "the message stays on one line");
            compare(message.width, wrapped.width - wrappedToggle.width - Theme.field.labelGap);
            verify(message.height > messageOf(warned).height);
            compare(message.y, messageTop(wrapped));
            blockIsCentred(wrapped);
            fuzzyCompare(centreIn(wrappedToggle, wrapped), wrapped.boxHeight / 2, 1);
        }

        // Too narrow for the least label beside the least control, the
        // control goes under the label from the left edge, and the message
        // under the control.
        function test_a_narrow_row_puts_the_control_under_the_label() {
            const row = createTemporaryQmlObject("import qs.Ui; FormRow { label: 'Speed'; warning: 'Overridden'; TextField { objectName: 'input' } }", root);
            const input = findChild(row, "input");
            const least = Theme.field.labelWidth + Theme.field.labelGap + Theme.field.minWidth;
            row.width = least;
            compare([row.stacked, xIn(input, row), input.width], [false, least - Theme.field.minWidth, Theme.field.minWidth]);
            row.width = least - 1;
            compare([row.stacked, xIn(input, row), input.width], [true, 0, Theme.field.maxWidth]);
            compare(input.mapToItem(row, 0, 0).y, labelOf(row).height + Theme.field.gap);
            const message = messageOf(row);
            compare(message.y, Math.ceil(input.mapToItem(row, 0, input.height).y - Theme.inkBelow(input)) + Theme.field.gap);
            compare(row.boxHeight, input.mapToItem(row, 0, input.height).y);
            compare(row.height, message.y + message.height);
        }

        // expected-log: FormRow: no warningTone named "loud" -- the test names an unknown tone on purpose
        function test_a_message_draws_in_its_tone() {
            const message = messageOf(warned);
            const tones = [["warning", Theme.color.warning], ["danger", Theme.color.danger], ["muted", Theme.text.hint.color], ["loud", Theme.color.warning]];
            for (const [tone, colour] of tones) {
                warned.warningTone = tone;
                verify(Qt.colorEqual(message.color, colour), "tone " + tone + " draws " + message.color);
            }
            verify(!Qt.colorEqual(Theme.color.warning, Theme.color.danger) && !Qt.colorEqual(Theme.color.warning, Theme.text.hint.color), "the tones share a colour");
            warned.warningTone = "warning";
        }

        function test_without_a_label_column_the_control_takes_the_row() {
            verify(!labelOf(bare).visible, "the label draws without its column");
            compare(bare.valueX, 0);
            compare(xIn(thin, bare), 0);
            compare(thin.width, Math.min(bare.width, Theme.control.maxWidth));
            compare(bare.height, thin.height);
            const message = messageOf(bareWarned);
            compare(thinWarned.mapToItem(bareWarned, 0, 0).y, 0);
            compare(xIn(message, bareWarned), 0);
            compare(message.y, thinWarned.height + Theme.field.gap);
            compare(bareWarned.height, thinWarned.height + Theme.field.gap + message.height + room());
        }

        function test_a_theme_moves_the_columns() {
            compare(UnitTheme.override({ field: { labelWidth: 80, labelGap: 5, maxWidth: 200 }, row: { height: 44 } }), "ok");
            compare(choice.width, 200);
            compare(rightIn(choice, filled), filled.width);
            compare(labelOf(filled).width, filled.width - 205);
            compare(plain.height, 44);
        }

        // A message, a sub-text line, is followed by a group space; a row
        // without one keeps the column's spacing; the last row ends at its
        // message.
        function test_a_group_space_follows_a_message() {
            tryVerify(() => afterWarning.mapToItem(spaced, 0, 0).y - messageBottom(warnedFirst, spaced) === Theme.stack.group, 1000, "the row after a message");
            compare(plainNext.y - afterWarning.y, Theme.row.height + Theme.stack.row, "the row after a row without a message");
            compare(spaced.height, messageBottom(warnedLast, spaced), "the column's end after its last row");
        }

        function test_a_message_page_reference_asks_for_its_page() {
            warningPages.clear();
            const message = messageOf(paged);
            compare(message.linked, true, "the reference's words are a link");
            message.clicked();
            compare(warningPages.count, 1);
            compare(warningPages.signalArguments[0][0], "acme.voice");
            compare(warningPages.signalArguments[0][1], "Details");
        }

        function test_an_info_page_reference_asks_for_its_page() {
            infoPages.clear();
            const label = labelOf(paged);
            const link = helpParagraphs(label, root).find(child => child.linked);
            verify(link !== undefined);
            label.openInfo();
            link.clicked();
            compare(label.infoOpen, false);
            compare(infoPages.count, 1);
            compare(Array.from(infoPages.signalArguments[0]), ["acme.models", "Keys"]);
        }

        function test_the_smoke_hook_names_the_row() {
            compare(plain.objectName, "fieldRow");
        }
    }
}
