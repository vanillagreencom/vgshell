.pragma library

// The token table: every value the shell draws with, its type and its
// default. The defaults are the `vgs` theme. ThemeLogic.js judges a shell
// document against this table and resolves it, and states the expression
// grammar.
//
// A component token derives from its own component first, so a theme that
// sets one fill keeps the text on it readable.

function color(value) { return { type: "color", value: value }; }
function length(value, min, max) {
    var out = { type: "length", value: value };
    if (min !== undefined) out.min = min;
    if (max !== undefined) out.max = max;
    return out;
}
function bodyLines(value) { return { type: "body-lines", value: value }; }
function duration(value) { return { type: "duration", value: value }; }
function family(value) { return { type: "family", value: value }; }
function weight(value) { return { type: "weight", value: value }; }
function flag(value) { return { type: "flag", value: value }; }
function easing(value) { return { type: "easing", value: value }; }
function number(value, min, max) { return { type: "number", value: value, min: min, max: max }; }

function share(value) { return number(value, 0, 1); }

function step(units) { return length("mul({space.unit}, " + units + ")"); }

function scaled(factor) { return length("mul({font.size}, " + factor + ")"); }

function neutral(amount) { return color("mix({palette.background}, {palette.foreground}, " + amount + ")"); }

function faded(amount) { return color("mix({palette.foreground}, {palette.background}, " + amount + ")"); }

// The corner of a rounded role whose shorter side is SIDE, an expression:
// `radius.control` scaled to that side by ThemeLogic's `corner`.
function rounded(side) { return length("corner({radius.control}, " + side + ")"); }

// One typography role. `face` is `sans`, `mono` or `caps`, the family of
// `font.family` the role draws in. `letterSpacing` is in em; Label multiplies it by the
// size, because QML takes letter spacing in pixels.
function role(face, sizeFactor, fontWeight, letterSpacing, lineHeight, uppercase, colorRole) {
    return {
        family: family("{font.family." + face + "}"),
        size: scaled(sizeFactor),
        weight: weight(fontWeight),
        letterSpacing: number(letterSpacing, -0.2, 1),
        lineHeight: number(lineHeight, 0.8, 3),
        uppercase: flag(uppercase),
        color: color("{color." + colorRole + "}")
    };
}

// The three colours of one status: the role, the text on it and its faint
// fill.
function status(name) {
    var out = {};
    out[name] = color("{palette." + name + "}");
    out["on" + name[0].toUpperCase() + name.slice(1)] = color("contrast({color." + name + "})");
    out[name + "Subtle"] = color("alpha({palette." + name + "}, 0.14)");
    return out;
}

// One button variant: its fill, the text on it, the hover and pressed
// fills moved from that fill, and its outline. `path` is the variant's own
// path, so a theme that sets one fill keeps every value derived from it.
function variant(path, background, fontWeight, hoverToward, pressedToward) {
    return {
        background: color(background),
        foreground: color("contrast({" + path + ".background})"),
        hover: color("mix({" + path + ".background}, {" + hoverToward + "}, 0.12)"),
        pressed: color("mix({" + path + ".background}, {" + pressedToward + "}, 0.24)"),
        border: color("{" + path + ".background}"),
        weight: weight(fontWeight)
    };
}

// One badge tone: a faint fill of the role, with the role moved 0.28
// toward black or white, whichever the background contrasts with, as its
// text, so the text holds the readability floor on the fill over every
// resting surface (ThemeLogic.READABILITY_PAIRS) and stays near the role.
function tone(role) {
    return { background: color("{color." + role + "Subtle}"), foreground: color("mix({color." + role + "}, contrast({palette.background}), 0.28)") };
}

function merge() {
    var out = {};
    for (var i = 0; i < arguments.length; i++)
        for (var key in arguments[i])
            out[key] = arguments[i][key];
    return out;
}

// Entries nothing in VGS reads. Each stays so that an installed theme
// package that sets it still passes the theme judge, which refuses an
// unknown token (D107):
//   radius.lg                    no reader since VGS-2341
//   control.lg.paddingX          no reader since VGS-2466
//   button.paddingX              no reader since VGS-2466
//   button.size.{sm,md,lg}.paddingX  no reader since VGS-2466
//   kbd.actionGap                no reader since VGS-2924

// Text draws in sans, in sentence case; keys, code, paths and tool names
// draw in mono and the bar in caps, at 12 and 13 px. At the default size
// the floors are 13 px for reading text and 12 px for the others; a
// plugin that owns its look draws no smaller. `keyName`, a hint's key name
// at 11 px, draws only inside the shared hint's cap and sets no floor.
// `calendarWeekday`, the owner-requested 10 px calendar header, also sets
// no floor. A `lineHeight` is a multiple of the role's font size, chosen so a
// multi-line role's line box is a multiple of 4 px at the default size.
// Label turns it into a fixed line box unless that would undercut the
// font's own line box.
var TEXT = {
    display: role("sans", 2.27, 700, -0.02, 1.3, false, "textHeading"),
    h1: role("sans", 1.6, 700, -0.01, 1.333, false, "textHeading"),
    h2: role("sans", 1.33, 600, 0, 1.4, false, "textHeading"),
    h3: role("sans", 1.07, 600, 0, 1.5, false, "textHeading"),
    // The title of every window: h3 2 px larger, on the same 24 px line box.
    windowTitle: role("sans", 1.2, 600, 0, 1.333, false, "textHeading"),
    eyebrow: role("caps", 0.93, 700, 0.18, 1, true, "accent"),
    // A heading under a section's title: a part of a group, a card's name
    // and a navigation list's group.
    subheader: role("sans", 0.93, 500, 0, 1.429, false, "textMuted"),
    subheading: role("sans", 1.07, 400, 0, 1.75, false, "textMuted"),
    body: role("sans", 1, 400, 0, 1.6, false, "text"),
    bodyStrong: role("sans", 1, 600, 0, 1.6, false, "text"),
    // The notice's muted opt-out, one pixel under its action at font.size 15.
    calloutDismiss: role("sans", 0.93, 400, 0, 1.714, false, "textMuted"),
    // One line of text in a control's row, a select's choice or a list
    // item: body, hint and code at line height 1, so the row centres its
    // glyphs as it centres its icon and its inline label.
    item: role("sans", 1, 400, 0, 1, false, "text"),
    itemHint: role("sans", 0.87, 400, 0, 1, false, "textMuted"),
    itemCode: role("mono", 0.87, 500, 0, 1, false, "text"),
    // A menu entry's text and its shortcut: a pixel under item and
    // itemHint at the default size, so a menu reads lighter than the
    // fields and lists that share those roles.
    menuItem: role("sans", 0.93, 400, 0, 1, false, "text"),
    menuItemHint: role("sans", 0.8, 400, 0, 1, false, "textFaint"),
    // The key/value pair: `label` names a value and `value` is the text
    // beside it, both at the body size, so centred on one row they share a
    // baseline; weight and ink tell them apart.
    label: role("sans", 1, 500, 0, 1.6, false, "text"),
    calendarWeekday: role("caps", 2 / 3, 500, 0.08, 1, true, "textMuted"),
    // A tile's caption under its icon, small enough that a long word such
    // as "Performance" fits a third of a flyout.
    tileCaption: role("sans", 0.8, 500, 0, 1, false, "textMuted"),
    value: role("sans", 1, 400, 0, 1, false, "textMuted"),
    hint: Object.assign(role("sans", 0.87, 400, 0, 1.55, false, "textMuted"), {
        color: color("reachMix({color.textMuted}, mix({color.textMuted}, {palette.background}, 0.10), {color.surfaceRaised}, 4.5, {text.hint.weight})")
    }),
    // One state in a Badge, which gives it its tone's ink.
    tag: role("sans", 0.87, 500, 0, 1, false, "textMuted"),
    tooltip: role("sans", 0.8, 500, 0, 1.333, false, "text"),
    // One line in a control, which places it: a taller line box would
    // only widen a rounded button (Theme.controlPadding).
    button: role("sans", 0.93, 500, 0, 1, false, "text"),
    kbd: role("mono", 0.8, 600, 0.02, 1, false, "text"),
    keyName: merge(role("mono", 0.7333333333, 600, 0.02, 1, false, "text"), { color: color("{kbd.foreground}") }),
    // KeyCaps uses this role for a shortcut's linked guidance.
    keyHint: merge(role("sans", 0.8, 400, 0, 1, false, "textFaint"), {
        color: color("reachMix(contrast({color.surfaceRaised}), mix({color.surfaceRaised}, readable({color.textFaint}, {color.surfaceRaised}, contrast({color.surfaceRaised})), 0.88), {color.surfaceRaised}, {kbd.wordMargin})")
    }),
    code: role("mono", 0.87, 500, 0, 1.5, false, "text"),
    // A folder path in a Local Sync chip: the code role's face, weight and
    // ink at the key name's 11 px (owner, flyout v6, VGS-2190).
    pathChip: role("mono", 0.7333333333, 500, 0, 1, false, "text"),
    bar: role("caps", 0.8, 500, 0.08, 1, true, "text")
};

