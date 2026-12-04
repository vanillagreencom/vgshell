#!/usr/bin/env python3
"""Source preparation and glyph controls. The row runs the real slow path."""
# loads: scripts/smoke/mutation_core.py scripts/qml_controls.py scripts/qml_source.py -- the controls prepare and compare disposable copies
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
from textwrap import dedent
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts/smoke"))
spec = importlib.util.spec_from_file_location(
    "launcher_latency", ROOT / "scripts/smoke/launcher-latency.py")
latency = importlib.util.module_from_spec(spec)
spec.loader.exec_module(latency)


class Instrument(unittest.TestCase):
    def test_reflow_preserves_input_order_and_isolates_the_slow_arm(self):
        cases = (
            ("single line", "event.accepted = root.handleKey(event);", "keyHintResolver(colors, part)"),
            ("reflowed", "event.accepted /* handled */ =\n            root.handleKey(/* pressed */ event);",
             "keyHintResolver(\n            /* shared ground */ colors,\n            part)"),
        )
        for layout, assignment, resolver in cases:
            with self.subTest(layout=layout):
                self.check_input_order_and_slow_arm(assignment, resolver)

    def check_input_order_and_slow_arm(self, assignment, resolver):
        # The smoke row instruments the shipped files. These fixtures own the
        # layouts so formatting changes in the shell cannot break the control.
        launcher = dedent("""\
            Item {
                id: root
                function setFilter(next) {
                    freezeCardTop();
                    rebuildDisplay();
                }
                TextInput {
                    id: field
                    Keys.onPressed: event => {
                        ASSIGNMENT
                    }
                    onTextEdited: root.setFilter(text)
                }
            }
        """).replace("ASSIGNMENT", assignment)
        theme = dedent("""\
            Singleton {
                id: root
                function keyHintInk(colors, part) {
                    return toColor(ThemeLogic.formatColor(RESOLVER));
                }
            }
        """)
        stock_theme = theme.replace("RESOLVER", resolver)
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, VGSHELL_WORLD_ROOT=directory):
            for mode in ("normal", "slow"):
                with self.subTest(mode=mode):
                    tree = Path(directory) / "tmp/vgshell-smoke.launcher" / f"tree-launcher-latency-{mode}"
                    launcher_copy, theme_copy = tree / latency.LAUNCHER, tree / latency.THEME
                    for path, source in ((launcher_copy, launcher), (theme_copy, stock_theme)):
                        path.parent.mkdir(parents=True)
                        path.write_text(source)
                    latency.prepare(tree, slow=mode == "slow")
                    observed = launcher_copy.read_text()
                    start = observed.index("function setFilter(next)")
                    end = observed.index("TextInput", start)
                    filter_body = observed[start:end]
                    self.assertLess(filter_body.index('latencyNote("filter-begin"'), filter_body.index("freezeCardTop()"))
                    self.assertLess(filter_body.index("rebuildDisplay()"), filter_body.index('latencyNote("filter-end"'))
                    start = observed.index("Keys.onPressed:")
                    end = observed.index("onTextEdited:", start)
                    keys = observed[start:end]
                    edges = ['latencyNote("press"', assignment, 'Keys.onReleased:',
                             'latencyNote("release"', 'event.accepted = false;']
                    positions = [keys.index(edge) for edge in edges]
                    self.assertEqual(positions, sorted(positions))
                    self.assertIn("field.positionToRectangle(1).x - field.positionToRectangle(0).x", observed)
                    for event in ("press", "release", "filter-begin", "filter-end"):
                        self.assertEqual(observed.count(f'latencyNote("{event}"'), 1)
                    expected_resolver = resolver if mode == "normal" else "ThemeLogic.keyHintInk(source.values, colors, part)"
                    expected = theme.replace("RESOLVER", expected_resolver)
                    self.assertEqual(theme_copy.read_text(), expected)


