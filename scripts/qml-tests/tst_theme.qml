import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.launcher/Appearance.js" as LauncherAppearance

// Theme reaches a component: a published value is the theme's, a theme
// change re-evaluates a binding without rebuilding the item, the revision
// rises after the groups hold the new theme, and a refused document changes
// nothing. A theme change runs the bindings on a group it changes and none
// on a group it leaves, and the revision rises for a theme that changes no
// group. The user's Appearance values, Theme's one input, resolve over the
// theme before the revision rises, an equal text resolves nothing again,
// and no text draws the theme alone. The document revision rises for
// another theme document and never for an Appearance value. The pixel rows
// read colours back from a rendered item.
Item {
    id: root
    width: 200
    height: 100

    Rectangle { id: filled; width: 20; height: 20; color: Theme.color.accent }
    Button { id: button; text: "Go"; y: 40 }
    property int revisionsSeen: 0
    property string accentAtRevision: ""
    property int radiusAtRevision: -1
    // One binding on each of three groups, counted where it evaluates. The
    // count is a member of a plain object, which no binding follows. `color`
    // and `space` hold values alone; `motion` holds groups of its own, and
    // its binding reads a value inside one.
    readonly property var evaluations: ({ color: 0, space: 0, motion: 0 })
    function counted(group, value) { evaluations[group] += 1; return value; }
    readonly property string accentRead: counted("color", Theme.color.accent)
    readonly property real spaceRead: counted("space", Theme.space.md)
    readonly property int fastRead: counted("motion", Theme.motion.duration.fast)
    property int colorChanges: 0
    property int spaceChanges: 0
    property int motionChanges: 0
    property int glassChanges: 0
    property int themeGlassChanges: 0
    property int launcherChanges: 0
    readonly property var launcherLook: Theme.appearance(LauncherAppearance.TOKENS, LauncherAppearance.LIGHT,
        { surface: "launcher", clear: LauncherAppearance.CLEAR })
    onLauncherLookChanged: launcherChanges += 1
    Connections {
        target: Theme
        function onRevisionChanged() { root.revisionsSeen += 1; root.accentAtRevision = Theme.color.accent; root.radiusAtRevision = Theme.popover.radius; }
        function onColorChanged() { root.colorChanges += 1; }
        function onSpaceChanged() { root.spaceChanges += 1; }
        function onMotionChanged() { root.motionChanges += 1; }
        function onGlassChanged() { root.glassChanges += 1; }
        function onThemeGlassChanged() { root.themeGlassChanges += 1; }
    }

    TestCase {
        name: "theme"
        when: windowShown

        function init() {
            Theme.appearanceInput = "";
            UnitTheme.reset();
        }

        function test_default_values() {
            compare(Theme.name, "vgs");
            compare(Theme.color.accent, "#ffff5a36");
            compare(Theme.text.body.family, "Inter Variable");
            compare(Theme.text.label.family, "JetBrains Mono");
            compare(Theme.bar.height, 28);
            compare(Theme.motion.duration.fast, 100);
        }

        function test_groups_are_frozen() {
            verify(Object.isFrozen(Theme.color));
            verify(Object.isFrozen(Theme.text.body));
            Theme.color.accent = "#ff000000";
            compare(Theme.color.accent, "#ffff5a36");
        }

        function test_change_reaches_a_binding_without_a_rebuild() {
            const before = filled;
            compare(String(filled.color), "#ff5a36");
            compare(UnitTheme.override({ palette: { accent: "#00ff00" } }), "ok");
            compare(String(filled.color), "#00ff00");
            verify(filled === before);
            // The button's fill animates to the new theme.
            tryCompare(button.background, "color", Qt.color("#00ff00"));
        }

        function test_revision_rises_after_the_groups() {
            const seen = root.revisionsSeen;
            const revision = Theme.revision;
            compare(UnitTheme.override({ palette: { accent: "#0000ff" } }), "ok");
            compare(Theme.revision, revision + 1);
            compare(root.revisionsSeen, seen + 1);
            compare(root.accentAtRevision, "#ff0000ff");
        }

        // One theme change from the defaults per row: the group it changes
        // with the value its binding then reads, and the groups it leaves.
        // The length reaches `motion` too, whose `list.rise` is a space.
        function test_a_change_runs_the_bindings_of_its_groups_alone_data() {
            return [
                { tag: "a colour", tokens: { palette: { accent: "#00ff00" } }, changed: "color", read: "accentRead", value: "#ff00ff00", left: ["space", "motion"] },
                { tag: "a length", tokens: { space: { unit: 8 } }, changed: "space", read: "spaceRead", value: 16, left: ["color"] },
                { tag: "a value inside a group's group", tokens: { motion: { duration: { fast: 50 } } }, changed: "motion", read: "fastRead", value: 50, left: ["color", "space"] },
            ];
        }

        function test_a_change_runs_the_bindings_of_its_groups_alone(row) {
            const evaluations = Object.assign({}, root.evaluations);
            const changes = { color: root.colorChanges, space: root.spaceChanges, motion: root.motionChanges };
            const seen = root.revisionsSeen;
            compare(UnitTheme.override(row.tokens), "ok");
            for (const left of row.left) {
                compare(root.evaluations[left], evaluations[left], left + ": no binding on a group left ran");
                compare(root[left + "Changes"], changes[left], left + ": a group left emitted no change");
            }
            verify(root.evaluations[row.changed] > evaluations[row.changed], "the binding on the changed group ran");
            compare(root[row.read], row.value);
            compare(root[row.changed + "Changes"], changes[row.changed] + 1);
            compare(root.revisionsSeen, seen + 1);
        }

        function test_an_equal_theme_runs_no_binding_and_raises_the_revision() {
            compare(UnitTheme.override({ palette: { accent: "#00ff00" } }), "ok");
            const evaluations = Object.assign({}, root.evaluations);
            const seen = root.revisionsSeen;
            compare(UnitTheme.override({ palette: { accent: "#00ff00" } }), "ok");
            compare(root.evaluations.color, evaluations.color);
            compare(root.evaluations.space, evaluations.space);
            compare(root.evaluations.motion, evaluations.motion);
            compare(root.revisionsSeen, seen + 1, "a handler on the revision still runs");
        }

        function test_refused_document_changes_nothing() {
            compare(UnitTheme.override({ palette: { accent: "#123456" } }), "ok");
            const revision = Theme.revision;
            compare(UnitTheme.override({ palette: { acent: "#000000" } }), "theme: refused: token=palette.acent reason=unknown-token");
            compare(Theme.color.accent, "#ff123456");
            compare(Theme.revision, revision);
        }

        // VGlass's look is built from the look inputs alone: an Appearance
        // change that moves none of them keeps the built look, and a new
        // accent builds it again.
        function test_a_look_is_kept_across_an_unrelated_appearance_change() {
            const look = Theme.glass;
            const before = root.glassChanges;
            Theme.appearanceInput = JSON.stringify({ controlRadius: 8 });
            Theme.appearanceInput = JSON.stringify({ controlRadius: 8, cardShape: "square" });
            compare(root.glassChanges, before, "an unrelated Appearance change keeps VGlass's look");
            verify(Theme.glass === look);
            compare(UnitTheme.override({ palette: { accent: "#123456" } }), "ok");
            verify(root.glassChanges > before, "a new accent builds the look again");
        }

        // One new theme document changes several inputs before the shared
        // glass and the launcher publish their new looks.
        function test_a_theme_switch_rebuilds_each_look_once() {
            verify(Qt.colorEqual(Theme.glass.glass.base, "#101010"));
            verify(Qt.colorEqual(Theme.themeGlass.glass.base, "#101010"));
            verify(Qt.colorEqual(root.launcherLook.text.foreground, "#e8e8e8"));
            const before = [root.glassChanges, root.themeGlassChanges, root.launcherChanges];
            const revision = Theme.documentRevision;
            compare(UnitTheme.override({ scheme: { mode: "light" }, palette: { accent: "#236b88" },
                motion: { scale: 0.5 }, font: { family: { sans: "JetBrains Mono" } }, color: { surfaceRaised: "#e8e4d8" } }), "ok");
            compare(Theme.documentRevision, revision + 1);
            verify(Qt.colorEqual(Theme.glass.glass.base, "#f2f2f2"));
            verify(Qt.colorEqual(Theme.themeGlass.glass.base, "#f2f2f2"));
            verify(Qt.colorEqual(root.launcherLook.text.foreground, "#2a2a2a"));
            verify(Qt.colorEqual(root.launcherLook.palette.accent, "#236b88"));
            compare(root.launcherLook.motion.scale, 0.5);
            compare([root.glassChanges, root.themeGlassChanges, root.launcherChanges], before.map(count => count + 1));
        }

        function test_appearance_values_resolve_before_the_revision() {
            const revision = Theme.revision;
            const text = JSON.stringify({ controlRadius: 8 });
            Theme.appearanceInput = text;
            compare(Theme.revision, revision + 1);
            compare(Theme.popover.radius, 13, "a 240 px list takes the corner rule's 8 * 7.5^0.25 = 13.2");
            compare(root.radiusAtRevision, 13, "the groups hold the values before the revision rises");
            compare(Theme.appearanceState.sources.controlRadius, "user");
            verify(Object.isFrozen(Theme.appearanceState));
            Theme.appearanceInput = JSON.stringify({ controlRadius: 8 });
            compare(Theme.revision, revision + 1, "an equal text resolves nothing again");
            compare(UnitTheme.override({ palette: { accent: "#123456" } }), "ok");
            compare(Theme.popover.radius, 13, "a theme change keeps the user's values");
            Theme.appearanceInput = "";
            compare(Theme.popover.radius, 0, "no text draws the theme alone");
            compare(Theme.appearanceState.sources.windowRadius, "theme");
        }

        // Both families are bundled, so each is one Qt can draw here.
        function test_an_interface_font_reaches_the_text_and_the_capitals() {
            const color = Theme.color;
            Theme.appearanceInput = JSON.stringify({ interfaceFont: "JetBrains Mono" });
            compare(Theme.text.body.family, "JetBrains Mono", "the reading text takes the font");
            Theme.appearanceInput = JSON.stringify({ interfaceFont: "Inter Variable" });
            compare(Theme.text.bar.family, "Inter Variable", "the bar's capitals take the font");
            compare(Theme.text.button.family, "Inter Variable");
            compare(Theme.text.code.family, "JetBrains Mono", "code keeps the fixed-width family");
            compare(Theme.appearanceState.theme.interfaceFont, "Inter Variable");
            verify(Theme.color === color, "a font leaves the colour group's object");
            Theme.appearanceInput = JSON.stringify({ terminalFont: "Inter Variable" });
            compare(Theme.text.bar.family, "JetBrains Mono", "the terminal font sets no token");
            compare(Theme.appearanceState.values.terminalFont, "Inter Variable");
        }

        function test_the_document_revision_follows_the_theme_document_alone() {
            const document = Theme.documentRevision;
            const revision = Theme.revision;
            Theme.appearanceInput = JSON.stringify({ windowRadius: 12 });
            compare(Theme.revision, revision + 1, "the Appearance value is published");
            compare(Theme.documentRevision, document, "an Appearance value is no new theme document");
            compare(UnitTheme.override({ palette: { accent: "#123456" } }), "ok");
            compare(Theme.documentRevision, document + 1, "another theme document raises it once");
            Theme.appearanceInput = "";
            compare(Theme.documentRevision, document + 1);
        }

        // expected-log: appearance: refused: windowRadius=99 -- the refused member the test plants is logged
        function test_a_refused_value_is_logged_and_set_by_theme() {
            Theme.appearanceInput = JSON.stringify({ windowRadius: 99, controlRadius: 4 });
            compare(Theme.hyprland.window.radius, 0);
            compare(Theme.button.radius, 4, "the other member still applies");
            compare(Theme.appearanceState.sources.windowRadius, "theme");
        }

        function test_pixels_follow_the_theme() {
            compare(UnitTheme.override({ palette: { accent: "#ff0000" } }), "ok");
            wait(100);
            const img = grabImage(filled);
            verify(img.red(10, 10) > 200 && img.green(10, 10) < 50, "the rectangle draws the accent");
        }
    }
}