// The name of one role of `text`, which a theme may point at any other
// role; the options are the roles themselves, never a second list.
function textRole(name) { return { type: "choice", value: name, options: Object.keys(TEXT) }; }

var TOKENS = {
    qrMatrix: {
        size: step(60),
        background: color("#ffffffff"),
        foreground: color("#000000ff")
    },
    // Whether the theme is light or dark, stated by the theme and never
    // inferred from its colours. No shell component reads it: it chooses
    // which palette a plugin-owned appearance resolves, as
    // ThemeLogic.acceptAppearance states.
    scheme: {
        mode: { type: "choice", value: "dark", options: ["dark", "light"] }
    },

    palette: {
        background: color("#000000"),
        foreground: color("#d7d7d9"),
        accent: color("#ff5a36"),
        success: color("#b4c96f"),
        warning: color("#ffb000"),
        danger: color("#f43f5e"),
        info: color("#74a7f7")
    },

    color: merge({
        background: color("{palette.background}"),
        surface: neutral(0.05),
        surfaceRaised: neutral(0.075),
        surfaceSunken: neutral(0.025),
        surfaceHover: neutral(0.11),
        border: neutral(0.19),
        borderStrong: neutral(0.27),
        borderSubtle: neutral(0.13),
        // The boundary of an input that shows its state by its outline: a
        // checkbox, a radio, a switch's off track and a text field: the
        // raised surface's colour, read from the palette alone, moved
        // halfway toward black or white, whichever the background contrasts
        // with, so the readability judge's 3:1 boundary floor holds on
        // every resting surface.
        borderControl: color("mix(mix({palette.background}, {palette.foreground}, 0.075), contrast({palette.background}), 0.5)"),
        // The resting outline of a box a label names, a text field, a list
        // (Select) or a bordered button: halfway from the background to
        // `borderControl`, below the boundary floor, since the box's text
        // and its place name it; hover and focus hold the floor (owner,
        // Slack 1794791406.335879; VGS-2341).
        borderRest: color("mix({palette.background}, {color.borderControl}, 0.5)"),
        text: color("{palette.foreground}"),
        textHeading: color("mix({palette.foreground}, contrast({palette.background}), 0.55)"),
        textMuted: faded(0.21),
        textFaint: faded(0.40),
        textDisabled: faded(0.6),
        accent: color("{palette.accent}"),
        accentHover: color("mix({palette.accent}, {palette.foreground}, 0.18)"),
        accentPressed: color("mix({palette.accent}, {palette.background}, 0.18)"),
        accentSubtle: color("alpha({palette.accent}, 0.14)"),
        onAccent: color("contrast({palette.accent})"),
        focus: color("{palette.accent}"),
        selection: color("alpha({palette.accent}, 0.35)"),
        // The wash a modal surface dims the page under it with: the
        // background moved toward black, so the page darkens in a light
        // theme too and a raised card over it is never the darker layer.
        scrim: color("alpha(mix({palette.background}, #000000, 0.14), 0.6)")
    }, status("success"), status("warning"), status("danger"), status("info")),

    space: {
        unit: length(4),
        xxs: step(0.5),
        xs: step(1),
        sm: step(1.5),
        md: step(2),
        lg: step(3),
        xl: step(4),
        xxl: step(6),
        xxxl: step(8)
    },

    // Every rounded role takes its corner from `control`, the corner of a
    // 32 px control, through `corner` at its own side (rounded()), so one
    // value rounds every part and a small part reaches a pill first. A part
    // whose size varies takes a nominal `side`: a card, a list or menu, and
    // a panel or dialog. A round mark, such as a radio, a face or a dot, is
    // `full` at every value.
    radius: {
        sm: length(0),
        md: length(0),
        lg: length(0),
        full: length(4096),
        control: length("{radius.md}"),
        side: {
            card: length(96),
            list: length(240),
            window: length(540)
        },
        // The corner VGlass rounds a square menu, dialog, popover or OSD to
        // (ThemeLogic.withAppearance), and a glass surface that has no
        // role token of its own.
        glass: length(16)
    },

    border: {
        thin: length(1),
        thick: length(2)
    },

    opacity: {
        disabled: share(0.5)
    },

    motion: {
        scale: number(1, 0, 4),
        duration: {
            fast: duration(100),
            normal: duration(150),
            slow: duration(250)
        },
        easing: {
            standard: easing("outCubic"),
            emphasized: easing("outQuint")
        },
        // The list motion pattern, ListCursor and ListEntrance in qs.Ui:
        // the cursor travels to a new row and takes its height, fades in
        // and out with the list's cursor, and a row that arrives rises
        // `rise` into place, each of the first `staggerRows` one
        // `stagger` after the row before it. The travel is `fast`: every
        // row a moving pointer crosses starts it again, and a longer one
        // trails the pointer.
        list: {
            travel: { duration: duration("{motion.duration.fast}"), easing: easing("{motion.easing.emphasized}") },
            resize: { duration: duration("{motion.duration.fast}"), easing: easing("{motion.easing.standard}") },
            fade: { duration: duration("{motion.duration.normal}"), easing: easing("{motion.easing.standard}") },
            enter: { duration: duration("mul({motion.duration.slow}, 1.2)"), easing: easing("{motion.easing.emphasized}") },
            stagger: duration(18),
            staggerRows: number(8, 0, 64),
            rise: length("{space.sm}")
        },
        // A summoned surface's drawn height following its content, the
        // launcher's card motion: `slow` and a fifth, on the standard curve.
        surface: {
            resize: { duration: duration("mul({motion.duration.slow}, 1.2)"), easing: easing("{motion.easing.standard}") }
        },
        flyout: {
            travel: { duration: duration("{motion.duration.fast}"), easing: easing("{motion.easing.standard}") },
            slide: length("{space.lg}")
        },
        // Text revealed word by word, as Jarvis's words: one word each
        // `step`, a pace per item as `list.stagger` is, not the length of
        // one transition, which `duration` holds.
        reveal: {
            step: duration(180)
        }
    },

    hyprland: {
        border: {
            size: length("{border.thick}", 0, 20)
        },
        window: {
            radius: length("{radius.md}", 0, 32),
            roundingPower: number(2, 1, 10),
            // Grouped window tabs; a user's corner radius sets half of it
            // here (ThemeLogic.APPEARANCE_RATIOS).
            groupRadius: length("{hyprland.window.radius}", 0, 32)
        },
        motion: {
            preset: { type: "choice", value: "smooth", options: ["none", "snappy", "smooth"] }
        },
        shadow: {
            // Mix toward black before alpha so light themes keep a dark shadow.
            color: color("alpha(mix({palette.background}, #000000, 0.72), 0.55)")
        },
        // Window glow: dark colours tinted toward the scheme, never the
        // bright accent, and a high range at render power 4 so rounded
        // corners do not clip it. Transparent while inactive: focus only.
        glow: {
            color: color("mix({palette.background}, {palette.accent}, 0.18)"),
            colorEnd: color("mix({palette.background}, {palette.foreground}, 0.1)"),
            angle: number(90, 0, 360),
            inactive: color("alpha({palette.background}, 0)"),
            range: length(40, 0, 100),
            renderPower: length(4, 1, 4)
        }
    },

    size: {
        // One-line control heights, Radix Themes' sizes 1, 2 and 3. A row's
        // height is the `row` group's own, so moving a control size never
        // moves list density.
        control: {
            sm: length(24),
            md: length(32),
            lg: length(40)
        },
        panel: {
            sm: length(280),
            md: length(360),
            lg: length(480),
            maxHeight: length(600)
        },
        // The shortest a live source preview gives up height to, so the
        // choices around it stay in view in a window at its cap.
        preview: {
            minHeight: length(120)
        },
        // A window-like panel: `width` wide, never closer than `gutter` to
        // either side of a narrower monitor, and `heightShare` of the
        // monitor's height tall. Every shell window maps with its top at
        // `topShare` of its monitor's height and grows down to at most
        // `tallHeightShare` of it (OverlayState.windowRoom).
        window: {
            width: length(600),
            heightShare: share(0.5),
            topShare: share(0.2),
            tallHeightShare: share(0.6),
            gutter: length("{space.lg}")
        }
    },

    icon: {
        stroke: number(1.5, 0.5, 4),
        size: {
            xs: length(12),
            sm: length(14),
            md: length(16),
            lg: length(20),
            xl: length(24)
        }
    },

    font: {
        size: length(15),
        family: {
            mono: family("JetBrains Mono"),
            sans: family("Inter Variable"),
            // The capitals: the bar and the calendar's weekdays. Its own
            // token, so the user's interface font reaches them and leaves
            // code and key names in `mono` (ThemeLogic.APPEARANCE).
            caps: family("{font.family.mono}")
        }
    },

    text: TEXT,

    screensaver: {
        background: color("#000000"),
        // Leave room for the regular stroke's sampled coverage on black.
        foreground: color("contrastMix(contrast({screensaver.background}), alpha({color.text}, 1), {screensaver.background}, 5)"),
        // Leave room for ttfx's floor-divided return steps and sampled ink.
        gradientStart: color("contrastMix(contrast({screensaver.background}), alpha({color.accent}, 1), {screensaver.background}, 6)"),
        // A brighter tint keeps the continuous gradient above the start.
        gradientEnd: color("contrastMix(contrast({screensaver.background}), mix({screensaver.gradientStart}, contrast({screensaver.background}), 0.4), {screensaver.background}, 5)")
    },

    // The rhythm every one-line control follows: a button, a text field, a
    // select and a segmented control are `size.control.md` tall. A segment
    // uses `control.paddingX`; a field and select use their optical inset.
    // `control.gap` stands between an icon and its text. `sm` and `lg` hold
    // the same two for a button of that size. The values are Radix Themes'
    // button sizes 1, 2 and 3 on the 4 px unit.
    control: {
        minWidth: step(4),
        // A settings input fits the default page and stays compact in a wide window.
        maxWidth: step(80),
        paddingX: step(3),
        gap: step(2),
        sm: { paddingX: step(2), gap: step(1) },
        lg: {
            paddingX: step(4),
            gap: step(3)
        }
    },

    // The rhythm of a row that holds controls: a list item, a menu item and
    // a field pad their content `paddingX` a side; a row's inline label takes
    // at least `labelWidth` and ends `gap` before its control; `lineGap` separates a
    // label from the line it names. `height` is a one-line row with a
    // control, and `twoLineHeight` one with a secondary line.
    // Row density is its own scale, apart from `size.control`.
    row: {
        height: length(36),
        twoLineHeight: length(56),
        paddingX: length("{space.lg}"),
        gap: length("{space.lg}"),
        labelWidth: length(152),
        lineGap: length("{space.xs}")
    },

    inset: {
        // The distance a corner of rectangular content keeps inside a
        // rounded corner's curve (Inset.clearing), for every component.
        cornerStep: length("{space.xs}"),
        window: length("{space.xl}"),
        dialog: length("{space.xl}"),
        popover: length("{space.lg}"),
        panel: length("{space.lg}"),
        // A full-screen overlay over a scrim, such as the theme browser:
        // no drawn container, its chrome this far from the output's edge.
        overlay: length("{space.xxxl}")
    },

    // Settings panes and the rhythm around the plugin page's tab strip.
    settingsPage: {
        sideExtra: length(5),
        verticalExtra: length(10),
        tabShift: length(5),
        titleLeadGap: length("{space.xs}")
    },

    // The gaps of a body: `row` between rows of one group, `group` before
    // each logical group of content or actions and nowhere else, such as a
    // button row after text or the row after a row's sub-text, `page`
    // between the blocks of a window's page, which a reader holds longer
    // than a flyout, and between two key/value rows ink to ink, `section`
    // before a section and under a tab strip, and `inline` between
    // controls side by side in one group, such as a row of buttons.
    // `heading` is the space a `SectionHeader` leaves above itself, from
    // the lowest drawn pixel above it to its capital top, so the eye reads
    // the same space under a switch, a select or a help line.
    stack: {
        row: length("{space.xs}"),
        group: length("{space.lg}"),
        page: step(5),
        section: length("{space.xxl}"),
        heading: step(12),
        titleSpace: bodyLines(1),
        inline: length("{space.md}")
    },

    surface: {
        radius: rounded("{radius.side.window}"),
        border: length("{border.thin}"),
        padding: length("{inset.panel}"),
        level: {
            base: { background: color("{color.surface}"), border: color("{color.border}") },
            raised: { background: color("{color.surfaceRaised}"), border: color("{color.borderStrong}") },
            sunken: { background: color("{color.surfaceSunken}"), border: color("{color.borderSubtle}") }
        }
    },

    divider: {
        thickness: length("{border.thin}"),
        color: color("{color.border}")
    },

    // A list of groups, such as a Status section's entries: the lines of
    // one group sit `row.lineGap` apart, groups sit `gap` apart, and a
    // hairline in `divider`, a tenth of the foreground over whatever it
    // sits on, is centred in each gap. Settings rows leave `paddingY`
    // above and below each row.
    groupList: {
        gap: length("{stack.group}"),
        paddingY: length("{space.sm}"),
        dividerRoom: length(13),
        divider: color("alpha({palette.foreground}, 0.1)")
    },

    // A card holds one of several repeated groups, such as an account in a
    // panel: its lines `gap` apart, `padding` inside an outline
    // `borderWidth` wide in `border`, on `background`, its corner `radius`.
    card: {
        radius: rounded("{radius.side.card}"),
        padding: length("{space.lg}"),
        gap: length("{row.lineGap}"),
        borderWidth: length("{border.thin}"),
        background: color("{color.surfaceRaised}"),
        border: color("{color.borderSubtle}")
    },

    // A callout, the notice banner, stands out from a page's rows to say
    // one thing a reader needs before them: its lines `gap` apart beside
    // its icon, `iconGap` from them, and links at the bottom.
    // `padding` clears its neutral fill and `radius` rounds its corner. Each tone holds only the
    // icon's foreground: danger and warning keep the badge's ink; info
    // keeps neutral ink with no hue. Title, text, opt-out and link inks
    // start from normal text, muted text and each accent state. contrastMix
    // keeps each readable ink unchanged, otherwise taking the nearest
    // mix toward the contrasting endpoint that holds 4.5:1 at its drawn
    // weight on the blend over surfaceHover, beyond the darkest/lightest
    // resting grounds. Solve opaque bytes even from a
    // translucent preference; the judge still reads each actual fill.
    // No theme-wide colour changes.
    callout: {
        // Eight percent toward contrast separates the banner on its real
        // ground: lighter in dark, darker in light, since white cannot be
        // lightened. A single translucent fill keeps that gap on panels,
        // pages and cards; inks solve against its hardest resting ground.
        background: color("alpha(contrast({palette.background}), 0.08)"),
        radius: rounded("{radius.side.card}"),
        padding: length("{space.lg}"),
        gap: length("{row.lineGap}"),
        iconGap: length("{space.md}"),
        // The same ink carries the regular-weight message of a notice without a title.
        title: color("contrastMix(contrast({palette.background}), alpha({color.text}, 1), over({callout.background}, alpha({color.surfaceHover}, 1)), 4.5, {text.body.weight})"),
        text: color("contrastMix(contrast({palette.background}), alpha({color.textMuted}, 1), over({callout.background}, alpha({color.surfaceHover}, 1)), 4.5, {text.body.weight})"),
        dismiss: color("contrastMix(contrast({palette.background}), alpha({color.textMuted}, 1), over({callout.background}, alpha({color.surfaceHover}, 1)), 4.5, {text.calloutDismiss.weight})"),
        link: {
            foreground: color("contrastMix(contrast({palette.background}), alpha({color.accent}, 1), over({callout.background}, alpha({color.surfaceHover}, 1)), 4.5, {text.body.weight})"),
            hover: color("contrastMix(contrast({palette.background}), alpha({color.accentHover}, 1), over({callout.background}, alpha({color.surfaceHover}, 1)), 4.5, {text.body.weight})"),
            pressed: color("contrastMix(contrast({palette.background}), alpha({color.accentPressed}, 1), over({callout.background}, alpha({color.surfaceHover}, 1)), 4.5, {text.body.weight})")
        },
        tone: {
            info: { icon: { type: "choice", value: "info", options: ["info", "triangle-alert", "circle-alert"] }, foreground: color("mix({color.text}, contrast({palette.background}), 0.15)") },
            warning: { icon: { type: "choice", value: "triangle-alert", options: ["info", "triangle-alert", "circle-alert"] }, foreground: tone("warning").foreground },
            danger: { icon: { type: "choice", value: "circle-alert", options: ["info", "triangle-alert", "circle-alert"] }, foreground: tone("danger").foreground }
        }
    },

    focusRing: {
        width: length("{border.thick}"),
        offset: length(2),
        radius: rounded("{size.control.md}"),
        color: color("{color.focus}")
    },

    button: {
        radius: rounded("{size.control.md}"),
        // A round icon button's corner, such as Send inside a message box: a
        // circle at the full control corner, as a field beside it is a pill.
        roundRadius: rounded("{size.control.md}"),
        border: length("{border.thin}"),
        paddingX: length("{control.paddingX}"),
        gap: length("{control.gap}"),
        // Per size: the icon-to-text gap and the icon. `md` is the
        // button's own `gap`.
        size: {
            sm: {
                paddingX: length("{control.sm.paddingX}"),
                gap: length("{control.sm.gap}"),
                icon: length("{icon.size.sm}")
            },
            md: {
                paddingX: length("{button.paddingX}"),
                gap: length("{button.gap}"),
                icon: length("{icon.size.md}")
            },
            lg: {
                paddingX: length("{control.lg.paddingX}"),
                gap: length("{control.lg.gap}"),
                icon: length("{icon.size.md}")
            }
        },
        variant: {
            primary: variant("button.variant.primary", "{color.accent}", 700, "palette.foreground", "palette.background"),
            secondary: merge(variant("button.variant.secondary", "alpha({palette.background}, 0)", 500, "palette.foreground", "palette.foreground"), {
                foreground: color("{color.text}"),
                hover: color("{color.surfaceHover}"),
                pressed: color("{color.surfaceRaised}"),
                border: color("{color.borderRest}")
            }),
            tertiary: merge(variant("button.variant.tertiary", "{color.surface}", 500, "palette.foreground", "palette.foreground"), {
                foreground: color("{color.text}"),
                border: color("{color.border}")
            }),
            ghost: merge(variant("button.variant.ghost", "alpha({palette.background}, 0)", 500, "palette.foreground", "palette.foreground"), {
                foreground: color("{color.text}"),
                hover: color("{color.surfaceHover}"),
                pressed: color("{color.surfaceRaised}"),
                border: color("alpha({palette.background}, 0)")
            }),
            danger: variant("button.variant.danger", "{color.danger}", 600, "palette.foreground", "palette.background")
        },
        checked: {
            background: color("{color.accentSubtle}"),
            hover: color("alpha({palette.accent}, 0.22)"),
            pressed: color("alpha({palette.accent}, 0.3)"),
            foreground: color("{color.accent}"),
            border: color("{color.accent}")
        }
    },

    segmented: {
        height: length("{size.control.md}"),
        radius: rounded("{segmented.height}"),
        // A segment runs inside the track's curve, `padding` from it.
        segmentRadius: length("nested({segmented.radius}, {segmented.padding}, {segmented.radius})"),
        padding: length("{space.xxs}"),
        paddingX: length("{control.paddingX}"),
        gap: length("{space.xxs}"),
        background: color("{color.surfaceSunken}"),
        border: color("{color.borderControl}"),
        foreground: color("{color.textMuted}"),
        selected: color("{color.surfaceRaised}"),
        selectedForeground: color("{color.text}"),
        // The chosen segment's mark: an accent stroke along its foot, as a
        // chosen tab draws, since the raised fill alone barely parts from
        // the track.
        indicator: length("{border.thick}"),
        indicatorColor: color("{color.accent}"),
        hover: color("{color.surfaceHover}"),
        pressed: color("{color.border}")
    },

    // A row of equal tiles, each an icon over a caption, that picks one
    // choice. The chosen tile takes the checked button's accent outline and
    // tint, not an accent fill, which is a surface's one primary action.
    // The focus ring draws in `focus`, which the chosen tile's accent
    // border is not, so the ring shows on it.
    tileGroup: {
        height: length("mul({size.control.lg}, 1.6)"),
        paddingX: length("{control.sm.paddingX}"),
        // Above and below the tallest tile's icon and caption, once they
        // need more than `height` leaves room for.
        paddingY: length("{space.lg}"),
        gap: length("{stack.inline}"),
        contentGap: length("{stack.row}"),
        radius: rounded("{tileGroup.height}"),
        icon: length("{icon.size.lg}"),
        captionRole: textRole("tileCaption"),
        background: color("{color.surface}"),
        border: color("{color.borderControl}"),
        foreground: color("{color.textMuted}"),
        hover: color("{color.surfaceHover}"),
        pressed: color("{color.surfaceRaised}"),
        selectedBackground: color("{color.accentSubtle}"),
        selectedBorder: color("{color.accent}"),
        selectedForeground: color("{color.accent}"),
        focus: color("{color.text}")
    },

    toggle: {
        size: {
            sm: { width: length(28), height: length(16) },
            md: { width: length(36), height: length(20) }
        },
        inset: length("{space.xxs}"),
        radius: rounded("{toggle.size.md.height}"),
        // The knob runs inside the track's curve, `inset` from it.
        knobRadius: length("nested({toggle.radius}, {toggle.inset}, {toggle.radius})"),
        on: color("{color.accent}"),
        onHover: color("{color.accentHover}"),
        onPressed: color("{color.accentPressed}"),
        offHover: color("mix({toggle.off}, {palette.foreground}, 0.15)"),
        offPressed: color("mix({toggle.off}, {palette.background}, 0.15)"),
        // The off track: the raised surface's colour moved 46% toward the
        // colour the background contrasts with, then 8% toward black, then
        // 30% toward the accent, so it takes the theme's hue. It holds 3:1
        // on every resting surface. The knob on it is white wherever white
        // holds 3:1 there, as it does on every catalog theme's track, since
        // a black knob on a hued track reads as a hole; else the colour
        // that contrasts with the track best.
        off: color("mix(mix(mix(mix({palette.background}, {palette.foreground}, 0.075), contrast({palette.background}), 0.46), #000000, 0.08), {color.accent}, 0.3)"),
        knobOn: color("contrast({toggle.on})"),
        knobOff: color("discernible(#ffffff, {toggle.off}, contrast({toggle.off}))"),
        // A disabled switch, on or off: the unfilled part of a slider under
        // a knob in the disabled text, with no hue.
        disabledTrack: color("{slider.trackColor}"),
        disabledKnob: color("{color.textDisabled}"),
        gap: length("{control.gap}")
    },

    checkbox: {
        size: length("{icon.size.md}"),
        radius: rounded("{checkbox.size}"),
        border: length("{border.thin}"),
        background: color("{color.surfaceSunken}"),
        borderColor: color("{color.borderControl}"),
        hoverBorder: color("{color.textFaint}"),
        pressed: color("{color.surfaceHover}"),
        checked: color("{color.accent}"),
        checkedHover: color("{color.accentHover}"),
        checkedPressed: color("{color.accentPressed}"),
        mark: color("contrast({checkbox.checked})"),
        gap: length("{control.gap}")
    },

    radio: {
        size: length("{icon.size.md}"),
        border: length("{border.thin}"),
        background: color("{color.surfaceSunken}"),
        borderColor: color("{color.borderControl}"),
        hoverBorder: color("{color.textFaint}"),
        pressed: color("{color.surfaceHover}"),
        checked: color("{color.accent}"),
        checkedHover: color("{color.accentHover}"),
        checkedPressed: color("{color.accentPressed}"),
        dot: length(6),
        gap: length("{control.gap}")
    },

    slider: {
        track: length(4),
        handle: length(14),
        radius: rounded("{slider.track}"),
        handleRadius: rounded("{slider.handle}"),
        trackColor: color("{color.borderStrong}"),
        fill: color("{color.accent}"),
        handleColor: color("{color.text}"),
        handleBorder: color("{color.background}")
    },

    // The colour picker (ColorPicker, ColorField): the shade area's
    // height, the hue strip's thickness, the swatch inside a closed colour
    // field, and the line around every swatch, which keeps a swatch whose
    // colour matches its ground in view. Its markers are the slider's
    // handle.
    colorPicker: {
        area: length(160),
        strip: length(12),
        chip: length(16),
        areaRadius: rounded("{colorPicker.area}"),
        stripRadius: rounded("{colorPicker.strip}"),
        chipRadius: rounded("{colorPicker.chip}"),
        swatchRadius: rounded("{size.control.md}"),
        outline: color("{color.borderControl}")
    },

    textField: {
        height: length("{size.control.md}"),
        radius: rounded("{textField.height}"),
        border: length("{border.thin}"),
        // Matches the left inset to the item role capitals' top and
        // bottom inset inside a medium field.
        paddingX: step(2.5),
        searchPadding: length(0),
        gap: length("{control.gap}"),
        // Halfway between the raised surface and the hover fill, near the
        // switcher's chosen segment (`segmented.selected`).
        background: color("mix({color.surfaceRaised}, {color.surfaceHover}, 0.5)"),
        borderColor: color("{color.borderRest}"),
        hover: color("{color.textFaint}"),
        focus: color("{color.focus}"),
        error: color("{color.danger}"),
        placeholder: color("{color.textFaint}"),
        icon: color("{color.textMuted}"),
        selection: color("{color.selection}"),
        selectedText: color("{color.text}")
    },

    // `paddingX` defaults to zero because a field's label is unboxed text
    // on its container's content edge; a theme may indent field rows by
    // moving it. `gap` stacks the label, the control and the hint;
    // `labelWidth` is the least room of an inline label and `labelGap` the
    // gap after it. The minimum decides when the row stacks, and the
    // maximum is the control column every boxed control of a page shares.
    field: {
        minWidth: step(32),
        maxWidth: step(60),
        inline: flag(false),
        paddingX: length(0),
        labelWidth: length("{row.labelWidth}"),
        labelGap: length("{row.gap}"),
        gap: length("{row.lineGap}")
    },

    spinner: {
        size: length("{icon.size.md}"),
        stroke: number("{icon.stroke}", 0.5, 4),
        color: color("{color.accent}"),
        track: color("{color.border}"),
        duration: duration(900)
    },

    // `fill` is the accent, the default for a bar that shows progress;
    // `neutral` fills a bar that measures a quantity at rest, such as
    // memory in use, in the muted ink with no hue, since a theme's accent
    // may be any hue and an accent fill can read as a warning.
    progress: {
        height: length("{space.xs}"),
        radius: rounded("{progress.height}"),
        track: color("{color.border}"),
        fill: color("{color.accent}"),
        neutral: color("{color.textMuted}"),
        indeterminateShare: share(0.3),
        duration: duration(1200)
    },

    // A row of level columns, in the progress colours.
    levelChart: {
        height: step(14),
        gap: length("{space.xs}")
    },

    // A fixed dark track keeps the complete fixed signal gradient legible
    // in both light and dark themes, including its mixed colours.
    inputMeter: {
        track: color("#202020"),
        low: color("#ffd600"),
        good: color("#00e676"),
        high: color("#ff3b30")
    },

    voiceOrb: {
        size: length(96),
        radius: share(0.28),
        gap: share(0.045),
        stroke: number("{icon.stroke}", 0.5, 4),
        arcStroke: number(0.75, 0.5, 4),
        amplitude: share(0.018),
        waveCount: number(3, 1, 4),
        arcSpan: number(2.4, 0.1, 6.28),
        arcOpacity: share(0.6),
        attack: duration(70),
        release: duration(250),
        period: duration(6000),
        tone: {
            accent: color("{palette.accent}"),
            info: color("{palette.info}"),
            success: color("{palette.success}"),
            warning: color("{palette.warning}"),
            danger: color("{palette.danger}"),
            muted: color("{color.textMuted}")
        }
    },

    badge: {
        radius: rounded("{badge.size.sm.height}"),
        size: {
            sm: { height: length(20), paddingX: length("{space.sm}") },
            md: { height: length("{size.control.sm}"), paddingX: length("{space.md}") }
        },
        gap: length("{space.xs}"),
        tone: {
            // A step above a raised surface, so a neutral chip keeps a
            // fill beside a toned one on every container; its text is the
            // muted text moved 0.1 toward black or white, which holds the
            // readability floor on that step in every catalog theme.
            neutral: { background: color("{color.surfaceHover}"), foreground: color("mix({color.textMuted}, contrast({palette.background}), 0.1)") },
            accent: tone("accent"),
            success: tone("success"),
            warning: tone("warning"),
            danger: tone("danger"),
            info: tone("info")
        },
        // The unread count (Badge's `unread` variant): each level's fill
        // and figures, `neutral` a count at rest, such as running agents,
        // in muted ink with no hue, since a theme's accent may be any hue
        // and an accent count can read as a warning or error count; and
        // `corner`, the count at a bar item's top-right:
        // a circle `height` across, a stacked line tall, with a `border`
        // ring in `borderColor`, the bar's background, parting it from the
        // glyph. At the shipped 24 px item the corner count is a 12 px
        // circle with a 1 px ring.
        unread: {
            letterSpacing: number(-1, -4, 4),
            tone: {
                neutral: { background: color("{color.textMuted}"), foreground: color("contrast({color.textMuted})") },
                normal: { background: color("{color.accent}"), foreground: color("{color.onAccent}") },
                warning: { background: color("{color.warning}"), foreground: color("{color.onWarning}") },
                danger: { background: color("{color.danger}"), foreground: color("{color.onDanger}") }
            },
            corner: {
                height: length("{bar.stacked.lineHeight}"),
                border: length("{border.thin}"),
                borderColor: color("{bar.background}")
            }
        }
    },

    // A key cap: `height` tall, `paddingX` a side of its label's optical
    // width, never narrower than it is tall. `foreground` is a hint's key
    // name; `valueForeground` a field's bound key, which is its value, in
    // body ink unless the cap's fill needs more contrast.
    // `capMargin` and `valueMargin` are the token contrast a
    // hint's 11 px key name and a field's 12 px value key are
    // solved to, here and in ThemeLogic.keyHintInk: room over the 4.5:1
    // drawn floor for each role's rendering loss. Hint key names need more
    // margin than larger value keys; the value margin must remain reachable
    // on a field's selection mark.
    kbd: {
        radius: rounded("{kbd.height}"),
        border: length(0),
        height: length("{badge.size.sm.height}"),
        paddingX: length("{space.sm}"),
        background: color("alpha(contrast({palette.background}), 0.08)"),
        borderColor: color("{color.borderStrong}"),
        foreground: color("reachMix(contrast(mix({color.surfaceRaised}, contrast({palette.background}), 0.08)), readable({color.textFaint}, {color.surfaceRaised}, contrast({color.surfaceRaised})), mix({color.surfaceRaised}, contrast({palette.background}), 0.08), {kbd.capMargin})"),
        valueForeground: color("reachMix(contrast(mix({color.surfaceRaised}, contrast({palette.background}), 0.08)), readable({color.text}, {color.surfaceRaised}, contrast({color.surfaceRaised})), mix({color.surfaceRaised}, contrast({palette.background}), 0.08), {kbd.valueMargin})"),
        wordMargin: number(5.2, 4.5, 21),
        capMargin: number(5.1, 4.5, 21),
        valueMargin: number(4.65, 4.5, 21),
        actionGap: length("{space.lg}")
    },

    // A folder path as a chip: `padding` inside on every side, on
    // `background`, `hoverBackground` under the pointer (owner, flyout v6,
    // VGS-2190).
    pathChip: {
        padding: length(3),
        background: color("alpha({palette.foreground}, 0.05)"),
        hoverBackground: color("alpha({palette.foreground}, 0.075)")
    },

    // A command or path shown to copy: its text on a sunken fill, a Copy
    // button at its right edge, and `confirm` the milliseconds the button
    // shows a check mark after a copy.
    codeLine: {
        radius: rounded("{size.control.md}"),
        border: length("{border.thin}"),
        padding: length("{space.md}"),
        gap: length("{control.gap}"),
        background: color("{color.surfaceSunken}"),
        borderColor: color("{color.borderSubtle}"),
        foreground: color("{color.text}"),
        confirm: number(1500, 0, 10000)
    },

    // People as round faces in a square box `size` wide. One person fills
    // the box. Two to four overlap, clockwise from the top left, each
    // `face` of the box across and ringed `ringWidth` in `ring`; past four,
    // three faces and a `chip` disc that counts the rest. A face without
    // an image shows initials, `initials` of its diameter, on its tint, or
    // on `tint` when it names none.
    avatarGroup: {
        size: length(40),
        face: share(0.6),
        ringWidth: length("{border.thick}"),
        ring: color("{color.surface}"),
        tint: color("{color.surfaceHover}"),
        chip: color("{color.surfaceRaised}"),
        foreground: color("{color.text}"),
        initials: share(0.42),
        weight: weight(600)
    },

    // The open tab's line is `indicator` thick. A closed tab's hover line,
    // where a row draws one, is `hoverIndicator` thick, thinner, so the
    // two read apart where they share a colour.
    tabs: {
        height: length("{size.control.md}"),
        paddingX: length("{control.paddingX}"),
        gap: length("{space.md}"),
        indicator: length("{border.thick}"),
        hoverIndicator: length("{border.thin}"),
        indicatorColor: color("{color.accent}"),
        foreground: color("{color.textMuted}"),
        hover: color("mix({color.textMuted}, {color.text}, 0.5)"),
        active: color("{color.text}"),
        border: color("{color.border}")
    },

    // `height` is a one-line row's; `twoLineHeight` a row with a
    // secondary line, whose two lines centre on the icon as one block. The
    // row the list's plate, `selected`, sits on, under the pointer or the
    // selection, and an active row draw both lines and their icon in
    // `selectedForeground`, which holds the readability floor on that plate
    // over every resting surface and over solid glass
    // (ThemeLogic.READABILITY_PAIRS, GLASS_PLATE_PAIRS): the accent badge's
    // text, moved toward black or white, whichever reads more on it, only
    // as far as it must to read 4.75:1 on the plate over the raised surface
    // lifted toward white by Glass.js's dark `solidLift`, 0.05; only a plate
    // of luminance 0.17 to 0.19, on which no text reads 4.75:1, refuses the
    // theme. The margin accounts for the judge's sampled regular-weight
    // ink rather than the plain colour ratio (ThemeLogic.drawnTextRatio).
    listItem: {
        height: length("{row.height}"),
        twoLineHeight: length("{row.twoLineHeight}"),
        paddingX: length("{row.paddingX}"),
        paddingY: length("{space.md}"),
        gap: length("{control.gap}"),
        iconGap: length("{space.lg}"),
        radius: rounded("{row.height}"),
        // The round ground under the icon of a row whose icon shows its
        // state (ListItem `iconState`), `size` across. The off ground is
        // the border's step from the background, since a surface step is
        // too faint to read as a disc.
        iconGround: {
            size: length(28),
            on: { background: color("{color.accent}"), foreground: color("{color.onAccent}") },
            off: { background: color("{color.border}"), foreground: color("{color.textMuted}") }
        },
        selected: color("{color.accentSubtle}"),
        selectedPressed: color("alpha({palette.accent}, 0.24)"),
        selectedForeground: color("contrastMix(contrast(mix(mix(alpha({color.surfaceRaised}, 1), #ffffff, 0.05), alpha({listItem.selected}, 1), 0.14)), {badge.tone.accent.foreground}, mix(mix(alpha({color.surfaceRaised}, 1), #ffffff, 0.05), alpha({listItem.selected}, 1), 0.14), 4.75)")
    },

    // A device's row: its battery turns `warning` at or below
    // `battery.warning` of a full charge and `danger` at or below
    // `battery.danger`, and its icon reads full from `battery.full`.
    deviceRow: {
        battery: {
            full: share(0.8),
            warning: share(0.2),
            danger: share(0.1)
        }
    },

    // A section heading's space to its first row: `paddingBottom` under a
    // title alone, `descriptionGap` under a description, each counting the
    // spacing of the Column the heading stands in; `gap` between the title
    // and the description.
    sectionHeader: {
        paddingBottom: length("{space.lg}"),
        descriptionGap: length("{space.xl}"),
        gap: length("{row.lineGap}")
    },

    // A navigation list's group headings, such as the System window's
    // sidebar: `headingSpace` above each heading from the rows above, and
    // `headingGap` under its title, apart from a page's `stack.heading` and
    // `sectionHeader`, so the page rhythm moves without moving the list.
    navList: {
        headingSpace: step(10.75),
        headingGap: length("{space.md}")
    },

    popover: {
        radius: rounded("{radius.side.list}"),
        padding: length("{inset.popover}"),
        gap: length("{space.xs}"),
        maxHeightShare: share(0.8),
        background: color("{color.surfaceRaised}"),
        border: color("{color.borderStrong}")
    },

    tooltip: {
        delay: number(500, 0, 5000),
        radius: rounded("{radius.side.list}"),
        padding: length("{space.md}"),
        gap: length("{space.xs}"),
        // A tooltip wraps its text past `maxWidth`, and never grows past its
        // output less `size.window.gutter` a side.
        maxWidth: length("{size.panel.sm}"),
        // A raised surface, as a popover, a menu and an OSD are.
        background: color("{color.surfaceRaised}"),
        border: color("{color.borderStrong}"),
        // The fill solid glass draws under a tooltip (Theme.glassSolid): the
        // raised surface lifted toward white by VGlass's dark lift, 0.05
        // (Glass.js glass.solidLift). The text below must read on it as
        // on `background`; the light lift of 0.1 only lightens a light
        // theme's fill under its dark text. ThemeLogic.readabilityShortfalls
        // judges the text on the lift VGlass draws, not on this copy.
        glass: color("mix({tooltip.background}, #ffffff, 0.05)"),
        // The title draws the theme's text where it reads 4.5:1 on that
        // fill, else black or white. A detail line draws the faint text,
        // else the muted text, else the title's colour, so solid glass
        // cannot leave either line below the readability floor.
        foreground: color("readable({color.text}, {tooltip.glass}, contrast({tooltip.glass}))"),
        detail: color("readable({color.textFaint}, {tooltip.glass}, readable({color.textMuted}, {tooltip.glass}, {tooltip.foreground}))")
    },

    // `maxHeight` is the height the entries take before the menu scrolls,
    // nine entries; `typeahead` the milliseconds the letters typed to jump
    // to an entry are kept. A menu is as wide as its widest entry, so an
    // entry's text ends a side padding from the border; `minWidth` is the
    // floor only a menu of one short word reaches.
    menu: {
        minWidth: length(80),
        maxHeight: length("mul({menu.item.height}, 9)"),
        typeahead: number(1000, 0, 5000),
        radius: rounded("{radius.side.list}"),
        gap: length("{space.xs}"),
        // A menu never grows wider than `maxWidth`, nor wider than its
        // output less `size.window.gutter` a side; a longer entry wraps.
        maxWidth: length("{size.panel.md}"),
        background: color("{color.surfaceRaised}"),
        border: color("{color.borderStrong}"),
        // The list stands `inset` inside the menu's edge on all four sides
        // (MenuList), so no entry's fill meets the border, and a `divider`
        // runs from border to border with `inset` above and below it.
        inset: length("{space.sm}"),
        divider: color("{divider.color}"),
        // An entry is a list row: at the row height the space above its
        // text's capitals matches its side padding. Its fill's corner runs
        // inside the menu's, `inset` from it. `icon` draws the check mark, a
        // glyph as tall as the text's capitals, so it follows the menuItem
        // size; `leadIcon` an entry's own leading icon; `chevron` the mark
        // that ends an entry opening a submenu, in faint ink.
        item: {
            height: length("{row.height}"),
            paddingX: length("{row.paddingX}"),
            gap: length("{control.gap}"),
            icon: length("mul({text.menuItem.size}, 0.8)"),
            leadIcon: length("{icon.size.md}"),
            radius: length("nested({menu.radius}, {menu.inset}, corner({radius.control}, {menu.item.height}))"),
            foreground: color("{color.text}"),
            shortcut: color("{color.textFaint}"),
            check: color("{color.accent}"),
            chevron: color("{color.textFaint}")
        }
    },

    select: {
        gap: length("{space.xs}")
    },

    // An on-screen display of one level, such as the volume: an icon
    // `icon` across, a bar `barWidth` long and a label, `gap` apart and
    // `padding` inside a card. The label column holds "100%" or the text,
    // whichever is wider, up to `labelMaxWidth`, where the text elides.
    // The card stands centred `margin` above the bottom of the room other
    // layers leave, and shows for `duration` milliseconds after the last
    // change, a count that motion does not scale.
    osd: {
        padding: length("{space.lg}"),
        gap: length("{space.lg}"),
        icon: length("{icon.size.xl}"),
        barWidth: length(144),
        labelMaxWidth: length(192),
        margin: step(16),
        duration: number(1200, 0, 60000),
        radius: rounded("{radius.side.list}"),
        background: color("{color.surfaceRaised}"),
        border: color("{color.borderStrong}")
    },

    // The bar a page shows while it holds an unsaved edit: its line and its
    // actions sit `gap` apart. After a save the line reads Saved in `saved`
    // for `duration` milliseconds, a count that motion does not scale.
    saveBar: {
        gap: length("{stack.inline}"),
        saved: color("{color.success}"),
        duration: number(1600, 0, 60000)
    },

    // Jarvis's reply card under the bar J shows for `duration`
    // milliseconds after its answer settles, a count that motion does not
    // scale, as `osd.duration`.
    replyCard: {
        duration: number(6000, 0, 60000)
    },

    // A message row keeps its avatar and text `paddingX` in from each side
    // and `paddingY` from its top and bottom, marked or not, so its mark
    // moves nothing and clears every edge. A marked row, such as the
    // answer a console opens at, stands on `mark` for `markHold`
    // milliseconds, a count that motion does not scale, then fades.
    messageRow: {
        paddingX: length("{stack.inline}"),
        paddingY: length("{stack.inline}"),
        // The least room a person's own turn leaves at its start, so its
        // fill never spans the row and reads as the other side's text.
        turnLead: step(20),
        mark: color("{listItem.selected}"),
        markHold: number(2000, 0, 60000)
    },

    // A confirmation card: `gap` separates its title, message, content and
    // row of actions, `actionGap` the actions; `titleRole` and `bodyRole`
    // name the roles of `text` its title and message draw in. `margin` is
    // the gap between the surface a host centres the card in and the edges
    // of the area other layers leave free. The card shows over the scrim:
    // its border is an input's boundary, 3:1 on every dimmed surface.
    dialog: {
        width: length("{size.panel.md}"),
        margin: length("{space.lg}"),
        padding: length("{inset.dialog}"),
        gap: length("{stack.group}"),
        actionGap: length("{stack.inline}"),
        maxHeightShare: share(0.8),
        radius: rounded("{radius.side.window}"),
        background: color("{color.surfaceRaised}"),
        border: color("{color.borderControl}"),
        titleRole: textRole("h3"),
        bodyRole: textRole("body")
    },

    // A card whose content is clipped to a parallelogram, its top edge
    // `skew` pixels right of its bottom edge. Its outline is `borderWidth`
    // of `border`, `hoverBorder` under the pointer, or `selectedBorderWidth`
    // of `selectedBorder` while selected, and `dim` washes the content of a
    // dimmed card, `hoverDim` under the pointer.
    angledCard: {
        skew: length(28),
        border: color("{color.borderStrong}"),
        hoverBorder: color("{color.textMuted}"),
        borderWidth: length("{border.thin}"),
        selectedBorder: color("{color.accent}"),
        selectedBorderWidth: length(3),
        dim: color("alpha({palette.background}, 0.42)"),
        hoverDim: color("alpha({palette.background}, 0.21)")
    },

    // A rail of angled cards: one expanded card between slices that
    // overlap each other by `overlap`, every length multiplied by one unit.
    // The unit is the carousel's width over the reference rail, the
    // expanded card plus `referenceSteps` slice steps plus
    // `referenceMargin` a side, or its height over the expanded card's
    // height, whichever is smaller, held between `minScale` and
    // `maxScale`; the two ranges meet at 1, so the clamp never inverts.
    // Cards within `band` slices past the ones shown stay built. The
    // selected card and its neighbours decode at their drawn size in
    // device pixels, the longer side no more than `decodeCap`, and the
    // rail moves over `duration`. The card is 768 by 476, on the 4 px grid
    // at a 1.61 ratio; the slices overlap by the card's lean, so neighbours
    // meet on one edge. A wallpaper slice that offers a download or an
    // update names it up the slice's slanted axis, starting
    // `sliceName.inset` along that axis from its bottom edge. Text beside
    // the rail, the browser's tabs
    // included, sits on the scrim over any wallpaper, not on a resting
    // surface, and a black wallpaper leaves the darkest backdrop,
    // `backdrop`: the scrim's colour moved toward black by one minus its
    // 0.6 opacity, made opaque. A chosen word or an open tab draws
    // `hintActive`, the white or black that contrasts more with that
    // backdrop, 4.58:1 or more on any colour; other text draws `hint`,
    // that colour moved 0.06 toward the theme's text. A failure line beside
    // the rail rests on
    // `failurePlate`, the theme's surface drawn solid, not on the scrim, so
    // no wallpaper reaches it. Its words and its leading danger mark draw
    // `hintDanger`: the theme's danger where it reads 4.5:1 on the plate,
    // and the theme's text colour where it does not. The search line, the empty
    // rail's line and the scope words sit on the scrim with the tabs, by
    // the owner's choice (Slack 1792263064), though no one colour reads
    // 4.5:1 there over both a white and a black wallpaper. The scope
    // line's Apply to: label and its slash draw `hint` at
    // `scopeLabelOpacity`, and its words at `scopeOpacity`. The open tab's
    // indicator draws `tabIndicator`: the theme's accent where it reads
    // 3:1 on that backdrop, and `hintActive` where it does not.
    carousel: {
        expandedWidth: length(768),
        expandedHeight: length(476),
        sliceWidth: length(108),
        sliceHeight: length(432),
        overlap: length("{angledCard.skew}"),
        referenceSteps: number(13, 0, 64),
        referenceMargin: length(20),
        minScale: number(0.35, 0.1, 1),
        maxScale: number(2, 1, 4),
        band: number(2, 0, 16),
        decodeCap: length(2048),
        duration: duration("{motion.duration.normal}"),
        hint: color("mix({carousel.hintActive}, {color.text}, 0.06)"),
        backdrop: color("alpha(mix({color.scrim}, #000000, 0.4), 1)"),
        hintActive: color("contrast({carousel.backdrop})"),
        failurePlate: color("alpha({color.surface}, 1)"),
        hintDanger: color("readable({color.danger}, {carousel.failurePlate}, {color.text})"),
        tabIndicator: color("discernible({color.accent}, {carousel.backdrop}, {carousel.hintActive})"),
        scopeLabelOpacity: share(0.5),
        scopeOpacity: share(0.75),
        sliceName: {
            inset: length("{space.xxl}")
        }
    },

    // The embedded bar: `barWidth` thick, `barInset` from the area's edge,
    // inside a `gutter` the content leaves free while it overflows; a thumb
    // never shorter than `minThumb`. It shows while hovered or scrolling
    // and fades to `idleOpacity` `fadeDelay` milliseconds after, over
    // `fade`. The content fades out across a `fadeHeight` band at each
    // edge where it is clipped, shallow enough that the first visible list
    // row's title, about 29 px below that edge, keeps the readability floor.
    scrollArea: {
        barWidth: length("{space.xs}"),
        barInset: length("{space.xxs}"),
        gutter: length("mul({space.xs}, 2)"),
        minThumb: length("{size.control.sm}"),
        barRadius: rounded("{scrollArea.barWidth}"),
        bar: color("{color.borderStrong}"),
        barHover: color("{color.textFaint}"),
        idleOpacity: share(0),
        fadeDelay: number(800, 0, 5000),
        fade: duration("{motion.duration.slow}"),
        fadeHeight: length("{space.xxxl}")
    },

    // A title that opens a menu of choices: its text over an underline
    // `underlineGap` below it, and a caret `gap` after it.
    titleButton: {
        gap: length("{space.xs}"),
        underline: length("{border.thin}"),
        underlineGap: length("{space.xxs}"),
        foreground: color("{color.textHeading}"),
        hover: color("{color.accent}"),
        underlineColor: color("{color.borderStrong}"),
        caret: color("{color.textMuted}")
    },

    // The action of a key/value row (RowAction): its text drawn as a link,
    // over an underline `underline` thick on hover and none at rest, at
    // least `underlineGap` under the text's baseline and one clear row under
    // its descenders (Inset.underlineTop). Each tone holds the
    // text and underline colour at rest, on hover and pressed. Actions side
    // by side in one row (RowActions) stand `gap` apart, one step of the
    // space scale above `stack.inline`, so each reads as its own link. A
    // danger action leads with an `icon` sized mark `iconGap` before its
    // text, so it reads apart from an accent action by more than colour.
    rowAction: {
        underline: length("{border.thin}"),
        underlineGap: length("{space.xxs}"),
        gap: length("{space.lg}"),
        icon: length("{icon.size.sm}"),
        iconGap: length("{space.xs}"),
        tone: {
            accent: {
                foreground: color("{color.accent}"),
                hover: color("{color.accentHover}"),
                pressed: color("{color.accentPressed}")
            },
            danger: {
                foreground: color("{color.danger}"),
                hover: color("mix({color.danger}, {palette.foreground}, 0.18)"),
                pressed: color("mix({color.danger}, {palette.background}, 0.18)")
            }
        }
    },

    bar: {
        height: length(28),
        background: color("{color.background}"),
        foreground: color("{color.text}"),
        active: color("{color.accent}"),
        onActive: color("contrast({bar.active})"),
        gap: length("{space.md}"),
        padding: length("{space.lg}"),
        // One item of the bar, a workspace pill or a widget's BarItem: its
        // height, its horizontal padding, the gap between items of one
        // widget, its icon's size, the gap between that icon and its text,
        // its corner, and its fill under a press. Hover draws no fill.
        item: {
            height: length("{size.control.sm}"),
            paddingX: length("{space.md}"),
            icon: length("{icon.size.md}"),
            gap: length("{space.xs}"),
            iconGap: length("{control.gap}"),
            radius: rounded("{bar.item.height}"),
            pressed: color("{color.border}"),
            // The separator between paired readings: the bar text at a
            // quarter strength, never a state colour.
            separator: color("mix({bar.foreground}, {bar.background}, 0.75)")
        },
        // Two readings of one item stacked on two short lines, the Stacked
        // layout: the bar text at `size` on lines `lineHeight` tall, a
        // line tighter than the font's own. Both follow the item's height,
        // and a line is just under half of it, so the two lines fit the
        // item at every height once the judge rounds each to a pixel. At
        // the shipped 24 px item that is 10 px text on 12 px lines. Each
        // line draws its own `icon` at the text size with a 1 px
        // `iconStroke`, a lighter line than the bar icon's to suit the
        // smaller glyph.
        stacked: {
            size: length("mul({bar.item.height}, 0.4)"),
            lineHeight: length("mul({bar.item.height}, 0.48)"),
            icon: length("{bar.stacked.size}"),
            iconStroke: number(1, 0.5, 4)
        },
        // A gap or a separator the user adds from the bar's menu: the gap's
        // empty width, the room either side of the separator's line, and
        // the line's height and colour. The separator is shorter and fainter
        // than the bar's icons so it divides without reading as a widget.
        spacer: {
            gap: length(15),
            inset: length(5),
            height: length(12),
            line: color("alpha({bar.foreground}, 0.2)")
        },
        // The < and > buttons of a zone whose widgets do not fit: each a
        // bar item on `backdrop`, beside a fade `fade` wide from
        // `backdrop` to `clear` over the clipped widgets. A dragged widget
        // held at a button scrolls the zone one widget every `hold`
        // milliseconds, a count that motion does not scale.
        scroll: {
            fade: length("{space.lg}"),
            backdrop: color("{bar.background}"),
            clear: color("alpha({bar.background}, 0)"),
            hold: number(400, 0, 5000)
        }
    }
};
