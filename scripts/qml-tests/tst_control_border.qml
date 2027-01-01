import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// The resting outline of every box a label names: a text field, a text
// area, a shortcut field, a list (Select), a secondary button and an
// outlined icon button draw one colour, `color.borderRest`, below the 3:1
// boundary floor and halfway from the background toward the old control
// border; a focused field outlines in its own focus colour. An off switch's
// track takes the theme's accent hue.
Item {
    id: root
    width: 600
    height: 400

    Column {
        spacing: 8
        TextField { id: field; placeholderText: "Name" }
        TextArea { id: area }
        ShortcutField { id: shortcut }
        Select { id: select; model: ["One", "Two"] }
        Button { id: button; text: "Save"; variant: "secondary" }
        IconButton { id: icon; iconName: "copy"; label: "Copy"; variant: "secondary" }
        Switch { id: off; checked: false }
    }

    UnitCase {
        name: "control border"
        when: windowShown

        function init() { Theme.appearanceInput = ""; UnitTheme.reset(); }
        function cleanup() { root.forceActiveFocus(); UnitTheme.reset(); }

        // The first drawn rectangle under ITEM with a control's outline, not
        // a focus ring.
        function outlineOf(item) {
            const queue = [item];
            while (queue.length > 0) {
                const next = queue.shift();
                if (next.border !== undefined && next.border.width > 0 && next.targetRadius === undefined) return next;
                if (next.background !== undefined && next.background !== null) queue.push(next.background);
                for (const child of next.children) queue.push(child);
            }
            return null;
        }

        function test_every_resting_box_draws_one_outline_data() {
            return [{ tag: "dark", theme: {} },
                { tag: "light", theme: { scheme: { mode: "light" }, palette: { background: "#f2efe6", foreground: "#1c1b1a" } } }];
        }
        function test_every_resting_box_draws_one_outline(data) {
            compare(UnitTheme.override(data.theme), "ok");
            for (const [name, control] of [["text field", field], ["text area", area], ["shortcut field", shortcut], ["select", select], ["secondary button", button], ["outlined icon button", icon]]) {
                const outline = outlineOf(control);
                verify(outline !== null, name + " draws an outline");
                verify(Qt.colorEqual(outline.border.color, Theme.color.borderRest), name + " rests on borderRest: " + outline.border.color);
            }
            const ratio = Theme.contrastRatio(Qt.color(Theme.color.borderRest), Qt.color(Theme.color.background));
            verify(ratio < Theme.boundaryFloor && ratio > Theme.contrastRatio(Qt.color(Theme.color.border), Qt.color(Theme.color.background)), "the resting outline sits between the divider and the floor: " + ratio);
        }

        function test_a_focused_field_draws_its_focus_outline() {
            off.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(field.activeFocus, true);
            tryVerify(() => Qt.colorEqual(outlineOf(field).border.color, Theme.textField.focus), 1000, "the focused field outlines in its focus colour");
            verify(!Qt.colorEqual(Theme.textField.focus, Theme.color.borderRest));
        }

        // The default theme's background and text are grey and its accent
        // orange: an off track that takes the accent's hue is no grey.
        function test_an_off_track_takes_the_accent_hue() {
            const track = Qt.color(Theme.toggle.off), accent = Qt.color(Theme.color.accent);
            verify(Qt.colorEqual(off.indicator.color, Theme.toggle.off), "the off switch draws the off track");
            verify(track.hsvSaturation > 0.1, "the track has a hue: " + track);
            verify(Math.abs(track.hsvHue - accent.hsvHue) < 0.05, "the track's hue is the accent's: " + track.hsvHue + " and " + accent.hsvHue);
            const ratio = Theme.contrastRatio(Qt.color(Theme.toggle.off), Qt.color(Theme.color.background));
            verify(ratio >= Theme.boundaryFloor, "the track holds the boundary floor: " + ratio + " " + Theme.toggle.off + " on " + Theme.color.background);
        }
    }
}
