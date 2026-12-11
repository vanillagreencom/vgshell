.pragma library

// This plugin owns its layout and colours; ThemeLogic.acceptAppearance
// judges the table named by the manifest's appearance declaration.
// Only palette.accent, motion.scale and font.family.sans reach this table
// from the theme. The cards are the shared glass (qs.Ui GlassSurface, the
// Glass page's Notifications row), whose style picks the overrides, LIGHT
// for Light and CLEAR for Clear, without replacing the layout, and hands
// the glass inputs `glass.ground` and `glass.base`.
// The user's card shape reaches it as `shape.round` (ThemeLogic.SHAPE_INPUT).

function color(value) { return { type: "color", value: value }; }
function length(value) { return { type: "length", value: value }; }
function duration(value) { return { type: "duration", value: value }; }
function family(value) { return { type: "family", value: value }; }
function weight(value) { return { type: "weight", value: value }; }
function number(value, min, max) { return { type: "number", value: value, min: min, max: max }; }
function share(value) { return number(value, 0, 1); }
function offset(value) { return number(value, -512, 512); }
// A wait that is not an animation, in milliseconds, so motion.scale leaves it.
function wait(value) { return number(value, 0, 10000); }
// One cubic bezier's two control points, as Easing.BezierSpline reads them.
function curve(x1, y1, x2, y2) { return { x1: share(x1), y1: share(y1), x2: share(x2), y2: share(y2) }; }
function ink(alpha) { return color("alpha({text.foreground}, " + alpha + ")"); }

// The visible gap between a notification and each screen edge its
// placement puts it at, the same at the top, the bottom and the sides: the
// stack's edge gap plus the gap a card keeps beside it. The banners
// (Stack.qml) and the inbox (Panel.qml) stand their cards this far in.
function edgeGap(look) { return look.stack.edge + look.card.gap; }

// How far a card column's box (CardScroll) stands from a screen edge so
// its nearest card stands edgeGap from it: at a side, less the shadow room
// the box keeps beside its cards (stack.pad); at the foot, less the gap
// the last card keeps under it and the scroll tail. Negative where that
// room hangs past the edge. The banners (Stack.qml) and the inbox
// (Panel.qml) place their boxes by it.
function cardInsets(look) {
    var gap = edgeGap(look);
    return { side: gap - look.stack.pad, bottom: gap - look.card.gap - look.stack.tail };
}

