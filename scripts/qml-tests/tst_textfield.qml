import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// TextField and Field: typing reaches `text`, the placeholder shows only
// while empty, the outline follows hover, focus and error, a leading icon
// moves the text in and centres on the placeholder's x-height within half
// a device pixel, on a whole device pixel, at 1x and at 2x, with or
// without placeholder text, action buttons
// sit at the end, a validator refuses, and Field lays out label, hint and
// error around a control.
Item {
    id: root
    width: 640
    height: 650

    TextField { id: plain; placeholderText: "Search plugins"; width: 200 }
    TextField { id: iconed; leadingIcon: "search"; width: 200; y: 40; actions: [ IconButton { id: clear; iconName: "x"; label: "Clear"; size: "sm"; onClicked: iconed.clear() } ] }
    TextField { id: numeric; width: 200; y: 80; validator: IntValidator { bottom: 0; top: 99 } }
    TextField { id: reverting; y: 180; width: 200; text: "saved"; committedText: "saved"; escapeReverts: true }
    Item {
        id: escapeOwner
        y: 620
        width: 220
        height: 40
        property int escapes: 0
        Keys.onEscapePressed: escapes += 1
        TextField { id: passEscape; width: parent.width; text: "saved"; committedText: "saved"; escapeReverts: true }
    }
    Field { id: field; label: "Name"; hint: "Shown in the bar"; width: 600; y: 120; TextField { id: inner; width: parent.width } }
    FontMetrics {
        id: itemMetrics
        font.family: Theme.text.item.family
        font.pixelSize: Theme.text.item.size
        font.weight: Theme.text.item.weight
    }
    Column {
        id: inlineGrid
        y: 220
        width: 360
        spacing: Theme.stack.row
        Field { id: switchField; label: "Switch"; inline: true; width: parent.width; Switch { id: inlineSwitch; size: "sm"; checked: true } }
        Field { id: labelField; label: "Text"; inline: true; width: parent.width; Label { id: inlineLabel; role: "item"; text: "Value"; width: parent.width } }
        Field { id: badgeField; label: "Badge"; inline: true; width: parent.width; Badge { id: inlineBadge; text: "Ready"; tone: "success" } }
        Field { id: textFieldRow; label: "Text field"; inline: true; width: parent.width; TextField { id: inlineText; width: parent.width; text: "abc" } }
        Field { id: longLabel; label: "Workspace authentication status for every signed-in account"; inline: true; width: parent.width; Label { role: "item"; text: "Present" } }
        Field { id: buttonField; label: "Button"; inline: true; width: parent.width; Button { id: inlineButton; text: "Open"; size: "sm"; variant: "secondary" } }
        Field { id: selectField; label: "Select"; hint: "Shown below the value."; inline: true; width: parent.width; Select { id: inlineSelect; width: parent.width; model: ["Default", "Ocean"] } }
    }

    Component {
        id: ledScene
        Window {
            width: 260
            height: 60
            color: "black"
            property alias field: ledField
            property alias metrics: ledMetrics
            TextField { id: ledField; x: 8; y: 8; width: 200; leadingIcon: "search"; placeholderText: "Search plugins" }
            FontMetrics { id: ledMetrics }
        }
    }

    UnitCase {
        name: "textfield"
        when: windowShown

        function init() { UnitTheme.reset(); plain.clear(); iconed.clear(); numeric.clear(); field.error = ""; field.inline = Qt.binding(() => Theme.field.inline); plain.focus = false; }

        function placeholder() { return plain.background.children[1]; }

        function test_search_fills_its_box_without_changing_form_bounds_data() {
            return [{tag: "parent", layout: false}, {tag: "layout", layout: true}];
        }
        function test_search_fills_its_box_without_changing_form_bounds(data) {
            const searchBox = createTemporaryQmlObject("import QtQuick; import QtQuick.Layouts; "
                + (data.layout ? "ColumnLayout" : "Item") + " { width: 900; height: 200 }", root);
            const search = createTemporaryQmlObject('import QtQuick; import QtQuick.Layouts; import qs.Ui; TextField { variant: "search"; width: parent.width; Layout.fillWidth: true; leadingIcon: "search" }', searchBox);
            for (const width of [900, 80, 900]) {
                searchBox.width = width;
                // InputWidth uses callLater; ColumnLayout applies its
                // attached maximum during polish. A width binding can still
                // read the holder's width before that allocation runs.
                // https://doc.qt.io/qt-6/qml-qttest-testcase.html#waitForPolish-method
                wait(0);
                if (data.layout) verify(waitForPolish(searchBox));
                compare(search.width, width);
            }
            compare(search.sidePadding, 0, "Plugins' icon starts at the content edge");
            compare(search.leftPadding, Theme.icon.size.md + Theme.textField.gap);
            compare(search.rightPadding, 0);
            compare(search.topPadding, 0);
            compare(search.bottomPadding, 0);

            // Outside a settings row a field takes its holder's width, never
            // under its minimum.
            const formBox = createTemporaryQmlObject("import QtQuick; import QtQuick.Layouts; "
                + (data.layout ? "ColumnLayout" : "Item") + " { width: 900; height: 200 }", root);
            const inputs = [
                createTemporaryQmlObject('import QtQuick; import qs.Ui; TextField { width: parent.width }', formBox),
                createTemporaryQmlObject('import QtQuick; import qs.Ui; TextField { width: parent.width; password: true }', formBox)
            ];
            for (const width of [900, 80, 600]) {
                formBox.width = width;
                // Without fillWidth, a layout keeps the preferred implicit width:
                // https://doc.qt.io/qt-6/qtquicklayouts-overview.html#specifying-preferred-size
                const formWidth = data.layout ? Theme.size.panel.sm / 2 : width;
                for (const field of inputs)
                    tryCompare(field, "width", Math.max(Theme.field.minWidth, formWidth));
            }
        }

        function test_search_rule_and_unchanged_form_decoration_data() {
            const rows = [];
            for (const mode of ["dark", "light"])
                for (const underline of [true, false])
                    rows.push({tag: mode + (underline ? " rule" : " no rule"), mode: mode, underline: underline});
            return rows;
        }
        function test_search_rule_and_unchanged_form_decoration(data) {
            compare(UnitTheme.override({scheme: {mode: data.mode}}), "ok");
            const holder = createTemporaryQmlObject("import QtQuick; Item { width: 360; height: 100 }", root);
            const search = createTemporaryQmlObject('import QtQuick; import qs.Ui; TextField { variant: "search"; placeholderText: "Search"; leadingIcon: "search" }', holder);
            search.searchUnderline = data.underline;
            const rule = search.background.children[2];
            compare(search.background.color.a, 0);
            compare(search.background.border.width, 0);
            compare(search.background.radius, 0);
            compare(rule.visible, data.underline);
            compare(rule.height, 1);
            compare([rule.x, rule.y, rule.width], [0, search.height - 1, search.width]);
            compare(String(rule.color), String(Qt.color(Theme.textField.borderColor)));
            compare(search.background.children[3].opacity, data.underline ? 0 : 1, "keyboard focus stays visible with or without the rule");
            compare(String(plain.background.color), String(Qt.color(Theme.textField.background)));
            compare(plain.background.border.width, Theme.textField.border);
            compare(plain.background.radius, Theme.textField.radius);
            compare(plain.background.children[2].visible, false);
            const password = createTemporaryQmlObject('import QtQuick; import qs.Ui; TextField { password: true; y: 40 }', holder);
            compare(password.echoMode, TextInput.Password);
            compare(String(password.background.color), String(Qt.color(Theme.textField.background)));
            compare(password.background.border.width, Theme.textField.border);
            compare(password.background.children[2].visible, false);
            compare(UnitTheme.override({textField: {searchPadding: 3}}), "ok");
            compare([search.sidePadding, search.topPadding, search.bottomPadding], [3, 3, 3]);
            compare([password.topPadding, password.bottomPadding], [0, 0], "search inset never changes a password");
        }

        function test_retained_keyboard_border_clears_on_initial_focus_after_one_frame_data() {
            return [{tag: "neutral", hovered: false, error: false}, {tag: "hovered", hovered: true, error: false}, {tag: "error", hovered: true, error: true}];
        }
        function test_retained_keyboard_border_clears_on_initial_focus_after_one_frame(data) {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            mouseMove(root, root.width - 1, root.height - 1);
            plain.forceActiveFocus(Qt.OtherFocusReason);
            compare(plain.cursorVisible, true);
            iconed.forceActiveFocus(Qt.OtherFocusReason);
            keyClick(Qt.Key_Backtab);
            compare(plain.activeFocus, true);
            tryCompare(plain.background.border, "color", Qt.color(Theme.textField.focus));
            if (data.hovered) {
                mouseMove(plain, plain.width / 2, plain.height / 2);
                tryCompare(plain, "hovered", true);
            }
            KeyNavLogic.focusInitial(plain, root.Window.window);
            plain.error = data.error;
            compare(plain.focusReason, Qt.OtherFocusReason);
            compare(plain.cursorVisible, true);
            renderedFrame(plain);
            const expected = data.error ? Theme.textField.error : data.hovered ? Theme.textField.hover : Theme.textField.borderColor;
            compare(String(plain.background.border.color), String(Qt.color(expected)));
            plain.error = false;
            mouseMove(root, root.width - 1, root.height - 1);
        }

        function test_typing_reaches_text() {
            plain.forceActiveFocus();
            keyClick("a");
            keyClick("b");
            compare(plain.text, "ab");
            compare(placeholder().visible, false);
            plain.clear();
            compare(placeholder().visible, true);
            compare(placeholder().text, "Search plugins");
        }

        function test_text_and_placeholder_are_vertically_centred() {
            const mark = placeholder();
            compare(mark.role, "item");
            const placeholderCentre = mark.mapToItem(plain, 0, mark.height / 2).y;
            verify(Math.abs(placeholderCentre - plain.height / 2) <= 1, "placeholder centre " + placeholderCentre + ", field centre " + plain.height / 2);
            plain.text = "abc";
            wait(0);
            const cursorCentre = plain.cursorRectangle.y + plain.cursorRectangle.height / 2;
            verify(Math.abs(cursorCentre - plain.height / 2) <= 1, "text centre " + cursorCentre + ", field centre " + plain.height / 2);
            const iconCentre = iconed.background.children[0].mapToItem(iconed, 0, iconed.background.children[0].height / 2).y;
            verify(Math.abs(iconCentre - iconed.height / 2) <= 1, "leading icon centre " + iconCentre + ", field centre " + iconed.height / 2);
        }

        function test_outline_follows_focus_and_error() {
            const ring = plain.background.children[plain.background.children.length - 1];
            compare(String(plain.outline), String(Qt.color(Theme.textField.borderColor)));
            compare(ring.visible, false);
            plain.forceActiveFocus(Qt.OtherFocusReason);
            compare(plain.activeFocus, true);
            compare(String(plain.outline), String(Qt.color(Theme.textField.borderColor)));
            compare(ring.visible, false);
            keyClick(Qt.Key_Tab);
            keyClick(Qt.Key_Backtab);
            compare(plain.activeFocus, true);
            compare(ring.visible, true);
            compare(String(plain.outline), String(Qt.color(Theme.textField.focus)));
            compare(String(ring.border.color), String(Qt.color(Theme.focusRing.color)));
            plain.error = true;
            compare(String(plain.outline), String(Qt.color(Theme.textField.error)));
            // A focused field in error keeps the error cue on its ring.
            compare(String(ring.border.color), String(Qt.color(Theme.textField.error)));
            plain.error = false;
            plain.focus = false;
            compare(ring.visible, false);
            mouseMove(plain, plain.width / 2, plain.height / 2);
            tryCompare(plain, "hovered", true);
            compare(String(plain.outline), String(Qt.color(Theme.textField.hover)));
            mouseMove(root, root.width - 1, root.height - 1);
        }

        function test_the_leading_icon_centres_on_the_x_height_data() {
            const rows = [];
            for (const scale of [1, 2]) {
                rows.push({ tag: "placeholder at " + scale + "x", scale: scale, placeholder: "Search plugins" });
                rows.push({ tag: "no placeholder at " + scale + "x", scale: scale, placeholder: "" });
            }
            return rows;
        }

        // The x-height centre is read from the drawn placeholder's own
        // baseline and the font's x-height, not from the label's reading of
        // it, in device pixels; the same reading must reject the field's
        // centre the icon stood on before, and the capital centre.
        function test_the_leading_icon_centres_on_the_x_height(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const scene = ledScene.createObject(null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            scene.visible = true;
            const field = scene.field;
            field.placeholderText = data.placeholder;
            const mark = field.background.children[0];
            const label = field.background.children[1];
            scene.metrics.font = label.font;
            const ratio = label.Screen.devicePixelRatio;
            const baseline = label.y + label.baselineOffset;
            const xCentre = baseline - scene.metrics.xHeight / 2;
            const capCentre = baseline - scene.metrics.capitalHeight / 2;
            const off = (top, centre) => Math.abs(top + mark.height / 2 - centre) * ratio;
            const top = mark.mapToItem(scene.contentItem, 0, 0).y;
            const textInkTop = baseline + (label.text === "" ? -scene.metrics.capitalHeight : scene.metrics.tightBoundingRect(label.text).y);
            const iconInkTop = Math.round((xCentre - mark.height / 2) * ratio) / ratio + mark.painted[1];
            const found = [ratio, label.text, off(mark.y, xCentre), Math.abs(top * ratio - Math.round(top * ratio)),
                off((field.background.height - mark.height) / 2, xCentre), off(Math.round((capCentre - mark.height / 2) * ratio) / ratio, xCentre),
                field.contentInkTop, Math.min(textInkTop, iconInkTop)];
            scene.destroy();
            compare(found[0], data.scale, "the window draws at its screen's scale");
            compare(found[1], data.placeholder);
            verify(found[2] <= 0.5, "the icon is " + found[2] + " device px off the x-height centre");
            verify(found[3] < 0.01, "the icon's top " + top + " is on a whole device pixel");
            // At 1x the default field's centre and its x-height centre
            // round to one pixel; at 2x they are a device pixel apart.
            if (data.scale === 2) verify(found[4] > 0.5, "control: the field's centre reads as level");
            verify(found[5] > 0.5, "control: the capital centre reads as level");
            fuzzyCompare(found[6], found[7], 0.5 / data.scale, "the field publishes the first drawn content, not its transparent top");
        }

        function test_leading_icon_and_actions() {
            verify(iconed.leftPadding > plain.leftPadding, "a leading icon moves the text in");
            compare(iconed.background.children[0].size, Theme.icon.size.md);
            compare(iconed.leftPadding, Theme.textField.paddingX + Theme.icon.size.md + Theme.textField.gap);
            compare(iconed.actions.length, 1);
            verify(iconed.rightPadding > plain.rightPadding, "an action reserves space at the end");
            const glyphRight = clear.mapToItem(iconed, clear.width - clear.glyphEnd, 0).x;
            fuzzyCompare(glyphRight, iconed.width - Theme.textField.paddingX, 1);
            iconed.text = "abc";
            mouseClick(clear);
            compare(iconed.text, "");
        }

        function test_text_left_inset_matches_the_capital_inset() {
            const capInset = Math.round(Theme.textField.height / 2 + itemMetrics.capitalHeight / 2) - itemMetrics.capitalHeight;
            fuzzyCompare(plain.leftPadding, capInset, 1);
            const placeholderLeft = placeholder().mapToItem(plain, 0, 0).x;
            fuzzyCompare(placeholderLeft, capInset, 1);
        }

        function test_validator_refuses() {
            numeric.forceActiveFocus();
            keyClick("x");
            compare(numeric.text, "");
            keyClick("4");
            keyClick("2");
            compare(numeric.text, "42");
            compare(numeric.acceptableInput, true);
        }

        function test_escape_reverts_uncommitted_text_when_enabled() {
            escapeOwner.escapes = 0;
            reverting.forceActiveFocus();
            reverting.text = "changed";
            keyClick(Qt.Key_Escape);
            compare(reverting.text, "saved");
            compare(escapeOwner.escapes, 0);
            passEscape.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            compare(passEscape.text, "saved");
            compare(escapeOwner.escapes, 1, "an unchanged field leaves Escape for its owner");
            plain.text = "changed";
            plain.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            compare(plain.text, "changed", "a field without the opt-in keeps Escape for its owner");
        }

        function test_field_lays_out_label_hint_and_error() {
            const hint = displayedTextItems(field).find(child => child.role === "hint");
            compare(displayedText(hint), "Shown in the bar");
            compare(String(hint.color), String(Qt.color(Theme.text.hint.color)));
            field.error = "Taken";
            compare(displayedText(hint), "Taken");
            compare(String(hint.color), String(Qt.color(Theme.color.danger)));
            const pad = Theme.field.paddingX;
            tryVerify(() => inner.mapToItem(field, 0, 0).x === pad);
            compare(inner.width, Math.min(field.width - 2 * pad, Theme.control.maxWidth));
            field.inline = true;
            tryVerify(() => inner.mapToItem(field, inner.width, 0).x === field.width - pad);
            compare(inner.width, Theme.field.maxWidth);
            tryVerify(() => hint.mapToItem(field, 0, 0).x === pad, 5000, "the hint moves under the label");
            compare(hint.width, field.width - 2 * pad - Theme.field.maxWidth - Theme.field.labelGap);
        }

        // A label too long for its room wraps to a second line, whole,
        // and the control starts where `valueX` says.
        function test_a_long_inline_label_wraps_and_the_value_column_is_published() {
            const label = semanticLabelItems(longLabel).find(child => child.objectName === "fieldLabel");
            verify(label.lineCount > 1, "the label wraps in its room");
            compare(label.labelItem.truncated, false);
            const value = displayedTextItems(longLabel).find(child => child.role === "item");
            compare(value.mapToItem(longLabel, 0, 0).x, longLabel.valueX);
            compare(longLabel.valueX, longLabel.width - value.width);
            verify(longLabel.children[1].height >= label.implicitHeight, "the row holds both lines");
        }

        function test_inline_fields_share_row_height_and_value_column() {
            const rows = [switchField, labelField, badgeField, textFieldRow, buttonField, selectField];
            for (const row of rows.filter(row => row.hint === ""))
                compare(row.children[1].height, Theme.row.height);
            const pairs = [[switchField, inlineSwitch], [labelField, inlineLabel], [badgeField, inlineBadge], [textFieldRow, inlineText], [buttonField, inlineButton], [selectField, inlineSelect]];
            for (const pair of pairs)
                {
                const row = pair[0].children[1];
                fuzzyCompare(pair[1].mapToItem(row, 0, pair[1].height / 2).y, row.boxHeight / 2, 1);
                compare(pair[1].mapToItem(row, pair[1].width, 0).x, row.width, "every control ends on one edge");
            }
            const hint = displayedTextItems(selectField).find(child => child.role === "hint");
            compare(hint.mapToItem(selectField, 0, 0).x, 0);
        }

        function test_theme_change_moves_the_field() {
            compare(UnitTheme.override({ textField: { height: 44, background: "#00ff00" }, field: { inline: true, maxWidth: 200, paddingX: 3 } }), "ok");
            compare(plain.height, 44);
            compare(String(plain.background.color), "#00ff00");
            compare(field.inline, true);
            tryVerify(() => inner.mapToItem(field, 0, 0).x === field.width - 3 - 200);
            compare(inner.width, 200);
            compare(switchField.children[1].height, Theme.row.height);
        }
    }
}
