.pragma library

// VGS's own symbols, for a mark Lucide does not draw, such as Jarvis's J
// (docs/decisions/D111-own-symbols-in-lucides-grid.md). Each is drawn as
// Lucide draws its icons, so it reads as one of them: a 24 by 24 unit box,
// a stroke of 2 units with round caps and joins, its ink centred on the
// box. A company's mark is its own filled shape. Per name, prefixed `vgs-`
// so no Lucide name can take it: the stroked path and the filled path, as
// in Lucide.js, which merges these into its set (scripts/vendor-lucide
// writes that trailer).

// REVISIT(D111): a symbol goes once Lucide ships its mark.
var LETTER_J = ["M10 4.5h7 M17 4.5v10a5 5 0 0 1 -10 0", ""];
// Lucide's `star` at Lucide.VERSION: Lucide draws no filled star.
var STAR = "M11.525 2.295a.53 .53 0 0 1 .95 0l2.31 4.679a2.123 2.123 0 0 0 1.595 1.16l5.166.756a.53 .53 0 0 1 .294 .904l-3.736 3.638a2.123 2.123 0 0 0 -.611 1.878l.882 5.14a.53 .53 0 0 1 -.771 .56l-4.618-2.428a2.122 2.122 0 0 0 -1.973 0L6.396 21.01a.53 .53 0 0 1 -.77 -.56l.881-5.139a2.122 2.122 0 0 0 -.611 -1.879L2.16 9.795a.53 .53 0 0 1 .294 -.906l5.165-.755a2.122 2.122 0 0 0 1.597 -1.16z";
// The marks of the two companies whose conversations a task links to, as
// each publishes its own: Slack's from slack.com's page header
// (a.slack-edge.com, marketing/img/nav/logo.svg) and Linear's from the
// logo-dark.svg of its brand kit (linear.app/brand), both read 2026-12-27.
// They stay the companies' own marks and no licence of VGS covers them: use
// each only on a link to its own service. The shapes are unchanged, scaled
// to the box and filled in the icon's one ink.
var SLACK = "M6.23 14.62C6.23 15.78 5.29 16.72 4.13 16.72C2.98 16.72 2.03 15.78 2.03 14.62C2.03 13.46 2.97 12.52 4.13 12.52H6.22V14.62H6.23Z M7.28 14.62C7.28 13.46 8.22 12.52 9.37 12.52C10.53 12.52 11.47 13.46 11.47 14.62V19.86C11.47 21.03 10.53 21.96 9.37 21.96C8.22 21.96 7.28 21.03 7.28 19.86V14.62Z M9.38 6.19C8.22 6.19 7.28 5.25 7.28 4.09C7.28 2.94 8.22 2 9.38 2C10.54 2 11.47 2.94 11.47 4.09V6.19H9.38Z M9.38 7.25C10.54 7.25 11.48 8.19 11.48 9.35C11.48 10.5 10.54 11.44 9.38 11.44H4.12C2.95 11.44 2.02 10.5 2.02 9.35C2.02 8.19 2.96 7.25 4.12 7.25H9.38Z M17.79 9.35C17.79 8.19 18.73 7.25 19.88 7.25C21.04 7.25 21.98 8.19 21.98 9.35C21.98 10.51 21.04 11.44 19.88 11.44H17.79V9.35Z M16.74 9.35C16.74 10.52 15.8 11.45 14.64 11.45C13.49 11.45 12.55 10.51 12.55 9.35V4.09C12.55 2.93 13.49 2 14.64 2C15.8 2 16.74 2.93 16.74 4.09V9.35Z M14.64 17.77C15.8 17.77 16.73 18.71 16.73 19.86C16.73 21.02 15.79 21.96 14.64 21.96C13.48 21.96 12.54 21.02 12.54 19.86V17.77H14.64Z M14.64 16.72C13.47 16.72 12.54 15.78 12.54 14.62C12.54 13.46 13.48 12.52 14.64 12.52H19.9C21.06 12.52 22 13.46 22 14.62C22 15.78 21.06 16.72 19.9 16.72H14.64Z";
var LINEAR = "M2.25 14.3c-0.04 -0.19 0.18 -0.31 0.32 -0.17L9.87 21.44c0.14 0.14 0.02 0.36 -0.17 0.32C6.01 20.89 3.11 17.99 2.25 14.3ZM2 11.38c0 0.06 0.02 0.11 0.06 0.15L12.47 21.94c0.04 0.04 0.1 0.06 0.15 0.06 0.47 -0.03 0.94 -0.09 1.39 -0.19 0.15 -0.03 0.21 -0.22 0.1 -0.33L2.52 9.89c-0.11 -0.11 -0.3 -0.06 -0.33 0.1 -0.09 0.45 -0.16 0.92 -0.19 1.39ZM2.84 7.94c-0.03 0.07 -0.02 0.16 0.04 0.22l12.96 12.96c0.06 0.06 0.15 0.07 0.22 0.04 0.36 -0.16 0.7 -0.34 1.04 -0.54 0.11 -0.07 0.13 -0.22 0.04 -0.31L3.69 6.87c-0.09 -0.09 -0.24 -0.07 -0.31 0.04 -0.2 0.33 -0.38 0.68 -0.54 1.04ZM4.53 5.61c-0.07 -0.07 -0.08 -0.19 -0.01 -0.27C6.36 3.29 9.02 2 11.99 2 17.52 2 22 6.48 22 12.01c0 2.97 -1.29 5.63 -3.34 7.47 -0.08 0.07 -0.2 0.07 -0.27 -0.01L4.53 5.61Z";
var ICONS = {
    "vgs-slack": ["", SLACK],
    "vgs-linear": ["", LINEAR],
    // A star filled in its own colour, as a checked star toggle draws.
    "vgs-star-filled": [STAR, STAR],
    // The letter J: a top bar and a stem that hooks left, its ink 10 units
    // wide and 15 tall about the box's centre.
    "vgs-letter-j": LETTER_J,
    // Icon owns drawing this held-state variant through the same paths.
    "vgs-letter-j-hidden": LETTER_J
};
var VARIANTS = { "vgs-letter-j-hidden": "lower-disabled" };
