#!/usr/bin/env python3
# loads: scripts/shell_source.py -- the checker subprocess imports the Bash source reader
"""Plant copy, shim and source writes in disposable smoke row sources."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

CHECK = Path(__file__).with_name("check-smoke-abandon.py")
ENV = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C.UTF-8",
       "PYTHONDONTWRITEBYTECODE": "1"}

CASES = (
    ("snapshot", 'cp -p -- "$source" "$sandbox/source-before.json" 2>/dev/null\n'
     'cp -- "$sandbox/source-before.json" "$source.next" && mv -T -- "$source.next" "$source"\n',
     [("before-snapshot", 1, 20, "missing")]),
    ("shim", 'if true; then cat 2>>"${shim:?}/fake" <<\'BODY\'\nbytes\nBODY\nfi\n',
     [("shim-write", 1, 22, "missing")]),
    ("source", 'cp -- "$sandbox/original" "$repo"/shell/Probe.qml\n',
     [("source-write", 1, 27, "missing")]),
    ("named-writers", 'mkdir -p -- "$repo/shell/Trial"\nsentinel_stand_over "$shim/tool" <"$fixture"\n',
     [("source-write", 1, 13, "missing"), ("shim-write", 2, 21, "missing")]),
    ("late", 'printf test >"$repo/shell/Probe.qml"\nsmoke_row_abandon=(restore)\n',
     [("source-write", 1, 14, "later")]),
    ("cleared", 'smoke_row_abandon=(restore)\nsmoke_row_abandon=()\nln -s -- fake "$shim/fake"\n',
     [("shim-write", 3, 15, "cleared")]),
    ("registered", 'smoke_row_abandon=(restore "$path")\ncp -- "$path" "$sandbox/config-before" 2>&1\n'
     'mv -- "$sandbox/config-before" "$path"\n',
     [("before-snapshot", 2, 15, "earlier")]),
    ("helper", 'change() { printf test >"$repo/shell/Probe.qml"; }\nsmoke_row_abandon=(restore)\nchange\n',
     [("source-write", 1, 25, "unproved disposition=review-cross-scope")]),
    # Bar Controls restores the shim with cp and uses a named coprocess.
    ("partition", 'smoke_row_abandon=(restore)\ncp -a -- "$fresh_history/shim" "$shim"\n'
     'coproc zone_held { :; }\n',
     [("shim-write", 2, 32, "unproved disposition=review-function-partition")]),
    ("two-writes", 'old_version() { printf bytes >"$shim/old.next" && mv -T -- "$shim/old.next" "$shim/old"; }\n'
     'smoke_row_abandon=(restore)\nold_version\n',
     [("shim-write", 1, 31, "unproved disposition=review-cross-scope"),
      ("shim-write", 1, 77, "unproved disposition=review-cross-scope")]),
    ("decoys", r'''# cp src "$sandbox/comment-before"
cp -- "$sandbox/input-before.json" "$sandbox/live"
cp -- "$path" "$sandbox/comparison-before.json"
cmp -- "$path" "$sandbox/comparison-before.json"
cp -- "$sandbox/comparison-before.json" "$sandbox/unrelated.json"
cp -- "$shim/tool" "$sandbox/backup"
cp -- "$repo/shell/Probe.qml" "$sandbox/backup"
mv -- "$shim/tool" "$sandbox/backup"
ln -s -- "$repo/shell/Probe.qml" "$sandbox/reader"
cp -- "$sandbox/src" "$sandbox/plain" <"$repo/shell/Probe.qml"
cp -- "$sandbox/src" "$sandbox/plain" >"$sandbox/redirect-before"
cat <"$shim/file"
cat <<<"$shim/file"
printf %s ">\$shim/file" "$repo/shell/Probe.qml"
printf %s \> "$shim/file"
printf %s "$words" >'$repo/shell/Probe.qml'
[[ "$left" > "$shim/right" ]]
cat <<'BODY'
smoke_row_abandon=(restore)
cp src "$sandbox/heredoc-before"
printf %s >"$shim/heredoc"
BODY
''', []),
    ("quoted-registration", """printf '%s\\n' 'smoke_row_abandon=(restore)'
cat <<'BODY'
smoke_row_abandon=(restore)
BODY
cp -- "$path" "$sandbox/config-before"
cp -- "$sandbox/config-before" "$path"
""", [("before-snapshot", 5, 15, "missing")]),
)


def run(directory, *options):
    return subprocess.run([sys.executable, str(CHECK), *options, str(directory)],
                          capture_output=True, text=True, env=ENV, timeout=10)


def records(result):
    return [line for line in result.stdout.splitlines() if line.startswith("smoke-abandon-")]


with tempfile.TemporaryDirectory(prefix="smoke-abandon-") as scratch:
    root = Path(scratch)
    for name, source, matches in CASES:
        folder = root / name
        folder.mkdir()
        path = folder / "row.sh"
        path.write_text(source, encoding="utf-8")
        (folder / "ignore.txt").write_text('printf ignored >"$repo/shell/Probe.qml"\n')
        unresolved = [entry for entry in matches if entry[-1] != "earlier"]
        findings = [entry for entry in unresolved if not entry[-1].startswith("unproved ")]
        expected = [
            f"smoke-abandon-{kind} {path}:{line}:{column} registration={status}"
            for kind, line, column, status in unresolved
        ]
        summary = (f"check-smoke-abandon: candidates={len(matches)} "
                   f"findings={len(findings)} unproved={len(unresolved) - len(findings)}")
        for options, blocking in (((), unresolved), (("--report",), findings)):
            result = run(folder, *options)
            assert result.returncode == int(bool(blocking)), (name, options, result)
            assert records(result) == expected, (name, options, result)
            assert result.stdout.splitlines()[-1] == summary, (name, options, result)

    empty = root / "empty"
    empty.mkdir()
    broken = root / "broken"
    broken.mkdir()
    (broken / "row.sh").write_text('echo "unfinished\n')
    unreadable = root / "unreadable"
    unreadable.mkdir()
    (unreadable / "row.sh").write_bytes(b"\xff\n")
    for directory in (root / "missing", empty, broken, unreadable):
        for options in ((), ("--report",)):
            result = run(directory, *options)
            assert result.returncode == 2 and not records(result), result
            assert result.stderr.startswith("check-smoke-abandon: unreadable: "), result

print("test-check-smoke-abandon: ok")