var TOKENS = {
    // The theme's accent replaces this default. It colours a notice's page
    // link.
    palette: {
        accent: color("#ff5a36")
    },

    motion: {
        scale: number(1, 0, 4),
        duration: {
            short2: duration(100),
            short3: duration(150),
            short4: duration(200),
            medium1: duration(250),
            medium2: duration(300),
            medium3: duration(350),
            medium4: duration(400),
            long2: duration(500),
            stagger: duration(18)
        },
        curve: {
            standard: curve(0.2, 0, 0, 1),
            standardDecel: curve(0, 0, 0, 1),
            emphasizedDecel: curve(0.05, 0.7, 0.1, 1),
            emphasizedAccel: curve(0.3, 0, 0.8, 0.15)
        },
        // How many rows of a panel cascade carry their own delay, and the
        // wait after the last row fades before the rows go.
        staggerRows: number(10, 0, 64),
        settle: wait(40),
        // How long a toast shows its no-action caption, and the act
        // shortcut's caption-only refusal toast shows.
        noActionHold: wait(1600)
    },

    // The interface font replaces this default, the shipped theme's own
    // (shell/Commons/Tokens.js). Every text of the plugin draws in it.
    font: {
        family: { sans: family("Inter Variable") }
    },

    text: {
        foreground: color("#e8e8e8"),
        // A 1 px shadow under a title lifts light ink off dark glass: the
        // header's, and the summary's, which the card draws a shade
        // lighter. `lift` is black where black reads on the ink, so a light
        // ink, and clear where the ink is dark, where a shadow would draw a
        // second dark edge under every glyph.
        lift: color("readable(#000000, {text.foreground}, alpha(#000000, 0))"),
        shadow: color("mix(alpha(#000000, 0), {text.lift}, 0.45)"),
        summaryShadow: color("mix(alpha(#000000, 0), {text.lift}, 0.4)"),
        title: { size: length(14), weight: weight(700), letterSpacing: offset(0), lineHeight: number(1, 0.8, 3) },
        // The subtitle is the inbox header's count and the label a
        // control's text, chrome at the 12 px floor
        // (shell/Commons/Tokens.js).
        subtitle: { size: length(12), color: color("{text.body.color}") },
        // Keep body text at the shell's reading floor (shell/Commons/Tokens.js).
        // Alpha belongs to the text colour so inline images stay at full strength.
        // scripts/test-notifications-logic.js checks both text roles.
        body: { size: length(13), color: color("alpha({text.foreground}, 0.8)") },
        // A notice's page link in its body, underlined: the theme's accent
        // where it reads at 4.5:1 on the card over any wallpaper, else the
        // accent mixed halfway to the foreground where that reads, else the
        // foreground. scripts/check-theme-contrast.js holds it to 4.5:1 in
        // every shipped and catalogued theme.
        link: color("readable({palette.accent}, {card.nearInk}, readable(mix({palette.accent}, {text.foreground}, 0.5), {card.nearInk}, {text.foreground}))"),
        label: { size: length(12), weight: weight(500), opacity: share(0.7) }
    },

    orb: {
        shadeStop: share(0.45),
        shade: color("alpha(#000000, 0.35)"),
        clear: color("alpha(#000000, 0)"),
        spot: color("alpha(#ffffff, 0.42)"),
        spotEnd: color("alpha(#ffffff, 0)"),
        spotX: share(0.3),
        spotY: share(0.42),
        spotWidth: share(0.46),
        spotHeight: share(0.3),
        spotAngle: offset(-18)
    },

    // 1 while the user's card shape is Rounded, 0 under Square.
    shape: {
        round: share(1)
    },

    radius: {
        // Larger than any side, so a corner rounds to a pill or a circle.
        full: length(4096),
        // The corner of every part drawn from the card's shape: the card,
        // the list header, the action buttons and the scroll bar. A face,
        // a mark and the toast dot keep `full`.
        card: length("mul({radius.full}, {shape.round})"),
        clearance: length(4)
    },

    stack: {
        // The stack's gap from each screen edge its position places it at,
        // which with card.gap is the visible gap to the nearest card
        // (Stack.qml), the room left for the cards' side shadows, the
        // scroll room after the last card, and the least room a scrolling
        // stack leaves at the screen edge across from its own. The screen
        // edges are those of the space other layers do not reserve.
        edge: length(5),
        pad: length(40),
        tail: length(24),
        // The mask band reserves no layout space.
        fadeHeight: length(96),
        headerFadeHeight: length(48),
        fadeCurve: curve(0.4, 0, 0.6, 1),
        far: length(12)
    },

    // What the shared glass hands the look (ThemeLogic.GLASS_INPUTS): the
    // card over the backdrop nearest its text's ink, which text that reads
    // at 4.5:1 on reads so over any backdrop, and the card's body colour,
    // which the faces mix into. The defaults are the Dark style's.
    glass: {
        ground: color("#404040"),
        base: color("#101010")
    },

    card: {
        nearInk: color("{glass.ground}"),
        width: length(420),
        gap: length(8),
        dot: length(34),
        drop: length(14),
        squashWide: share(0.16),
        squashFlat: share(0.14),
        lift: length(2),
        // Equal clearance to drawn content on every side. A pill at the
        // maxHeight below needs 13.8 here to contain the media square
        // (r * (1 - 1 / sqrt(2))); 14 keeps the existing safe bound.
        pad: length(14),
        // Keep CardScroll's safe text column and the pill's clearance
        // bound. bodyLines separately caps the message, so a shorter
        // title/message does not have to fill this height.
        maxHeight: length(94),
        gapIcon: length(12),
        glyphStroke: length(2),
        // Under the summary.
        lineGap: length(1),
        // Every card cuts its title at one line and its body at two.
        summaryLines: number(1, 1, 1),
        bodyLines: number(2, 2, 2),
        exitScale: share(0.3)
    },

    panel: {
        rowCap: number(6, 1, 20)
    },

    // The slot a card's image, people or application icon sits in, square
    // and `size` wide on every card, one line or more, so every card with
    // media starts its text at the same x, `card.pad + size + card.gapIcon`
    // in, and a one-line card is as tall as a card of a summary and one
    // body line. An image is cropped to the square with corners of
    // `radius`; an application icon and a hinted Lucide icon are both drawn
    // `icon` wide, centred in it, so a symbol matches an application icon;
    // people fill it as faces.
    media: {
        size: length(40), icon: length(40), radius: length("mul(8, {shape.round})"),
        avatar: { size: length(36), icon: length(28), fill: color("{face.chip}") },
        outcome: {
            size: length(20), icon: length(12), ringWidth: length(2),
            // Filled marks take contrasting ink even in LIGHT, where the
            // ordinary success and danger glyphs draw in dark tones.
            ink: {
                success: color("contrast({tone.success})"),
                warning: color("contrast({tone.warning})"),
                danger: color("contrast({tone.danger})"),
                info: color("contrast({tone.info})")
            }
        }
    },

    face: {
        share: share(0.6),
        ring: color("{glass.base}"),
        ringWidth: length(2),
        // Every face is opaque, so a face over another cuts it out rather
        // than showing it through. A person's face takes one tint, picked
        // by NotificationLogic.faceTint from the name; the chip is neutral.
        // Each is mixed into the glass, so light mode lightens it and the
        // foreground stays readable on it.
        chip: color("mix({glass.base}, {text.foreground}, 0.26)"),
        tint: {
            coral: color("mix({glass.base}, #e8715a, 0.6)"),
            amber: color("mix({glass.base}, #e0a23a, 0.6)"),
            green: color("mix({glass.base}, #5fb36b, 0.6)"),
            blue: color("mix({glass.base}, #4aa3c7, 0.6)"),
            indigo: color("mix({glass.base}, #7a7ee0, 0.6)"),
            magenta: color("mix({glass.base}, #c46fb4, 0.6)"),
            teal: color("mix({glass.base}, #3fb8a6, 0.6)"),
            rose: color("mix({glass.base}, #e06a8c, 0.6)")
        },
        initials: share(0.42),
        initialsWeight: weight(600)
    },

    // The colour of a hinted icon per x-vgs-tone, one per design-system
    // status tone and each the default theme's `palette` value of the same
    // name, danger lifted for the dark card over a light wallpaper; LIGHT
    // darkens them for the pale glass. scripts/test-notifications-logic.js
    // holds each to 3:1 on the card over any wallpaper.
    tone: {
        success: color("#b4c96f"),
        warning: color("#ffb000"),
        danger: color("mix(#f43f5e, #ffffff, 0.15)"),
        info: color("#74a7f7")
    },

    badge: {
        size: length(16),
        radius: length(4),
        gap: length(6),
        // Under the icon, which covers it.
        fill: ink(0)
    },

    // Full-label actions overlay the unchanged text column at the right.
    tray: {
        spacing: length(6),
        slide: length(8),
        // Two pill side paddings let text fade out before the first label.
        fadeWidth: length(24),
        // Leave the lines behind the button labels barely visible, so every
        // label reads over them; the other lines keep their ink.
        fadeAlpha: share(0.18),
        // Only alpha reaches the text's mask; this ink paints no plate.
        fadeInk: color("{text.foreground}")
    },

    pill: {
        padX: length(12),
        height: length(28),
        pressed: ink(0.16),
        hover: ink(0.11),
        emphasized: ink(0.07),
        rest: ink(0.045),
        border: ink(0.1),
        borderRest: ink(0.06),
        borderWidth: length(1),
        pressScale: share(0.95),
        idle: share(0.8)
    },

    header: {
        width: length(420),
        height: length(48),
        gap: length(4),
        drop: length(10),
        lineGap: length(1),
        titleGap: length(6),
        controlsInset: length(10),
        controlsGap: length(8),
        iconGap: length(4),
        // The icon buttons draw no fill, so their opaque ink is judged on
        // the same glass ground as the header text.
        icon: {
            rest: color("#b8b8b8"),
            active: color("{text.foreground}"),
            warning: color("readable({tone.warning}, {glass.ground}, readable(mix({tone.warning}, {text.foreground}, 0.5), {glass.ground}, {text.foreground}))"),
            history: color("{text.link}")
        }
    },

    scrollbar: {
        width: length(12),
        gap: length(4),
        minHeight: length(24),
        thin: length(3),
        wide: length(6),
        idle: share(0.14),
        moving: share(0.35),
        active: share(0.45)
    },

    // The glass's edge light on a card: while a toast is a dot its lights
    // whirl and glow brighter, and a hover brightens them: extra orbits per
    // second, and the boosts.
    edge: {
        spin: number(2.4, 0, 16),
        orbBoost: number(0.9, 0, 8),
        hoverBoost: number(0.45, 0, 8)
    }
};

var LIGHT = {
    text: {
        foreground: "#2a2a2a"
    },
    header: { icon: { rest: "#424242" } },
    // Each dark tone darkened along its own hue, not mixed toward the grey
    // foreground, which drains the hue at icon size; success turns from the
    // dark tone's yellow-green to a green so it does not read olive.
    tone: {
        success: "#457a14",
        warning: "#936500",
        danger: "#c42a44",
        info: "#2f6bc8"
    }
};

// Clear: white ink over the faint glass, judged on its ground, the
// compositor's shading over a white window, where only full white holds
// 4.5:1, and over a saturated magenta one, where no accent does, so the
// message draws whole, size carries the hierarchy and a page link is told
// by its underline; each tone lightened along its own hue to hold 3:1.
var CLEAR = {
    text: {
        foreground: "#ffffff",
        body: { color: "{text.foreground}" },
        link: "{text.foreground}"
    },
    header: { icon: { rest: "{text.foreground}", warning: "{text.foreground}" } },
    tone: {
        success: "#e2f2b0",
        warning: "#ffe0a0",
        danger: "#ffc6cf",
        info: "#d2e2ff"
    }
};
