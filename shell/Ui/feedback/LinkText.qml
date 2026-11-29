import QtQuick
import QtQuick.Templates as T
import qs.Commons
import qs.Ui
import "../foundation/LineBreak.js" as LineBreak

// Text with cited substrings as independent links. The text property is plain
// text; `link` names the cited words, one string or a list of them, and
// every occurrence of each is drawn as a link and activates the component
// with those words (`activated`). The words of a list never overlap in a
// text. `lineCount` is the wrapped label's line count, for owners that
// measure whether the message stayed on one line, `inkAbove` and
// `topForLeadingIcon()`, for an icon leading the first line, are the
// label's (Label.qml), and `inkBelow` is the
// label's over the last line's text, which the plain twin
// lays out at the same width. Use it where a consumer
// surface cites a file that the core can open through `vgshell edit`.
// A page reference in the text, `[words](page:<plugin id>)` or
// `[words](page:<plugin id>/<tab>)`, or a file reference,
// `[words](file:<encoded path>)`, which PageReference.js reads, draws its words
// alone, as a link when the reference names a page or file and its words
// do not overlap an explicit link. Activating it emits `pageActivated`
// with that page and tab, "" for no tab, in place of `activated`: a file
// reference's page is `file:<path>`. The owner hands it on to the core's
// one reference route, which opens a page in Settings and a file or folder
// through the core edit route (`shell.tui.edit`); a reference to no page,
// as `[words](page:)`, reads as its words.
// The focus ring goes round the selected link's words, `linkBox`, not
// the whole text, so a ring on a line of prose shows which words act.
// The box holds the words and the punctuation against their end, since a
// ring cannot part a mark from its word and the text keeps its spacing
// at rest. It runs from their highest ink to the underline's bottom, and
// the ring stands `focusRing.offset` clear of it on every side. The glyph
// before the words stands a pixel past the ring's outer edge or further:
// where the line is short of that room, `drawn` holds a no-break gap
// there. `ringBelow` is how far the ring's outer edge lies
// under this item, for an owner whose edge the ring must clear.
// `focusPreview` draws that ring for an owner that keeps the keyboard and
// names this link as its current one, as a tooltip's item does.
// Every occurrence is drawn in `linkColor`, the accent unless the look
// that hosts the text hands its own, over its own underline, the font's
// line width thick, `underlineOffset` under each line's baseline. A link
// inside running text draws it at rest and on hover, so colour is not all
// that tells it from the words around it; a link that is the whole text,
// `standalone`, draws it only while the pointer is on its words (Jarvis
// decision 1792464386-2557738-17858). Keyboard focus draws the ring
// alone. Qt Quick draws a link's or `<u>`'s underline at the font's
// underline position, which a descender meets (Qt 6.11
// qquickstyledtext.cpp, parseAnchorAttributes; qquicktextnodeengine.cpp,
// addTextDecorations). `inkBelow` counts the underline where it draws
// at rest; a standalone link's hover underline draws in the space under
// its words and moves nothing; the ring's box holds the underline's room.
//
// `markdown` reads `text` as Markdown another program supplies, made
// inert first (`inertMarkdown`), and draws it formatted: emphasis,
// headings, lists and paragraphs, with no mark and no address. Qt reads
// the document; LinkText draws its links. Each link to an http or https
// address is a link as above, in `linkColor` over LinkText's own
// underline, with the ring and the keys, and activating it emits
// `addressActivated` with the address. Any other link, a page, a file or
// a script, reads as its words. `trailingLink` names words drawn after
// the document's last word, a no-break space apart, as a link that emits
// `activated` with them, such as a summary's More.. link. The document
// keeps the plain mode's rhythm: every line takes the label's line box,
// and a block gap, `space.sm`, stands between blocks, a paragraph, a list
// item or a heading alike. The mode keeps no page reference, cited word or
// space wrapping, and its ink readings are its label font's first line,
// not the document's.
T.Control {
    id: root

    property string text: ""
    property var link: ""
    property string role: "body"
    property alias inkRole: label.inkRole
    property alias referenced: label.referenced
    property bool focusPreview: false
    property bool parseReferences: true
    property bool markdown: false
    property string trailingLink: ""
    // The Markdown mode's reading of the drawn document: its characters,
    // one per document position, and its links in them as
    // { start, end, words, page, tab, url }.
    property var reading: ({ text: "", links: [] })
    // Whether readMarkdown is building the document, and whether the
    // control is complete, before which there is nothing to read.
    property bool rewriting: false
    property bool built: false
    // The drawn document's line box and the gap between its blocks.
    readonly property real lineBox: label.lineBox
    readonly property real blockGap: Theme.space.sm
    onTextChanged: readMarkdown()
    onMarkdownChanged: readMarkdown()
    onLinkColorChanged: readMarkdown()
    onTrailingLinkChanged: readMarkdown()
    onLineBoxChanged: readMarkdown()
    onBlockGapChanged: readMarkdown()
    property bool dottedUnderline: false
    property bool underlineAtRest: false
    readonly property alias labelItem: label
    readonly property alias capCentre: label.capCentre
    property bool wrapAtSpaces: false
    property alias color: label.color
    property color linkColor: Theme.color.accent
    property alias wrapMode: label.wrapMode
    property alias horizontalAlignment: label.horizontalAlignment
    readonly property alias lineCount: label.lineCount
    readonly property var reference: parseReferences && !markdown ? PageReference.parse(text) : ({ words: "", page: "", tab: "" })
    // The text drawn and the words of it that are the link.
    readonly property var references: markdown ? ({ text: reading.text, links: [] })
        : parseReferences ? PageReference.references(text) : ({ text: text, links: [] })
    readonly property string plain: references.text
    // The words of `link` the text holds, and whether it holds any: a link
    // it does not cite gives way to the page reference.
    readonly property var citedWords: markdown ? [] : (Array.isArray(link) ? link : [link]).filter(item => item !== "" && plain.indexOf(item) !== -1)
    readonly property bool cited: citedWords.length > 0
    readonly property string words: cited ? citedWords[0] : reference.page !== "" ? reference.words : ""
    readonly property var links: {
        if (markdown) return reading.links;
        const pages = references.links.filter(item => item.page !== "");
        if (!cited) return pages;
        const explicit = explicitLinks();
        const uncovered = pages.filter(item => !explicit.some(other => item.start < other.end && other.start < item.end));
        return explicit.concat(uncovered).sort((a, b) => a.start - b.start);
    }
    readonly property bool distinctTargets: !cited || citedWords.length > 1 || links.some(item => item.page !== "")
    property int currentLink: 0
    property bool tabLinked: false
    // One link whose words are the whole text.
    readonly property bool standalone: links.length === 1 && plain === links[0].words
    readonly property bool linked: links.length > 0
    readonly property int hoveredIndex: linked && pointer.containsMouse ? linkAt(pointer.mouseX, pointer.mouseY) : -1
    readonly property bool hoveredLink: hoveredIndex !== -1
    // The room the ring takes before the words: its offset, its width and
    // one pixel clear of the glyph there.
    readonly property real ringRoom: Theme.focusRing.offset + Theme.focusRing.width + 1
    // The text drawn: `plain` with the gaps the ring needs.
    readonly property var layout: markdown ? ({ text: reading.text, links: reading.links }) : positioned(underline.font)
    readonly property string drawn: wrapAtSpaces && !markdown ? spaceWrapped : layout.text
    property string spaceWrapped: ""
    // Replacing spaces with newlines keeps link offsets in the plain twin.
    // Measure from handlers, as Label does: TextMetrics.text is writable.
    function breakLines() { if (wrapAtSpaces && !markdown) spaceWrapped = LineBreak.atSpaces(layout.text, width, lineMetrics); }
    onLayoutChanged: breakLines()
    onWidthChanged: breakLines()
    onWrapAtSpacesChanged: breakLines()
    Component.onCompleted: { built = true; readMarkdown(); syncLinks(); breakLines(); }
    // The selected link and the marks against its end, as the
    // [start, end) indices of `drawn`.
    readonly property var run: linked && currentLink < layout.links.length ? [layout.links[currentLink].start, marked(layout.links[currentLink].end)] : [0, 0]
    // That run's box in this item, on the line it is laid out on, once
    // the twin holds the text. The arguments name what the twin's layout
    // depends on, since its positions are a function a binding cannot
    // follow. A new text reaches the twin before `run` follows it, so the
    // box waits for a run that lies inside the text; the twin has no
    // position past its end.
    readonly property rect linkBox: linked && !rewriting && shapedLength === drawn.length && run[1] > run[0] && run[1] <= drawn.length
        ? (markdown ? markdownBox(page.contentWidth, page.contentHeight, page.lineCount) : wordsBox(twin.contentWidth, twin.contentHeight, twin.lineCount))
        : Qt.rect(0, 0, width, height)
    readonly property real ringBelow: linkBox.y + linkBox.height + Theme.focusRing.offset + Theme.focusRing.width - height
    // Each occurrence's span on each line it is laid out on, as
    // { line, left, right, index }, under the same wait for the twin: where
    // the pointer reaches the words and where a hovered one is underlined.
    // The Markdown mode's lines are not evenly pitched, so its spans hold
    // their line's `top` and `height` in place of a usable `line`.
    readonly property var underlined: linked && !rewriting && shapedLength === drawn.length
        ? (markdown ? markdownSpans(page.contentWidth, page.contentHeight, page.lineCount) : wordSpans(twin.contentWidth, twin.contentHeight, twin.lineCount))
        : []
    // The length of the document that lays out `drawn`: the Markdown
    // mode's drawn page, else the plain twin.
    readonly property int shapedLength: markdown ? page.length : twin.length
    // The label's distance from one line's baseline to the next.
    readonly property real linePitch: label.contentHeight / Math.max(1, label.lineCount)
    readonly property real underlineThickness: Inset.underlineWidth(underline.lineWidth)
    // How far under each line's baseline the underline starts.
    readonly property real underlineOffset: Inset.underlineTop(DescenderInk.depth(label.font), Screen.devicePixelRatio)
    signal activated(string words)
    signal pageActivated(string page, string tab)
    signal addressActivated(string url)
    signal clicked()

    function htmlEscaped(value) {
        // StyledText requires <br> for a newline; a raw newline is whitespace,
        // unlike the plain geometry twin's line break.
        // https://doc.qt.io/qt-6/qml-qtquick-text.html#textFormat-prop
        return String(value).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>").replace(/\u202f/g, "&#x202f;");
    }

    function markup(plain, colour) {
        let out = "";
        let end = 0;
        for (const item of layout.links) {
            out += htmlEscaped(plain.slice(end, item.start));
            out += "<font color=\"" + colour + "\">" + htmlEscaped(plain.slice(item.start, item.end)) + "</font>";
            end = item.end;
        }
        return out + htmlEscaped(plain.slice(end));
    }

    // Where the glyphs against index `end` of `drawn` stop.
    function marked(end) {
        while (end < drawn.length && !/\s/.test(drawn.charAt(end))) end++;
        return end;
    }

    // The gap before an occurrence, where `beside` is the text before it,
    // nearest glyph first: as many narrow no-break spaces, glue the line
    // never breaks at, as the room there is short of `ringRoom`. A word
    // space there is room, and no glyph or a line break past it needs
    // none. Styled text reads a run of spaces
    // of any kind as one plain space and keeps a space only as an entity
    // (Qt 6.11 qquickstyledtext.cpp, parse and parseEntity), which
    // `htmlEscaped` writes.
    function gap(beside) {
        const space = beside.charAt(0) === " ";
        const next = beside.charAt(space ? 1 : 0);
        if (next === "" || /\s/.test(next)) return "";
        const short = ringRoom - (space ? underline.advanceWidth(" ") : 0);
        return "\u202f".repeat(Math.max(0, Math.ceil(short / underline.advanceWidth("\u202f"))));
    }

    // `plain` with each occurrence's gap. The gap stays on the far side of
    // the space before the words, so no wrapped line starts with one, and
    // the text after the words keeps its spacing. `font` names what the
    // gaps depend on, since a metric is a function a binding cannot follow.
    function explicitLinks() {
        const result = [];
        for (const phrase of citedWords) {
            for (let at = plain.indexOf(phrase); at !== -1; at = plain.indexOf(phrase, at + phrase.length))
                result.push({ start: at, end: at + phrase.length, words: phrase, page: "", tab: "" });
        }
        return result;
    }

    function positioned(font) {
        let out = "";
        let end = 0;
        const positionedLinks = [];
        for (const item of links) {
            const part = plain.slice(end, item.start);
            const ends = part.endsWith(" ") ? 1 : 0;
            out += part.slice(0, part.length - ends) + gap(part.slice(-2).split("").reverse().join("")) + part.slice(part.length - ends);
            const start = out.length;
            out += item.words;
            positionedLinks.push({ start: start, end: out.length, page: item.page, tab: item.tab });
            end = item.end;
        }
        return { text: out + plain.slice(end), links: positionedLinks };
    }

    // Where the underline of line `line` ends, from the label's top.
    function underlineBottom(line) {
        return label.baselineOffset + line * linePitch + underlineOffset + underlineThickness;
    }

    // Text reports no character position, so a TextEdit twin laid out in
    // the label's font, width, wrap and alignment gives the words' x and
    // line; Text and TextEdit break lines through the same QTextLayout.
    // The box is on whole pixels, as the ring round it draws. Its top is
    // floored so the ring clears the first pixel row of ink. Words that wrap
    // take their lines' full width.
    function wordsBox(twinWidth, twinHeight, twinLines) {
        const from = twin.positionToRectangle(run[0]);
        const first = lineOf(from, twinHeight, twinLines);
        const last = lineOf(twin.positionToRectangle(run[1] - 1), twinHeight, twinLines);
        const held = drawn.slice(run[0], run[1]);
        const top = Math.floor(label.baselineOffset + first * linePitch + underline.tightBoundingRect(held).y);
        const height = Math.ceil(underlineBottom(last)) - top;
        if (last !== first) return Qt.rect(0, top, width, height);
        const left = Math.round(from.x);
        return Qt.rect(left, top, Math.round(from.x + underline.advanceWidth(held)) - left, height);
    }

    function lineOf(r, twinHeight, twinLines) {
        return Math.floor((r.y + r.height / 2) / (twinLines > 0 ? twinHeight / twinLines : 1));
    }

    function wordSpans(twinWidth, twinHeight, twinLines) {
        const spans = [];
        for (let index = 0; index < layout.links.length; index++) {
            const item = layout.links[index];
            let span = null;
            for (let i = item.start; i < item.end; i++) {
                const glyph = twin.positionToRectangle(i);
                const line = lineOf(glyph, twinHeight, twinLines);
                const right = glyph.x + underline.advanceWidth(drawn.charAt(i));
                if (span !== null && span.line === line) {
                    span.right = right;
                } else {
                    span = { line: line, left: glyph.x, right: right, index: index };
                    spans.push(span);
                }
            }
        }
        return spans;
    }

    // The Markdown mode's spans and ring box, read from the drawn document
    // itself: a line's top is its cursor rectangle's, and its baseline the
    // label font's ascent below it, the font every link's words take.
    function markdownSpans(twinWidth, twinHeight, twinLines) {
        const spans = [];
        for (let index = 0; index < layout.links.length; index++) {
            const item = layout.links[index];
            let span = null;
            for (let i = item.start; i < item.end; i++) {
                const glyph = page.positionToRectangle(i);
                const right = glyph.x + underline.advanceWidth(drawn.charAt(i));
                if (span !== null && span.top === glyph.y) {
                    span.right = right;
                } else {
                    span = { line: -1, left: glyph.x, right: right, index: index, top: glyph.y, height: glyph.height };
                    spans.push(span);
                }
            }
        }
        return spans;
    }

    function markdownBox(twinWidth, twinHeight, twinLines) {
        const from = page.positionToRectangle(run[0]);
        const to = page.positionToRectangle(run[1] - 1);
        const held = drawn.slice(run[0], run[1]);
        const top = Math.floor(from.y + underline.ascent + underline.tightBoundingRect(held).y);
        const bottom = Math.ceil(to.y + underline.ascent + underlineOffset + underlineThickness);
        if (to.y !== from.y) return Qt.rect(0, top, width, bottom - top);
        const left = Math.round(from.x);
        return Qt.rect(left, top, Math.round(from.x + underline.advanceWidth(held)) - left, bottom - top);
    }

    // Text as Markdown that loads nothing. Qt draws a Markdown image,
    // and an <img> in the raw HTML GitHub's dialect passes through, by
    // loading its source from the network or a file:
    // https://doc.qt.io/qt-6/qml-qtquick-text.html#textFormat-prop
    // Outside fenced code and code spans, found as best it can, an inline
    // image, and a full, collapsed or shortcut one whose label a definition
    // names, becomes its alt text. Safety rests on the last step alone,
    // over the whole text: a word joiner, U+2060, follows every "<" and
    // every "!" before "[", so no tag, HTML block, autolink or image can
    // start, and code keeps its characters, since the joiner is a default
    // ignorable that draws nothing:
    // https://www.unicode.org/reports/tr44/#Default_Ignorable_Code_Point
    function inertMarkdown(text) {
        const label = key => key.trim().replace(/\s+/g, " ").toLowerCase();
        const defined = {};
        text.replace(/^ {0,3}\[((?:[^\[\]\\]|\\.)+)\]:/gm, (all, name) => { defined[label(name)] = true; return all; });
        const escaped = (prose, at) => at > 0 && prose[at - 1] === "\\";
        const images = prose => prose
            .replace(/!\[((?:[^\[\]\\]|\\.|\[[^\[\]]*\])*)\]\((?:[^()]|\([^()]*\))*\)/g,
                (all, alt, at, whole) => escaped(whole, at) ? all : alt)
            .replace(/!\[((?:[^\[\]\\]|\\.|\[[^\[\]]*\])*)\](?:\[((?:[^\[\]\\]|\\.)*)\])?/g,
                (all, alt, name, at, whole) => !escaped(whole, at) && defined[label(name ? name : alt)] ? alt : all);
        const code = /^ {0,3}(`{3,}|~{3,})[\s\S]*?(?:\n {0,3}\1[`~]*[ \t]*(?=\n|(?![\s\S]))|(?![\s\S]))|(`+)(?!`)[\s\S]*?[^`]\2(?!`)/gm;
        let out = "";
        let at = 0;
        for (let found = code.exec(text); found !== null; found = code.exec(text)) {
            out += images(text.slice(at, found.index)) + found[0];
            at = code.lastIndex;
        }
        return (out + images(text.slice(at))).replace(/</g, "<\u2060").replace(/!\[/g, "!\u2060[");
    }

    // WORDS as Markdown that Qt reads back as exactly those characters:
    // every one but a letter, a digit or a space is a numeric character
    // reference, so no mark, tag or entity of the words takes effect.
    function asReferences(words) {
        return Array.from(words).map(c => /[A-Za-z0-9 ]/.test(c) ? c : "&#" + c.codePointAt(0) + ";").join("");
    }
    // WORDS as inline HTML in Markdown, in COLOUR when one is given. Qt's
    // importer collects inline HTML, the references inside it included,
    // and inserts it with insertHtml (Qt 6.11 qtextmarkdownimporter.cpp,
    // cbText MD_TEXT_HTML and MD_TEXT_ENTITY), so the words take the
    // colour and no anchor. HTML reads a run of spaces as one, and
    // Markdown drops a paragraph's leading and trailing spaces;
    // `white-space: pre-wrap` keeps every space and still wraps at them
    // (https://doc.qt.io/qt-6/richtext-html-subset.html, CSS Properties),
    // so the words keep the characters and positions Qt first read.
    function verbatim(words, colour) {
        const part = value => ("0" + Math.round(value * 255).toString(16)).slice(-2);
        const inner = colour === undefined ? asReferences(words)
            : "<font color=\"#" + part(colour.r) + part(colour.g) + part(colour.b) + "\">" + asReferences(words) + "</font>";
        return "<span style=\"white-space: pre-wrap\">" + inner + "</span>";
    }
    // HTML, Qt's own export of the page, with every block on `lineBox`,
    // as a fixed line height, and `blockGap` under each block but the
    // last, in place of the margins Markdown gave it. Qt's export opens
    // each paragraph, list item, heading and code block with its own tag
    // and style, and a list item with two style attributes; `white-space:
    // pre-wrap` keeps a heading's runs of spaces as its stylesheet keeps a
    // paragraph's. CSS properties:
    // https://doc.qt.io/qt-6/richtext-html-subset.html
    // The export marks its selection with <!--StartFragment-->, inside the
    // first block's tag, and Qt's import reads only what follows the mark,
    // so with the marks kept the first block takes none of its style
    // (qmltestrunner on the offscreen platform, Qt 6.12.1, 2026-11-29: that
    // block's lines stepped 19 px while the list items' stepped 24).
    function spaced(html) {
        const marked = html.replace(/<!--(Start|End)Fragment-->/g, "");
        const block = /<(p|li|pre|h[1-6])((?:\s[^>]*)?)>/g;
        const found = [];
        for (let match = block.exec(marked); match !== null; match = block.exec(marked)) found.push(match);
        let out = "";
        let at = 0;
        for (let i = 0; i < found.length; i++) {
            const match = found[i];
            const rules = "margin-top:0px; margin-bottom:" + (i === found.length - 1 ? 0 : blockGap) + "px; line-height:" + lineBox
                + "px; -qt-line-height-type:fixed; white-space:pre-wrap;";
            const styles = /\sstyle="([^"]*)"/g;
            let style = "";
            for (let kept = styles.exec(match[2]); kept !== null; kept = styles.exec(match[2])) style += kept[1] + ";";
            style = style.replace(/(margin-top|margin-bottom|line-height|-qt-line-height-type|white-space)\s*:[^;]*;?/g, "");
            out += marked.slice(at, match.index) + "<" + match[1] + match[2].replace(/\sstyle="[^"]*"/g, "") + " style=\"" + style + " " + rules + "\">";
            at = match.index + match[0].length;
        }
        return out + marked.slice(at);
    }

    // The runs of the twin's characters that lie under one link, as
    // { start, end, url }. TextEdit names a link by a point alone: the
    // middle of the character, on its line, between its position and the
    // next. A block or line separator is never a link's character.
    // https://doc.qt.io/qt-6/qml-qtquick-textedit.html#linkAt-method
    function anchorRuns(plain) {
        const runs = [];
        let here = page.positionToRectangle(0);
        for (let at = 0; at < plain.length; at++) {
            const next = page.positionToRectangle(at + 1);
            const x = next.y === here.y && next.x > here.x ? (here.x + next.x) / 2 : here.x;
            const url = /[\u2028\u2029]/.test(plain.charAt(at)) ? "" : page.linkAt(x, here.y + here.height / 2);
            here = next;
            if (url === "") continue;
            const last = runs[runs.length - 1];
            if (last !== undefined && last.url === url && last.end === at) last.end = at + 1;
            else runs.push({ start: at, end: at + 1, url: url });
        }
        return runs;
    }

    // Read the Markdown into the drawn page, then take each link's anchor
    // out of it: Qt draws an anchor in the application
    // palette's link colour, which its foreground brush keeps over any
    // colour the item sets (Qt 6.11 qtextmarkdownimporter.cpp, cbEnterSpan
    // MD_SPAN_A; qquicktextnodeengine.cpp, addTextBlock). TextEdit's insert
    // and remove act on the document whatever `readOnly` holds, and insert
    // reads Markdown in this format (Qt 6.11 qquicktextedit.cpp, insert and
    // remove). Each run's words go back in place, a web address's in
    // `linkColor`, so the characters and their positions stay those Qt
    // read. A document that does not come back as those characters is
    // logged under a fixed key that carries none of its text, which can
    // hold what the person was asked about (docs/architecture/secrets.md),
    // and its web links read as their words. The trailing link follows
    // the document, so it stays a link while the document ends in it.
    // Markdown sets no line height and TextEdit has none (Qt 6.12
    // qquicktextedit_p.h), and only HTML sets a block's, so the page then
    // turns to rich text, which keeps the document Qt read, and takes its
    // own HTML again with each block's line box and gap (`spaced`). The
    // check below holds that the characters came through, and
    // tst_linktext's rhythm case that the formatting and spacing did.
    function readMarkdown() {
        if (rewriting || !built) return;
        if (!markdown) {
            if (reading.text !== "" || reading.links.length > 0) reading = ({ text: "", links: [] });
            if (page.text !== "") page.text = "";
            return;
        }
        rewriting = true;
        // Cleared first: TextEdit keeps a text that equals its document's
        // own (Qt 6.11 qquicktextedit.cpp, setText), so the same words
        // read afresh still bring their anchors back.
        page.text = "";
        page.textFormat = TextEdit.MarkdownText;
        page.text = inertMarkdown(text);
        const plain = page.getText(0, page.length);
        const runs = anchorRuns(plain);
        const found = [];
        for (let i = runs.length - 1; i >= 0; i--) {
            const run = runs[i];
            const words = plain.slice(run.start, run.end);
            const web = /^https?:\/\/\S+$/i.test(run.url);
            page.remove(run.start, run.end);
            page.insert(run.start, web ? verbatim(words, linkColor) : verbatim(words));
            if (web) found.unshift({ start: run.start, end: run.end, words: words, page: "", tab: "", url: run.url });
        }
        const join = trailingLink === "" || plain === "" ? "" : "\u00a0";
        if (trailingLink !== "") page.insert(page.length, verbatim(join + trailingLink, linkColor));
        page.textFormat = TextEdit.RichText;
        page.text = spaced(page.getFormattedText(0, page.length));
        const read = page.getText(0, page.length);
        rewriting = false;
        const loose = value => value.replace(/\u00a0/g, " ");
        const same = loose(read) === loose(plain + join + trailingLink);
        if (!same) console.error("LinkText: markdown-rewrite=mismatch");
        const trailing = trailingLink === "" || !loose(read).endsWith(loose(join + trailingLink)) ? []
            : [{ start: read.length - trailingLink.length, end: read.length, words: trailingLink, page: "", tab: "", url: "" }];
        reading = { text: read, links: (same ? found : []).concat(trailing) };
    }

    function onWords(x, y) {
        return linkAt(x, y) !== -1;
    }

    function linkAt(x, y) {
        const span = underlined.find(span => x >= span.left && x < span.right
            && (span.top !== undefined ? y >= span.top && y < span.top + span.height : y >= span.line * linePitch && y < (span.line + 1) * linePitch));
        return span === undefined ? -1 : span.index;
    }

    // Qt refuses to remove the active receiver from the Tab chain. Release
    // focus before publishing the new membership, rather than racing a
    // handler against a binding on `linked`.
    // Qt 6.11 QQuickItem::setActiveFocusOnTab:
    // https://code.qt.io/cgit/qt/qtdeclarative.git/tree/src/quick/items/qquickitem.cpp?h=6.11
    function syncLinks() {
        currentLink = 0;
        const next = links.length > 0;
        if (!next) focus = false;
        tabLinked = next;
    }
    onLinksChanged: syncLinks()
    // A ScrollArea reveals the focused item only when the focus moves to
    // it, the whole text, and the keys move the selected link while the
    // focus stays here. So the text reveals the ring's box itself, in
    // each area around it, innermost first, as each area maps the box
    // through those inside it. It runs a turn later: after the area's own
    // reveal of the text, and once the box's bindings have followed it.
    function revealLink() {
        if (!visualFocus || !linked) return;
        for (let at = parent; at !== null; at = at.parent) if (at instanceof ScrollArea) at.reveal(linkFrame);
    }
    onLinkBoxChanged: if (visualFocus) Qt.callLater(root.revealLink)
    onVisualFocusChanged: if (visualFocus) Qt.callLater(root.revealLink)
    onClicked: {
        const target = links[currentLink];
        if (target !== undefined && target.url !== undefined && target.url !== "") addressActivated(target.url);
        else if (target !== undefined && target.page !== "") pageActivated(target.page, target.tab);
        else activated(target === undefined ? "" : target.words);
    }

    readonly property real inkAbove: label.y + label.inkAbove
    function topForLeadingIcon(iconHeight, origin, link) { return label.y + label.topForLeadingIcon(iconHeight, origin, link); }
    function topForCapCenter(box) { return label.topForCapCenter(box); }
    function capTop() { return label.capTop(); }

    // positionAt reads layout through a method, so follow its inputs and
    // layout notifications explicitly, as the link boxes above do.
    // https://doc.qt.io/qt-6/qml-qtquick-textedit.html#positionAt-method
    readonly property int lastLineStart: {
        void twin.font;
        void twin.wrapMode;
        void twin.horizontalAlignment;
        void twin.contentWidth;
        void twin.lineCount;
        return !root.markdown && !label.truncated && twin.text === drawn && twin.length === drawn.length && twin.width === label.width
            ? twin.positionAt(0, twin.contentHeight - 1) : -1;
    }

    // An occurrence inside running text is underlined at rest, so the
    // underline reaches the last line when the last occurrence ends past
    // that line's start; a standalone link's ends at its words.
    readonly property real inkBelow: {
        if (markdown) return 0;
        const lastStart = lastLineStart;
        const glyphs = label.inkBelow;
        const lastUnderlined = linked && (underlineAtRest || !standalone) && lastStart >= 0 && layout.links.some(item => item.end > lastStart);
        return height - label.y - label.height + (lastUnderlined ? Math.min(glyphs, label.height - underlineBottom(label.lineCount - 1)) : glyphs);
    }

    implicitWidth: markdown ? page.implicitWidth : label.implicitWidth
    implicitHeight: markdown ? page.implicitHeight : label.implicitHeight
    height: implicitHeight
    activeFocusOnTab: tabLinked
    Accessible.name: plain
    Accessible.role: linked ? Accessible.Link : Accessible.StaticText

    // Qt Keys accepts handled events before the control's default handler:
    // https://doc.qt.io/qt-6/qml-qtquick-keys.html#key-handling-priorities
    // Arrows move between links only where they reach different targets.
    Keys.onPressed: event => { event.accepted = links.length > 1 && distinctTargets && navigation.handle(event); }


    Keys.onReturnPressed: event => { if (root.linked) root.clicked(); else event.accepted = false; }
    Keys.onEnterPressed: event => { if (root.linked) root.clicked(); else event.accepted = false; }
    Keys.onSpacePressed: event => { if (root.linked) root.clicked(); else event.accepted = false; }

    Label {
        id: label
        role: root.role
        width: root.width
        visible: !root.markdown
        text: root.markdown ? "" : root.markup(root.drawn, root.linkColor)
        textFormat: Text.StyledText
        lastLine: root.lastLineStart < 0 ? null : root.drawn.slice(root.lastLineStart)
    }

    KeyNav {
        id: navigation
        focusTarget: root
        count: root.links.length
        currentIndex: root.currentLink
        orientation: "horizontal"
        onMoved: index => root.currentLink = index
    }

    Repeater {
        model: root.underlined
        Item {
            required property var modelData
            x: modelData.left
            y: modelData.top !== undefined ? modelData.top + underline.ascent + root.underlineOffset
                : label.baselineOffset + modelData.line * root.linePitch + root.underlineOffset
            width: modelData.right - modelData.left
            height: root.underlineThickness
            visible: root.underlineAtRest || !root.standalone || root.hoveredLink
            Rectangle {
                anchors.fill: parent
                visible: !root.dottedUnderline
                color: root.linkColor
            }
            Repeater {
                model: root.dottedUnderline ? Math.floor(parent.width / (2 * root.underlineThickness)) : 0
                Rectangle {
                    required property int index
                    x: index * 2 * root.underlineThickness
                    width: root.underlineThickness
                    height: width
                    radius: Theme.radius.full
                    color: root.linkColor
                }
            }
        }
    }

    TextEdit {
        id: twin
        visible: false
        readOnly: true
        activeFocusOnPress: false
        selectByMouse: false
        width: label.width
        color: label.color
        textFormat: TextEdit.PlainText
        text: root.markdown ? "" : root.drawn
        font: label.font
        wrapMode: label.wrapMode
        horizontalAlignment: label.horizontalAlignment
    }
    // The Markdown mode's document, which readMarkdown builds and which
    // draws itself, so its spans are the drawn text's own. Its HTML names
    // the label's font, so a new font builds it again.
    TextEdit {
        id: page
        visible: root.markdown
        readOnly: true
        activeFocusOnPress: false
        selectByMouse: false
        width: label.width
        color: label.color
        font: label.font
        wrapMode: label.wrapMode
        horizontalAlignment: label.horizontalAlignment
    }
    Connections {
        target: label
        function onFontChanged() { root.readMarkdown(); }
    }

    FontMetrics {
        id: underline
        font: label.font
    }

    TextMetrics {
        id: lineMetrics
        font: label.font
        onFontChanged: root.breakLines()
    }

    // FocusRing stands `focusRing.offset` outside this item, the words'
    // box, on every side.
    Item {
        id: linkFrame
        x: root.linkBox.x
        y: root.linkBox.y
        width: root.linkBox.width
        height: root.linkBox.height

        FocusRing {
            target: root
            outside: true
        }
    }

    // keyboard-path: Return, Enter and Space activate the focused link
    MouseArea {
        id: pointer
        anchors.fill: root.markdown ? page : label
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        onPressed: mouse => { mouse.accepted = root.onWords(mouse.x, mouse.y); }
        onClicked: mouse => {
            root.currentLink = root.linkAt(mouse.x, mouse.y);
            root.forceActiveFocus(Qt.MouseFocusReason);
            root.clicked();
        }
        PointerCursor {
            enabled: root.hoveredLink
        }
    }
}
