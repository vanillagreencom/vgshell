import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Appearance.js" as Appearance

// Jarvis's words while its voice is muted: they appear a word at a time
// until they catch up with the caption, then every animation has ended;
// at most three lines draw, the newest at the bottom, and only the tail
// they need is laid out; a caption that grows inside its last drawn word
// keeps its words, and one that changes an earlier word starts over; a
// word wider than the view breaks after a slash or a hyphen, and a cut
// line opens at such a break; motion scale 0 shows the text whole. Words takes plain values: the
// bubble's are its look's, as
// `words` below is handed them; tst_jarvis_reply_card.qml reads the reply
// card's real Words and tst_jarvis_overlay.qml the bubble's.
Item {
    id: root
    width: 400
    height: 200

    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })
    Words {
        id: words
        width: 380
        window: root.look.words.lines
        stepDuration: root.look.words.step
        fadeDuration: root.look.words.fade
        liftDuration: root.look.words.lift
        newestInk: root.look.ink.text
        olderInk: root.look.ink.text
        newestOpacity: root.look.words.newest
        middleOpacity: root.look.words.middle
        oldestOpacity: root.look.words.oldest
    }

    // The body role's font, which every line of Words draws in.
    Label {
        id: probe
        visible: false
        role: "body"
    }
    TextMetrics {
        id: measure
        font: probe.font
    }

    TestCase {
        name: "jarvis-words"
        when: windowShown

        function init() {
            UnitTheme.reset();
            words.text = "";
            words.width = 380;
        }

        // The drawn lines, top to bottom, each as its plain text.
        function drawn() {
            return words.children.filter(child => child.line !== undefined && child.visible)
                .sort((a, b) => a.y - b.y);
        }
        function textOf(slot) {
            return (slot.line.head === "" ? "" : slot.line.head + " ") + slot.line.last;
        }

        function test_words_catch_up_then_stand_still() {
            words.text = "On it. The balance is ready";
            verify(words.count < 6, "the words do not appear at once");
            tryVerify(() => words.count > 1 && words.count < 6, 2000, "the words appear one at a time: " + words.count);
            tryVerify(() => words.settled, 5000, "the reveal ends");
            compare(words.shown, "On it. The balance is ready");
            compare(words.newest, 1, "the newest word ends opaque");
        }

        function test_three_lines_at_most_newest_at_the_bottom() {
            const text = Array(40).fill("scripted reply").join(" ") + " end";
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            words.text = text;
            tryVerify(() => words.settled && words.count === 81, 1000);
            verify(words.lineCount > root.look.words.lines, "the caption is longer than the window: " + words.lineCount);
            verify(words.start > 0 && words.lines.length <= root.look.words.lines + 1,
                "only the tail is laid out: start=" + words.start + " lines=" + words.lines.length);
            const shown = drawn();
            compare(shown.length, root.look.words.lines);
            const bottom = shown[shown.length - 1];
            compare(bottom.y + bottom.height, words.implicitHeight, "the newest line sits at the bottom");
            compare([words.shownLines, words.shownHeight], [root.look.words.lines, words.implicitHeight], "a full window reports its lines");
            verify(textOf(bottom).endsWith("end"), "the bottom line ends the caption: " + textOf(bottom));
            const tail = shown.map(textOf).join(" ");
            verify(text.endsWith(" " + tail), "the lines are the caption's last, in order: " + tail);
            verify(bottom.opacity > shown[0].opacity, "the oldest line is fainter");
        }

        // Words laid out at one width and then drawn at a wider one, as the
        // box widens from the line it drew to the answer's own width once
        // the answer's first word shows, fill every line they keep room
        // for: no empty slot stands above the first drawn line, and the
        // lines read the caption's end as the wider width breaks it.
        function test_a_wider_view_draws_every_line_it_keeps_room_for() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const text = "After that the evening is free, except for the reminder to call your mother about the trip in March.";
            words.width = 90;
            words.text = text;
            tryVerify(() => words.settled && words.count === words.list.length, 1000);
            verify(words.dropped > 0, "the narrow view drops lines above its window: " + words.dropped);
            words.width = 380;
            verify(words.lineCount > 1, "the caption takes more than one line at the wide view: " + words.lineCount);
            const shown = drawn();
            compare(shown.length, words.shownLines, "every line the window keeps room for draws");
            const bottom = shown[shown.length - 1];
            compare(bottom.y + bottom.height, words.implicitHeight, "the newest line sits at the bottom");
            compare(shown[0].y, words.implicitHeight - words.shownHeight, "no empty slot stands above the first drawn line");
            const tail = shown.map(textOf).join(" ");
            verify(text.endsWith(tail) && tail.split(" ").length > 4, "the lines read the caption's end: " + tail);
            for (const slot of shown) {
                measure.text = textOf(slot);
                verify(measure.advanceWidth <= words.width, "a line fits the wide view: " + textOf(slot));
            }
        }

        function test_motion_scale_zero_shows_the_text_whole() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            words.text = "Done in one";
            tryVerify(() => words.settled && words.shown === "Done in one", 100);
            compare([words.shownLines, words.shownHeight], [1, words.lineBox], "one line reports one line's box for a ground that hugs it");
        }

        // A word wider than the view breaks after a slash or a hyphen, each
        // line taking the next part while it fits, and between characters
        // only within a part still wider than the view; no line runs past
        // the view and the lines read the word whole, in order.
        readonly property string path: "/home/sam/Documents/Projects/2026/Quarterly-Reports/Final-Drafts/Reviewed-by-Finance/Expense-Reconciliation-Q4-Version-17-final.xlsx"
        function test_a_wide_word_breaks_after_a_slash_or_a_hyphen_data() {
            return [
                { tag: "a path", word: path, breaks: /[\/-]$/ },
                { tag: "a hyphen word", word: "Expense-Reconciliation-Q4-Version-17-final-Reviewed-by-Finance-Quarterly-Reports-Draft", breaks: /-$/ },
                { tag: "an unbroken word", word: Array(4).fill("Supercalifragilisticexpialidocious").join(""), breaks: null }
            ];
        }
        function test_a_wide_word_breaks_after_a_slash_or_a_hyphen(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            words.text = data.word;
            tryVerify(() => words.settled && words.count === 1, 1000);
            const fits = text => {
                measure.text = text;
                return measure.advanceWidth <= words.width;
            };
            verify(!fits(data.word), "the word is wider than the view");
            compare(words.dropped, 0, "every line of the word is laid out");
            const lines = words.lines.map(line => line.last);
            verify(lines.length > 1, "the word takes more than one line: " + JSON.stringify(lines));
            compare(lines.join(""), data.word, "the lines read the word whole");
            for (let i = 0; i < lines.length; i++) {
                verify(fits(lines[i]), "no line runs past the view: " + lines[i]);
                if (i === lines.length - 1) continue;
                const rest = data.word.slice(lines.slice(0, i + 1).join("").length);
                if (data.breaks !== null) {
                    verify(data.breaks.test(lines[i]), "a line ends after a slash or a hyphen: " + JSON.stringify(lines));
                    const next = rest.match(/^[^\/-]*[\/-]?/)[0];
                    verify(!fits(lines[i] + next), "a line takes every part that fits: " + JSON.stringify(lines));
                } else {
                    verify(!fits(lines[i] + rest[0]), "a word with no break takes every character that fits: " + JSON.stringify(lines));
                }
            }
        }

        // The cut start of the window's top line, past which words stand,
        // opens after a slash or a hyphen of the word it cuts, or at a word,
        // never inside a part such as "ome/sam".
        function test_a_cut_line_opens_at_a_break() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            words.text = "Saved it to " + path + " and copied it to " + path + " as well";
            tryVerify(() => words.settled && words.count === words.list.length, 1000);
            const window = root.look.words.lines;
            verify(words.dropped + words.lines.length > window, "words stand above the window");
            for (const line of words.lines.slice(Math.max(0, words.lines.length - window - 1), words.lines.length - window + 1)) {
                const whole = (line.head === "" ? "" : line.head + " ") + line.last;
                const cut = line.cutHead + " " + line.cutLast;
                verify(cut.startsWith(words.ellipsis + " "), "the cut line opens with an ellipsis: " + cut);
                const rest = cut.slice(words.ellipsis.length + 1);
                verify(whole.endsWith(rest), "the cut line ends as the line does: " + JSON.stringify([whole, cut]));
                const gone = whole.slice(0, whole.length - rest.length);
                verify(gone === "" || gone.endsWith(" ") || /[\/-]$/.test(gone), "the cut opens at a break: " + JSON.stringify([whole, cut]));
            }
        }

        function test_a_caption_that_grows_inside_its_last_word_keeps_its_words() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            words.text = "help you with that";
            tryVerify(() => words.settled && words.count === 4, 100);
            UnitTheme.reset();
            words.text = "help you with that.";
            compare(words.count, 4, "the drawn words stay");
            tryVerify(() => words.settled && words.shown === "help you with that.", 2000);
        }

        function test_a_caption_that_changes_an_earlier_word_starts_over() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            words.text = "first reply here";
            tryVerify(() => words.settled, 100);
            UnitTheme.reset();
            words.text = "first reply here and more";
            verify(words.count >= 3, "an extended caption keeps its words");
            words.text = "another reply here today";
            verify(words.count < 2, "a new caption starts over: " + words.count);
            tryVerify(() => words.settled && words.shown === "another reply here today", 2000);
            words.text = "";
            compare(words.visible, false);
        }
    }
}
