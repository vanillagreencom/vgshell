#!/usr/bin/env python3
"""Hold every masked field in the shell to qs.Ui's PasswordField.

docs/architecture/secrets.md § Rules owns the rule. Read on every QML and
JavaScript file under shell/ and the vgs-plugin templates, comments aside:
  masked-field       a file other than shell/Ui/controls/PasswordField.qml
                     names `echoMode`, so it masks a field of its own. A
                     PasswordField shows its text through `echo`
  password-property  a PasswordField binds, or a script sets through that
                     field's id, a property that does not belong on it:
                     `text`, `validator`, `inputMask`, `maximumLength`,
                     `passwordMaskDelay` or `escapeReverts`
A script is judged through the field's id. Review holds a component a
plugin builds on PasswordField.

Usage: check-password-fields.py [ROOT...]
Each ROOT is a directory; the defaults are shell/ and the templates of the
vgs-plugin skill. Every finding is one line, `<rule> <file>:<line>
<property>`. The pass is `check-password-fields: ok files=<n> fields=<n>`.
Exit 0 when clean, 1 on any finding, 2 when a file cannot be read or fewer
than FLOOR fields are found, printed as
`check-password-fields: unreadable: <path>: <reason>`.
"""
import os
import re
import sys

# A check writes nothing into the tree it reads, so the shared module leaves
# no bytecode cache beside it.
sys.dont_write_bytecode = True
from qml_controls import OBJECT_ID, blocks
from qml_source import Unreadable, blank_comments, source_texts

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
ROOTS = (os.path.join(REPO, "shell"), os.path.join(REPO, ".agents", "skills", "vgs-plugin", "templates"))
OWNER = os.path.join("Ui", "controls", "PasswordField.qml")
MASK = re.compile(r"\bechoMode\b")
PROPERTY = "(text|validator|inputMask|maximumLength|passwordMaskDelay|escapeReverts)"
BINDING = re.compile(r"(?:^|(?<=[;\n]))\s*" + PROPERTY + r"\s*:")
# The shell types secrets in nine places. Fewer than this many fields means
# the reader broke, with room for a field to retire.
FLOOR = 5


def line_of(text, at):
    return text.count("\n", 0, at) + 1


def judge(path, text, findings):
    """Add the findings of one file and count the PasswordFields it declares."""
    code = blank_comments(text)
    for hit in MASK.finditer(code):
        findings.append(f"masked-field {path}:{line_of(code, hit.start())} echoMode")
    if not path.endswith(".qml"):
        return 0
    fields = [block for block in blocks(blank_comments(text, literals=False)) if (block.type or "").rpartition(".")[2] == "PasswordField"]
    for block in fields:
        own = block.own_text()
        for hit in BINDING.finditer(own):
            findings.append(f"password-property {path}:{block.own_lines[hit.start(1)]} {hit.group(1)}")
        named = OBJECT_ID.search(own)
        if named is not None:
            write = re.compile(r"(?<![\w.$])" + re.escape(named.group(1)) + r"\." + PROPERTY + r"\s*=(?!=)")
            for hit in write.finditer(code):
                findings.append(f"password-property {path}:{line_of(code, hit.start())} {hit.group(1)}")
    return len(fields)


def main(argv):
    roots = [os.path.abspath(root) for root in argv[1:]] or ROOTS
    findings, files, fields = [], 0, 0
    try:
        for root in roots:
            for path, text in source_texts(root):
                files += 1
                if path != os.path.join(root, OWNER):
                    fields += judge(path, text, findings)
        if fields < FLOOR:
            raise Unreadable(roots[0], f"fields={fields} floor={FLOOR}")
    except Unreadable as exc:
        print(f"check-password-fields: unreadable: {exc.path}: {exc.strerror}")
        return 2
    for finding in findings:
        print(finding)
    if findings:
        print(f"check-password-fields: findings={len(findings)}")
        return 1
    print(f"check-password-fields: ok files={files} fields={fields}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
