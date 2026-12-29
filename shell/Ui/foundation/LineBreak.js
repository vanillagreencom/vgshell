.pragma library

// Qt's Text.Wrap can break after a hyphen, making a command look as if it
// contains a space. Values break at spaces instead.

// TEXT broken at its spaces alone into lines no wider than WIDTH, joined by
// line feeds, the lines `rows` gives its words. It adds no character, so
// every line keeps the interface font's own height: a word joiner that the
// interface font lacks can select a fallback with a taller line box.
// With no width yet the text comes back whole.
// Only drawn text takes it; an accessible name or a stored value keeps the
// plain text.
function atSpaces(text, width, metrics) {
    if (!(width > 0)) return text;
    const words = text.split(" ");
    const lines = rows(words, width, metrics).map(row => words.slice(row.from, row.to).join(" "));
    return lines.join("\n");
}

// WORDS, a list of words, broken into rows no wider than WIDTH, each
// { from, to }, the indices of its first word and of the word after its
// last: each row takes the next word while it fits. METRICS is a
// TextMetrics in the label's font, whose advanceWidth is the width the
// label lays a line out at, so the label's own wrap breaks no row it is
// handed. FontMetrics can measure a different width under hinting.
// The function writes
// METRICS.text, so a caller runs it from a handler; a binding would read
// its own writes as a loop. A word wider than WIDTH takes a row of its
// own, which the label's wrap breaks. No words make no rows.
function rows(words, width, metrics) {
    const out = [];
    let line = null;
    let first = 0;
    for (let i = 0; i < words.length; i++) {
        const longer = line === null ? words[i] : line + " " + words[i];
        metrics.text = longer;
        if (line === null || metrics.advanceWidth <= width) {
            line = longer;
        } else {
            out.push({ from: first, to: i });
            line = words[i];
            first = i;
        }
    }
    if (line !== null) out.push({ from: first, to: words.length });
    return out;
}

// WORD's parts, each ending after a slash or a hyphen, where Qt's own wrap
// breaks a path or a hyphenated word in the other boxes; a word with
// neither is one part.
function parts(word) {
    const out = [];
    let part = "";
    for (const glyph of word) {
        part += glyph;
        if (glyph === "/" || glyph === "-") {
            out.push(part);
            part = "";
        }
    }
    if (part !== "") out.push(part);
    return out;
}

// WORD broken into pieces no wider than WIDTH: after a slash or a hyphen
// (parts), each piece taking the next part while it fits, and between
// characters only within a part still wider than WIDTH, which starts a
// piece of its own. A word that fits is one piece. METRICS is as rows'.
function pieces(word, width, metrics) {
    const fits = text => {
        metrics.text = text;
        return metrics.advanceWidth <= width;
    };
    if (fits(word)) return [word];
    const out = [];
    let piece = "";
    for (const part of parts(word)) {
        if (fits(piece + part)) {
            piece += part;
            continue;
        }
        if (piece !== "") out.push(piece);
        piece = "";
        if (fits(part)) {
            piece = part;
            continue;
        }
        for (const glyph of part) {
            if (piece !== "" && !fits(piece + glyph)) {
                out.push(piece);
                piece = glyph;
            } else {
                piece += glyph;
            }
        }
    }
    if (piece !== "") out.push(piece);
    return out;
}
