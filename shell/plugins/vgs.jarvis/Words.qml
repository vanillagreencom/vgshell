import QtQuick
import qs.Ui

// Jarvis's words while its voice is muted, above the orb: the newest line
// at the bottom and at most `words.lines` lines, each older line fainter.
// Words appear one each `stepDuration` until they catch up with `text`,
// the newest fading in over `fadeDuration`; a new line moves the lines up
// over `liftDuration` while the line leaving the top fades out. Each is a Qt
// animation that ends once the words catch up, never a ticking driver, and
// at motion scale 0 every duration is 0, so the text appears whole. It
// draws only, in the values its owner hands it: the bubble hands its
// look's, the reply card under the bar J the theme's.
//
// A caption that grows, as a duplex voice's does chunk by chunk, keeps the
// words drawn: it extends them when every drawn word but the last is the
// same and the last drawn word begins the word in its place, as "that"
// becomes "that." A caption that changes an earlier word starts over.
//
// Per frame only the reveal's count, the newest word's opacity and the
// lift move; no text is laid out again. The lines are laid out here, at
// spaces, when a word is added or the caption, width or font changes. A
// word added lays out only from `start`, the first word of the oldest line
// still drawn, so a long reply lays out its tail alone; a new width or font
// lays the words out again from the first, since the tail's start and the
// lines dropped before it hold only at the measure that found them.
//
// A word wider than the view breaks onto lines of its own after a slash or
// a hyphen, as Qt's wrap breaks a path in the other boxes, and between
// characters only within a part still wider than the view, so no line runs
// past the clip (LineBreak.pieces). Where words stand above the window, its
// top line opens with an ellipsis, its first words, then its first word's
// parts, giving way to it, so a cut never reads as the start; the console
// holds the whole reply.
Item {
    id: root

    // How many lines show, the pace, the newest line's ink and every older
    // line's, and each line's opacity: the newest line's, the oldest shown
    // line's, and the others'.
    required property int window
    required property int stepDuration
    required property int fadeDuration
    required property int liftDuration
    required property color newestInk
    required property color olderInk
    required property real newestOpacity
    required property real middleOpacity
    required property real oldestOpacity
    property int horizontalAlignment: Text.AlignHCenter
    property string text: ""
    property var displayAnswer: null
    property var previousAnswer: null
    readonly property var list: text.trim() === "" ? [] : text.trim().split(/\s+/)
    property real progress: 0
    readonly property int count: Math.min(list.length, Math.floor(progress))
    // The words drawn now, as plain text.
    readonly property string shown: list.slice(0, count).join(" ")
    // The newest word's opacity while it fades in.
    property real newest: 1
    // Whether a word draws at an opacity above none: the newest word starts
    // at none, so a first word alone draws nothing until its fade moves.
    readonly property bool inked: count > 1 || count === 1 && newest > 0
    property real lift: 0
    readonly property real lineBox: probe.lineBox
    // The laid-out tail, oldest first, each { from, head, last, cutHead,
    // cutLast }: a line's first word in `list`, its words but the last, its
    // last word, and the same line led by an ellipsis where words stand
    // above it. A piece of a broken word is a line's `last` alone. It holds
    // one line above the window, the line a lift fades out.
    property var lines: []
    // Lines dropped from the front of the tail; with `lines`, how many
    // lines the shown words take.
    property int dropped: 0
    property int start: 0
    // The pieces of the word at `start` that lines already dropped.
    property int startPiece: 0
    readonly property int lineCount: count === 0 ? 0 : dropped + lines.length
    // The lines the window shows and their height, at the bottom of this
    // item: the box an owner's ground hugs.
    readonly property int shownLines: Math.min(lineCount, window)
    readonly property real shownHeight: shownLines * lineBox
    readonly property bool settled: count === list.length && !reveal.running && !fade.running && !rise.running
    // The previous caption's words, which the next must extend.
    property var held: []
    readonly property string ellipsis: "\u2026"

    implicitHeight: window * lineBox
    visible: count > 0
    clip: true
    Accessible.ignored: true

    function extendsDrawn(drawn, next) {
        if (drawn.length > next.length) return false;
        for (let i = 0; i < drawn.length - 1; i++) if (drawn[i] !== next[i]) return false;
        return drawn.length === 0 || next[drawn.length - 1].startsWith(drawn[drawn.length - 1]);
    }

    // The words from `start` to `count` broken at spaces into lines no wider
    // than the view, by qs.Ui's LineBreak.rows, measured by a TextMetrics in
    // the label's font. It writes metrics.text, so it runs from handlers
    // only.
    function relayout() {
        const before = lineCount;
        if (count === 0 || !(width > 0)) {
            lines = [];
            return;
        }
        let rows = [];
        for (const row of LineBreak.rows(list.slice(start, count), width, metrics)) {
            const from = start + row.from;
            const words = list.slice(from, start + row.to);
            // LineBreak.rows gives a word wider than the view a row alone.
            const broken = words.length === 1 ? LineBreak.pieces(words[0], width, metrics) : [words[0]];
            if (broken.length === 1) {
                rows.push({ from: from, piece: 0, words: words });
                continue;
            }
            for (let piece = from === start ? startPiece : 0; piece < broken.length; piece++)
                rows.push({ from: from, piece: piece, words: [broken[piece]] });
        }
        const keep = window + 1;
        if (rows.length > keep) {
            dropped += rows.length - keep;
            rows = rows.slice(rows.length - keep);
            start = rows[0].from;
            startPiece = rows[0].piece;
        }
        lines = rows.map(row => {
            const cut = ledByEllipsis(row.words);
            return { from: row.from, head: row.words.slice(0, -1).join(" "), last: row.words[row.words.length - 1],
                cutHead: cut.slice(0, -1).join(" "), cutLast: cut[cut.length - 1] };
        });
        // A new line lifts the lines above it; a caption that starts over
        // lifts nothing.
        if (before > 0 && lineCount > before) {
            lift = lineBox;
            rise.restart();
        }
    }

    // WORDS, a line's, led by an ellipsis: its first words give way until
    // the line fits the view, then a lone word's first parts after a slash
    // or a hyphen (LineBreak.parts), and its first characters only within
    // a last part still too wide.
    function ledByEllipsis(words) {
        const kept = words.slice();
        const fits = line => {
            metrics.text = line;
            return metrics.advanceWidth <= width;
        };
        while (kept.length > 1 && !fits(root.ellipsis + " " + kept.join(" "))) kept.shift();
        while (kept[0].length > 1 && !fits(root.ellipsis + " " + kept[0])) {
            const split = LineBreak.parts(kept[0]);
            kept[0] = split.length > 1 ? split.slice(1).join("") : kept[0].slice(1);
        }
        return [root.ellipsis].concat(kept);
    }

    onListChanged: {
        reveal.stop();
        // A bounded display snapshot can drop words already drawn. Move
        // the reveal with the window, so the retained words never replay.
        const next = displayAnswer;
        const same = next !== null && previousAnswer !== null
            && next.gen === previousAnswer.gen && next.op === previousAnswer.op;
        const removed = same ? Math.max(0, next.first - previousAnswer.first) : 0;
        previousAnswer = next;
        const drawn = held.slice(removed, Math.min(held.length, Math.floor(progress)));
        held = list;
        if (removed > 0) {
            start = 0;
            startPiece = 0;
            dropped = 0;
            progress = Math.max(0, progress - removed);
        }
        if (!extendsDrawn(drawn, list)) {
            rise.stop();
            lift = 0;
            lines = [];
            dropped = 0;
            start = 0;
            startPiece = 0;
            progress = 0;
        }
        relayout();
        reveal.to = list.length;
        reveal.duration = Math.max(0, list.length - progress) * stepDuration;
        reveal.start();
    }
    onCountChanged: {
        relayout();
        if (count === 0) return;
        newest = 0;
        fade.restart();
    }
    // The words laid out again from the first at a new measure, with no
    // lift: a tail found at a narrower width starts too late for a wider
    // one, which would draw its last line alone under empty slots while
    // `lineCount` kept their room.
    function measureChanged() {
        rise.stop();
        lift = 0;
        lines = [];
        dropped = 0;
        start = 0;
        startPiece = 0;
        relayout();
    }
    onWidthChanged: measureChanged()

    NumberAnimation { id: reveal; target: root; property: "progress" }
    NumberAnimation { id: fade; target: root; property: "newest"; from: 0; to: 1; duration: root.fadeDuration }
    NumberAnimation { id: rise; target: root; property: "lift"; to: 0; duration: root.liftDuration }

    // The body role's font and line box, which every line draws in.
    Label {
        id: probe
        visible: false
        role: "body"
    }
    TextMetrics {
        id: metrics
        font: probe.font
        onFontChanged: root.measureChanged()
    }
    TextMetrics {
        id: space
        font: probe.font
        text: " "
    }

    // One slot per line, the newest at the bottom, each at its own opacity.
    // The slot above the window draws the line a lift moves out, fading.
    Repeater {
        model: root.window + 1
        Item {
            id: slot
            required property int index
            readonly property var line: root.lines.length > index ? root.lines[root.lines.length - 1 - index] : null
            // The window's top line, and the one a lift moves out above it,
            // open with the ellipsis where words stand above them.
            readonly property bool cut: line !== null && index >= root.window - 1
                && root.dropped + root.lines.length - 1 - index > 0
            width: root.width
            height: root.lineBox
            y: (root.window - 1 - index) * root.lineBox + root.lift
            visible: line !== null && (index < root.window || root.lift > 0)
            readonly property color ink: index === 0 ? root.newestInk : root.olderInk
            opacity: index === 0 ? root.newestOpacity
                : index === root.window ? root.oldestOpacity * root.lift / Math.max(1, root.lineBox)
                : index === root.window - 1 ? root.oldestOpacity : root.middleOpacity
            Row {
                x: root.horizontalAlignment === Text.AlignLeft ? 0 : Math.max(0, (slot.width - width) / 2)
                spacing: space.advanceWidth
                Label {
                    visible: text !== ""
                    role: "body"
                    color: slot.ink
                    textFormat: Text.PlainText
                    text: slot.line === null ? "" : slot.cut ? slot.line.cutHead : slot.line.head
                }
                // A line's last word, the newest word on the bottom line,
                // which fades in on its own.
                Label {
                    role: "body"
                    color: slot.ink
                    textFormat: Text.PlainText
                    opacity: slot.index === 0 ? root.newest : 1
                    text: slot.line === null ? "" : slot.cut ? slot.line.cutLast : slot.line.last
                }
            }
        }
    }
}
