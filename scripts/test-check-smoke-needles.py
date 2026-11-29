#!/usr/bin/env python3
# loads: scripts/check-smoke-needles.py scripts/qml_source.py scripts/shell_source.py -- the controls run the check
"""Exercise the production needle reader on disposable smoke rows and sources.

The planted comment needles are must-fail controls, including values assembled
outside the edit call. An unrelated label containing a comment marker must
pass; only the matched source span decides overlap.
"""
import pathlib
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest

CHECK = pathlib.Path(__file__).with_name('check-smoke-needles.py')
SOURCE = 'Item {\n    property string url: "file://host/*literal*/"\n    // stable note\n    width: 1 /* trailing */\n}\n'


class SmokeNeedles(unittest.TestCase):
    def test_static_value_forms_and_comment_overlap(self):
        cases = [
            ('code', "edit_tree c shell/Test.qml '    width: 1' '    width: 2'\n", 0, None),
            ('literal URL', "edit_tree c shell/Test.qml '\"file://host/*literal*/\"' '\"other\"'\n", 0, None),
            ('irrelevant label', "plugin_control Test.qml '// label' '    width: 1' '    width: 2'\n", 0, None),
            ('line comment', "edit_tree c shell/Test.qml '// stable note' ''\n", 1, 'needle-comment'),
            ('block comment', "edit_tree c shell/Test.qml '1 /* trailing */' '2'\n", 1, 'needle-comment'),
            ('inside comment', "edit_tree c shell/Test.qml 'stable note' ''\n", 1, 'needle-comment'),
            ('variable', "old='// stable note'\nedit_tree c shell/Test.qml \"$old\" ''\n", 1, 'needle-comment'),
            ('concatenated variables', "a='/'\nb='/ stable note'\nold=\"$a$b\"\nedit_tree c shell/Test.qml \"$old\" ''\n", 1, 'needle-comment'),
            ('heredoc value', "old=$(cat <<'NEEDLE'\n// stable note\nNEEDLE\n)\nedit_tree c shell/Test.qml \"$old\" ''\n", 1, 'needle-comment'),
            ('forwarded parameter', "change() { local old=\"$1\"; shift; edit_tree c shell/Test.qml \"$old\" ''; }\nchange '// stable note'\n", 1, 'needle-comment'),
            ('array argument', "change() { edit_tree c \"$1\" \"$2\" ''; }\na=(shell/Test.qml '// stable note')\nchange \"${a[@]}\"\n", 1, 'needle-comment'),
            ('unresolved helper invocation', "change() { edit_tree c shell/Test.qml \"$1\" ''; }\nunknown_runner change '// stable note'\n", 2, 'needle-unreadable'),
            ('unknown value', "edit_tree c shell/Test.qml \"$unknown\" ''\n", 2, 'needle-unreadable'),
            ('computed value', "old=$(generate)\nedit_tree c shell/Test.qml \"$old\" ''\n", 2, 'needle-unreadable'),
            ('guarded shifted groups', "change() { local name=\"$1\"; shift; while (( $# >= 3 )); do\nedit_tree \"$name\" \"$1\" \"$2\" \"$3\" || return 1\nshift 3\ndone\n}\nchange c shell/Test.qml 'width: 1' '' shell/Test.qml '// stable note' ''\n", 1, 'needle-comment'),
            ('unguarded shifted groups', "change() { shift; while (( $# >= 3 )); do\nedit_tree c \"$1\" \"$2\" \"$3\"\nshift 3\ndone\n}\nchange c shell/Test.qml 'width: 1' '' shell/Test.qml '// stable note' ''\n", 1, 'needle-comment'),
            ('partial shifted group', "change() { shift; while (( $# >= 3 )); do\nedit_tree c \"$1\" \"$2\" \"$3\" || return 1\nshift 3\ndone\n}\nchange c shell/Test.qml 'width: 1' '' shell/Test.qml\n", 2, 'needle-unreadable'),
            ('unsupported shifted guard', "change() { shift; while (( $# >= 3 )); do\nedit_tree c \"$1\" \"$2\" \"$3\" || break\nshift 3\ndone\n}\nchange c shell/Test.qml 'width: 1' '' shell/Test.qml '// stable note' ''\n", 2, 'needle-unreadable'),
        ]
        for name, row, status, key in cases:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as tmp:
                root = pathlib.Path(tmp)
                rows = root / 'scripts/smoke/rows'
                rows.mkdir(parents=True)
                (root / 'shell/plugins/vgs.themes').mkdir(parents=True)
                (root / 'shell/Test.qml').write_text(SOURCE)
                (root / 'shell/plugins/vgs.themes/Test.qml').write_text(SOURCE)
                (rows / 'test.sh').write_text(row)
                result = subprocess.run([sys.executable, str(CHECK), str(root)], capture_output=True, text=True,
                                        env={'PATH': '/usr/bin:/bin', 'LC_ALL': 'C'}, timeout=30)
                self.assertEqual(result.returncode, status, result.stdout + result.stderr)
                if key:
                    self.assertTrue(result.stdout.startswith(key + ' '), result.stdout)
                else:
                    self.assertRegex(result.stdout, r'^check-smoke-needles: ok rows=1 edits=1\n$')

    def test_shared_python_overlay_quote_cannot_repeat_in_a_comment(self):
        repo = CHECK.parent.parent
        for quote in (False, True):
            with self.subTest(quote=quote), tempfile.TemporaryDirectory() as tmp:
                root = pathlib.Path(tmp)
                (root / 'scripts/smoke/rows').mkdir(parents=True)
                (root / 'scripts/smoke/rows/test.sh').write_text(':\n')
                (root / 'scripts/smoke/harness.sh').write_text("""python3 - <<'PY'
from pathlib import Path
path = Path("shell/Hosts/OverlaySurface.qml")
source = path.read_text()
old = "model: surface.inputItems"
assert source.count(old) == 1
path.write_text(source.replace(old, "model: surface.inputItems.slice(1)"))
PY
""")
                path = root / 'shell/Hosts/OverlaySurface.qml'
                path.parent.mkdir(parents=True)
                # loads: shell/Hosts/OverlaySurface.qml -- the control copies the shipped source
                shutil.copyfile(repo / 'shell/Hosts/OverlaySurface.qml', path)
                if quote:
                    path.write_text(path.read_text() + '\n// model: surface.inputItems\n')
                result = subprocess.run([sys.executable, str(CHECK), str(root)], capture_output=True, text=True,
                                        env={'PATH': '/usr/bin:/bin', 'LC_ALL': 'C'}, timeout=60)
                self.assertEqual(result.returncode, 1 if quote else 0, result.stdout + result.stderr)
                if quote:
                    self.assertRegex(
                        result.stdout,
                        r'(?m)^needle-comment .*/scripts/smoke/harness\.sh:\d+ '
                        r'target=shell/Hosts/OverlaySurface\.qml$',
                    )
                else:
                    self.assertEqual(result.stdout, 'check-smoke-needles: ok rows=1 edits=0\n')

    def test_inline_literal_and_unresolved_dependencies(self):
        programs = [
            ('literal', "p = Path('shell/Test.qml')", 'old = "width: 1"', 0, False),
            ('comment', "p = Path('shell/Test.qml')", 'old = "// stable note"', 1, False),
            ('computed', "p = Path('shell/Test.qml')", 'old = make_needle()', 0, True),
            ('unsupported assignment', "p = Path('shell/Test.qml')", 'old = "width: 1"\nif changed:\n    old = make_needle()', 0, True),
            ('dynamic input literal output', "p = Path(compute())\noutput = Path('shell/Test.qml')", 'old = "width: 1"', 0, True),
        ]
        for owner in ('harness.sh', 'tree.sh', 'rows/test.sh'):
            for name, source, assignment, status, unknown in programs:
                with self.subTest(owner=owner, name=name), tempfile.TemporaryDirectory() as tmp:
                    root = pathlib.Path(tmp)
                    (root / 'scripts/smoke/rows').mkdir(parents=True)
                    (root / 'shell').mkdir()
                    (root / 'shell/Test.qml').write_text(SOURCE)
                    (root / 'scripts/smoke/rows/test.sh').write_text(':\n')
                    (root / 'scripts/smoke' / owner).write_text("python3 - <<'PY'\nfrom pathlib import Path\n" + source + "\ntext = p.read_text()\n" + assignment + "\nassert text.count(old) == 1\np.write_text(text.replace(old, 'changed'))\nPY\n")
                    for args in ([str(root)], ['--unresolved-inputs', str(root)]):
                        result = subprocess.run([sys.executable, str(CHECK), *args], capture_output=True, text=True,
                                                env={'PATH': '/usr/bin:/bin', 'LC_ALL': 'C'}, timeout=30)
                        self.assertEqual(result.returncode, 0 if args[0].startswith('--') else status, result.stdout + result.stderr)
                        if args[0].startswith('--'):
                            self.assertEqual(bool(result.stdout), unknown, result.stdout)

    def test_missing_source_tree_cannot_certify_rows(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            rows = root / 'scripts/smoke/rows'
            rows.mkdir(parents=True)
            (rows / 'test.sh').write_text("edit_tree c shell/Test.qml 'width: 1' 'width: 2'\n")
            result = subprocess.run([sys.executable, str(CHECK), str(root)], capture_output=True, text=True,
                                    env={'PATH': '/usr/bin:/bin', 'LC_ALL': 'C'}, timeout=30)
            self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
            self.assertTrue(result.stdout.startswith('needle-unreadable '), result.stdout)

    def test_repository_discovery_covers_the_current_edit_family(self):
        result = subprocess.run([sys.executable, str(CHECK)], capture_output=True, text=True,
                                env={'PATH': '/usr/bin:/bin', 'LC_ALL': 'C'}, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        match = re.fullmatch(r'check-smoke-needles: ok rows=(\d+) edits=(\d+)\n', result.stdout)
        self.assertIsNotNone(match, result.stdout)
        rows = CHECK.parent / 'smoke/rows'
        # loads: scripts/smoke/rows/*.sh -- compare the checker report with the current row inventory
        self.assertEqual(int(match[1]), len(list(rows.glob('*.sh'))))
        read_row = runpy.run_path(str(CHECK))['Row']
        # loads: scripts/smoke/rows/idle-inhibit.sh -- the reader follows the surviving legacy edit calls
        edits = [(targets, needles) for _, targets, needles in read_row(rows / 'idle-inhibit.sh').edits()]
        self.assertIn((['bin/vgshell-idle-inhibit'], ['            if new == "" and name.startswith(":"):']), edits)
        self.assertGreaterEqual(int(match[2]), len(edits))


if __name__ == '__main__':
    unittest.main()