class FirstChangedGlyph(unittest.TestCase):
    def test_capture_starts_at_the_plain_input_origin(self):
        surface = [100, 200, 1755, 933]
        for field, expected in (
                ([10, 20, 300, 40], (110, 220, 40)),
                ([34, 20, 300, 40], (134, 220, 40)),
                ([42, 20, 300, 40], (142, 220, 40))):
            with self.subTest(field=field):
                self.assertEqual(latency.glyph_geometry(field, surface), expected)

    def test_missing_or_invalid_text_origin_is_not_a_capture(self):
        for field, surface in (
                ("absent", [0, 0, 1755, 933]),
                (None, [0, 0, 1755, 933]),
                ([0, 0, 300, 40], "absent"),
                ([0, None, 300, 40], [0, 0, 1755, 933]),
                ([0, True, 300, 40], [0, 0, 1755, 933]),
                ([0, float("nan"), 300, 40], [0, 0, 1755, 933]),
                ([0, 0, 11, 40], [0, 0, 1755, 933]),
                ([0, 0, 300, 0], [0, 0, 1755, 933])):
            with self.subTest(field=field, surface=surface):
                with self.assertRaises(ValueError):
                    latency.glyph_geometry(field, surface)

    def test_preceding_queued_frame_is_not_the_response(self):
        blank = bytes([0] * 24)
        glyph = bytes([200] * 24)
        frames = [{"pixels": blank}, {"pixels": blank}, {"pixels": glyph}]
        self.assertEqual(latency.first_glyph(blank, glyph, frames, 8), (2, 24))

    def test_glyph_does_not_wait_for_the_adjacent_caret_to_settle(self):
        blank = bytes([0] * 36)
        glyph = bytes([200] * 24 + [0] * 12)
        final = bytes([200] * 24 + [255] * 12)
        frames = [{"pixels": glyph}, {"pixels": final}]
        self.assertEqual(latency.first_glyph(blank, final, frames, 8), (0, 24))

    def test_glyph_discriminator_excludes_both_caret_footprints(self):
        surface = [100, 200, 1755, 933]
        crop = (134, 220, 2)
        blank_caret = latency.caret_channels([27, 20, 8, 2], surface, crop)
        final_caret = latency.caret_channels([40, 20, 8, 2], surface, crop)
        blank = bytes([180] * 3 + [0] * 33) * 2
        caret_frame = bytes([0] * 18 + [180] * 6 + [0] * 12) * 2
        glyph = bytes([0] * 3 + [200] * 15 + [0] * 18) * 2
        final = bytes([0] * 3 + [200] * 15 + [180] * 6 + [0] * 12) * 2
        frames = [{"pixels": caret_frame}, {"pixels": glyph}]
        self.assertEqual(latency.first_glyph(blank, final, frames, 8, blank_caret | final_caret),
                         (1, 30))

    def test_unread_first_character_width_refuses(self):
        for columns in (None, 0, 13, True, 8.5):
            with self.subTest(columns=columns), self.assertRaises(ValueError):
                latency.first_glyph(bytes([0] * 36), bytes([200] * 36),
                                    [{"pixels": bytes([200] * 36)}], columns)

    def test_unmeasured_never_becomes_zero_latency(self):
        for final, frames in (
                (bytes([0] * 24), [{"pixels": bytes([0] * 24)}]),
                (bytes([200] * 24), [{"pixels": bytes([0] * 24)}])):
            with self.subTest(final=final), self.assertRaises(ValueError):
                latency.first_glyph(bytes([0] * 24), final, frames, 8)


class BlankRestoration(unittest.TestCase):
    def test_blink_passes_but_persistent_pixels_outside_caret_fail(self):
        # At 1x the idle halo reaches the first column of the capture, in
        # rows one and two. This covers a fractional edge and a clipped box.
        surface = [100, 200, 1755, 933]
        crop = (134, 220, 4)
        caret = latency.caret_channels([27.5, 21.25, 7, 1.5], surface, crop)
        blank = bytes(144)
        for changed_pixel in (None, (1, 1), (0, 3)):
            with self.subTest(changed_pixel=changed_pixel):
                frames = []
                for blink in (180, 50, 0):
                    pixels = bytearray(blank)
                    for start in (36, 72):
                        pixels[start:start + 3] = bytes([blink] * 3)
                    if changed_pixel is not None:
                        column, row = changed_pixel
                        start = (row * 12 + column) * 3
                        pixels[start:start + 3] = b"\xff\xff\xff"
                    frames.append({"pixels": bytes(pixels)})
                with patch.object(latency.time, "monotonic", side_effect=(0, 1, 5, 10)):
                    captures = iter(frames)

                    def settle():
                        return latency.settled(lambda _: next(captures), Path("blank.ppm"), caret, blank)

                    if changed_pixel is None:
                        self.assertIs(settle(), frames[1])
                    else:
                        with self.assertRaises(TimeoutError):
                            settle()


if __name__ == "__main__":
    unittest.main()
