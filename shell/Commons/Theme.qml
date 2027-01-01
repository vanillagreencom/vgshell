pragma Singleton
import QtQuick
import Quickshell
import "Tokens.js" as Tokens
import "ThemeLogic.js" as ThemeLogic
import "Glass.js" as Glass
import "Inset.js" as Inset

// The design tokens as QML values: one read-only group per top-level group
// of Tokens.js, so a file reads `Theme.color.accent` or `Theme.text.body`.
// Every group is a deep-frozen object of primitives, so a write from any
// file changes nothing: a colour is the string `#aarrggbb` a colour
// property takes, never a colour value, whose channels a frozen object
// cannot protect. A theme change replaces the groups whose values it
// changes and rebuilds no component: a binding on such a group
// re-evaluates, and a group whose values stay keeps its object, so no
// binding on it runs. A handler that needs every group from one theme runs
// on `revisionChanged`, which fires after the last group holds the new
// values, also when no group changed. `documentRevision` rises after it,
// and only for another theme document: a handler that reads what a theme
// package or an apply changed runs on it, so an edit of the user's
// Appearance values does not start it. The bundled fonts load here, so
// their families are available before any component asks for them; a
// family a theme names that Qt does not list is logged once and drawn with
// the bundled family the token's default names.
Singleton {
    id: root

    readonly property string name: source.name
    readonly property int revision: source.revision
    readonly property int documentRevision: source.documentRevision
    // The theme file's state as ThemeSource last read it: `pending`, then
    // `loaded`, `absent`, `refused` or `unreadable`. A refused edit moves it
    // without a new revision.
    readonly property string fileState: source.state
    // The user's Appearance values, shell.json `appearance` as JSON text,
    // "" for none. Config alone binds it; scripts/check-plugin-boundary.py
    // refuses a plugin that names it.
    property string appearanceInput: ""
    // Where each Appearance value comes from, frozen: { values, theme,
    // sources, hyprland } (ThemeLogic.withAppearance). The groups below
    // already hold the resolved values.
    readonly property var appearanceState: source.appearance
    // One key for all theme inputs to a look. A theme switch can change
    // several of these at once, and unrelated Appearance edits leave the
    // key unchanged even though they publish a new source.values object.
    readonly property string lookInputKey: ThemeLogic.appearanceInputKey(source.values)
    readonly property var lookInputs: JSON.parse(lookInputKey)
    readonly property string cardShape: appearanceState.values.cardShape === "square" ? "square" : "rounded"
    // The user's glass choices have their own lifetime. Theme publication
    // also replaces appearanceState, without changing these values.
    readonly property string savedGlassStyle: appearanceState.values.glassStyle ?? "auto"
    readonly property string glassChoiceKey: JSON.stringify({
        glassEnabled: appearanceState.values.glassEnabled,
        glassSurfaces: appearanceState.values.glassSurfaces
    })
    // Whether the compositor's layer glass is loaded and ready, which Clear
    // needs (ThemeLogic.glassFor). The core's Hyprland state alone binds the
    // input.
    property bool layerGlassInput: false
    readonly property bool layerGlassReady: layerGlassInput
    // The style glass draws in: Light, Dark or Clear, Auto being the
    // theme's mode (ThemeLogic.glassStyle).
    readonly property string glassStyle: glassLooks.selected.style
    // Keep the Glass page's model stable while the choices change.
    readonly property var glassSurfaceRows: ThemeLogic.glassSurfaceRows()
    function glassSurfaceChoice(surface) {
        return ThemeLogic.glassSurfaceChoice(appearanceState.values, surface);
    }
    // Glass, the one shared glass material (Glass.js), in glassStyle,
    // resolved as a plugin's own look is. GlassSurface of qs.Ui draws it on
    // a styled surface, and `themeGlass` on any other.
    readonly property var glass: glassLooks.selected.converted
    // Glass in the theme's own mode, which windows and every surface that
    // draws the theme's own text draw: their text follows the theme, never
    // the Glass page's style (ThemeLogic.GLASS_SURFACES `styled`).
    readonly property var themeGlass: themeGlassLook.material.converted

    readonly property var themeGlassLook: {
        const inputs = lookInputs;
        const mode = ThemeLogic.valueAt(inputs, ThemeLogic.SCHEME_MODE);
        return { inputs: inputs, mode: mode, material: glassMaterial(inputs, ThemeLogic.glassStyle({}, mode)) };
    }
    // Keep the material and the theme inputs that built it together, so a
    // plugin look on glass cannot rebuild with one from an older theme.
    readonly property var glassLooks: {
        const themed = themeGlassLook;
        const style = ThemeLogic.glassStyle({ glassStyle: savedGlassStyle }, themed.mode);
        return { themed: themed, selected: style === themed.material.style ? themed.material : glassMaterial(themed.inputs, style) };
    }

    // The pass draws the converted material. A plugin look takes its raw
    // ground and body from the same resolved material (GLASS_INPUTS).
    function glassMaterial(inputs, style) {
        const accepted = ThemeLogic.acceptAppearance(Glass.TOKENS, Glass.LIGHT, inputs, { style: style, clear: Glass.CLEAR });
        if (!accepted.ok)
            console.error("glass: refused: " + ThemeLogic.refusalLine(accepted).replace(/^theme: refused: /, ""));
        const values = accepted.ok ? accepted.values : null;
        return { style: style, values: values, converted: converted(Glass.TOKENS, values) };
    }

    // Whether and how glass draws on SURFACE, a Glass page id or "controls",
    // in a window that is MATERIAL or not (ThemeLogic.glassFor): { on,
    // style, drawable }.
    function glassFor(surface, material) {
        return ThemeLogic.glassFor(appearanceState.values, surface, { mode: scheme.mode, layerGlass: layerGlassReady, material: material === true });
    }

    // What a glass surface whose fill is the colour `fill` draws while
    // solid: that fill made opaque and lifted toward white by the
    // `glass.solidLift` of MATERIAL, a converted Glass.js table, the theme
    // mode's unless named (ThemeLogic.liftedOpaque).
    function glassSolid(fill, material) {
        return toColor(ThemeLogic.formatColor(ThemeLogic.liftedOpaque(fill, (material === undefined ? themeGlass : material).glass.solidLift)));
    }

    // COLOR, a colour or a colour string, at the disabled opacity: what a
    // locked control's part draws (DisabledReason), so a focus ring the
    // part holds keeps its own full strength.
    function faded(color) {
        const c = typeof color === "string" ? Qt.color(color) : color;
        return toColor(ThemeLogic.formatColor({ r: c.r, g: c.g, b: c.b, a: c.a * opacity.disabled }));
    }

    readonly property var scheme: published.scheme
    readonly property var palette: published.palette
    readonly property var color: published.color
    readonly property var space: published.space
    readonly property var radius: published.radius
    readonly property var border: published.border
    readonly property var opacity: published.opacity
    readonly property var motion: published.motion
    readonly property var hyprland: published.hyprland
    readonly property var size: published.size
    readonly property var icon: published.icon
    readonly property var font: published.font
    readonly property var text: published.text
    readonly property var screensaver: published.screensaver
    readonly property var control: published.control
    readonly property var row: published.row
    readonly property var inset: published.inset
    readonly property var settingsPage: published.settingsPage
    // The strip moves up by tabShift and gives that room to the page below.
    function pluginTabGap() { return stack.section + settingsPage.tabShift; }
    readonly property var stack: published.stack
    readonly property var surface: published.surface
    readonly property var divider: published.divider
    readonly property var groupList: published.groupList
    readonly property var card: published.card
    readonly property var callout: published.callout
    readonly property var focusRing: published.focusRing
    readonly property var button: published.button
    readonly property var segmented: published.segmented
    readonly property var tileGroup: published.tileGroup
    readonly property var toggle: published.toggle
    readonly property var checkbox: published.checkbox
    readonly property var radio: published.radio
    readonly property var slider: published.slider
    readonly property var colorPicker: published.colorPicker
    readonly property var textField: published.textField
    readonly property var field: published.field
    readonly property var spinner: published.spinner
    readonly property var progress: published.progress
    readonly property var levelChart: published.levelChart
    readonly property var inputMeter: published.inputMeter
    readonly property var voiceOrb: published.voiceOrb
    readonly property var badge: published.badge
    readonly property var kbd: published.kbd
    readonly property var codeLine: published.codeLine
    readonly property var pathChip: published.pathChip
    readonly property var avatarGroup: published.avatarGroup
    readonly property var qrMatrix: published.qrMatrix
    readonly property var tabs: published.tabs
    readonly property var listItem: published.listItem
    readonly property var deviceRow: published.deviceRow
    readonly property var sectionHeader: published.sectionHeader
    readonly property var navList: published.navList
    readonly property var scrollArea: published.scrollArea
    readonly property var titleButton: published.titleButton
    readonly property var rowAction: published.rowAction
    readonly property var popover: published.popover
    readonly property var tooltip: published.tooltip
    readonly property var menu: published.menu
    readonly property var select: published.select
    readonly property var osd: published.osd
    readonly property var saveBar: published.saveBar
    readonly property var replyCard: published.replyCard
    readonly property var messageRow: published.messageRow
    readonly property var dialog: published.dialog
    readonly property var angledCard: published.angledCard
    readonly property var carousel: published.carousel
    readonly property var bar: published.bar

    // The accepted values converted once, as one frozen tree. It follows
    // the fonts too, so a family judged before a bundled font was ready is
    // judged again.
    readonly property var convertedValues: convert(source.values, [mono, sans].filter(font => font.status === FontLoader.Ready).map(font => font.name))
    readonly property real bodyLineBox: Math.max(Math.round(convertedValues.text.body.size * convertedValues.text.body.lineHeight), Math.ceil(bodyMetrics.height))
    // A group property whose binding answers the object it holds emits no
    // change signal, and no binding on it runs (a run under qmltestrunner,
    // Qt 6.11.2).
    readonly property var published: identity.keep(convertBodyLines(Tokens.TOKENS, convertedValues))

    // A resolved colour is `#rrggbbaa`; Qt reads eight digits with alpha
    // first, so the alpha moves to the front here and nowhere else.
    // A control's side padding under a rounded corner: `pad`, or more
    // until its content clears the drawn corner by `inset.cornerStep`
    // (Inset.controlPadding).
    function controlPadding(pad, radius, height, contentHeight) {
        return Inset.controlPadding(pad, radius, height, contentHeight, inset.cornerStep);
    }

    // The nearest Pane sets the heading role, including for a panel inside a window.
    function sectionTitleRole(item) {
        for (let parent = item.parent; parent !== null; parent = parent.parent)
            if (parent.windowLayout !== undefined) return parent.windowLayout ? "eyebrow" : "h3";
        return "h3";
    }

    // The corner a menu or select entry's highlight draws: `menu.item.radius`
    // up to a one-line entry's half height, on a wrapped entry too, so every
    // entry clears it with a one-line entry's side padding.
    readonly property real menuItemCorner: Math.min(menu.item.radius, menu.item.height / 2)

    // WCAG 2 contrast ratio of two opaque colours, and WCAG 2.2 SC 1.4.11's
    // floor for a boundary against what lies beside it.
    readonly property real boundaryFloor: ThemeLogic.BOUNDARY_FLOOR
    function contrastRatio(a, b) {
        return ThemeLogic.contrastRatio(a, b);
    }
    // White or black, whichever contrasts more with `color`: the rule of
    // the `contrast()` token function.
    function contrastOf(color) {
        return toColor(ThemeLogic.formatColor(ThemeLogic.contrastColor(color)));
    }

    // The same composition the token judge's over() expression reads.
    function composite(fill, ground) {
        return toColor(ThemeLogic.formatColor(ThemeLogic.overlay(Qt.color(fill), Qt.color(ground))));
    }

    // The ink of a hint key or a field's bound value on
    // the composed ground CONTEXT hands, or its default ink for null
    // (ThemeLogic.keyHintInk).
    function keyHintInk(context, part) {
        const colors = context === null ? null : {
            fill: Qt.color(context.fill), plate: Qt.color(context.plate), sheen: Qt.color(context.sheen)
        };
        return toColor(ThemeLogic.formatColor(keyHintResolver(colors, part)));
    }
    // ThemeSource replaces values for both theme and Appearance edits.
    // A readonly binding stays reactive (Quickshell 0.3.1 QML language:
    // https://quickshell.org/docs/v0.3.1/guide/qml-language), so each
    // resolved value tree owns a fresh resolver and releases the old cache.
    readonly property var keyHintResolver: ThemeLogic.keyHintResolver(source.values)
    // The ground a shared hint's ink is solved on: GIVEN when it names its
    // fill, else GIVEN's plate and sheen, or none, over the fill GROUND
    // answers, the one the surface holding the hint publishes (qs.Ui
    // HintGround.js); null with neither. GROUND is called only then, so a
    // caller that names its fill reads no ancestor. Glass, a drawn
    // surface's (GlassSurface.hintGround) or an application window's, reads
    // as the theme judge reads list text on glass (ThemeLogic
    // GLASS_PLATE_PAIRS): made opaque, so hints and the text beside them
    // are judged against the same ground.
    function hintContext(given, ground) {
        let fill = given === null ? undefined : given.fill;
        if (fill === undefined) {
            const found = ground();
            if (found === null) return null;
            const color = Qt.color(found);
            fill = color.a < 1 ? glassSolid(color) : color;
        }
        return {
            fill: fill,
            plate: given === null || given.plate === undefined ? "transparent" : given.plate,
            sheen: given === null || given.sheen === undefined ? "transparent" : given.sheen
        };
    }
    // The room a row takes under its sub-text, a hint, error or warning
    // line, so the next row of `column` starts `stack.group` below that
    // line: the group space less the column's spacing. A row without
    // sub-text, outside a positioner (`index` -1) or last of the shown rows
    // takes none, so the space after a section or a page stays its own. A
    // positioner gives a hidden or zero-sized child index -1 and judges
    // `isLastItem` over the children it places (Qt 6.11
    // qquickpositioners.cpp, updateAttachedProperties).
    function subTextRoom(subText, index, last, column) {
        const spacing = column && column.spacing !== undefined ? column.spacing : 0;
        return subText && index >= 0 && !last ? Math.max(0, stack.group - spacing) : 0;
    }

    // How far above its bottom edge an item's drawn content ends, so a
    // `Section` measures the space above its heading from what the eye
    // sees. An item that declares `inkBelow`, such as a `Label`, a
    // `Switch` or a `FormRow`, answers for itself; a Column ends where the
    // last child it lays out does, above its bottom padding, a Row or a
    // Flow where its lowest shown child does, below its edge for a child
    // that overhangs it, such as a setup step's primary Button, and a Loader
    // where its item does. A control answers through its contentItem,
    // positioned within its padding (https://doc.qt.io/qt-6/qml-qtquick-controls-control.html),
    // unless its background draws the box. A Rectangle paints its own box,
    // even with children (https://doc.qt.io/qt-6/qml-qtquick-rectangle.html);
    // other wrappers end at their lowest shown child's ink, and leaves
    // draw to their edge. A Column lays
    // out its shown, sized children in order
    // (https://doc.qt.io/qt-6/qml-qtquick-column.html). No Column child's
    // `y` is read, since a positioner sets it on a later polish than the
    // page's height is read for a resize; a Row places its children along
    // x alone, so a Row child's `y` is its own
    // (https://doc.qt.io/qt-6/qml-qtquick-row.html), and a Flow sets a
    // child's `y` only where it wraps a line, which its width decides, not
    // the page's height (https://doc.qt.io/qt-6/qml-qtquick-flow.html).
    function inkBelow(item) {
        // A creation context can die before a still-visible QObject.
        // Geometry is stored data, never a QML-method lookup: Qt's
        // QQmlVMEMetaObject::method refuses an invalid context, whereas
        // readProperty reads its stored value. Bindings stop when their
        // context dies, so consumers can read the last geometry until the
        // object leaves the visual tree, without entering its dead code.
        // https://doc.qt.io/qt-6/qqmlcontext.html#the-context-hierarchy
        // https://code.qt.io/cgit/qt/qtdeclarative.git/tree/src/qml/qml/qqmlvmemetaobject.cpp?h=6.11
        if (item === null || item === undefined || item.visible === undefined) return 0;
        if (typeof item.inkBelow === "number") return item.inkBelow;
        if (item instanceof Loader) return item.item instanceof Item ? item.height - item.item.height + inkBelow(item.item) : 0;
        if (item instanceof Rectangle) return 0;
        if (item.background instanceof Item && item.background.visible) return 0;
        if (item.contentItem instanceof Item && item.contentItem !== item) {
            const content = item.contentItem;
            return item.height - content.y - content.height + inkBelow(content);
        }
        if (!(item instanceof Column)) {
            const shown = item.children.filter(child => child.visible && child.width > 0 && child.height > 0);
            const below = shown.length === 0 ? 0 : item.height - Math.max(...shown.map(child => child.y + child.height - inkBelow(child)));
            // Only positioners report overhang beyond the wrapper's box.
            return item instanceof Row || item instanceof Flow ? below : Math.max(0, below);
        }
        const children = item.children;
        for (let i = children.length - 1; i >= 0; i--) {
            const child = children[i];
            if (child.visible && child.width > 0 && child.height > 0) return item.bottomPadding + inkBelow(child);
        }
        return 0;
    }

    // How far right of its left edge an item's drawn content ends, so a
    // FormRow opens its label's explainer past the control it draws. An
    // item that declares an `inkEnd` value, such as a `Switch`, or a
    // side measure, such as a `Label`, answers for itself, and a Loader where its
    // item does; any other item draws to its right edge.
    function inkEnd(item) {
        if (item === null || item === undefined || item.visible === undefined) return 0;
        const end = item.inkEnd;
        if (typeof end === "number") return end;
        if (end !== null && typeof end === "object" && end.source === item) {
            const ink = labelSideInk(end);
            return ink === null ? item.width : (ink.x + ink.width) * end.metrics.scale;
        }
        if (item instanceof Loader) return item.item instanceof Item ? item.item.x + inkEnd(item.item) : 0;
        return item.width;
    }

    // How far right of its left edge an item's drawn content starts, the
    // counterpart of inkEnd, so a Button measures its side gaps to ink. An
    // item that declares an `inkStart` value or side measure, such as a `Label`,
    // answers for itself; any other item draws from its left edge.
    function inkStart(item) {
        if (item === null || item === undefined || item.visible === undefined) return 0;
        const start = item.inkStart;
        if (typeof start === "number") return start;
        if (start !== null && typeof start === "object" && start.source === item) {
            const ink = labelSideInk(start);
            return ink === null ? 0 : ink.x * start.metrics.scale;
        }
        return 0;
    }

    function labelSideKnown(item) {
        return item.text !== "" && item.lineCount <= 1 && item.effectiveHorizontalAlignment === Text.AlignLeft;
    }

    // Keep declarations as data, not QML methods: a Label's creation
    // context can die while its QObject remains visible (inkBelow).
    // The child belongs to that Label; its definition and bindings use
    // Theme's live context. A plain holder notifies no binding while the
    // first read creates the child. Component delays its instance:
    // https://quickshell.org/docs/v0.3.1/guide/qml-language/
    function labelSideInk(measure) {
        if (!labelSideKnown(measure.source)) return null;
        if (measure.metrics === null) measure.metrics = labelSideComponent.createObject(measure.source, { target: measure.source });
        return measure.metrics.ink;
    }

    Component {
        id: labelSideComponent
        FontMetrics {
            id: sideMetrics
            required property Item target
            readonly property int probeSize: 256
            readonly property real scale: target.font.pixelSize / probeSize
            // Native-size tightBoundingRect rounds glyph bounds even
            // without hinting. At 256 px, tracking/spacing scaled alike,
            // VGS-2466 tmp/tst_side_metrics.qml on Qt 6.11.2 measured
            // New/Save/Set up sides within 0.44 px at 12/20 px, where
            // native-size New's end missed drawn ink by 1.82 px.
            readonly property var ink: {
                if (!root.labelSideKnown(target)) return null;
                void font;
                return tightBoundingRect(target.typography.uppercase ? target.text.toUpperCase() : target.text);
            }
            font: {
                const attributes = Object.assign({}, target.font, {
                    pixelSize: probeSize,
                    letterSpacing: target.font.letterSpacing / scale,
                    wordSpacing: target.font.wordSpacing / scale,
                    hintingPreference: Font.PreferNoHinting
                });
                // Qt.font applies pointSize after pixelSize when both exist;
                // copy properties, never mutate the borrowed font value.
                delete attributes.pointSize;
                return Qt.font(attributes);
            }
        }
    }

    // How far below its top edge an item's drawn content starts, the
    // counterpart of inkBelow, so a GroupList centres its hairline between
    // what the eye sees of two groups. An item that declares `inkAbove`,
    // such as a `Label` or a `FormRow`, answers for itself; a Column starts
    // where the first child it lays out does, below its top padding, a Row
    // or a Flow where its highest shown child does, and a Loader where its
    // item does. Controls and wrappers follow the same content and painted
    // box rules as inkBelow, so a divider reads both ends alike. A Row places its
    // children along x alone, so a child's `y` is its own
    // (https://doc.qt.io/qt-6/qml-qtquick-row.html), and a Flow's first
    // line stands at its top.
    function inkAbove(item) {
        if (item === null || item === undefined || item.visible === undefined) return 0;
        if (typeof item.inkAbove === "number") return item.inkAbove;
        if (item instanceof Loader) return item.item instanceof Item ? inkAbove(item.item) : 0;
        if (item instanceof Rectangle || (item.background instanceof Item && item.background.visible)) return 0;
        const content = item.contentItem;
        if (content instanceof Item && content !== item) return content.y + inkAbove(content);
        const shown = item.children.filter(child => child.visible && child.width > 0 && child.height > 0);
        if (!(item instanceof Column)) return shown.length === 0 ? 0 : Math.min(...shown.map(child => child.y + inkAbove(child)));
        return shown.length === 0 ? 0 : item.topPadding + inkAbove(shown[0]);
    }

    // The shared formatter also accepts a token-derived RGBA record, such
    // as Sound's interpolated live peak. Drawing callers never author RGB.
    function toColor(text) {
        text = typeof text === "string" ? text : ThemeLogic.formatColor(text);
        return "#" + text.slice(7, 9) + text.slice(1, 7);
    }

    // Every easing the judge accepts, by its QML enumerator. A name the
    // engine lacks is a defect of this file, not of a theme.
    readonly property var easings: {
        const out = {};
        for (const name of ThemeLogic.EASINGS) {
            const key = name[0].toUpperCase() + name.slice(1);
            if (Easing[key] === undefined) throw new Error("theme: easing " + name + " has no QML enumerator");
            out[name] = Easing[key];
        }
        return out;
    }

    // The QML value of one resolved token. `fallback` is the token's
    // default value, `loaded` the bundled families that are ready, and
    // `families` the families Qt knows, read once per conversion. A family
    // stands until the one its default names is loaded, so an unavailable
    // family always has a bundled family to draw in its place.
    function convertLeaf(leaf, value, fallback, loaded, families, missing) {
        switch (leaf.type) {
        case "color":
            return toColor(value);
        case "easing":
            return easings[value];
        case "family":
            if (loaded.indexOf(fallback) === -1 || loaded.indexOf(value) !== -1 || families().indexOf(value) !== -1) return value;
            const substitution = value + "\n" + fallback;
            if (missing.indexOf(substitution) === -1) {
                missing.push(substitution);
                console.warn("theme: font=" + value + " unavailable; drawing " + fallback);
            }
            return fallback;
        default:
            return value;
        }
    }

    // `values` resolved from `table` as one deep-frozen tree of QML values.
    // `defaults` holds each family's fallback, in the same shape.
    function convertTree(table, values, defaults, loaded) {
        const missing = [];
        let known = null;
        const families = () => {
            if (known === null) known = Qt.fontFamilies();
            return known;
        };
        const walk = (level, node, fallback) => {
            const out = {};
            for (const key of Object.keys(level))
                out[key] = ThemeLogic.isLeaf(level[key]) ? convertLeaf(level[key], node[key], fallback[key], loaded, families, missing) : walk(level[key], node[key], fallback[key]);
            return Object.freeze(out);
        };
        return walk(table, values, defaults);
    }

    // Match Label's font. Its inputs precede unit conversion, so changing
    // a body family cannot create a publication/measurement binding loop.
    FontMetrics {
        id: bodyMetrics
        font.family: root.convertedValues.text.body.family
        font.pixelSize: root.convertedValues.text.body.size
        font.weight: root.convertedValues.text.body.weight
        font.variableAxes: ({ wght: root.convertedValues.text.body.weight })
        font.letterSpacing: root.convertedValues.text.body.letterSpacing * root.convertedValues.text.body.size
        font.capitalization: root.convertedValues.text.body.uppercase ? Font.AllUppercase : Font.MixedCase
    }

    // A body-lines token is a count in the portable table. Convert that
    // unit here, after font families are converted, into drawn pixels.
    function convertBodyLines(table, values) {
        const walk = (level, node) => {
            let out = node;
            for (const key of Object.keys(level)) {
                let value = node[key];
                if (ThemeLogic.isLeaf(level[key])) {
                    if (level[key].type === "body-lines") {
                        value = Math.ceil(value * root.bodyLineBox);
                    }
                } else value = walk(level[key], value);
                if (value !== node[key]) {
                    if (out === node) out = Object.assign({}, node);
                    out[key] = value;
                }
            }
            return out === node ? node : Object.freeze(out);
        };
        return walk(table, values);
    }

    // Keeps a group's object across a publication that leaves its values.
    // `held.tree` is the tree `published` last answered, a member of a
    // plain object and no property: the write in `keep` emits nothing, so
    // `published` does not depend on its own value.
    QtObject {
        id: identity

        readonly property var held: ({ tree: null })

        // `tree`, with each subtree that holds the values of its
        // counterpart in the tree last answered replaced by that
        // counterpart. Both trees have the table's shape.
        function keep(tree) {
            const walk = (previous, next) => {
                if (typeof next !== "object") return next;
                let same = true;
                const out = {};
                for (const key of Object.keys(next)) {
                    out[key] = walk(previous[key], next[key]);
                    same = same && out[key] === previous[key];
                }
                return same ? previous : Object.freeze(out);
            };
            held.tree = held.tree === null ? tree : walk(held.tree, tree);
            return held.tree;
        }
    }

    function convert(values, loaded) {
        return convertTree(Tokens.TOKENS, values, source.defaults.values, loaded);
    }

    // A plugin's own look, for a plugin whose manifest declares
    // `appearance`: its table resolved against the active theme's
    // `scheme.mode`, `palette.accent`, `motion.scale`, `font.family.sans`,
    // the user's interface font, and `color.surfaceRaised`, and nothing
    // else of it, and the user's card shape (ThemeLogic.SHAPE_INPUT),
    // converted as the shell's groups are. A binding on it
    // follows the theme and answers the same values for any theme with
    // those five and the same card shape.
    // A look drawn on glass hands GLASS, { surface, its Glass page id;
    // clear, its Clear overrides }: while that surface takes glass the look
    // follows glassStyle and takes the drawn glass's ground and body, and
    // while it does not, the theme's mode and the glass of that mode, the
    // ground its standard look stands in for.
    // A refusal is logged and answers null, so the caller fails loudly
    // instead of drawing a look the judge did not accept. A family is drawn
    // as the judge resolved it and is never substituted.
    function appearance(table, light, glass) {
        // Only a table that takes the card shape rebuilds when it changes.
        const shaped = ThemeLogic.nodeAt(table, ThemeLogic.SHAPE_INPUT) !== undefined;
        let inputs, material;
        if (glass === undefined) {
            inputs = lookInputs;
        } else {
            const looks = glassLooks;
            inputs = looks.themed.inputs;
            const choices = JSON.parse(glassChoiceKey);
            choices.glassStyle = looks.selected.style;
            const decision = ThemeLogic.glassFor(choices, glass.surface, { mode: looks.themed.mode });
            const chosen = decision.on && decision.style === looks.selected.style ? looks.selected : looks.themed.material;
            material = { style: chosen.style, clear: glass.clear, values: chosen.values };
        }
        const accepted = ThemeLogic.acceptAppearance(table, light, inputs, material,
            shaped ? { cardShape: root.cardShape } : undefined);
        if (!accepted.ok) {
            console.error("appearance: refused: " + ThemeLogic.refusalLine(accepted).replace(/^theme: refused: /, ""));
            return null;
        }
        return converted(table, accepted.values);
    }

    // TABLE's resolved VALUES as QML values, or null for none.
    function converted(table, values) {
        if (values === null) return null;
        return convertBodyLines(table, convertTree(table, values, values, []));
    }

    // A bundled font, loaded from the file the environment variable
    // `variable` names: the private copy `vgshell run` makes at each start
    // (bin/vgshell font_copies), which no package upgrade rewrites under a
    // running shell. A process that starts the shell or the greeter another
    // way names the files itself. An unset variable is logged and loads
    // nothing, so Qt substitutes a system font for the family.
    component BundledFont: FontLoader {
        required property string variable
        property string path: Quickshell.env(variable) ?? ""
        source: path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : ""
        Component.onCompleted: if (!path) console.error("theme: font=unset env=" + variable)
        onStatusChanged: if (status === FontLoader.Error) console.error("theme: bundled font failed to load: " + source)
    }

    BundledFont {
        id: mono
        variable: "VGSHELL_FONT_MONO"
    }

    BundledFont {
        id: sans
        variable: "VGSHELL_FONT_SANS"
    }

    ThemeSource {
        id: source
        userText: root.appearanceInput
    }
}
