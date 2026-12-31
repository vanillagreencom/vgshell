import QtQuick
import QtTest
import qs.Commons
import qs.Ui

Item {
    id: root
    width: 420
    height: 900

    function labelOf(item) { return item.children[0]; }

    LinkText {
        id: linked
        width: 360
        text: "hyprland.lua and hyprland.lua"
        link: "hyprland.lua"
    }
    LinkText {
        id: escaped
        y: 40
        width: 360
        text: "<hyprland.lua> & hyprland.lua"
        link: "hyprland.lua"
    }
    LinkText {
        id: changing
        y: 280
        width: 360
        text: "Set by theme"
        link: "Hyprland config"
    }
    LinkText {
        id: plain
        y: 80
        width: 360
        text: "plain"
    }
    LinkText {
        id: missing
        y: 120
        width: 360
        text: "VGS opens the cited file."
        link: "hyprland.lua"
    }
    // Prose with its link inside one line, and the same prose in a width
    // that wraps the link onto its second line.
    LinkText {
        id: inline
        y: 160
        width: 360
        text: "Read the notes in hyprland.lua today."
        link: "hyprland.lua"
    }
    LinkText {
        id: wrapped
        y: 200
        width: prefix.advanceWidth + 10
        wrapMode: Text.Wrap
        text: "Read the notes in hyprland.lua today."
        link: "hyprland.lua"
    }
    // A link the full stop closes: the stop stands outside its ring.
    LinkText {
        id: closing
        y: 240
        width: 360
        text: "Read the notes in hyprland.lua."
        link: "hyprland.lua"
    }
    TextMetrics { id: before; font: labelOf(inline).font; text: "Read the notes in" }
    TextMetrics { id: prefix; font: labelOf(inline).font; text: "Read the notes in " }
    TextMetrics { id: words; font: labelOf(inline).font; text: "hyprland.lua" }
    SignalSpy { id: activated; target: linked; signalName: "activated" }
    SignalSpy { id: inlineActivated; target: inline; signalName: "activated" }
    // A page reference inside prose, one at the text's start with no tab,
    // and one that names no page.
    LinkText {
        id: paged
        y: 320
        width: 360
        text: "Add a key on the [Models page](page:acme.models/Details) first."
    }
    LinkText {
        id: tabless
        y: 360
        width: 360
        text: "[Models](page:acme.models) holds the keys."
    }
    LinkText {
        id: pageless
        y: 400
        width: 360
        text: "Turn it on in [Plugins](page:)."
    }
    // A fixed link whose words the text does not hold, beside a page
    // reference: a Settings row's declared link under a hint of another state.
    LinkText {
        id: elsewhere
        y: 440
        width: 360
        link: "Key site"
        text: "Choose it in [Models](page:acme.models/Settings)."
    }
    // A link whose "y" reaches under the baseline, as Remove key's does.
    LinkText {
        id: descending
        y: 480
        width: 360
        text: "Remove key"
        link: "Remove key"
    }
    // A link in a look that hands its own link colour.
    LinkText {
        id: hosted
        y: 520
        width: 360
        text: "Read the notes in hyprland.lua today."
        link: "hyprland.lua"
        linkColor: "#123456"
    }
    // A file reference in prose, as a Setup hint cites a file outside the
    // configuration directory.
    LinkText {
        id: filed
        y: 560
        width: 360
        text: "Shorten [AGENTS.md](file:~%2F.local%2Fshare%2Fvgs%2FAGENTS.md) first."
    }
    LinkText {
        id: multiple
        y: 600
        width: 400
        text: "notes: [notes](file:%2Fhome%2FMy%20Home%2Fnotes%20%28draft%29.md) or [notes](page:vgs.voice/Details)."
    }
    LinkText {
        id: explicit
        y: 640
        width: 400
        text: "[notes](page:vgs.voice) or [notes](page:acme.models)."
        link: "notes"
    }
    // Two cited words, named in another order than the text holds them, as
    // a row's message links its source and its way back.
    LinkText {
        id: several
        y: 680
        width: 400
        text: "Your config sets 4. Use the theme"
        link: ["Use the theme", "Your config"]
    }
    SignalSpy { id: severalActivated; target: several; signalName: "activated" }
    SignalSpy { id: multiplePages; target: multiple; signalName: "pageActivated" }
    SignalSpy { id: explicitPages; target: explicit; signalName: "pageActivated" }
    SignalSpy { id: explicitActivated; target: explicit; signalName: "activated" }
    FontMetrics { id: font; font: labelOf(inline).font }
    SignalSpy { id: elsewherePages; target: elsewhere; signalName: "pageActivated" }
    SignalSpy { id: pagedPages; target: paged; signalName: "pageActivated" }
    SignalSpy { id: pagedActivated; target: paged; signalName: "activated" }
    SignalSpy { id: tablessPages; target: tabless; signalName: "pageActivated" }
    SignalSpy { id: filedPages; target: filed; signalName: "pageActivated" }
    SignalSpy { id: filedActivated; target: filed; signalName: "activated" }

    // How far the underline's top lies under the baseline, in device
    // pixels, by scale: as close as one clear device row under the
    // descenders allows, 2 device px closer than before at 2x and where it
    // was at 1x (Jarvis decision 1792451829-3591639-28142).
    readonly property var underlineTop: ({ 1: 5, 2: 8 })

    Component {
        id: scaledWindow
        Window { width: 640; height: 120; color: "black" }
    }
    Component { id: lastLineLink; LinkText { width: 180; wrapMode: Text.Wrap } }
    // Markdown another program supplies, under the fixed rows.
    Component { id: markdownLink; LinkText { y: 720; width: 360; markdown: true; wrapMode: Text.Wrap } }

    TestCase {
        name: "linktext"
        when: windowShown

        function init() {
            activated.clear();
            inlineActivated.clear();
            linked.forceActiveFocus();
        }

        function test_link_occurrences_are_marked_after_escaping() {
            const html = labelOf(linked).text;
            compare((html.match(/<font color=/g) || []).length, 2);
            verify(html.indexOf("hyprland.lua") !== -1);
            const escapedHtml = labelOf(escaped).text;
            verify(escapedHtml.indexOf("&lt;") !== -1);
            verify(escapedHtml.indexOf("&amp;") !== -1);
            compare((escapedHtml.match(/<font color=/g) || []).length, 2);
        }

        function test_styled_text_preserves_explicit_breaks_data() {
            return [
                { tag: "no newline", text: "alpha beta", want: "alpha beta" },
                { tag: "explicit break", text: "alpha\nbeta", want: "alpha<br>beta" },
                { tag: "blank line", text: "alpha\n\nbeta", want: "alpha<br><br>beta" }
            ];
        }

        function test_styled_text_preserves_explicit_breaks(data) {
            compare(linked.htmlEscaped(data.text), data.want);
        }

        function test_last_line_uses_the_existing_twin_data() {
            return [
                { tag: "empty", text: "", last: "" },
                { tag: "escaped", text: "<T> &", last: "<T> &" },
                { tag: "wrapped", text: "gjpqy\nT", last: "T" }
            ];
        }

        function test_last_line_uses_the_existing_twin(data) {
            const item = createTemporaryObject(lastLineLink, root, { text: data.text });
            verify(item !== null);
            const label = labelOf(item);
            const twin = item.twin;
            verify(twin instanceof TextEdit);
            verify(item.Window.window !== null);
            compare(twin.parent, null);
            compare(twin.Window.window, null);
            tryCompare(label, "lastLine", data.last);
            compare(label.twinHolder.twin, null);
            fuzzyCompare(item.inkBelow, item.height - label.y - label.height + label.inkBelow, 0.001);
            twin.width = label.width + 1;
            tryCompare(label, "lastLine", null);
            compare(label.twinHolder.twin, null, "pending supplied layout never falls back to another twin");
            fuzzyCompare(item.inkBelow, item.height - label.y - label.height + label.inkBelow, 0.001);
            twin.width = Qt.binding(() => label.width);
            tryCompare(label, "lastLine", data.last);
            compare(label.twinHolder.twin, null);
        }

        function test_empty_link_takes_no_tab_focus() {
            compare(linked.activeFocusOnTab, true);
            compare(plain.activeFocusOnTab, false);
            compare(missing.linked, false);
            compare(missing.activeFocusOnTab, false);
        }

        function test_initial_focus_has_no_ring_and_tab_shows_it() {
            linked.forceActiveFocus(Qt.OtherFocusReason);
            const ring = ringOf(linked);
            verify(ring !== undefined, "the linked word owns its ring");
            compare(linked.activeFocus, true);
            compare(linked.Accessible.name, linked.text);
            compare(linked.Accessible.role, Accessible.Link);
            compare(linked.visualFocus, false);
            // The ring's visible is bound to its target's visualFocus, so each
            // check reads it at once. Qt 6.11.2 QuickTestResult::waitForRendering
            // waits for the next frameSwapped and requests no frame: a frame
            // that swaps before it connects leaves it to time out.
            compare(ring.visible, false);
            keyClick(Qt.Key_Tab);
            compare(escaped.activeFocus, true);
            compare(escaped.visualFocus, true);
            const nextRing = ringOf(escaped);
            verify(nextRing !== undefined, "the next linked word owns its ring");
            compare(nextRing.visible, true);
            compare(linked.visualFocus, false);
            compare(ring.visible, false);
            keyClick(Qt.Key_Backtab);
            compare(linked.activeFocus, true);
            compare(linked.visualFocus, true);
            compare(ring.visible, true);
        }

        function test_each_reference_has_its_own_pointer_and_keyboard_target() {
            compare(multiple.plain, "notes: notes or notes.");
            compare((labelOf(multiple).text.match(/<font color=/g) || []).length, 2);
            compare(multiple.underlined.length, 2);
            const spans = multiple.underlined;
            multiplePages.clear();
            for (const span of spans)
                mouseClick(multiple, (span.left + span.right) / 2, multiple.height / 2);
            compare(multiplePages.count, 2);
            compare(multiplePages.signalArguments[0][0], "file:%2Fhome%2FMy%20Home%2Fnotes%20%28draft%29.md");
            compare(PageReference.file(multiplePages.signalArguments[0][0]), "/home/My Home/notes (draft).md");
            compare(multiplePages.signalArguments[1][0], "vgs.voice");
            compare(multiplePages.signalArguments[1][1], "Details");
            mouseClick(multiple, 2, multiple.height / 2);
            compare(multiplePages.count, 2, "the same label outside a reference is plain text");
            multiple.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Home);
            const firstBox = multiple.linkBox.x;
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Right);
            verify(multiple.linkBox.x > firstBox, "the ring follows the keyboard target");
            keyClick(Qt.Key_Space);
            compare(multiplePages.count, 4);
            compare(multiplePages.signalArguments[2][0], "file:%2Fhome%2FMy%20Home%2Fnotes%20%28draft%29.md");
            compare(multiplePages.signalArguments[3][0], "vgs.voice");
            keyClick(Qt.Key_Left);
            keyClick(Qt.Key_Enter);
            compare(multiplePages.signalArguments[4][0], "file:%2Fhome%2FMy%20Home%2Fnotes%20%28draft%29.md");
            multiplePages.clear();
            keyClick(Qt.Key_Right);
            compare(multiplePages.count, 0, "navigation opens no target");
        }

        function test_an_explicit_link_keeps_its_activation() {
            explicitPages.clear();
            explicitActivated.clear();
            explicit.forceActiveFocus();
            keyClick(Qt.Key_Return);
            const span = explicit.underlined[1];
            mouseClick(explicit, (span.left + span.right) / 2, explicit.height / 2);
            compare(explicitActivated.count, 2);
            compare(explicitPages.count, 0);
        }

        function test_each_cited_word_is_its_own_target() {
            compare(several.links.map(item => item.words), ["Your config", "Use the theme"], "the links stand in the text's order");
            compare(several.underlined.length, 2);
            severalActivated.clear();
            several.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Right);
            compare(several.currentLink, 1, "an arrow selects the other words");
            keyClick(Qt.Key_Space);
            const span = several.underlined.find(item => item.index === 0);
            mouseClick(several, (span.left + span.right) / 2, span.line * several.linePitch + several.linePitch / 2);
            compare(severalActivated.signalArguments.map(args => args[0]), ["Your config", "Use the theme", "Your config"], "each activation names its words");
        }

        function test_a_page_reference_draws_its_words_as_the_link() {
            compare(paged.plain, "Add a key on the Models page first.");
            compare(paged.Accessible.name, "Add a key on the Models page first.");
            const html = labelOf(paged).text;
            compare((html.match(/<font color=/g) || []).length, 1);
            verify(html.indexOf(">Models page</font>") !== -1, "the reference's words are the link");
            compare(paged.underlined.length, 1, "the words draw one underline");
            compare(html.indexOf("page:"), -1, "the target is not drawn");
            compare(paged.activeFocusOnTab, true);
        }

        function test_a_page_reference_activates_its_page_and_tab() {
            pagedPages.clear();
            pagedActivated.clear();
            tablessPages.clear();
            paged.forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(pagedPages.count, 1);
            compare(pagedPages.signalArguments[0][0], "acme.models");
            compare(pagedPages.signalArguments[0][1], "Details");
            compare(pagedActivated.count, 0, "a page reference emits no plain activation");
            mouseClick(tabless, 4, tabless.height / 2);
            compare(tablessPages.count, 1);
            compare(tablessPages.signalArguments[0][0], "acme.models");
            compare(tablessPages.signalArguments[0][1], "", "a reference without a tab names none");
        }

        // The file reference travels as the page `file:<path>`, which the
        // owner hands on to the core's reference route.
        function test_a_file_reference_activates_its_path() {
            compare(filed.plain, "Shorten AGENTS.md first.");
            compare(labelOf(filed).text.indexOf("file:"), -1, "the target is not drawn");
            compare(filed.underlined.length, 1, "the words draw one underline");
            compare(filed.activeFocusOnTab, true);
            filedPages.clear();
            filedActivated.clear();
            filed.forceActiveFocus();
            keyClick(Qt.Key_Return);
            mouseClick(filed, filed.linkBox.x + filed.linkBox.width / 2, filed.linkBox.y + filed.linkBox.height / 2);
            compare(filedPages.count, 2, "the keyboard and the pointer each activate it once");
            for (const args of filedPages.signalArguments) {
                compare(args[0], "file:~%2F.local%2Fshare%2Fvgs%2FAGENTS.md");
                compare(args[1], "");
            }
            compare(filedActivated.count, 0, "a file reference emits no plain activation");
        }

        function test_a_link_the_text_does_not_hold_gives_way_to_the_page_reference() {
            compare(elsewhere.plain, "Choose it in Models.");
            compare(elsewhere.words, "Models");
            compare(elsewhere.linked, true);
            elsewherePages.clear();
            elsewhere.forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(elsewherePages.count, 1);
            compare(elsewherePages.signalArguments[0][0], "acme.models");
            compare(elsewherePages.signalArguments[0][1], "Settings");
        }

        function test_a_reference_to_no_page_reads_as_its_words() {
            compare(pageless.plain, "Turn it on in Plugins.");
            compare(pageless.linked, false);
            compare(pageless.activeFocusOnTab, false);
        }

        function test_clicked_signal_activates() {
            linked.clicked();
            compare(activated.count, 1);
        }

        function test_keyboard_activates() {
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Enter);
            keyClick(Qt.Key_Space);
            compare(activated.count, 3);
        }

        function descendants(item) {
            const found = [];
            for (const child of item.children) found.push(child, ...descendants(child));
            return found;
        }

        function ringOf(item) {
            return descendants(item).find(child => child.target === item && child.border !== undefined);
        }

        // Each case: the item, the line its link is on and what its ring
        // holds: the words and the punctuation against their end.
        function test_focus_ring_stands_clear_of_the_link_words_on_every_side() {
            const cases = [
                [inline, 0, "hyprland.lua"],
                [wrapped, 1, "hyprland.lua"],
                [closing, 0, "hyprland.lua."]
            ];
            const clear = Theme.focusRing.offset;
            for (const [item, line, held] of cases) {
                const label = labelOf(item);
                const box = item.linkBox;
                const baseline = line * label.lineBox + label.baselineOffset;
                const x = line === 0 ? font.advanceWidth(item.drawn.slice(0, item.run[0])) : 0;
                fuzzyCompare(box.x, x, 0.5, "the box starts at the words");
                fuzzyCompare(box.width, font.advanceWidth(held), 1, "the box is as wide as the words and the mark against them");
                compare(box.y, Math.floor(baseline + font.tightBoundingRect(held).y), "the box starts at the words' highest ink");
                compare(box.y + box.height, Math.ceil(baseline + item.underlineOffset + item.underlineThickness), "the box ends at the underline's bottom");
                verify(box.y > line * label.lineBox, "the box starts at the words' ink, not their line box: " + box.y);
                item.forceActiveFocus(Qt.TabFocusReason);
                const ring = ringOf(item);
                verify(ring !== undefined && ring.visible, "the focused link draws its ring");
                const at = ring.mapToItem(item, 0, 0);
                const stroke = ring.border.width;
                compare(box.x - (at.x + stroke), clear, "clear of the words' start");
                compare(at.x + ring.width - stroke - (box.x + box.width), clear, "clear of the words' end");
                compare(box.y - (at.y + stroke), clear, "clear of the words' top");
                compare(at.y + ring.height - stroke - (box.y + box.height), clear, "clear of the underline");
                verify(ring.width < item.width, "the ring leaves the prose outside it");
            }
            // The glyph before the words stands a pixel past the ring's outer
            // edge, and no further than one gap space more. The text after
            // the words keeps its spacing.
            const reach = Theme.focusRing.offset + Theme.focusRing.width + 1;
            const glue = font.advanceWidth("\u202f");
            for (const item of [inline, wrapped, closing]) {
                const start = item.drawn.indexOf("hyprland.lua");
                const before = item.drawn.slice(0, start).match(/[ \u202f]*$/)[0];
                verify(font.advanceWidth(before) >= reach, "room for the ring: " + font.advanceWidth(before));
                if (before.indexOf("\u202f") !== -1)
                    verify(font.advanceWidth(before) - glue < reach, "no wider than the ring needs: " + font.advanceWidth(before));
                verify(!before.endsWith("\u202f"), "no line starts with a gap before the words");
                compare(item.drawn.slice(start), item.plain.slice(item.plain.indexOf("hyprland.lua")), "the text from the words on is drawn as written");
                compare(item.drawn.replace(/\u202f/g, ""), item.plain, "the gaps are all the drawn text adds");
            }
            verify(inline.drawn.indexOf("\u202f") !== -1, "a word space narrower than the ring's room gets the gap");
            verify(labelOf(inline).text.indexOf("&#x202f; <font") !== -1, "styled text keeps the gap only as its entity");
            compare(inline.Accessible.name, inline.plain, "the gap is drawn, not read out");
        }

        // A message that changes to a shorter one, as a row's does when
        // its source changes, is measured only with its own link's run:
        // a position past the new text logs a QTextCursor warning, which
        // fails this file.
        function test_a_shorter_text_is_measured_with_its_own_run() {
            changing.text = "Overridden by your Hyprland config";
            changing.text = "Set by your Hyprland config";
            changing.text = "Hyprland config sets 10 px";
            compare(changing.run, [0, 15]);
            verify(changing.linkBox.width > 0 && changing.linkBox.x === 0, "the box is the link's at the text's start");
        }

        // The device rows from `from` to `to` that hold ink in the columns
        // [columns[0], columns[1]) of a grab on black.
        function inkRows(img, columns, from, to) {
            const rows = [];
            for (let row = from; row < Math.min(to, img.height); row++) {
                for (let col = columns[0]; col < columns[1]; col++) {
                    const c = img.pixel(col, row);
                    if (Math.max(c.r, c.g, c.b) > 0.02) {
                        rows.push(row);
                        break;
                    }
                }
            }
            return rows;
        }

        function underlines(item) {
            return descendants(item).filter(child => child.modelData !== undefined);
        }

        // Each case: the item, the baseline of the line its link is on, and
        // the text on that line under the link. Every run of its underline
        // starts a clear pixel row under the font's descent, which the
        // words' lowest ink stays above.
        function test_the_underline_keeps_a_row_under_the_descenders() {
            const cases = [
                [descending, labelOf(descending).baselineOffset, "Remove key"],
                [wrapped, labelOf(wrapped).baselineOffset + labelOf(wrapped).lineBox, "hyprland.lua"]
            ];
            for (const [item, baseline, inked] of cases) {
                const runs = underlines(item);
                compare(runs.length, 1, item.text + " draws one underline");
                const top = runs[0].y;
                const ink = font.tightBoundingRect(inked);
                verify(top >= baseline + font.descent + 1, item.text + ": the underline starts " + (top - baseline) + " px under the baseline, the descent is " + font.descent);
                verify(top - (baseline + ink.y + ink.height) >= 1, item.text + ": the words' ink ends " + (top - baseline - ink.y - ink.height) + " px over the underline");
                compare(runs[0].height, Math.max(1, Math.round(font.lineWidth)));
            }
        }

        // The underline runs under each occurrence alone, from its first
        // glyph to its last one's end.
        function test_the_underline_runs_under_the_words() {
            const runs = underlines(inline);
            compare(runs.length, 1);
            const start = font.advanceWidth(inline.drawn.slice(0, inline.run[0]));
            verify(Math.abs(runs[0].x - start) <= 1, "the underline starts at the words: " + runs[0].x + ", not " + start);
            verify(Math.abs(runs[0].width - words.advanceWidth) <= 1, "the underline is the words' width: " + runs[0].width + ", not " + words.advanceWidth);
            compare(underlines(linked).length, 2, "each occurrence is underlined");
            compare(underlines(plain).length, 0);
            compare(underlines(missing).length, 0);
        }

        function test_the_link_and_its_underline_take_the_handed_colour() {
            verify(!Qt.colorEqual(hosted.linkColor, Theme.color.accent), "the handed colour is not the accent");
            verify(labelOf(hosted).text.indexOf("<font color=\"" + hosted.linkColor + "\">hyprland.lua</font>") !== -1, labelOf(hosted).text);
            const hostedRule = underlines(hosted)[0].children.find(child => child instanceof Rectangle && child.visible);
            verify(hostedRule !== undefined, "the solid underline draws");
            verify(Qt.colorEqual(hostedRule.color, hosted.linkColor), "the underline draws " + hostedRule.color);
            verify(Qt.colorEqual(inline.linkColor, Theme.color.accent), "a link handed no colour draws the accent");
            const inlineRule = underlines(inline)[0].children.find(child => child instanceof Rectangle && child.visible);
            verify(inlineRule !== undefined, "the default solid underline draws");
            verify(Qt.colorEqual(inlineRule.color, Theme.color.accent));
        }

        // The underline draws only while the pointer is on the words, at the
        // font's line width; the words before the link draw none. Its name
        // sorts it before the click tests: after a mouseClick the runner's
        // moves leave the area's containsMouse set (this file under
        // scripts/qml-unit.sh on 2026-10-13).
        function test_hover_alone_draws_the_underline() {
            // A link inside running text is underlined at rest and on hover.
            const run = underlines(inline)[0];
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(inline, "hoveredLink", false);
            compare(inline.standalone, false);
            compare(run.visible, true, "a link in running text is underlined at rest");
            compare(run.height, Math.max(1, Math.round(font.lineWidth)));
            mouseMove(inline, inline.linkBox.x + inline.linkBox.width / 2, inline.height / 2);
            tryCompare(inline, "hoveredLink", true);
            compare(run.visible, true, "and on hover");
            // A link that is the whole text is underlined on hover alone.
            const alone = underlines(descending)[0];
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(descending, "hoveredLink", false);
            compare(descending.standalone, true);
            compare(alone.visible, false, "a link that is the whole text draws no underline at rest");
            mouseMove(descending, descending.linkBox.x + descending.linkBox.width / 2, descending.height / 2);
            tryCompare(descending, "hoveredLink", true);
            compare(alone.visible, true, "the hovered words draw their underline");
            compare(alone.height, Math.max(1, Math.round(font.lineWidth)));
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(descending, "hoveredLink", false);
            compare(alone.visible, false, "the underline goes on exit");
        }

        // The drawn underline, read from the window's device pixels at 1x
        // and 2x. A link that is the whole text, and a word under its
        // TextUnderline, draw none at rest and none under keyboard focus,
        // which draws the ring alone; a link inside running text draws the
        // same underline at rest, under focus and on hover. On hover each
        // stands `underlineTop` under the baseline, a clear row under the
        // lowest descender ink of "gypqj".
        function test_hover_draws_the_underline_at_its_top_data() {
            const rows = [];
            for (const scale of [1, 2])
                for (const kind of ["link", "in-text", "word"])
                    rows.push({ tag: kind + " at " + scale + "x", kind: kind, scale: scale });
            return rows;
        }

        function test_hover_draws_the_underline_at_its_top(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const window = scaledWindow.createObject(null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            window.visible = true;
            const linked = data.kind !== "word";
            const item = data.kind === "link"
                ? Qt.createQmlObject("import qs.Ui\nLinkText { x: 8; y: 8; text: \"gypqj gypqj\"; link: \"gypqj gypqj\" }", window.contentItem)
                : data.kind === "in-text"
                ? Qt.createQmlObject("import qs.Ui\nLinkText { x: 8; y: 8; text: \"Open gypqj gypqj now\"; link: \"gypqj gypqj\" }", window.contentItem)
                : Qt.createQmlObject("import qs.Ui\nLabel { id: word; x: 8; y: 8; text: \"gypqj gypqj\"; TextUnderline { label: word } }", window.contentItem);
            const label = linked ? labelOf(item) : item;
            const drawn = linked ? item.drawn : item.text;
            const ratio = label.Screen.devicePixelRatio;
            const words = Qt.createQmlObject("import QtQuick\nTextMetrics {}", window.contentItem);
            words.font = label.font;
            const at = drawn.indexOf("gypqj");
            const advance = text => { words.text = text; return words.advanceWidth; };
            const wordStart = advance(drawn.slice(0, at));
            const wordEnd = advance(drawn.slice(0, at + 5));
            const spaceEnd = advance(drawn.slice(0, at + 6));
            const origin = label.mapToItem(window.contentItem, 0, 0);
            const baseline = Math.floor((origin.y + label.baselineOffset) * ratio);
            const below = Math.ceil((origin.y + label.baselineOffset + label.font.pixelSize) * ratio);
            // The glyph columns of the link's first word, and the columns of
            // the space after it, which only an underline inks.
            const glyphs = [Math.floor((origin.x + wordStart) * ratio), Math.floor((origin.x + wordEnd) * ratio)];
            const space = [Math.ceil((origin.x + wordEnd) * ratio), Math.floor((origin.x + spaceEnd) * ratio)];
            verify(space[1] > space[0], "the space between the words holds a column");
            const show = on => linked
                ? mouseMove(item, on ? item.linkBox.x + item.linkBox.width / 2 : item.width + 40, on ? item.height / 2 : item.height + 40)
                : item.children.find(child => child.label === item).visible = on;
            // A word's underline rests unseen until its owner shows it.
            if (linked) {
                show(false);
                tryCompare(item, "hoveredLink", false);
            }
            const restLine = inkRows(grabImage(window.contentItem), space, baseline, below);
            let focusLine = restLine;
            if (linked) {
                window.requestActivate();
                tryCompare(window, "active", true);
                item.forceActiveFocus(Qt.TabFocusReason);
                compare(ringOf(item).visible, true, "keyboard focus draws the ring");
                // The ring's bottom edge lies under the underline's room.
                focusLine = inkRows(grabImage(window.contentItem), space, baseline, Math.floor((origin.y + item.linkBox.y + item.linkBox.height) * ratio));
                item.focus = false;
            }
            show(true);
            if (linked) tryCompare(item, "hoveredLink", true);
            const hoverImage = grabImage(window.contentItem);
            const hovered = inkRows(hoverImage, space, baseline, below);
            // The descenders: the glyph columns' ink above the underline.
            const descender = inkRows(hoverImage, glyphs, baseline, hovered.length > 0 ? hovered[0] : below).pop();
            const run = linked ? underlines(item)[0] : item.children.find(child => child.label === item);
            const top = (run.mapToItem(window.contentItem, 0, 0).y - origin.y - label.baselineOffset) * ratio;
            show(false);
            window.destroy();
            compare(ratio, data.scale, "the window draws at its screen's scale");
            verify(descender > baseline, "the descenders ink under the baseline");
            if (data.kind === "in-text") {
                compare(restLine, hovered, "a link in running text draws its hover underline at rest");
                compare(focusLine, hovered, "and the same under keyboard focus");
            } else {
                compare(restLine, [], "no underline at rest");
                compare(focusLine, [], "no underline under keyboard focus");
            }
            verify(hovered.length > 0, "the hover draws the underline");
            compare(top, root.underlineTop[data.scale], "the underline's top in device pixels under the baseline");
            verify(hovered[0] - descender - 1 >= 1, "one clear device row between the descenders and the underline: " + (hovered[0] - descender - 1));
        }

        function test_pointer_activates_only_the_link() {
            mouseClick(linked, 4, linked.height / 2);
            compare(activated.count, 1);
            mouseClick(linked, linked.width - 4, linked.height / 2);
            compare(activated.count, 1);
            mouseClick(inline, before.advanceWidth / 2, inline.height / 2);
            compare(inlineActivated.count, 0, "the words before the link do not activate it");
            mouseClick(inline, inline.linkBox.x + inline.linkBox.width / 2, inline.height / 2);
            compare(inlineActivated.count, 1, "the link's words activate it");
        }

        // The Markdown mode's drawn document.
        function markdownTwin(item) { return item.children.find(child => child instanceof TextEdit && child.visible); }
        function made(text, trailing) {
            const item = markdownLink.createObject(root, { text: text, trailingLink: trailing === undefined ? "" : trailing });
            tryVerify(() => item.plain !== "" || text === "", 1000, "the Markdown is read");
            return item;
        }
        function clickLink(item, words) {
            const index = item.links.findIndex(link => link.words === words);
            verify(index !== -1, words + " is a link in " + JSON.stringify(item.plain));
            tryVerify(() => item.underlined.some(span => span.index === index), 1000, "the words are laid out");
            const span = item.underlined.find(span => span.index === index);
            mouseClick(item, (span.left + span.right) / 2, span.top + span.height / 2);
        }

        // Qt reads the Markdown: no mark and no address shows, blocks stand
        // apart at U+2029 and a list's markers are drawn, not characters.
        // A link to an http or https address is a link where it stands;
        // a page, a file or a script reads as its words, and an image or a
        // tag loads nothing. A link's words keep each space Qt read, and
        // the trailing link follows the last word.
        function test_markdown_reads_as_formatted_text_with_web_links_data() {
            const plan = "https://example.invalid/plan";
            return [
                { tag: "emphasis-and-list", text: "**Bold** and *italic*\n\n- one\n- two", plain: "Bold and italic\u2029one\u2029two", links: [] },
                { tag: "heading", text: "# Title\n\nBody", plain: "Title\u2029Body", links: [] },
                { tag: "web-link", text: "See [the plan](" + plan + ").", plain: "See the plan.", links: [["the plan", plan]] },
                { tag: "bold-link", text: "**[VGS-7](" + plan + ")**: choose", plain: "VGS-7: choose", links: [["VGS-7", plan]] },
                { tag: "other-schemes", text: "[page](page:vgs.settings) [file](file:///etc/passwd) [run](javascript:alert(1))", plain: "page file run", links: [] },
                { tag: "image", text: "![the cover](https://example.invalid/cover.png) stays", plain: "the cover stays", links: [] },
                { tag: "tag", text: "<b>bold</b>", plain: "<\u2060b>bold<\u2060/b>", links: [] },
                { tag: "spaced-code-links", text: "Run [`make  check`](" + plan + ")\nbefore [`git  push`](page:vgs.settings)\n\nThen [`say  so`](" + plan + ").",
                    trailing: "More..", plain: "Run make  check before git  push\u2029Then say  so.\u00a0More..",
                    links: [["make  check", plan], ["say  so", plan], ["More..", ""]] }
            ];
        }
        function test_markdown_reads_as_formatted_text_with_web_links(data) {
            const item = made(data.text, data.trailing);
            compare(item.plain, data.plain);
            compare(JSON.stringify(item.links.map(link => [link.words, link.url])), JSON.stringify(data.links));
            for (const link of item.links) compare(item.plain.slice(link.start, link.end), link.words, "a link's span holds its words");
            verify(markdownTwin(item).visible, "the document draws");
            verify(!labelOf(item).visible, "the plain label does not");
            item.destroy();
        }

        // The width of WORDS in the type role ROLE, at WEIGHT when given.
        function advance(role, words, weight) {
            const metrics = Qt.createQmlObject("import QtQuick\nTextMetrics {}", root);
            metrics.font = Qt.font({ family: role.family, pixelSize: role.size, weight: weight === undefined ? role.weight : weight });
            metrics.text = words;
            const width = metrics.advanceWidth;
            metrics.destroy();
            return width;
        }

        // The formatted-text rule (design-system.md § Copy), one sample of
        // each element. A wrapped line follows on the label's line box; a
        // block gap stands between blocks, a smaller one between list items
        // and under a heading, a larger one above a heading and none between
        // code lines, and a code block's band takes its padding from the
        // gaps around it. Headings draw in their level's role, code in the
        // code role on its band, and a quote indented past its bar.
        function test_markdown_sets_each_element_by_the_formatted_text_rule() {
            const words = "The briefing reads the calendar, the weather and the open asks, in that order, and stops at the first question you answer.";
            const item = made(words + "\n\n**Run** `make check` first.\n\n# Section\n\nBody under it.\n\n## Detail\n\n- one\n- two\n\n"
                + "> Quoted line\n\n```\ncode one\n  code two\n```\n\nAfter code.");
            compare(item.plain, words + "\u2029Run make check first.\u2029Section\u2029Body under it.\u2029Detail\u2029one\u2029two"
                + "\u2029Quoted line\u2029code one\u2029  code two\u2029After code.");
            const page = markdownTwin(item);
            const at = index => page.positionToRectangle(index);
            const top = index => at(index).y;
            const starts = [0];
            for (let i = 0; i < item.plain.length; i++) if (item.plain.charAt(i) === "\u2029") starts.push(i + 1);
            const box = item.labelItem.lineBox, space = Theme.space, pad = Theme.codeLine.padding;
            const roleBox = role => Math.round(role.size * role.lineHeight);
            let second = 1;
            while (second < starts[1] && top(second) === top(0)) second++;
            verify(second < starts[1] - 1, "the first paragraph wraps");
            fuzzyCompare(top(second) - top(0), box, 1, "a wrapped line follows on the line box");
            fuzzyCompare(top(starts[1]) - top(starts[1] - 2), box + space.lg, 1, "a block gap follows a paragraph");
            fuzzyCompare(top(starts[3]) - top(starts[1]), box + space.xxl + roleBox(Theme.text.h2) + space.xs, 1, "a heading stands apart from what is above it");
            fuzzyCompare(top(starts[5]) - top(starts[3]), box + space.xxl + roleBox(Theme.text.h3) + space.xs, 1, "and a subheading");
            fuzzyCompare(top(starts[6]) - top(starts[5]), box + space.xs, 1, "list items stand closer");
            fuzzyCompare(top(starts[7]) - top(starts[6]), box + space.lg, 1, "a quote follows on the block gap");
            fuzzyCompare(top(starts[9]) - top(starts[8]), roleBox(Theme.text.code), 1, "code lines take no gap");
            fuzzyCompare(top(starts[10]) - top(starts[7]), box + 2 * (space.lg + pad + roleBox(Theme.text.code)), 1, "a code block's band takes its room");

            const width = (from, to) => at(to).x - at(from).x;
            fuzzyCompare(width(starts[2], starts[3] - 1), advance(Theme.text.h2, "Section"), 1, "a heading draws in the h2 role");
            fuzzyCompare(width(starts[4], starts[5] - 1), advance(Theme.text.h3, "Detail"), 1, "a subheading in the h3 role");
            fuzzyCompare(width(0, 3), advance(Theme.text.body, "The"), 1, "prose keeps the body role");
            fuzzyCompare(width(starts[1], starts[1] + 3), advance(Theme.text.body, "Run", Font.Bold), 1, "bold keeps the body family at its weight");
            fuzzyCompare(width(starts[1] + 15, starts[2] - 1), advance(Theme.text.body, "first."), 1, "prose after inline code keeps the body role");
            fuzzyCompare(width(starts[1] + 4, starts[1] + 14), advance(Theme.text.code, "make check"), 1, "inline code in the code role");
            const fill = (from, to) => page.getFormattedText(from, to).indexOf("background-color") !== -1;
            verify(fill(starts[1] + 4, starts[1] + 14), "inline code takes the code line's fill");
            verify(!fill(0, starts[1] - 1) && !fill(starts[1], starts[1] + 3) && !fill(starts[1] + 15, starts[2] - 1), "prose and bold take no fill");
            fuzzyCompare(width(starts[8], starts[9] - 1), advance(Theme.text.code, "code one"), 1, "a code line in the code role");
            fuzzyCompare(at(starts[8]).x - at(0).x, pad, 1, "a code line stands inside its band");
            fuzzyCompare(at(starts[7]).x - at(0).x, space.lg, 1, "a quote is indented");
            verify(at(starts[5]).x > at(0).x, "a list item keeps its indent");

            const band = item.bands.filter(drawn => drawn.kind === "code");
            const bar = item.bands.filter(drawn => drawn.kind === "quote");
            compare(band.length, 1, "one band holds the code block");
            compare(bar.length, 1, "one bar marks the quote");
            const quoteEnd = at(starts[8] - 1), codeEnd = at(starts[10] - 1);
            compare(band[0].width, item.width, "the band runs the text's width");
            verify(band[0].y <= top(starts[8]) - pad + 1 && band[0].y + band[0].height >= codeEnd.y + codeEnd.height + pad - 1, "the band holds its lines and padding");
            verify(band[0].y >= quoteEnd.y + quoteEnd.height + space.lg - 1, "the band clears the quote by a block gap");
            verify(top(starts[10]) >= band[0].y + band[0].height + space.lg - 1, "and the paragraph after it");
            compare(bar[0].x, 0);
            compare(bar[0].width, Theme.border.thick);
            verify(bar[0].y <= top(starts[7]) && bar[0].y + bar[0].height >= quoteEnd.y + quoteEnd.height, "the bar runs beside the quote's line");
            const filled = item.children.filter(child => child instanceof Rectangle && child.width === item.width);
            verify(filled.some(child => Qt.colorEqual(child.color, Theme.codeLine.background)), "the band draws in the code line's fill");
            item.destroy();
        }

        // Qt's anchor would draw in the palette's link colour: the drawn
        // document holds none, so every link is LinkText's own.
        function test_markdown_draws_no_qt_anchor() {
            const item = made("Read [one](https://example.invalid/1) and [two](page:vgs.settings), then [three](https://example.invalid/3).");
            const twin = markdownTwin(item);
            for (let at = 0; at < item.plain.length; at++) {
                const box = twin.positionToRectangle(at);
                compare(twin.linkAt(box.x + 1, box.y + box.height / 2), "", "no anchor at " + at);
            }
            compare(item.links.length, 2);
            tryVerify(() => item.underlined.length >= 2, 1000, "each web link has its own underline");
            item.destroy();
        }

        function test_markdown_links_activate_their_address_by_pointer_and_keys() {
            const item = made("Read [one](https://example.invalid/1) and [two](https://example.invalid/2).");
            const spy = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"addressActivated\" }", root);
            spy.target = item;
            const words = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"activated\" }", root);
            words.target = item;
            clickLink(item, "two");
            compare(spy.count, 1);
            compare(spy.signalArguments[0][0], "https://example.invalid/2");
            item.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Return);
            compare(spy.signalArguments[1][0], "https://example.invalid/1", "Return opens the selected link");
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Space);
            compare(spy.signalArguments[2][0], "https://example.invalid/2", "an arrow moves to the next link");
            compare(words.count, 0, "a web link emits its address alone");
            spy.destroy();
            words.destroy();
            item.destroy();
        }

        function test_plain_rtl_wrapping_follows_the_drawn_alignment() {
            const words = "שלום".repeat(18);
            const item = lastLineLink.createObject(root, { y: 720, width: 360, text: words, link: words, role: "item" });
            verify(item.underlined.length > 1, "the Hebrew filename wraps");
            const span = item.underlined[item.underlined.length - 1];
            verify(span.left > 10, "the last line is right aligned");
            fuzzyCompare(span.right, item.width, 1);
            const y = (span.line + 0.5) * item.linePitch;
            compare(item.linkAt(10, y), -1, "the gap before the last line does not act");
            compare(item.linkAt(item.width - 10, y), 0, "the glyphs at the right edge act");
            item.destroy();
        }

        function test_plain_linked_label_measures_its_last_line() {
            const item = lastLineLink.createObject(root, { y: 720, width: 360,
                text: "Read the notes in\nhyprland.lua", link: "hyprland.lua" });
            compare(item.lastLineStart, item.drawn.indexOf("hyprland.lua"));
            compare(item.labelItem.lastLine, "hyprland.lua");
            compare(item.underlined[0].line, 1);
            item.destroy();
        }

        function test_plain_adjacent_hebrew_links_keep_their_own_words() {
            const labels = ["שלום", "עולם"];
            const item = lastLineLink.createObject(root, { y: 720, width: 360,
                text: "Read " + labels.join(" ") + " today." });
            item.link = labels;
            const twin = item.twin;
            const spy = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"activated\" }", root);
            spy.target = item;
            compare(item.links.map(link => link.words), labels);
            const starts = labels.map(words => item.drawn.indexOf(words));
            const xAt = at => twin.positionToRectangle(at).x;
            const lineY = item.linePitch / 2;
            const start = xAt(starts[0]), end = xAt(starts[1] + labels[1].length);
            compare(item.underlined.length, 2);
            for (let index = 0; index < labels.length; index++) {
                const right = index === 0 ? end : xAt(starts[1]);
                const left = index === 0 ? xAt(starts[0] + labels[0].length) : start;
                const span = item.underlined[index];
                verify(span.left < span.right);
                fuzzyCompare(span.left, left, 1);
                fuzzyCompare(span.right, right, 1);
                mouseClick(item, (left + right) / 2, lineY);
                compare(spy.count, index + 1);
                compare(spy.signalArguments[index][0], labels[index]);
                fuzzyCompare(item.linkBox.x, left, 1);
                fuzzyCompare(item.linkBox.x + item.linkBox.width, right, 1);
            }
            verify(item.underlined[1].right <= item.underlined[0].left);
            spy.destroy();
            item.destroy();
        }

        function test_markdown_adjacent_hebrew_links_keep_their_own_words() {
            const labels = ["שלום", "עולם"];
            const addresses = ["https://example.invalid/1", "https://example.invalid/2"];
            const item = made("Read [" + labels[0] + "](" + addresses[0] + ") [" + labels[1] + "](" + addresses[1] + ") today.");
            const page = markdownTwin(item);
            const starts = [5, 10];
            const xAt = at => page.positionToRectangle(at).x;
            const runLeft = xAt(starts[0]), runRight = xAt(starts[1] + labels[1].length);
            const line = page.positionToRectangle(0);
            const y = line.y + line.height / 2;
            const spy = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"addressActivated\" }", root);
            spy.target = item;
            compare(JSON.stringify(item.links.map(link => [link.words, link.url])),
                JSON.stringify(labels.map((label, index) => [label, addresses[index]])));
            compare(item.underlined.length, 2);
            verify(!/<a(?:\s|>)/.test(page.getFormattedText(0, page.length)), "the document has no native anchors");

            let clicks = 0;
            const widths = [];
            for (let index = 0; index < labels.length; index++) {
                const words = labels[index], start = starts[index];
                // The surrounding Latin carets give the outer edges of
                // the Hebrew run. Inside it, the glyphs run right to left.
                const right = index === 0 ? runRight : xAt(start);
                const left = index === 0 ? xAt(start + words.length) : runLeft;
                const span = item.underlined.find(candidate => candidate.index === index);
                widths.push(right - left);
                verify(span.left < span.right, "the link's span increases in visual order");
                compare(span.top, line.y);
                fuzzyCompare(span.right, right, 1);
                fuzzyCompare(span.left, left, 1);
                let edge = right;
                for (let at = 0; at < words.length; at++) {
                    const next = at + 1 < words.length ? xAt(start + at + 1) : left;
                    const x = (edge + next) / 2;
                    compare(item.linkAt(x, y), index, "the character belongs to " + words);
                    compare(page.linkAt(x, y), "", "the drawn character has no native anchor");
                    mouseClick(item, x, y);
                    compare(spy.count, ++clicks);
                    compare(spy.signalArguments[clicks - 1][0], addresses[index]);
                    edge = next;
                }
            }
            verify(item.underlined[1].right <= item.underlined[0].left, "the links' pointer spans do not overlap");
            compare(item.linkAt((xAt(9) + xAt(10)) / 2, y), -1, "the space between the links has no owner");

            spy.clear();
            item.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Home);
            fuzzyCompare(item.linkBox.x, item.underlined[0].left, 1);
            fuzzyCompare(item.linkBox.x + item.linkBox.width, item.underlined[0].right, 1);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Right);
            fuzzyCompare(item.linkBox.x, item.underlined[1].left, 1);
            fuzzyCompare(item.linkBox.x + item.linkBox.width, item.underlined[1].right, 1);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            compare(spy.count, 3);
            compare(spy.signalArguments[0][0], addresses[0]);
            compare(spy.signalArguments[1][0], addresses[1]);
            compare(spy.signalArguments[2][0], addresses[0]);

            // Wrap after the first label. Qt's caret at its first logical
            // character can then be on the far side of the displayed word.
            item.width = runLeft + widths[0] + (xAt(9) - xAt(10)) + 2;
            compare(item.underlined.length, 2);
            verify(item.underlined[0].top < item.underlined[1].top, "the labels are on different lines");
            for (let index = 0; index < labels.length; index++) {
                const span = item.underlined[index];
                fuzzyCompare(span.right - span.left, widths[index], 1, "wrapping keeps every glyph");
            }
            spy.destroy();
            item.destroy();
        }

        function test_markdown_short_hebrew_link_can_be_far_from_its_logical_caret() {
            const address = "https://example.invalid/1";
            const item = made("Read [ש](" + address + ")לום today.");
            const page = markdownTwin(item);
            const left = page.positionToRectangle(6).x;
            const right = page.positionToRectangle(9).x;
            const line = page.positionToRectangle(0);
            const y = line.y + line.height / 2;
            const spy = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"addressActivated\" }", root);
            spy.target = item;
            compare(item.links.length, 1);
            compare(item.underlined.length, 1);
            fuzzyCompare(item.underlined[0].left, left, 1);
            fuzzyCompare(item.underlined[0].right, right, 1);
            mouseClick(item, (left + right) / 2, y);
            compare(spy.count, 1);
            compare(spy.signalArguments[0][0], address);
            spy.destroy();
            item.destroy();
        }

        function test_markdown_arabic_ligatures_keep_their_link_data() {
            return [
                { tag: "entire-label", labels: ["لا", "كتاب"] },
                { tag: "inside-label", labels: ["كتاب", "السلام"] }
            ];
        }

        function test_markdown_arabic_ligatures_keep_their_link(data) {
            const [first, second] = data.labels;
            const address1 = "https://example.invalid/1", address2 = "https://example.invalid/2";
            const item = made("Read [" + first + "](" + address1 + ") [" + second + "](" + address2 + ") today.");
            const spy = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"addressActivated\" }", root);
            spy.target = item;
            compare(JSON.stringify(item.links.map(link => link.words)), JSON.stringify(data.labels));
            clickLink(item, first);
            clickLink(item, second);
            compare(spy.count, 2);
            compare(spy.signalArguments[0][0], address1);
            compare(spy.signalArguments[1][0], address2);
            spy.destroy();
            item.destroy();
        }

        // The trailing words follow the last word a no-break space apart,
        // as a link that emits them, and follow their own changes.
        function test_markdown_trailing_link_follows_the_last_word() {
            const item = made("Choose A or B", "More..");
            compare(item.plain, "Choose A or B\u00a0More..");
            compare(JSON.stringify(item.links.map(link => [link.words, link.url])), JSON.stringify([["More..", ""]]));
            const words = Qt.createQmlObject("import QtTest\nSignalSpy { signalName: \"activated\" }", root);
            words.target = item;
            item.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(words.count, 1);
            compare(words.signalArguments[0][0], "More..");
            item.linkColor = "#123456";
            tryCompare(item, "plain", "Choose A or B\u00a0More..");
            compare(item.links.length, 1, "a new colour reads the document again once");
            item.trailingLink = "";
            tryCompare(item, "plain", "Choose A or B");
            compare(item.links.length, 0);
            item.text = "Choose [C](https://example.invalid/c)";
            tryCompare(item, "plain", "Choose C");
            compare(item.links.length, 1);
            words.destroy();
            item.destroy();
        }

        // Ask text loads nothing: an image becomes its alt text, and a word
        // joiner after every "<" and every "![" keeps a tag, an autolink or
        // an image from starting, code included.
        function test_inert_markdown_starts_no_image_or_tag_data() {
            return [
                { tag: "inline-image", text: "![alt](https://example.invalid/a.png)", want: "alt" },
                { tag: "reference-image", text: "![alt][cover]\n\n[cover]: https://example.invalid/a.png", want: "alt\n\n[cover]: https://example.invalid/a.png" },
                { tag: "undefined-reference", text: "![alt][none]", want: "!\u2060[alt][none]" },
                { tag: "html", text: "<img src=\"file:///etc/hostname\">", want: "<\u2060img src=\"file:///etc/hostname\">" },
                { tag: "autolink", text: "<https://example.invalid>", want: "<\u2060https://example.invalid>" },
                { tag: "code-span", text: "`![a](b)`", want: "`!\u2060[a](b)`" },
                { tag: "escaped", text: "\\![alt](u)", want: "\\!\u2060[alt](u)" }
            ];
        }
        function test_inert_markdown_starts_no_image_or_tag(data) {
            compare(linked.inertMarkdown(data.text), data.want);
        }
    }
}
