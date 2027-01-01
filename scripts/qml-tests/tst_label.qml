import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// Label draws one typography role: every font property and the colour come
// from the role, a theme change moves them, an unknown role is logged and
// drawn as body, and the weight reaches the variable font: a heavier weight
// leaves more ink. Reading text draws in the bundled sans family and chrome
// in the bundled mono family at the reference's metrics, and a chrome role
// with line height 1 has a line box exactly the font's height, so centring
// the box centres the text. The roles use the reference scale. A
// key/value row's label and its value draw in the pair of roles whose
// capitals are within a pixel of one height, and on the row they share a
// baseline within a pixel. An absent family draws the bundled family its
// token's default names. An icon that leads a line of mixed case stands
// with its centre within half a device pixel of the line's x-height
// centre, on a whole device pixel, at 1x and at 2x; one that leads a line
// in capitals or figures stands on the capital centre. An empty line
// reads as mixed case, unless its role draws in capitals. The capital
// centre and the line box's centre do not read as level with mixed case.
Item {
    id: root
    width: 300
    height: 220

    Rectangle { anchors.fill: parent; color: "black" }
    Label { id: body; text: "Plugin updates" }
    Label { id: bodyTwo; text: "Plugin updates\nready"; y: 120 }
    Label { id: capitals; role: "bar"; text: "Community registry"; y: 30 }
    Label { id: light; text: "Weight"; y: 60; font.weight: 300; font.variableAxes: ({ wght: 300 }); color: "white" }
    Label { id: heavy; text: "Weight"; y: 90; font.weight: 800; font.variableAxes: ({ wght: 800 }); color: "white" }
    Repeater {
        id: roles
        model: Object.keys(Theme.text)
        Label { required property string modelData; role: modelData; text: "10" }
    }
    Label { id: bar; role: "bar"; text: "10"; y: 170 }
    FontMetrics { id: barMetrics; font: bar.font }
    Component {
        id: ledScene
        Window {
            width: 400
            height: 60
            color: "black"
            property alias mark: ledMark
            property alias text: ledText
            Row {
                x: 8
                y: 8
                Icon { id: ledMark; y: ledText.topForLeadingIcon(height); name: "circle-alert" }
                Label { id: ledText }
            }
            FontMetrics { id: ledMetrics; font: ledText.font }
            property alias metrics: ledMetrics
        }
    }
    Field { id: pair; label: "Agents running"; inline: true; width: 300; y: 190; Label { id: pairValue; role: "value"; text: "3" } }
    Component { id: lastLineLabel; Label { width: 100 } }
    Component { id: lastLineMetrics; FontMetrics {} }
    Component { id: sideLabel; Label { width: 300; role: "button"; wrapMode: Text.Wrap } }
    Component {
        id: sideContextOwner
        Item {
            property Component factory: Component {
                Label { text: "New"; width: 300; role: "button" }
            }
        }
    }

    UnitCase {
        name: "label"
        when: windowShown

        function init() { UnitTheme.reset(); }

        function ink(item) {
            const img = grabImage(item);
            let n = 0;
            for (let x = 0; x < img.width; x++)
                for (let y = 0; y < img.height; y++)
                    if (img.red(x, y) > 128) n++;
            return n;
        }

        // Vertical readers and changing text/fonts do no side work until
        // a known side is requested. Both side readers then share one
        // live measure; unknown sides retain their box-edge contract.
        function test_side_metrics_wait_for_a_side_read_data() {
            return [
                { tag: "start first", text: "New", first: "start", known: true },
                { tag: "end first", text: "Save", first: "end", known: true },
                { tag: "empty", text: "", first: "end", known: false },
                { tag: "wrapped", text: "two words wrap around", first: "start", known: false, width: 45 },
                { tag: "centred", text: "New", first: "end", known: false, align: Text.AlignHCenter },
                { tag: "right aligned", text: "New", first: "start", known: false, align: Text.AlignRight }
            ];
        }
        function test_side_metrics_wait_for_a_side_read(data) {
            const label = createTemporaryObject(sideLabel, root, {
                text: data.text, width: data.width === undefined ? 300 : data.width,
                horizontalAlignment: data.align === undefined ? Text.AlignLeft : data.align
            });
            if (data.width !== undefined) tryVerify(() => label.lineCount > 1);
            else if (data.text !== "") tryCompare(label, "lineCount", 1);
            compare(label.sideHolder.metrics, null, "creation without a side reader");
            Theme.inkAbove(label);
            Theme.inkBelow(label);
            compare(label.sideHolder.metrics, null, "vertical readers request no side work");
            label.font.pixelSize = 20;
            if (data.text !== "") label.text += "W";
            if (data.width !== undefined) tryVerify(() => label.lineCount > 1);
            compare(label.sideHolder.metrics, null, "unread font/text changes request no side work");
            const preference = label.font.hintingPreference;
            if (data.first === "start") Theme.inkStart(label);
            else Theme.inkEnd(label);
            if (!data.known) {
                compare(Theme.inkStart(label), 0);
                compare(Theme.inkEnd(label), label.width);
                compare(label.sideHolder.metrics, null, "unknown sides build no measure");
                label.text = "New";
                label.width = 300;
                label.horizontalAlignment = Text.AlignLeft;
                tryCompare(label, "lineCount", 1);
            }
            const end = Theme.inkEnd(label);
            verify(end > Theme.inkStart(label));
            const measure = label.sideHolder.metrics;
            verify(measure !== null, "the first known side builds its measure");
            compare(label.font.hintingPreference, preference, "measuring never changes the drawing font");
            label.text = "WWWWWW";
            tryVerify(() => Theme.inkEnd(label) > end, 1000, "the measured side follows text");
            const textEnd = Theme.inkEnd(label);
            label.font.pixelSize = 30;
            tryVerify(() => Theme.inkEnd(label) > textEnd, 1000, "the measured side follows the font");
            compare(label.sideHolder.metrics, measure, "both sides and input changes reuse the same measure");
            label.horizontalAlignment = Text.AlignRight;
            compare(Theme.inkStart(label), 0);
            compare(Theme.inkEnd(label), label.width);
        }

        function test_side_readers_ignore_a_destroyed_label_context() {
            const parent = createTemporaryQmlObject("import QtQuick; Item {}", root);
            const label = createTemporaryObject(sideLabel, parent, { text: "New" });
            verify(Theme.inkEnd(label) > 0);
            parent.destroy();
            tryVerify(() => label.visible === undefined, 1000);
            compare(Theme.inkStart(label), 0);
            compare(Theme.inkEnd(label), 0);
        }

        // A factory's context can leave while the Label belongs to a
        // different live parent. Both first-read and already-read sides
        // remain data-readable without looking up a dead QML method.
        function test_a_side_read_survives_its_creation_context_data() {
            return [{ tag: "first read after context leaves", readFirst: false },
                { tag: "measure already owned", readFirst: true }];
        }
        function test_a_side_read_survives_its_creation_context(data) {
            const owner = createTemporaryObject(sideContextOwner, root);
            const label = owner.factory.createObject(root);
            tryCompare(label, "lineCount", 1);
            const before = data.readFirst ? [Theme.inkStart(label), Theme.inkEnd(label)] : null;
            owner.destroy();
            tryVerify(() => owner.parent === undefined, 1000);
            verify(label.visible && label.width > 0);
            const after = [Theme.inkStart(label), Theme.inkEnd(label)];
            verify(after[1] > after[0]);
            verify(label.sideHolder.metrics !== null);
            if (before !== null) compare(after, before);
            label.destroy();
        }

        function test_role_sets_every_font_property() {
            const role = Theme.text.bar;
            compare(capitals.font.family, role.family);
            compare(capitals.font.pixelSize, role.size);
            compare(capitals.font.weight, role.weight);
            compare(capitals.font.variableAxes.wght, role.weight);
            // QFont keeps letter spacing to a sixteenth of a pixel.
            fuzzyCompare(capitals.font.letterSpacing, role.letterSpacing * role.size, 0.07);
            compare(capitals.font.capitalization, Font.AllUppercase);
            compare(capitals.typography.lineHeight, role.lineHeight);
            compare(String(capitals.color), String(Qt.color(role.color)));
            compare(body.font.capitalization, Font.MixedCase);
            compare(String(body.color), String(Qt.color(Theme.text.body.color)));
        }

        // The values are the reference's, restated here rather than read
        // from the table, so a changed row reddens this test: the family,
        // the size in pixels, the weight, the letter spacing in em, whether
        // the role draws in capitals, and the line height.
        function test_role_draws_the_reference_metrics_data() {
            const sans = "Inter Variable";
            const mono = "JetBrains Mono";
            return [
                { tag: "display", family: sans, size: 34, weight: 700, spacing: -0.02, uppercase: false, lineHeight: 1.3 },
                { tag: "h1", family: sans, size: 24, weight: 700, spacing: -0.01, uppercase: false, lineHeight: 1.333 },
                { tag: "h2", family: sans, size: 20, weight: 600, spacing: 0, uppercase: false, lineHeight: 1.4 },
                { tag: "h3", family: sans, size: 16, weight: 600, spacing: 0, uppercase: false, lineHeight: 1.5 },
                { tag: "windowTitle", family: sans, size: 18, weight: 600, spacing: 0, uppercase: false, lineHeight: 1.333 },
                { tag: "eyebrow", family: mono, size: 15, weight: 700, spacing: 0.18, uppercase: true, lineHeight: 1 },
                { tag: "subheading", family: sans, size: 16, weight: 400, spacing: 0, uppercase: false, lineHeight: 1.75 },
                { tag: "body", family: sans, size: 15, weight: 400, spacing: 0, uppercase: false, lineHeight: 1.6 },
                { tag: "bodyStrong", family: sans, size: 15, weight: 600, spacing: 0, uppercase: false, lineHeight: 1.6 },
                { tag: "item", family: sans, size: 15, weight: 400, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "itemHint", family: sans, size: 13, weight: 400, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "itemCode", family: mono, size: 13, weight: 500, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "menuItem", family: sans, size: 14, weight: 400, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "menuItemHint", family: sans, size: 12, weight: 400, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "calloutDismiss", family: sans, size: 14, weight: 400, spacing: 0, uppercase: false, lineHeight: 1.714 },
                { tag: "hint", family: sans, size: 13, weight: 400, spacing: 0, uppercase: false, lineHeight: 1.55 },
                { tag: "label", family: sans, size: 15, weight: 500, spacing: 0, uppercase: false, lineHeight: 1.6 },
                { tag: "subheader", family: sans, size: 14, weight: 500, spacing: 0, uppercase: false, lineHeight: 1.429 },
                { tag: "tag", family: sans, size: 13, weight: 500, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "calendarWeekday", family: mono, size: 10, weight: 500, spacing: 0.08, uppercase: true, lineHeight: 1 },
                { tag: "tileCaption", family: sans, size: 12, weight: 500, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "value", family: sans, size: 15, weight: 400, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "button", family: sans, size: 14, weight: 500, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "kbd", family: mono, size: 12, weight: 600, spacing: 0.02, uppercase: false, lineHeight: 1 },
                { tag: "keyName", family: mono, size: 11, weight: 600, spacing: 0.02, uppercase: false, lineHeight: 1 },
                { tag: "keyHint", family: sans, size: 12, weight: 400, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "code", family: mono, size: 13, weight: 500, spacing: 0, uppercase: false, lineHeight: 1.5 },
                { tag: "pathChip", family: mono, size: 11, weight: 500, spacing: 0, uppercase: false, lineHeight: 1 },
                { tag: "tooltip", family: sans, size: 12, weight: 500, spacing: 0, uppercase: false, lineHeight: 1.333 },
                { tag: "bar", family: mono, size: 12, weight: 500, spacing: 0.08, uppercase: true, lineHeight: 1 }
            ];
        }

        function test_role_draws_the_reference_metrics(data) {
            let label = null;
            for (let i = 0; i < roles.count; i++)
                if (roles.itemAt(i).role === data.tag) label = roles.itemAt(i);
            verify(label !== null, "a label draws role " + data.tag);
            compare(label.font.family, data.family);
            compare(label.font.pixelSize, data.size);
            compare(label.font.weight, data.weight);
            compare(label.font.variableAxes.wght, data.weight);
            // QFont keeps letter spacing to a sixteenth of a pixel.
            fuzzyCompare(label.font.letterSpacing, data.spacing * data.size, 0.07);
            compare(label.font.capitalization, data.uppercase ? Font.AllUppercase : Font.MixedCase);
            compare(label.typography.lineHeight, data.lineHeight);
        }

        // Every role of the table is a row above, so a role added without
        // its reference values reddens this test.
        function test_every_role_is_pinned() {
            compare(Object.keys(Theme.text).sort(), test_role_draws_the_reference_metrics_data().map(row => row.tag).sort());
        }

        // The scale's steps, restated: a role at a size between them adds a
        // step the hierarchy does not need. A menu entry's text takes 14;
        // the owner-requested calendar weekday header takes 10.
        function test_roles_use_the_reference_scale() {
            const sizes = Object.keys(Theme.text).map(name => Theme.text[name].size);
            compare(Array.from(new Set(sizes)).sort((a, b) => a - b), [10, 11, 12, 13, 14, 15, 16, 18, 20, 24, 34]);
        }

        // A key/value row's label and its value: capitals within a pixel of
        // one height, and baselines within a pixel on the row.
        function test_a_label_and_its_value_read_as_one_line() {
            const label = displayedTextRenderer(semanticLabelItems(pair).find(child => child.objectName === "fieldLabel"));
            compare(label.role, "label");
            const labelMetrics = Qt.createQmlObject("import QtQuick\nFontMetrics {}", root);
            labelMetrics.font = label.font;
            const valueMetrics = Qt.createQmlObject("import QtQuick\nFontMetrics {}", root);
            valueMetrics.font = pairValue.font;
            verify(Math.abs(labelMetrics.capitalHeight - valueMetrics.capitalHeight) <= 1, "capitals " + labelMetrics.capitalHeight + " and " + valueMetrics.capitalHeight);
            const keyBase = label.mapToItem(pair, 0, label.baselineOffset).y;
            const valueBase = pairValue.mapToItem(pair, 0, pairValue.baselineOffset).y;
            verify(Math.abs(keyBase - valueBase) <= 1, pair.label + " baselines " + keyBase + " and " + valueBase);
            labelMetrics.destroy();
            valueMetrics.destroy();
        }

        function test_bar_line_box_is_the_font_height() {
            compare(bar.lineHeightMode, Text.FixedHeight);
            compare(bar.lineHeight, bar.lineBox);
            compare(bar.lineBox, Math.ceil(bar.fontHeight));
            fuzzyCompare(bar.implicitHeight, barMetrics.height, 1);
        }

        function test_every_role_line_box_is_whole_pixel() {
            for (let i = 0; i < roles.count; i++) {
                const label = roles.itemAt(i);
                compare(label.lineBox, Math.round(label.lineBox), label.role);
            }
        }

        // A role that wraps sets its line box on the 4 px grid at the
        // default font size, so wrapped text keeps the layout's rhythm.
        function test_multi_line_roles_sit_on_the_grid() {
            let checked = 0;
            for (let i = 0; i < roles.count; i++) {
                const label = roles.itemAt(i);
                if (label.typography.lineHeight <= 1) continue;
                compare(label.lineBox % 4, 0, label.role + " line box " + label.lineBox);
                checked += 1;
            }
            verify(checked >= 9, "the role walk found " + checked + " multi-line roles; the walk is broken");
        }

        function test_body_line_height_uses_font_size_multiple() {
            const lineBox = Math.round(15 * 1.6);
            compare(bodyTwo.lineHeightMode, Text.FixedHeight);
            compare(bodyTwo.lineHeight, lineBox);
            fuzzyCompare(bodyTwo.implicitHeight, 2 * lineBox, 1);
        }

        function test_a_leading_icon_centres_on_its_line_data() {
            const rows = [];
            for (const scale of [1, 2]) {
                const at = " at " + scale + "x";
                rows.push({ tag: "mixed case" + at, scale: scale, role: "body", text: "The catalog is unavailable.", capitals: false });
                rows.push({ tag: "an uppercase role" + at, scale: scale, role: "bar", text: "Community registry", capitals: true });
                rows.push({ tag: "figures" + at, scale: scale, role: "body", text: "42%", capitals: true });
                rows.push({ tag: "empty text" + at, scale: scale, role: "body", text: "", capitals: false });
                rows.push({ tag: "empty text in an uppercase role" + at, scale: scale, role: "bar", text: "", capitals: true });
            }
            return rows;
        }

        // The centres here are read from the drawn text's own baseline
        // (Text.baselineOffset) and the font's x-height and capital height,
        // not from the label's reading of them. Each placement is judged in
        // device pixels, and the same reading must reject the other
        // centre and, for mixed case, the line box's centre.
        function test_a_leading_icon_centres_on_its_line(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const scene = ledScene.createObject(null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            scene.visible = true;
            scene.text.role = data.role;
            scene.text.text = data.text;
            const ratio = scene.text.Screen.devicePixelRatio;
            const mark = scene.mark;
            const label = scene.text;
            const xCentre = label.baselineOffset - scene.metrics.xHeight / 2;
            const capCentre = label.baselineOffset - scene.metrics.capitalHeight / 2;
            const wanted = data.capitals ? capCentre : xCentre;
            const other = data.capitals ? xCentre : capCentre;
            const off = (top, centre) => Math.abs(top + mark.height / 2 - centre) * ratio;
            const top = mark.mapToItem(scene.contentItem, 0, 0).y;
            const found = [ratio, off(mark.y, wanted), Math.abs(top * ratio - Math.round(top * ratio)),
                off(Math.round((other - mark.height / 2) * ratio) / ratio, wanted), off(Math.round((label.lineBox - mark.height) / 2), wanted)];
            scene.destroy();
            compare(found[0], data.scale, "the window draws at its screen's scale");
            verify(found[1] <= 0.5, "the mark is " + found[1] + " device px off the " + (data.capitals ? "capital" : "x-height") + " centre");
            verify(found[2] < 0.01, "the mark's top " + top + " is on a whole device pixel");
            verify(found[3] > 0.5, "control: the " + (data.capitals ? "x-height" : "capital") + " centre reads as level");
            // A capitals role sets one line in its font's own height, so
            // its line box centres near its capitals.
            if (!data.capitals) verify(found[4] > 0.5, "control: the line-box centre reads as level");
        }

        function test_measurements_read_back() {
            verify(bodyTwo.halfLeading > 0, "body text has fixed leading");
            fuzzyCompare(bar.halfLeading, 0, 0.1);
            verify(capitals.capCentre > 0, "the cap centre is measured");
            verify(capitals.opticalWidth < capitals.implicitWidth, "tracked text has a smaller optical width");
            fuzzyCompare(capitals.topForCapCenter(Theme.badge.size.sm.height) + capitals.capCentre, Theme.badge.size.sm.height / 2, 1);
        }

        function test_supplied_last_line_keeps_pending_separate_from_default_data() {
            return [
                { tag: "plain", text: "gjpqy\nT", format: Text.PlainText, role: "body" },
                { tag: "styled", text: "<b>gjpqy</b><br>T", format: Text.StyledText, role: "body" },
                { tag: "capitals", text: "<b>gjpqy</b><br>T", format: Text.StyledText, role: "bar" }
            ];
        }

        function test_supplied_last_line_keeps_pending_separate_from_default(data) {
            const label = createTemporaryObject(lastLineLabel, root, {
                text: data.text, textFormat: data.format, role: data.role, lastLine: null
            });
            verify(label !== null);
            tryCompare(label, "lineCount", 2);
            const metrics = createTemporaryObject(lastLineMetrics, root, { font: label.font });
            verify(metrics !== null);
            for (const supplied of [null, "T", "", "gjpqy", null, undefined]) {
                label.lastLine = supplied;
                if (supplied === undefined)
                    tryVerify(() => label.twinHolder.twin !== null && label.lastLineText() === "T");
                const known = supplied === undefined ? "T" : supplied;
                const ink = known === null ? null : metrics.tightBoundingRect(label.typography.uppercase ? known.toUpperCase() : known);
                const depth = ink === null ? label.typography.uppercase ? 0 : metrics.descent : Math.max(0, ink.y + ink.height);
                const baseline = label.baselineOffset + label.contentHeight / 2;
                fuzzyCompare(label.inkBelow, label.height - baseline - depth, 0.001);
                if (supplied !== undefined) {
                    compare(label.twinHolder.twin, null, "pending and known supplied lines never construct a second twin");
                } else {
                    verify(label.twinHolder.twin !== null, "no override retains the standalone last-line owner");
                    tryCompare(label.twinHolder.twin, "lineCount", 2);
                    compare(label.lastLineText(), "T");
                }
            }
        }

        function test_a_link_icon_centres_on_its_words_data() {
            const rows = [];
            for (const scale of [1, 2])
                for (const text of ["Remove", "Sign out", "Remove key", "42%", "", "Remove\nready", "Remove\nready\nnow"])
                    rows.push({ tag: JSON.stringify(text) + " at " + scale + "x", text: text, scale: scale });
            return rows;
        }

        function test_a_link_icon_centres_on_its_words(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const scene = ledScene.createObject(null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10, visible: true });
            const label = scene.text;
            const mark = scene.mark;
            label.text = data.text;
            mark.y = Qt.binding(() => label.topForLeadingIcon(mark.height, 0, true));
            const ink = scene.metrics.tightBoundingRect(data.text);
            const centre = data.text === "42%" ? label.baselineOffset - scene.metrics.capitalHeight / 2
                : data.text === "" || label.lineCount > 1 ? label.baselineOffset - scene.metrics.xHeight / 2
                : label.baselineOffset + ink.y / 2;
            const ratio = label.Screen.devicePixelRatio;
            const error = Math.abs(mark.y + (mark.painted[1] + mark.painted[3]) / 2 - centre) * ratio;
            const deviceTop = mark.mapToItem(scene.contentItem, 0, 0).y * ratio;
            scene.destroy();
            compare(ratio, data.scale);
            verify(error <= 0.5, "link icon is " + error + " device px from its chosen centre");
            fuzzyCompare(deviceTop, Math.round(deviceTop), 0.001);
        }

        // expected-log: theme: font=No Such Family VGS unavailable; drawing JetBrains Mono -- the bar role names an absent family on purpose
        // expected-log: theme: font=No Such Family VGS unavailable; drawing Inter Variable -- the body names an absent family on purpose
        function test_theme_change_moves_the_role() {
            compare(UnitTheme.override({ text: { body: { size: 20, family: "No Such Family VGS", uppercase: true }, bar: { family: "No Such Family VGS" } } }), "ok");
            compare(body.font.pixelSize, 20);
            compare(body.font.capitalization, Font.AllUppercase);
            // An absent family draws the bundled family its token's default
            // names: sans for body, mono for the bar.
            compare(body.font.family, "Inter Variable");
            compare(capitals.font.family, "JetBrains Mono");
        }

        // expected-log: Label: no text role named "heading" -- the test names an unknown role on purpose
        function test_unknown_role_is_logged_and_drawn_as_body() {
            const label = Qt.createQmlObject("import qs.Ui\nLabel { role: \"heading\"; text: \"x\" }", root);
            compare(label.font.pixelSize, Theme.text.body.size);
            label.destroy();
        }

        function test_weight_reaches_the_font() {
            wait(100);
            const lightInk = ink(light);
            const heavyInk = ink(heavy);
            verify(lightInk > 0, "the light label drew");
            verify(heavyInk > lightInk, "weight 800 leaves more ink than 300: " + heavyInk + " against " + lightInk);
        }
    }
}
