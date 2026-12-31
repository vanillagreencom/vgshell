#!/usr/bin/env python3
"""Controls for check-password-fields.py: each planted field in a scratch
tree gives the one finding it names, or none."""
import os
import subprocess
import sys
import tempfile

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CHECK = os.path.join(REPO, "scripts", "check-password-fields.py")
ENV = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C"}
HEAD = "import QtQuick\nimport qs.Ui\n"
CLEAN = HEAD + "Item {\n" + "    PasswordField { placeholderText: \"made up\" }\n" * 5 + "}\n"

CASES = [
    ("a PasswordField that is emptied and filled", "Item {\n    PasswordField { id: secret; echo: asked }\n    function go() { secret.clear(); secret.insert(0, word); }\n}\n", None),
    ("a TextField keeps its own properties", "TextField { id: name; maximumLength: 80\n    function go() { name.text = \"\"; }\n}\n", None),
    ("a masked TextField", "TextField {\n    echoMode: TextInput.Password\n}\n", "masked-field {}:4 echoMode"),
    ("a masked TextInput that can show its text", "TextInput {\n    echoMode: shown ? TextInput.Normal : TextInput.Password\n}\n", "masked-field {}:4 echoMode"),
    ("a script that masks a field", "TextField { id: name\n    function go() {\n        name.echoMode = TextInput.Password;\n    }\n}\n", "masked-field {}:5 echoMode"),
    ("a masked field built from a string", "Item {\n    property var made: Qt.createQmlObject('TextField { echoMode: 2 }', this)\n}\n", "masked-field {}:4 echoMode"),
    ("a comment that names the mode", "Item {\n    // echoMode is PasswordField's\n}\n", None),
    ("a PasswordField with a validator", "Item {\n    PasswordField {\n        validator: IntValidator { bottom: 0 }\n    }\n}\n", "password-property {}:5 validator"),
    ("a PasswordField with an input mask", "PasswordField { id: pin; inputMask: \"99\" }\n", "password-property {}:3 inputMask"),
    ("a PasswordField with a maximum length", "Item {\n    Ui.PasswordField { maximumLength: 8 }\n}\n", "password-property {}:4 maximumLength"),
    ("a PasswordField with a mask delay", "PasswordField {\n    passwordMaskDelay: 500\n}\n", "password-property {}:4 passwordMaskDelay"),
    ("a PasswordField that Escape reverts", "PasswordField { escapeReverts: true }\n", "password-property {}:3 escapeReverts"),
    ("a PasswordField with a bound text", "PasswordField {\n    text: word\n}\n", "password-property {}:4 text"),
    ("a script that sets a PasswordField's text", "Item {\n    PasswordField { id: secret }\n    function go() {\n        secret.text = \"\";\n    }\n}\n", "password-property {}:6 text"),
    ("a script that reads it", "Item {\n    PasswordField { id: secret }\n    property bool ready: secret.text === \"\"\n}\n", None),
]


def run(root):
    return subprocess.run([sys.executable, CHECK, root], capture_output=True, text=True, check=False, env=ENV)


def main():
    failed = 0

    def report(ok, name, proc):
        nonlocal failed
        failed += not ok
        print(("  ok    " if ok else "  FAIL  ") + name + ("" if ok else f"\nexit={proc.returncode}\n{proc.stdout}{proc.stderr}"))

    with tempfile.TemporaryDirectory(prefix="test-check-password-fields-") as scratch:
        clean = os.path.join(scratch, "Clean.qml")
        planted = os.path.join(scratch, "Planted.qml")
        with open(clean, "w", encoding="utf-8") as out:
            out.write(CLEAN)
        for name, text, want in CASES:
            with open(planted, "w", encoding="utf-8") as out:
                out.write(HEAD + text)
            proc = run(scratch)
            findings = [line for line in proc.stdout.splitlines() if not line.startswith("check-password-fields:")]
            report((proc.returncode, findings) == ((0, []) if want is None else (1, [want.format(planted)])), name, proc)
        os.unlink(clean)
        proc = run(scratch)
        report(proc.returncode == 2 and proc.stdout.startswith("check-password-fields: unreadable:"), "a tree with too few fields is unreadable", proc)
    print("test-check-password-fields: " + ("failing" if failed else "ok"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
