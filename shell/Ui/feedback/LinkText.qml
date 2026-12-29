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
// A text its owner keeps out of the Tab chain (`activeFocusOnTab: false`)
// and shows no `focusPreview` draws no ring and keeps no such gap.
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
// is set by the formatted-text rule that docs/architecture/design-system.md
// § Copy states, `prose`: its blocks in the HTML (`spaced`), and a code
// block's band and a quote's bar under them (`bands`). A paragraph, a
// list item and a quote line take the label's line box, a heading and a
// code line their role's. The mode keeps no page reference, cited word or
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
    property string markdownHitText: ""
    readonly property string plainHitText: !markdown && linked ? plainAnchors(drawn) : ""
    // The drawn document's line box and the formatted-text rule
    // (docs/architecture/design-system.md § Copy). A heading takes the
    // role of its level, `#` first and every level past the last role
    // taking that role.
    readonly property real lineBox: label.lineBox
    readonly property var prose: ({
        gap: Theme.space.lg,
        itemGap: Theme.space.xs,
        headingSpace: Theme.space.xxl,
        headingGap: Theme.space.xs,
        headings: [Theme.text.h2, Theme.text.h3, Theme.text.bodyStrong],
        quoteIndent: Theme.space.lg,
        quoteInk: Theme.color.textMuted,
        quoteBar: Theme.border.thick,
        quoteBarColor: Theme.color.borderStrong,
        code: Theme.text.code,
        codeLine: Theme.codeLine
    })
    // Each block's kind, one per block of `reading.text` in order, or
    // none where Qt's export and the document disagree, as a table's
    // cells do.
    property var blockKinds: []
    onTextChanged: readMarkdown()
    onMarkdownChanged: readMarkdown()
    onLinkColorChanged: readMarkdown()
    onTrailingLinkChanged: readMarkdown()
    onLineBoxChanged: readMarkdown()
    onProseChanged: readMarkdown()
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
    // one pixel clear of the glyph there. A text whose owner keeps it out of
    // the Tab chain, overriding `activeFocusOnTab`, which otherwise follows
    // `tabLinked`, and that shows no `focusPreview` draws no ring, so its
    // words take no gap.
    readonly property bool ringless: !focusPreview && tabLinked && !activeFocusOnTab
    readonly property real ringRoom: ringless ? 0 : Theme.focusRing.offset + Theme.focusRing.width + 1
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
        ? (markdown ? markdownBox() : wordsBox(twin.contentWidth, twin.contentHeight, twin.lineCount))
        : Qt.rect(0, 0, width, height)
    // Each run of code lines' band and each run of quote lines' bar, as
    // { kind, x, y, width, height }, from the drawn page's carets: a
    // band reaches `codeLine.padding` past its lines' glyphs, a bar runs
    // from the first line's glyphs to the last's. The arguments name what
    // the page's layout depends on, as for `linkBox`.
    readonly property var bands: markdown && !rewriting && blockKinds.length > 0 ? blockBands(page.contentHeight, page.width) : []
    function blockBands(contentHeight, pageWidth) {
        const text = reading.text, starts = [0];
        for (let at = 0; at < text.length; at++) if (text.charAt(at) === "\u2029") starts.push(at + 1);
        const out = [];
        for (let first = 0; first < starts.length; first++) {
            const kind = blockKinds[first].kind;
            if (kind !== "code" && kind !== "quote") continue;
            let last = first;
            while (last + 1 < starts.length && blockKinds[last + 1].kind === kind) last++;
            const top = page.positionToRectangle(starts[first]);
            const end = page.positionToRectangle(last + 1 < starts.length ? starts[last + 1] - 1 : text.length);
            const pad = kind === "code" ? prose.codeLine.padding : 0;
            out.push({ kind: kind, x: 0, y: top.y - pad, width: kind === "code" ? pageWidth : prose.quoteBar, height: end.y + end.height - top.y + 2 * pad });
            first = last;
        }
        return out;
    }
    readonly property real ringBelow: linkBox.y + linkBox.height + Theme.focusRing.offset + Theme.focusRing.width - height
    // Each occurrence's span on each line it is laid out on, as
    // { line, left, right, index }, under the same wait for the twin: where
    // the pointer reaches the words and where a hovered one is underlined.
    // The Markdown mode's lines are not evenly pitched, so its spans hold
    // their line's `top` and `height` in place of a usable `line`.
    readonly property var underlined: {
        if (!linked || rewriting || shapedLength !== drawn.length || twin.length !== drawn.length) return [];
        return visualSpans(twin.contentWidth, twin.contentHeight, twin.lineCount, twin.width,
            twin.font, twin.wrapMode, twin.effectiveHorizontalAlignment, Screen.devicePixelRatio);
    }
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

    // Preserve text positions, including the forced wraps and ring gaps
    // that the Label draws, in the invisible twin's formatted text.
    function plainAnchors(plain) {
        const alignment = label.effectiveHorizontalAlignment;
        const align = alignment === Qt.AlignRight ? "right" : alignment === Qt.AlignHCenter ? "center"
            : alignment === Qt.AlignJustify ? "justify" : "left";
        // An HTML block's physical alignment avoids TextEdit's own
        // RTL alignment conversion (Qt 6.12 updateDefaultTextOption).
        let out = '<p align="' + align + '" style="margin:0;white-space:pre-wrap">';
        let end = 0;
        for (let index = 0; index < layout.links.length; index++) {
            const item = layout.links[index];
            out += htmlEscaped(plain.slice(end, item.start));
            out += hitLink(htmlEscaped(plain.slice(item.start, item.end)), index);
            end = item.end;
        }
        return out + htmlEscaped(plain.slice(end)) + "</p>";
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
        let left = Infinity, right = -Infinity;
        for (const span of underlined) {
            if (span.index !== currentLink) continue;
            left = Math.min(left, span.left);
            right = Math.max(right, span.right);
        }
        if (left === Infinity) return Qt.rect(0, 0, width, root.height);
        const end = layout.links[currentLink].end;
        if (end < run[1]) {
            const mark = twin.positionToRectangle(end);
            const after = twin.positionToRectangle(run[1]);
            if (mark.y === from.y && after.y === from.y) {
                left = Math.min(left, mark.x, after.x);
                right = Math.max(right, mark.x, after.x);
            }
        }
        return Qt.rect(Math.round(left), top, Math.round(right) - Math.round(left), height);
    }

    function lineOf(r, twinHeight, twinLines) {
        return Math.floor((r.y + r.height / 2) / (twinLines > 0 ? twinHeight / twinLines : 1));
    }

    // The invisible twin assigns synthetic anchors to the same shaped
    // text. Qt hit-tests the glyph clusters, including ligatures and bidi
    // boundaries (Qt 6.12 QTextDocumentLayout, ExactHit). Search only
    // lines touched by a link, and use the same spans for input and focus.
    function visualSpans(contentWidth, contentHeight, lineCount, twinWidth, font, wrap, alignment, scale) {
        const lines = new Map();
        for (const link of layout.links) {
            for (let at = link.start; at < link.end; at++) {
                const caret = twin.positionToRectangle(at);
                lines.set(caret.y, caret.height);
            }
        }
        const spans = [];
        // Even the only caret of a short link can be elsewhere in a
        // directional run. Search the line at device-pixel resolution.
        const step = 1 / Math.max(1, scale);
        // TextEdit.contentWidth includes overflow (Qt 6.12). A plain,
        // left-aligned document has no text offset beyond that width.
        const scanWidth = !markdown && alignment === TextEdit.AlignLeft ? contentWidth : twinWidth;
        for (const [top, lineHeight] of lines) {
            const firstSpan = spans.length;
            const y = top + lineHeight / 2;
            const left = -step;
            const right = Math.ceil(scanWidth / step) * step + step;
            let owner = "";
            let edge = left;
            for (let x = left + step; x <= right; x += step) {
                const hit = twin.linkAt(x, y);
                if (hit === owner) continue;
                let lo = x - step, hi = x;
                while (hi - lo > 0.015625) {
                    const mid = (lo + hi) / 2;
                    if (twin.linkAt(mid, y) === owner) lo = mid;
                    else hi = mid;
                }
                if (owner !== "") spans.push({ line: -1, left: edge, right: hi, top: top, height: lineHeight, index: Number(owner.slice(4)) });
                owner = hit;
                edge = hi;
            }
            if (owner !== "") spans.push({ line: -1, left: edge, right: right, top: top, height: lineHeight, index: Number(owner.slice(4)) });
            if (spans.length > firstSpan) {
                const last = spans[spans.length - 1];
                const tail = twin.positionAt(last.right + 0.03125, y);
                // Qt clips exact hits at the natural text width, which
                // omits the wrap space even when bidi draws it before
                // the rightmost glyph. Restore that space's advance.
                if (drawn.charAt(tail) === " " && twin.positionToRectangle(tail + 1).y > top
                    && twin.positionToRectangle(tail).x <= last.left
                    && twin.positionAt(twinWidth + 0.5, y) === tail)
                    last.right = Math.min(twinWidth, last.right + underline.advanceWidth(" "));
            }
        }
        spans.sort((a, b) => a.index - b.index || a.top - b.top || a.left - b.left);
        return markdown ? spans : spans.map(span => ({
            left: span.left, right: span.right, index: span.index,
            line: lineOf({ y: span.top, height: span.height }, contentHeight, lineCount)
        }));
    }

    function markdownBox() {
        let first = Infinity, last = -Infinity, left = Infinity, right = -Infinity;
        for (const span of underlined) {
            if (span.index !== currentLink) continue;
            first = Math.min(first, span.top);
            last = Math.max(last, span.top);
            left = Math.min(left, span.left);
            right = Math.max(right, span.right);
        }
        if (first === Infinity) return Qt.rect(0, 0, width, height);
        const words = drawn.slice(run[0], run[1]);
        const top = Math.floor(first + underline.ascent + underline.tightBoundingRect(words).y);
        const bottom = Math.ceil(last + underline.ascent + underlineOffset + underlineThickness);
        if (first !== last) return Qt.rect(0, top, width, bottom - top);
        const end = layout.links[currentLink].end;
        if (end < run[1]) {
            const mark = twin.positionToRectangle(end);
            const after = twin.positionToRectangle(run[1]);
            if (mark.y === first && after.y === first) {
                left = Math.min(left, mark.x, after.x);
                right = Math.max(right, mark.x, after.x);
            }
        }
        return Qt.rect(Math.round(left), top, Math.round(right) - Math.round(left), bottom - top);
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
    function hitLink(markup, index) {
        return "<a href=\"vgs:" + index + "\" style=\"text-decoration:none\">" + markup + "</a>";
    }

    // The export marks its selection with <!--StartFragment-->, inside the
    // first block's tag, and Qt's import reads only what follows the mark,
    // so with the marks kept the first block takes none of its style
    // (qmltestrunner on the offscreen platform, Qt 6.12.1, 2026-11-29: that
    // block's lines stepped 19 px while the list items' stepped 24).
    function unmarked(html) {
        return html.replace(/<!--(Start|End)Fragment-->/g, "");
    }

    // Whether a run's or a block's STYLE draws in code: TextEdit's export
    // names the item's own family on every run, and Qt's Markdown reading
    // gives code alone another, the system's fixed font (a windowless
    // TextEdit under PySide6 6.12.1, 2026-12-10).
    function inCode(style) {
        const family = /(?:^|[;\s])font-family\s*:\s*'?([^;',]*)/.exec(style);
        return family !== null && family[1].trim() !== page.font.family;
    }
    // Each block's kind in the page's export of the Markdown it read, one
    // per block tag, a thematic break's <hr /> included. TextEdit's turn
    // to rich text keeps headings and a quote's left margin, 40 px a
    // level, but drops a code line's <pre> (same run), so a code line is a
    // block whose every run, or an empty one's own style, draws in code.
    // A paragraph of inline code alone reads as a code line.
    function kindsOf(html) {
        const block = /<(p|li|pre|h([1-6])|hr)((?:\s[^>]*)?)>/g;
        const found = [];
        for (let match = block.exec(html); match !== null; match = block.exec(html)) found.push(match);
        return found.map((match, i) => {
            const content = html.slice(match.index + match[0].length, i + 1 < found.length ? found[i + 1].index : html.length);
            const runs = [];
            content.replace(/<span style="([^"]*)">([^<]*)/g, (all, style, words) => { if (words !== "") runs.push(inCode(style)); return all; });
            const bare = content.replace(/<span[^>]*>[^<]*<\/span>/g, "").replace(/<[^>]*>/g, "").trim() !== "";
            const code = !bare && (runs.length > 0 ? runs.every(run => run) : inCode(match[3]));
            const indent = /margin-left:\s*(\d+)px/.exec(match[3]);
            const level = indent === null ? 0 : Math.round(Number(indent[1]) / 40);
            return match[2] !== undefined ? { kind: "heading", level: Number(match[2]) } : match[1] === "li" ? { kind: "item" }
                : code ? { kind: "code" } : level > 0 ? { kind: "quote", level: level } : { kind: "paragraph" };
        });
    }

    function roleOf(kind) {
        return kind.kind === "code" ? prose.code
            : kind.kind === "heading" ? prose.headings[Math.min(kind.level, prose.headings.length) - 1] : null;
    }
    // The space under a block of kind ABOVE when one of kind BELOW
    // follows. A code block's band reaches `codeLine.padding` past its
    // lines, so the gap to its neighbours takes that room too.
    function gapBetween(above, below) {
        const code = [above.kind, below.kind].filter(kind => kind === "code").length;
        if (code === 2) return 0;
        const base = below.kind === "heading" ? prose.headingSpace : above.kind === "heading" ? prose.headingGap
            : above.kind === "item" && below.kind === "item" ? prose.itemGap : prose.gap;
        return base + code * prose.codeLine.padding;
    }
    // One CSS declaration of a block's or a run's style.
    function declaration(name, value) {
        return " " + name + ":" + value + ";";
    }
    // Not `font`: T.Control's font is a final member (qmllint
    // property-override), and a method of that name shadows it.
    function typeface(role) {
        return declaration("font-family", "'" + role.family + "'") + declaration("font-size", role.size + "px") + declaration("font-weight", role.weight);
    }
    function css(colour) {
        const c = typeof colour === "string" ? Qt.color(colour) : colour;
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + c.a + ")";
    }
    // STYLE, a CSS declaration list, without the properties NAMES matches.
    function without(style, names) {
        return style.replace(new RegExp("(^|[;\\s])(" + names + ")\\s*:[^;]*;?", "g"), "$1");
    }

    // HTML, Qt's own export of the page, with each block set by `prose`
    // for its kind in KINDS, as a fixed line height, margins and fonts,
    // in place of the margins and sizes Markdown gave it. Qt's export
    // opens each block with its own tag and style, and a list item with
    // two style attributes; a run in code (`inCode`) takes the code role.
    // A heading's
    // block is a <p>: an <hN> scales any size its style sets (QTextDocument
    // under PySide6 6.12.1, 2026-12-10: h1 at 20px drew 30px). `white-space:
    // pre-wrap` keeps a heading's runs of spaces as its stylesheet keeps a
    // paragraph's. CSS properties:
    // https://doc.qt.io/qt-6/richtext-html-subset.html
    function spaced(html, kinds) {
        const marked = unmarked(html);
        const block = /<(p|li|pre|h[1-6]|hr)((?:\s[^>]*)?)>/g;
        const found = [];
        for (let match = block.exec(marked); match !== null; match = block.exec(marked)) found.push(match);
        const kindAt = i => kinds.length === found.length ? kinds[i] : { kind: "paragraph" };
        let out = "";
        let at = 0;
        for (let i = 0; i < found.length; i++) {
            const match = found[i], kind = kindAt(i), role = roleOf(kind);
            const indent = kind.kind === "quote" ? kind.level * prose.quoteIndent : kind.kind === "code" ? prose.codeLine.padding : 0;
            let rules = "margin-top:0px; margin-bottom:" + (i === found.length - 1 ? 0 : gapBetween(kind, kindAt(i + 1)))
                + "px; margin-left:" + indent + "px; margin-right:" + (kind.kind === "code" ? indent : 0)
                + "px; line-height:" + (role === null ? lineBox : Math.round(role.size * role.lineHeight))
                + "px; -qt-line-height-type:fixed; white-space:pre-wrap;";
            if (kind.kind === "heading") rules += typeface(role);
            if (kind.kind === "quote") rules += declaration("color", css(prose.quoteInk));
            const styles = /\sstyle="([^"]*)"/g;
            let style = "";
            for (let kept = styles.exec(match[2]); kept !== null; kept = styles.exec(match[2])) style += kept[1] + ";";
            style = without(style, "margin-[a-z]+|line-height|-qt-line-height-type|white-space|font-[a-z]+|color");
            out += marked.slice(at, match.index) + (match[1] === "hr" ? match[0]
                : "<" + (kind.kind === "heading" ? "p" : match[1]) + match[2].replace(/\sstyle="[^"]*"/g, "") + " style=\"" + style + " " + rules + "\">");
            at = match.index + match[0].length;
            const end = i + 1 < found.length ? found[i + 1].index : marked.length;
            const content = marked.slice(at, end);
            out += (kind.kind === "heading" ? content.replace(/<\/h[1-6]>/g, "</p>") : content).replace(/<span style="([^"]*)">/g, (all, span) => {
                const code = inCode(span);
                if (!code && kind.kind !== "heading") return all;
                return "<span style=\"" + without(span, code ? "font-family|font-size|font-weight" : "font-size|font-weight")
                    + (code ? typeface(prose.code) + (kind.kind === "code" ? "" : declaration("background-color", css(prose.codeLine.background))) : "") + "\">";
            });
            at = end;
        }
        return out + marked.slice(at);
    }

    // Qt exports an anchor around each linked format fragment
    // (QTextHtmlExporter::emitFragment, Qt 6.12). Tag those fragments
    // for the rich-text import so its own UTF-16 positions identify the
    // runs, including characters sharing a glyph and spaces at a wrap.
    function anchorRuns(plain, html) {
        let marker = "\uE000\uE001";
        while (plain.includes(marker)) marker = "\uE000" + marker;
        const urls = [];
        const entities = { amp: "&", quot: "\"", lt: "<", gt: ">" };
        const tagged = html.replace(/<a href="([^"]*)"(?: title="[^"]*")?>([\s\S]*?)<\/a>/g, (all, url, words) => {
            urls.push(url.replace(/&(amp|quot|lt|gt);/g, (match, name) => entities[name]));
            return marker + words + marker;
        });
        page.text = unmarked(tagged);
        const text = page.getText(0, page.length);
        const runs = [];
        let end = 0;
        for (const url of urls) {
            const start = text.indexOf(marker, end);
            end = text.indexOf(marker, start + marker.length) + marker.length;
            if (start < 0 || end < start + 2 * marker.length) {
                page.text = unmarked(html.replace(/<\/?a(?:\s[^>]*)?>/g, ""));
                return { runs: [], marker: marker };
            }
            runs.push({ start: start, end: end, url: url });
        }
        return { runs: runs, marker: marker };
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
    // own HTML again with each block set by the formatted-text rule
    // (`spaced`), for the kinds Qt's first export names (`kindsOf`). The
    // check below holds that the characters came through, and
    // tst_linktext's rhythm case that the formatting and spacing did.
    function readMarkdown() {
        if (rewriting || !built) return;
        if (!markdown) {
            if (reading.text !== "" || reading.links.length > 0) reading = ({ text: "", links: [] });
            if (page.text !== "") page.text = "";
            markdownHitText = "";
            blockKinds = [];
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
        page.textFormat = TextEdit.RichText;
        const first = page.getFormattedText(0, page.length);
        const kinds = kindsOf(unmarked(first));
        const tagged = anchorRuns(plain, first);
        const runs = tagged.runs, markerLength = tagged.marker.length;
        const found = [];
        for (let i = 0; i < runs.length; i++) {
            const run = runs[i];
            if (!/^https?:\/\/\S+$/i.test(run.url)) continue;
            const start = run.start - 2 * i * markerLength;
            const end = run.end - 2 * (i + 1) * markerLength;
            const last = found[found.length - 1];
            if (last !== undefined && last.url === run.url && last.end === start) {
                last.end = end;
                last.words = plain.slice(last.start, end);
            } else found.push({ start: start, end: end, words: plain.slice(start, end), page: "", tab: "", url: run.url });
            run.index = found.length - 1;
        }
        for (let i = runs.length - 1; i >= 0; i--) {
            const run = runs[i];
            const words = page.getText(run.start + markerLength, run.end - markerLength);
            page.remove(run.start, run.end);
            page.insert(run.start, run.index === undefined ? verbatim(words) : hitLink(verbatim(words, linkColor), run.index));
        }
        const join = trailingLink === "" || plain === "" ? "" : "\u00a0";
        if (trailingLink !== "") page.insert(page.length, verbatim(join) + hitLink(verbatim(trailingLink, linkColor), found.length));
        const hitText = spaced(page.getFormattedText(0, page.length), kinds);
        markdownHitText = found.length > 0 || trailingLink !== "" ? hitText : "";
        page.text = hitText.replace(/<\/?a(?:\s[^>]*)?>/g, "");
        const read = page.getText(0, page.length);
        const loose = value => value.replace(/\u00a0/g, " ");
        const same = loose(read) === loose(plain + join + trailingLink);
        if (!same) console.error("LinkText: markdown-rewrite=mismatch");
        const trailing = trailingLink === "" || !loose(read).endsWith(loose(join + trailingLink)) ? []
            : [{ start: read.length - trailingLink.length, end: read.length, words: trailingLink, page: "", tab: "", url: "" }];
        blockKinds = kinds.length === read.split("\u2029").length ? kinds : [];
        reading = { text: read, links: (same ? found : []).concat(trailing) };
        rewriting = false;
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

    // A visual edge may be the end of an RTL line. Use the final
    // caret's row to find its first logical character.
    readonly property int lastLineStart: {
        void twin.text;
        void twin.font;
        void twin.wrapMode;
        void twin.effectiveHorizontalAlignment;
        void twin.contentWidth;
        void twin.lineCount;
        if (root.markdown || label.truncated || twin.length !== drawn.length || twin.width !== label.width) return -1;
        const top = twin.positionToRectangle(drawn.length).y;
        let first = 0, last = drawn.length;
        while (first < last) {
            const middle = Math.floor((first + last) / 2);
            if (twin.positionToRectangle(middle).y < top) first = middle + 1;
            else last = middle;
        }
        return first;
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

    // Keep the measurement editor owned by this control and outside its
    // visual children. Qt Quick 6.12 updates paint nodes for hidden children
    // too (QQuickWindowPrivate::updateDirtyNode).
    readonly property TextEdit twin: TextEdit {
        visible: false
        readOnly: true
        activeFocusOnPress: false
        selectByMouse: false
        width: label.width
        color: label.color
        textFormat: root.markdown || root.linked ? TextEdit.RichText : TextEdit.PlainText
        text: root.markdown ? root.markdownHitText : root.linked ? root.plainHitText : root.drawn
        font: label.font
        wrapMode: label.wrapMode
        horizontalAlignment: label.horizontalAlignment
        LayoutMirroring.enabled: label.LayoutMirroring.enabled
    }
    // The code bands and quote bars under the Markdown mode's document.
    Repeater {
        model: root.bands
        Rectangle {
            required property var modelData
            readonly property bool code: modelData.kind === "code"
            x: modelData.x
            y: modelData.y
            width: modelData.width
            height: modelData.height
            radius: code ? Theme.codeLine.radius : Theme.radius.sm
            color: code ? root.prose.codeLine.background : root.prose.quoteBarColor
            border.width: code ? root.prose.codeLine.border : 0
            border.color: root.prose.codeLine.borderColor
        }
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
