.pragma library
// The colour picker's arithmetic: a colour as hue, saturation and value,
// each 0 to 1, and as the `#rrggbb` code a colour setting stores. The
// picker draws its shade area and hue strip from these codes: they are
// the colours a user picks from, computed from the hue, not drawing values
// a token could hold.

var CODE = /^#[0-9a-f]{6}$/;
var TYPED = /^#?([0-9a-f]{3}|[0-9a-f]{6})$/;

function clamp(value) {
    return Math.max(0, Math.min(1, value));
}

function channel(value) {
    return ("0" + Math.round(clamp(value) * 255).toString(16)).slice(-2);
}

// The `#rrggbb` code of hue H, saturation S and value V; a hue of 1 is red,
// as 0 is.
function code(h, s, v) {
    var hue = (clamp(h) % 1) * 6;
    var sector = Math.floor(hue);
    var f = hue - sector;
    var sat = clamp(s);
    var val = clamp(v);
    var p = val * (1 - sat);
    var q = val * (1 - sat * f);
    var t = val * (1 - sat * (1 - f));
    var rgb = [[val, t, p], [q, val, p], [p, val, t], [p, q, val], [t, p, val], [val, p, q]][sector];
    return "#" + channel(rgb[0]) + channel(rgb[1]) + channel(rgb[2]);
}

// The hue, saturation and value of CODE, a `#rrggbb` code. A grey has no
// hue and a black no hue or saturation: those keep HUE and, for black,
// SATURATION, the picker's own, so the marker does not jump while the
// user drags through them. Null for any other text.
function hsv(text, hue, saturation) {
    if (typeof text !== "string" || !CODE.test(text)) return null;
    var r = parseInt(text.slice(1, 3), 16) / 255;
    var g = parseInt(text.slice(3, 5), 16) / 255;
    var b = parseInt(text.slice(5, 7), 16) / 255;
    var max = Math.max(r, g, b);
    var range = max - Math.min(r, g, b);
    if (max === 0) return { h: hue, s: saturation, v: 0 };
    if (range === 0) return { h: hue, s: 0, v: max };
    var h = max === r ? (g - b) / range + (g < b ? 6 : 0)
        : max === g ? (b - r) / range + 2
        : (r - g) / range + 4;
    return { h: h / 6, s: range / max, v: max };
}

// The `#rrggbb` code TEXT names as a user types it: with or without its
// `#`, in three or six hex digits, in either case, spaces around it
// ignored. "" for any other text.
function parse(text) {
    var match = TYPED.exec(String(text).trim().toLowerCase());
    if (match === null) return "";
    var digits = match[1];
    if (digits.length === 3) digits = digits[0] + digits[0] + digits[1] + digits[1] + digits[2] + digits[2];
    return "#" + digits;
}
