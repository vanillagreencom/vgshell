import QtQuick
import QtTest
import qs.Commons
import qs.Unit

// The one corner rule: the Settings > UI value `controlRadius` (0..16, the
// corner of a 32 px control) sets every rounded role through
// corner = min(side / 2, c * (side / 32) ^ 0.25), rounded to a whole pixel
// as every length is. A small part reaches a pill before a large one, a
// nested part takes at most its outer corner less its inset, and the
// user's stored value keeps its meaning at the 32 px reference, so no
// shell.json conversion runs. Each role's side is read back from the token
// it names, so the expected corner is the rule's, not the table's.
Item {
    id: root
    width: 100
    height: 100

    function rule(c, side) { return Math.round(Math.min(side / 2, c * Math.pow(side / 32, 0.25))); }

    TestCase {
        name: "corner rule"
        when: windowShown

        // Theme first: the singleton is built on its first read, and attaches
        // the stand-in source UnitTheme resets.
        function init() { Theme.appearanceInput = ""; UnitTheme.reset(); }
        function cleanup() { Theme.appearanceInput = ""; UnitTheme.reset(); }

        // Every role that follows the rule, with the side it takes.
        function roles() {
            return [
                ["button", Theme.button.radius, Theme.size.control.md],
                ["round button", Theme.button.roundRadius, Theme.size.control.md],
                ["textField", Theme.textField.radius, Theme.textField.height],
                ["segmented", Theme.segmented.radius, Theme.segmented.height],
                ["tileGroup", Theme.tileGroup.radius, Theme.tileGroup.height],
                ["checkbox", Theme.checkbox.radius, Theme.checkbox.size],
                ["badge", Theme.badge.radius, Theme.badge.size.sm.height],
                ["kbd", Theme.kbd.radius, Theme.kbd.height],
                ["codeLine", Theme.codeLine.radius, Theme.size.control.md],
                ["toggle", Theme.toggle.radius, Theme.toggle.size.md.height],
                ["slider track", Theme.slider.radius, Theme.slider.track],
                ["slider handle", Theme.slider.handleRadius, Theme.slider.handle],
                ["colour area", Theme.colorPicker.areaRadius, Theme.colorPicker.area],
                ["colour strip", Theme.colorPicker.stripRadius, Theme.colorPicker.strip],
                ["colour chip", Theme.colorPicker.chipRadius, Theme.colorPicker.chip],
                ["colour swatch", Theme.colorPicker.swatchRadius, Theme.size.control.md],
                ["progress", Theme.progress.radius, Theme.progress.height],
                ["scroll bar", Theme.scrollArea.barRadius, Theme.scrollArea.barWidth],
                ["listItem", Theme.listItem.radius, Theme.listItem.height],
                ["bar.item", Theme.bar.item.radius, Theme.bar.item.height],
                ["focusRing", Theme.focusRing.radius, Theme.size.control.md],
                ["card", Theme.card.radius, Theme.radius.side.card],
                ["callout", Theme.callout.radius, Theme.radius.side.card],
                ["menu", Theme.menu.radius, Theme.radius.side.list],
                ["popover", Theme.popover.radius, Theme.radius.side.list],
                ["tooltip", Theme.tooltip.radius, Theme.radius.side.list],
                ["osd", Theme.osd.radius, Theme.radius.side.list],
                ["surface", Theme.surface.radius, Theme.radius.side.window],
                ["dialog", Theme.dialog.radius, Theme.radius.side.window]
            ];
        }

        function test_every_role_follows_the_rule_data() {
            return [{ tag: "square", c: 0 }, { tag: "small", c: 2 }, { tag: "middle", c: 8 }, { tag: "three quarters", c: 12 }, { tag: "full", c: 16 }];
        }

        function test_every_role_follows_the_rule(data) {
            Theme.appearanceInput = JSON.stringify({ controlRadius: data.c });
            for (const [name, value, side] of roles())
                compare(value, root.rule(data.c, side), name + " at side " + side);
        }

        // At the 32 px reference the corner is the stored value itself, so
        // a value saved before the rule draws a 32 px control as before.
        function test_the_reference_side_keeps_the_stored_value() {
            for (let c = 0; c <= 16; c++) {
                Theme.appearanceInput = JSON.stringify({ controlRadius: c });
                compare(Theme.button.radius, c, "controlRadius " + c);
            }
        }

        function test_a_small_part_is_a_pill_before_a_large_one() {
            Theme.appearanceInput = JSON.stringify({ controlRadius: 12 });
            compare(Theme.badge.radius, Theme.badge.size.sm.height / 2, "a 20 px chip is a pill");
            verify(Theme.button.radius < Theme.size.control.md / 2, "a 32 px control is not yet");
            verify(Theme.card.radius > Theme.button.radius, "a card's corner is larger in pixels");
            verify(Theme.card.radius / Theme.button.radius < Theme.radius.side.card / Theme.size.control.md, "but grows slower than its side");
        }

        function test_nested_parts_take_the_outer_corner_less_the_inset_data() {
            return [{ tag: "middle", c: 8 }, { tag: "full", c: 16 }];
        }

        function test_nested_parts_take_the_outer_corner_less_the_inset(data) {
            Theme.appearanceInput = JSON.stringify({ controlRadius: data.c });
            compare(Theme.menu.item.radius, Math.min(root.rule(data.c, Theme.menu.item.height), Theme.menu.radius - Theme.menu.inset), "the menu plate runs inside the list's corner");
            compare(Theme.toggle.knobRadius, Theme.toggle.radius - Theme.toggle.inset, "the knob runs inside the track's corner");
            compare(Theme.segmented.segmentRadius, Math.max(0, Theme.segmented.radius - Theme.segmented.padding), "a segment runs inside the switcher's corner");
        }
    }
}
