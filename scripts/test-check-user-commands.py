#!/usr/bin/env python3
"""One planted violation per rule of check-user-commands.py, the text each
rule must pass, the README "Show command" details exemption, the unreadable
trees, and the repository's own shell/ against a coverage floor. Each row builds a
throwaway shell/ holding one plugin, runs the check on it and asserts the
rule key, the location and the exit status. Each control runs its own copy
of the check with one rule removed, and a row or classification check must
fail on it."""
import concurrent.futures
import importlib.machinery
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import types

# A check loaded to read its lists compiles no bytecode into the tree.
sys.dont_write_bytecode = True

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.realpath(os.path.join(HERE, ".."))
CHECK = os.path.join(HERE, "check-user-commands.py")
ENV = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C"}
MAX_WORKERS = max(1, os.cpu_count() or 1)
RUN_SLOTS = threading.BoundedSemaphore(MAX_WORKERS)
IMPORT_LOCK = threading.Lock()
ADMITTED_LOCK = threading.Lock()
ADMITTED_CACHE = None

MANIFEST = '{ "schemaVersion": 1, "id": "acme.setup", "name": "Setup", "version": "1", "author": "a", "description": "Shows a token", "kinds": ["service"], "entryPoints": { "service": "Service.qml" } }\n'
SERVICE = 'import QtQuick\nItem {\n    property string note: "Checks the token"\n}\n'
FENCE = "```"


# Status entries of each page placement: a required and an optional
# step, a Details fact with `setup` false, a list of rows and a
# hidden entry.
STEPS = ('{ "ready": { "type": "state", "label": "Ready", "setup": true }, "extra": { "type": "state", "label": "Extra", "setup": "optional" },'
         ' "fact": { "type": "state", "label": "Fact", "setup": false }, "pairs": { "type": "rows", "label": "Pairs" },'
         ' "quiet": { "type": "state", "label": "Quiet", "hidden": true } }')


def manifest(**extra):
    text = MANIFEST.rstrip().rstrip("}")
    for key, value in extra.items():
        text += ', "' + key + '": ' + value
    return text + " }\n"


def qml(line):
    return "import QtQuick\nItem {\n" + line + "\n}\n"


def file_reference(words, path):
    script = "const m = require(process.argv[1]).load(process.argv[2]); process.stdout.write(m.fileReference(process.argv[3], process.argv[4]));"
    done = subprocess.run(["node", "-e", script, os.path.join(REPO, "bin", "lib", "qml-library.js"),
                           os.path.join(REPO, "shell", "Commons", "PageReference.js"), words, path],
                          capture_output=True, text=True, check=True, env=ENV)
    return done.stdout


FILE_LINK = file_reference("hyprland.lua", "hypr/hyprland.lua")
CAPS_LINK = file_reference("AGENTS.md", "/home/a folder (one)/AGENTS.md")


# rows: name, { file in the plugin: text }, rule key or None, location.
ROWS = [
    ("a clean plugin", {}, None, None),
    ("a manifest bare file citation", {"manifest.json": manifest(description='"Read hyprland.lua first."')}, "file-reference", "manifest.json:description"),
    ("a drawn uppercase instruction file", {"Service.qml": qml('    Label { text: "Open AGENTS.md." }')}, "file-reference", "Service.qml:3"),
    ("a home folder citation", {"Service.qml": qml('    Field { info: "Write files in ~/.local/bin." }')}, "file-reference", "Service.qml:3"),
    ("an absolute extensionless folder", {"Service.qml": qml('    Label { text: "/etc/pacman.d/hooks/" }')}, "file-reference", "Service.qml:3"),
    ("a JS prose constant", {"Logic.js": 'var NOTE = "Read config.ghostty first.";\n'}, "file-reference", "Logic.js:1"),
    ("a wrapped file citation", {"Service.qml": qml('    Label {\n        text: ready\n            ? "Done"\n            : "Check settings.json."\n    }')}, "file-reference", "Service.qml:6"),
    ("multiple file references including capitals", {"manifest.json": manifest(description=json.dumps("Read " + FILE_LINK + " and " + CAPS_LINK + "."))}, None, None),
    ("a bare filename after a file reference", {"manifest.json": manifest(description=json.dumps("Read " + FILE_LINK + " and AGENTS.md."))}, "file-reference", "manifest.json:description"),
    ("a page link does not open its filename words", {"manifest.json": manifest(description='"[AGENTS.md](page:acme.setup)"')}, "file-reference", "manifest.json:description"),
    ("a file reference helper argument", {"Service.qml": qml('    LinkText { text: "Open " + PageReference.fileReference("AGENTS.md", "/home/a/AGENTS.md") }')}, None, None),
    ("a local reference helper argument", {"Logic.js": 'function note(home) { return "Read " + homeReference("AGENTS.md", home, "/AGENTS.md"); }\n'}, None, None),
    ("an explicit file link", {"Service.qml": qml('    LinkText { text: "Open hyprland.lua."; link: "hyprland.lua" }')}, None, None),
    ("an explicit link does not cover a second filename", {"Service.qml": qml('    LinkText { text: "Open hyprland.lua and AGENTS.md."; link: "hyprland.lua" }')}, "file-reference", "Service.qml:3"),
    ("a file action supplies the route", {"manifest.json": manifest(status='{ "home": { "type": "state", "label": "Home", "actions": { "agents": { "label": "Open AGENTS.md", "file": true } } } }')}, None, None),
    ("a nonfile action supplies no file route", {"manifest.json": manifest(status='{ "home": { "type": "state", "label": "Home", "action": { "label": "Open AGENTS.md", "tui": "edit" } } }')}, "file-reference", "manifest.json:status.home.action.label"),
    ("a selected folder label", {"Service.qml": qml('    function choices() { return [{ label: "~/Jarvis", value: "~/Jarvis" }]; }')}, None, None),
    ("a different label is still prose", {"Service.qml": qml('    function choices() { return [{ label: "Read ~/Jarvis", value: "none" }]; }')}, "file-reference", "Service.qml:3"),
    ("a CodeLine path is technical data", {"Service.qml": qml('    CodeLine { text: "~/.config/vgshell/shell.json" }')}, None, None),
    ("a program argument is data", {"Logic.js": 'function run() { proc(["cat", "/etc/a.conf"]); }\n'}, None, None),
    ("URLs API routes config syntax and units", {"Service.qml": qml('    Label { text: "See https://example.org/a.json and https://example.org/docs/ for KB/s." }\n    property string route: "/v1/messages"\n    property string config: "source = /etc/hypr/a.conf"')}, None, None),
    ("a comment is not a file citation", {"Service.qml": qml('    // Open AGENTS.md.')}, None, None),
    ("a README step to run a command", {"README.md": "# Setup\n\n1. Run `vsys warden install` once.\n"}, "instruction", "README.md:3"),
    ("an instruction after a comma and or", {"README.md": "Open it from the launcher, or run `vgshell ipc call acme.setup invoke go \"\"`.\n"}, "instruction", "README.md:1"),
    ("an instruction to type at a command's prompt", {"docs.md": "Type the token at `secret-tool`'s prompt.\n"}, "instruction", "docs.md:1"),
    ("an instruction to paste a command", {"README.md": "Paste `sudo pacman -S gum` into a terminal.\n"}, "instruction", "README.md:1"),
    ("an instruction whose code holds a dot", {"README.md": "Then run `vgshell plugin enable acme.setup` again.\n"}, "instruction", "README.md:1"),
    ("an instruction past a dotted name", {"README.md": "Run the acme.setup step with `vgshell plugin enable acme.setup`.\n"}, "instruction", "README.md:1"),
    ("a verb inside a word opens no clause", {"README.md": "Each open runs `vsys --once --summary` once.\n"}, None, None),
    ("an instruction naming code that is no command", {"README.md": "Type a key such as `SUPER+SHIFT+M`.\n"}, None, None),
    ("a command named without an instruction", {"README.md": "The service runs `vgshell doctor --json` at start.\n"}, None, None),
    ("a noun run opens no clause", {"README.md": "A run that fails is logged as `agent-warden: summary=...`.\n"}, None, None),
    ("a shell block of a command", {"README.md": "Store it with:\n\n" + FENCE + "bash\nsecret-tool store service acme account a\n" + FENCE + "\n"}, "shell-block", "README.md:3"),
    ("an untagged block of a command", {"README.md": "Install:\n\n" + FENCE + "\n$ sudo pacman -S gum\n" + FENCE + "\n"}, "shell-block", "README.md:3"),
    ("a block of a script that is no command", {"README.md": "A caller waits:\n\n" + FENCE + "bash\nuntil [[ -s $done ]]; do sleep 0.05; done\n" + FENCE + "\n"}, None, None),
    ("a block of another language", {"README.md": "The layer writes:\n\n" + FENCE + "lua\nvgshell.rule()\n" + FENCE + "\n"}, None, None),
    ("an instruction inside a code block is the block's", {"README.md": FENCE + "text\nRun `gum` now.\n" + FENCE + "\n"}, None, None),
    ("README Show command details", {"README.md": "Settings offers Set up.\n\n<details><summary>Show command</summary>\n\nRun `vsys warden install`.\n\n" + FENCE + "bash\nvsys warden install\n" + FENCE + "\n\n</details>\n"}, None, None),
    ("a disclosure under another summary", {"README.md": "<details><summary>More</summary>\n\n" + FENCE + "bash\nvsys warden install\n" + FENCE + "\n\n</details>\n"}, "shell-block", "README.md:3"),
    ("an agent skill names the commands its agent runs", {"skills/diagnose/SKILL.md": "Run `vgshell plugin enable acme.setup` once.\n"}, None, None),
    ("a SKILL.md outside skills/<name>/ is read", {"docs/SKILL.md": "Run `vgshell plugin enable acme.setup` once.\n"}, "instruction", "docs/SKILL.md:1"),
    ("another file beside an agent skill is read", {"skills/diagnose/notes.md": "Run `vgshell plugin enable acme.setup` once.\n"}, "instruction", "skills/diagnose/notes.md:1"),
    ("a manifest hint telling the user to run a command", {"manifest.json": manifest(capabilities='["status"]', status='{ "a": { "type": "text", "label": "A", "hint": "Run loginctl enable-linger once" } }')}, "instruction", "manifest.json:status.a.hint"),
    ("a manifest named action label telling the user to run a command", {"manifest.json": manifest(capabilities='["status"]', status='{ "a": { "type": "state", "label": "A", "actions": { "fix": { "label": "Fix", "tui": "fix" }, "linger": { "label": "Run loginctl enable-linger once", "tui": "fix" } } } }')}, "instruction", "manifest.json:status.a.actions.linger.label"),
    ("a manifest handoff label", {"manifest.json": manifest(capabilities='["handoff"]', handoffs='{ "compose": { "label": "Jarvis" } }')}, None, None),
    ("a manifest handoff label telling the user to run a command", {"manifest.json": manifest(capabilities='["handoff"]', handoffs='{ "compose": { "label": "Run vgshell doctor" } }')}, "instruction", "manifest.json:handoffs.compose.label"),
    ("a manifest handoff label naming an unlinked page", {"manifest.json": manifest(capabilities='["handoff"]', handoffs='{ "compose": { "label": "Open Jarvis settings" } }')}, "page-reference", "manifest.json:handoffs.compose.label"),
    ("a manifest enum option label telling the user to run a command", {"manifest.json": manifest(schema='{ "mode": { "type": "enum", "label": "Mode", "options": [{ "value": "a", "label": "Run sudo pacman -S gum" }] } }')}, "instruction", "manifest.json:schema.mode.options.0.label"),
    ("a VPN requirement label telling the user to run a command", {"manifest.json": manifest(requirements='[{ "nmVpn": { "service": "org.freedesktop.NetworkManager.openvpn", "label": "Run sudo reboot" }, "purpose": "Connects profiles" }]')}, "instruction", "manifest.json:requirements.0.nmVpn.label"),
    ("a library requirement's label telling the user to run a command", {"manifest.json": manifest(requirements='[{"library":"libfixture.so.6","label":"Run sudo reboot","optional":true,"purpose":"Map"}]')}, "instruction", "manifest.json:requirements.0.label"),
    ("a library requirement's purpose telling the user to run a command", {"manifest.json": manifest(requirements='[{"library":"libfixture.so.6","optional":true,"purpose":"Run sudo reboot"}]')}, "instruction", "manifest.json:requirements.0.purpose"),
    ("a manifest list item's enum option label telling the user to run a command", {"manifest.json": manifest(schema='{ "rows": { "type": "list", "label": "Rows", "items": { "kind": { "type": "enum", "label": "Kind", "options": [{ "value": "a", "label": "Run sudo pacman -S gum" }] } } } }')}, "instruction", "manifest.json:schema.rows.items.kind.options.0.label"),
    ("a manifest description telling the user to run code", {"manifest.json": manifest(description='"Shows a token. Run `vgshell doctor` first"')}, "instruction", "manifest.json:description"),
    ("a manifest hold bind is boolean data", {"manifest.json": manifest(capabilities='["shortcut"]', hyprland='{ "binds": [{ "shortcut": "talk", "key": "SUPER+code:108", "hold": true }] }')}, None, None),
    ("a manifest tap bind is boolean data", {"manifest.json": manifest(capabilities='["shortcut"]', hyprland='{ "binds": [{ "shortcut": "tap", "key": "code:108", "tap": true }] }')}, None, None),
    ("a drawn QML string naming a command", {"Service.qml": qml('    property string hint: "Off; `vgshell plugin enable " + id + "` brings it back"')}, "code-command", "Service.qml:3"),
    ("a drawn text naming a command", {"Service.qml": qml('    Label { text: "Paste it with `secret-tool store`" }')}, "code-command", "Service.qml:3"),
    ("a Field's info naming a command", {"Service.qml": qml('    Field { info: "Off; `vgshell plugin enable acme.setup` brings it back" }')}, "code-command", "Service.qml:3"),
    ("a log line naming a command", {"Service.qml": qml('    Component.onCompleted: console.warn("acme: refused; start it with `vgshell run`")')}, None, None),
    ("a log line telling the user to run a command", {"Service.qml": qml('    Component.onCompleted: console.warn("acme: refused: run vgshell doctor")')}, "instruction", "Service.qml:3"),
    ("a JavaScript notice telling the user to run a command", {"Logic.js": '.pragma library\nfunction warn(shell) { shell.notify.send({ title: "Token missing", message: "Run `secret-tool store` to add it" }); }\n'}, "instruction", "Logic.js:2"),
    ("a notify message holding a bare command", {"Service.qml": qml('    function warn() { shell.notify.send({ message: "vgshell plugin enable acme.setup", title: "Token missing" }); }')}, "code-command", "Service.qml:3"),
    ("a command in a comment", {"Service.qml": qml('    // Run `vgshell doctor` to see it.')}, None, None),
    ("a command named by its path", {"README.md": "Run `bin/vgshell plugin enable acme.setup` once.\n"}, "instruction", "README.md:1"),
    ("a command as the subject of a verb that says what it does", {"README.md": "After a crash, `vgshell run` starts the shell again.\n"}, None, None),
    ("a command as the clause's subject", {"README.md": "Turn it off in Settings; `bin/vgshell plugin enable acme.setup` brings it back.\n"}, "instruction", "README.md:1"),
    ("a step that says use", {"README.md": "Use `vgshell doctor` to see what is missing.\n"}, "instruction", "README.md:1"),
    ("a step that says install with", {"README.md": "Install with `paru -S acme-tool` first.\n"}, "instruction", "README.md:1"),
    ("a step that says call", {"Logic.js": '.pragma library\nvar NOTE = "Call vgshell ipc call acme.setup invoke go";\n'}, "instruction", "Logic.js:2"),
    ("a bare command in a drawn string", {"Service.qml": qml('    Label { text: "vgshell plugin enable acme.setup" }')}, "code-command", "Service.qml:3"),
    ("a bare command as a CodeLine's text", {"Service.qml": qml('    CodeLine { text: "vgshell doctor" }')}, "code-command", "Service.qml:3"),
    ("drawn prose that opens with a command's name", {"Service.qml": qml('    Label { text: "vsys sees nothing wrong on this computer." }')}, None, None),
    ("a drawn state that opens with a command's name", {"Service.qml": qml('    Label { text: "loginctl did not answer" }')}, None, None),
    ("a template literal telling the user to run a command", {"Logic.js": '.pragma library\nvar NOTICE = { title: "Missing", message: `Run vgshell doctor for ${name}` };\n'}, "instruction", "Logic.js:2"),
    ("a drawn template literal holding a command", {"Service.qml": qml('    Label { text: `vgshell plugin enable ${id}` }')}, "code-command", "Service.qml:3"),
    ("a drawn binding wrapped over lines", {"Service.qml": qml('    Label {\n        text: ready\n            ? "Done"\n            : "`vgshell doctor` shows it"\n    }')}, "code-command", "Service.qml:6"),
    ("a TUI script's drawn line telling the user to run a command", {"tui/setup.sh": "#!/usr/bin/env bash\nsource \"$VGS_TUI_LIB\"\nvgs_tui_warn \"Run vgshell plugin enable acme.setup to finish.\"\n"}, "instruction", "tui/setup.sh:3"),
    ("a command a TUI line's verb takes after or", {"tui/setup.sh": "#!/usr/bin/env bash\nsource \"$VGS_TUI_LIB\"\nvgs_tui_warn \"Run this again, or vgshell plugin disable acme.setup, to end it.\"\n"}, "instruction", "tui/setup.sh:3"),
    ("a TUI script's comment and other output are not read", {"tui/setup.sh": "#!/usr/bin/env bash\nsource \"$VGS_TUI_LIB\"\n# vgs_tui_warn \"Run vgshell doctor first.\"\nprintf 'Run vgshell doctor first.\\n'\nvgs_tui_step \"Checking the token\"\n"}, None, None),
    ("a core TUI script's drawn line", {"../../../bin/vgshell-acme": "#!/usr/bin/env bash\nsource \"lib/tui.sh\"\nvgs_tui_warn \"Run vgshell doctor to check it.\"\n"}, "instruction", "bin/vgshell-acme:3"),
    ("a secrets label telling the user to run a command", {"manifest.json": manifest(capabilities='["secrets"]', secrets='{ "service": "acme", "label": "Run `vgshell doctor` first" }')}, "instruction", "manifest.json:secrets.label"),
    ("a manifest hint naming a Settings path", {"manifest.json": manifest(capabilities='["status"]', status='{ "a": { "type": "text", "label": "A", "hint": "Choose a model in Settings > Model." } }')}, "page-reference", "manifest.json:status.a.hint"),
    ("a string naming a section of a page", {"Logic.js": '.pragma library\nvar NOTE = "Install it under Extras to use it.";\n'}, "page-reference", "Logic.js:2"),
    ("a string naming the Plugins window as a place", {"Logic.js": '.pragma library\nvar NOTE = "Turn it on in Plugins.";\n'}, "page-reference", "Logic.js:2"),
    ("a string naming a page by its name", {"Service.qml": qml('    Label { text: "Select Connect on the Token Store page." }')}, "page-reference", "Service.qml:3"),
    ("a TUI line naming a page and its button", {"tui/setup.sh": "#!/usr/bin/env bash\nsource \"$VGS_TUI_LIB\"\nvgs_tui_error \"Setup failed. Open Setup settings and select Set up to try again.\"\n"}, None, None),
    ("a page named by the words of a page reference", {"manifest.json": manifest(capabilities='["status"]', status='{ "a": { "type": "text", "label": "A", "hint": "Choose a model on the [Setup page in Settings](page:acme.setup)." } }')}, None, None),
    ("a page reference whose target the next literal adds", {"Service.qml": qml('    Label { text: "Turn it on [in Plugins](page:" + id + ")." }')}, None, None),
    ("a page named by the words of a manifest link", {"manifest.json": manifest(schema='{ "a": { "type": "boolean", "label": "A", "description": "Open the Account page.", "link": { "text": "Account page", "url": "https://example.org/account" } } }')}, None, None),
    ("a nonexistent bare page target in a manifest", {"manifest.json": manifest(description='"Open [w](page:vgs.nosuch)."')}, "page-reference-target", "manifest.json:description"),
    ("a nonexistent tab target in a manifest", {"manifest.json": manifest(description='"Open [w](page:vgs.nosuch/Details)."')}, "page-reference-target", "manifest.json:description"),
    ("a nonexistent field target in a manifest", {"manifest.json": manifest(description='"Open [w](page:vgs.nosuch/Settings/home)."')}, "page-reference-target", "manifest.json:description"),
    ("a nonexistent page target in QML", {"Service.qml": qml('    Label { text: "[w](page:vgs.nosuch)" }')}, "page-reference-target", "Service.qml:3"),
    ("a nonexistent tab target in JavaScript", {"Logic.js": '.pragma library\nvar NOTE = "[w](page:vgs.nosuch/Details)";\n'}, "page-reference-target", "Logic.js:2"),
    ("an existing page target with a tab", {"Service.qml": qml('    Label { text: "[Setup page](page:acme.setup/Settings)" }')}, None, None),
    ("a field target naming no field of its plugin", {"manifest.json": manifest(description='"Open [w](page:acme.setup/Settings/nosuch)."')}, "page-reference-field", "manifest.json:description"),
    ("a field target in QML naming no field", {"Service.qml": qml('    Label { text: "[Home](page:acme.setup/Settings/nosuch)" }')}, "page-reference-field", "Service.qml:3"),
    ("an existing field target", {"manifest.json": manifest(schema='{ "a": { "type": "boolean", "label": "A" } }', description='"Open [w](page:acme.setup/Settings/a)."')}, None, None),
    ("a Keys target on a page that draws its Keys section", {"manifest.json": manifest(capabilities='["shortcut"]', hyprland='{ "binds": [{ "shortcut": "go", "key": "SUPER+G" }] }', description='"Open [w](page:acme.setup/Settings/Keys)."')}, None, None),
    ("a Keys target on a page with no key", {"manifest.json": manifest(description='"Open [w](page:acme.setup/Settings/Keys)."')}, "page-reference-field", "manifest.json:description"),
    ("an Attention target on a page with a step", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Settings/Attention)."')}, None, None),
    ("an Attention target on a page with nothing to set up", {"manifest.json": manifest(description='"Open [w](page:acme.setup/Settings/Attention)."')}, "page-reference-field", "manifest.json:description"),
    ("a Settings target naming its required step", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Settings/ready)."')}, None, None),
    ("a Settings target naming its optional step", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Settings/extra)."')}, None, None),
    ("a Settings target naming required tools", {"manifest.json": manifest(requirements='[{"command":"fixture","purpose":"Enables the fixture"}]', description='"Open [w](page:acme.setup/Settings/tool:fixture)."')}, None, None),
    ("a Settings target naming optional tools", {"manifest.json": manifest(requirements='[{"command":"fixture","optional":true,"purpose":"Enables an optional feature"}]', description='"Open [w](page:acme.setup/Settings/tool:fixture)."')}, None, None),
    ("a Settings target naming request-only tools", {"manifest.json": manifest(requirements='[{"command":"fixture","optional":true,"requestOnly":true,"purpose":"Enables an optional feature"}]', description='"Open [w](page:acme.setup/Settings/tool:fixture)."')}, "page-reference-field", "manifest.json:description"),
    ("a Settings target naming a Details fact", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Settings/fact)."')}, "page-reference-field", "manifest.json:description"),
    ("a Details target naming a fact", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Details/fact)."')}, None, None),
    ("a Details target naming a step", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Details/ready)."')}, "page-reference-field", "manifest.json:description"),
    ("a Details target naming a list of rows", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Details/pairs)."')}, "page-reference-field", "manifest.json:description"),
    ("a Details target naming a hidden entry", {"manifest.json": manifest(status=STEPS, description='"Open [w](page:acme.setup/Details/quiet)."')}, "page-reference-field", "manifest.json:description"),
    ("a target completed after a literal plugin prefix", {"Service.qml": qml('    Label { text: "[Setup page](page:vgs.nosuch" + id + ")" }')}, None, None),
    ("a template argument target", {"Service.qml": qml('    Label { text: `[Setup page](page:${id}/Settings)` }')}, None, None),
    ("an empty target opens the plugin list", {"Service.qml": qml('    Label { text: "[Plugins](page:)" }')}, None, None),
]


def build(tmp, files):
    plugin = os.path.join(tmp, "shell", "plugins", "acme.setup")
    os.makedirs(plugin)
    base = {"manifest.json": MANIFEST, "Service.qml": SERVICE}
    base.update(files)
    for name, text in base.items():
        os.makedirs(os.path.dirname(os.path.join(plugin, name)), exist_ok=True)
        with open(os.path.join(plugin, name), "w", encoding="utf-8") as fh:
            fh.write(text)
    return os.path.join(tmp, "shell")


def run_command(args, **kwargs):
    with RUN_SLOTS:
        return subprocess.run(args, **kwargs)


def run(check, root):
    return run_command([sys.executable, check, root], capture_output=True, text=True, env=ENV)


def row_failure(check, row):
    name, files, rule, where = row
    with tempfile.TemporaryDirectory() as tmp:
        done = run(check, build(tmp, files))
    lines = done.stdout.splitlines()
    if rule is None:
        if done.returncode != 0 or not lines or not lines[-1].startswith("check-user-commands: ok "):
            return f"{name}: want a pass, got exit {done.returncode}: {done.stdout.strip()} {done.stderr.strip()}"
        return None
    # A core script sits in bin/ beside the plugins' shell/.
    fragment = os.sep + where if where.startswith("bin" + os.sep) else os.sep + "acme.setup" + os.sep + where
    found = [line for line in lines if line.startswith(rule + " ") and fragment in line]
    if done.returncode != 1 or len(found) != 1:
        return f"{name}: want one {rule} at {where} and exit 1, got exit {done.returncode}: {done.stdout.strip()} {done.stderr.strip()}"
    return None


def rows_hold(check):
    """The failures of every row against CHECK, as lines."""
    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as executor:
        return [failure for failure in executor.map(lambda row: row_failure(check, row), ROWS) if failure]


def first_row_failure(check):
    for row in ROWS:
        failure = row_failure(check, row)
        if failure:
            return failure
    return None


# Where the judge's key lists sit in a manifest: a path, whether a `*`
# key or index comes between it and the keys, and the list. A key whose path
# is here is a table of keys, not a value.
NESTED = {
    ("schema",): (True, "SCHEMA_ENTRY_KEYS"),
    ("status",): (True, "STATUS_ENTRY_KEYS"),
    ("status", "*", "action"): (False, "STATUS_ACTION_KEYS"),
    ("requirements",): (True, "REQUIREMENT_KEYS"),
    ("requirements", "*", "dbus"): (False, "REQUIREMENT_DBUS_KEYS"),
    ("requirements", "*", "nmVpn"): (False, "REQUIREMENT_NM_VPN_KEYS"),
    ("tui",): (True, "TUI_KEYS"),
    ("tui", "*", "entry"): (False, "TUI_ENTRY_KEYS"),
    ("menu",): (True, "MENU_ROW_KEYS"),
    ("menu", "*", "toggle"): (False, "MENU_TOGGLE_KEYS"),
    ("secrets",): (False, "SECRETS_KEYS"),
    ("hyprland",): (False, "HYPRLAND_KEYS"),
    ("hyprland", "binds"): (True, "HYPRLAND_BIND_KEYS"),
    ("hyprland", "layerRules"): (True, "HYPRLAND_RULE_KEYS"),
}


def load_admitted_paths():
    """Every leaf path of a manifest PluginLogic admits, from its key lists."""
    names = ["MANIFEST_KEYS"] + sorted({name for _star, name in NESTED.values()})
    script = "const m = require(process.argv[1]).load(process.argv[2]); const out = {}; for (const n of process.argv.slice(3)) out[n] = m[n]; process.stdout.write(JSON.stringify(out));"
    done = run_command(["node", "-e", script, os.path.join(REPO, "bin", "lib", "qml-library.js"), os.path.join(REPO, "shell", "Core", "PluginLogic.js")] + names, capture_output=True, text=True, env=ENV)
    lists = json.loads(done.stdout)
    missing = [n for n in names if not isinstance(lists.get(n), list)]
    if done.returncode != 0 or missing:
        return None, f"the judge's key lists did not load: exit {done.returncode} missing={missing} {done.stderr.strip()}"
    leaves = []

    def expand(path):
        if path in NESTED:
            star, name = NESTED[path]
            for key in lists[name]:
                expand(path + (("*",) if star else ()) + (key,))
        else:
            leaves.append(path)
    for key in lists["MANIFEST_KEYS"]:
        expand((key,))
    return leaves, ""


def admitted_paths():
    global ADMITTED_CACHE
    with ADMITTED_LOCK:
        if ADMITTED_CACHE is None:
            ADMITTED_CACHE = load_admitted_paths()
        return ADMITTED_CACHE


def fields_unclassified(check):
    """Each admitted leaf path CHECK names in neither FIELDS nor EXEMPT, as
    lines; a pattern that runs on past a leaf, as schema.*.options.* does,
    names it."""
    loader = importlib.machinery.SourceFileLoader("check_user_commands_" + str(abs(hash(check))), check)
    module = types.ModuleType(loader.name)
    module.__file__ = check
    with IMPORT_LOCK:
        saved_qml_source = sys.modules.pop("qml_source", None)
        sys.path.insert(0, os.path.dirname(check))
        try:
            loader.exec_module(module)
        finally:
            sys.path.pop(0)
            if saved_qml_source is None:
                sys.modules.pop("qml_source", None)
            else:
                sys.modules["qml_source"] = saved_qml_source
    leaves, error = admitted_paths()
    if leaves is None:
        return [error]
    named = list(module.FIELDS) + list(module.EXEMPT)
    return [".".join(leaf) + ": named in neither FIELDS nor EXEMPT" for leaf in leaves if not any(tuple(p[:len(leaf)]) == leaf for p in named)]


def repository_shell_failures():
    failures = []
    # The repository's own shell/ passes, over a floor that proves the walk
    # read the tree: the plugins' Markdown and manifests and the shipped QML.
    done = run(CHECK, os.path.join(REPO, "shell"))
    summary = re.match(r"check-user-commands: ok files=(\d+) strings=(\d+) heads=(\d+)$", done.stdout.strip().splitlines()[-1] if done.stdout.strip() else "")
    if done.returncode != 0 or summary is None:
        failures.append(f"the repository's shell/: want a pass, got exit {done.returncode}: {done.stdout.strip()}")
    elif int(summary.group(1)) < 150 or int(summary.group(2)) < 5000 or int(summary.group(3)) < 20:
        failures.append(f"the repository's shell/: the walk read too little, files={summary.group(1)} strings={summary.group(2)} heads={summary.group(3)}: an extractor is broken")
    return failures


def unreadable_json_failures():
    with tempfile.TemporaryDirectory() as tmp:
        done = run(CHECK, build(tmp, {"manifest.json": "{ not json"}))
    if done.returncode != 2 or "check-user-commands: unreadable: " not in done.stdout:
        return [f"a manifest that is no JSON: want unreadable and exit 2, got exit {done.returncode}: {done.stdout.strip()}"]
    return []


def missing_root_failures():
    with tempfile.TemporaryDirectory() as tmp:
        done = run(CHECK, os.path.join(tmp, "missing"))
    if done.returncode != 2 or "check-user-commands: unreadable: " not in done.stdout:
        return [f"a root without plugins/: want unreadable and exit 2, got exit {done.returncode}: {done.stdout.strip()}"]
    return []


def plugin_argument_failures():
    # One plugin directory alone, as `vgs-plugin check` passes it, is read the
    # same way.
    with tempfile.TemporaryDirectory() as tmp:
        root = build(tmp, {"README.md": "Run `vsys warden install` once.\n"})
        done = run_command([sys.executable, CHECK, "--plugin", os.path.join(root, "plugins", "acme.setup")], capture_output=True, text=True, env=ENV)
    if done.returncode != 1 or not re.search(r"^instruction \S*/acme\.setup/README\.md:1 ", done.stdout, re.M):
        return [f"--plugin: want the README's instruction and exit 1, got exit {done.returncode}: {done.stdout.strip()}"]
    return []


def plugin_target_failures():
    failures = []
    for target, status in (("acme.sibling", 0), ("vgs.nosuch", 1)):
        with tempfile.TemporaryDirectory() as tmp:
            root = build(tmp, {"Service.qml": qml('    Label { text: "[w](page:' + target + '/Settings)" }')})
            os.mkdir(os.path.join(root, "plugins", "acme.sibling"))
            # A file with the target's name is not a plugin directory.
            with open(os.path.join(root, "plugins", "vgs.nosuch"), "w") as file:
                file.write("")
            done = run_command([sys.executable, CHECK, "--plugin", os.path.join(root, "plugins", "acme.setup")], capture_output=True, text=True, env=ENV)
        targets = [line for line in done.stdout.splitlines() if line.startswith("page-reference-target ")]
        if done.returncode != status or bool(targets) != (status == 1):
            failures.append(f"--plugin target={target}: want exit {status}, got exit {done.returncode}: {done.stdout.strip()}")
    return failures


# Controls: a copy of the check with one rule removed, beside a copy of the
# modules it loads, must fail the rows. The copy reads the heads from this
# repository, as the check does.
CONTROLS = [
    ("the file-reference rule", '            findings.append(("file-reference", path, where, text.strip()[:120]))', "            pass"),
    ("the instruction rule", "        findings.append((\"instruction\", path, line_of(prose, index), excerpt))", "        pass"),
    ("the shell-block rule", "if lang in SHELL_FENCES and body and first_word(body[0]) in heads:", "if False:"),
    ("the code-command rule", "                    findings.append((\"code-command\", path, line, value.strip()[:120]))", "                    pass"),
    ("the manifest strings", "            for _index, excerpt in instructions(text, heads, True):\n                findings.append((\"instruction\", path, where, excerpt))", "            pass"),
    ("the README Show command details exemption", "text = blank(read(path), DETAILS)", "text = read(path)"),
    ("the agent skill exemption", ' and not agent_skill(d, os.path.join(current, f))', ''),
    ("the drawn-property reach of code-command", "if DRAWN_BEFORE.search(masked, start, literal.start()) is None:", "if False:"),
    ("a notify message is drawn", '"title", "message", "label"', '"title", "label"'),
    ("a Field's info is drawn", '"hint", "info", "error"', '"hint", "error"'),
    ("a command named by its path", 'return os.path.basename(match.group(0).rstrip("/")) if match else ""', 'return match.group(0) if match else ""'),
    ("a command as the clause's subject", "    for match in SUBJECT.finditer(text):\n", "    for match in []:\n"),
    ("the verbs use, call and install with", ', "use", "call", r"install\\s+with")', ")"),
    ("a bare command in a drawn string", "if inline_named or opens_with_command(", "if inline_named or False and opens_with_command("),
    ("a CodeLine's text is copied", 'enclosing_type(masked, literal.start()) == "CodeLine"', "False"),
    ("drawn prose is no command line", "    return copied or (not text.endswith(", "    return True or (not text.endswith("),
    ("template literals", 'LITERAL = re.compile(STRING.pattern + r"|`(?:[^`\\\\]|\\\\.)*`", re.S)', "LITERAL = re.compile(STRING.pattern, re.S)"),
    ("a literal's binding reaches back over wrapped lines", "                start = statement_start(masked, literal.start())\n", "                start = masked.rfind(\"\\n\", 0, literal.start()) + 1\n"),
    ("a user-facing manifest key is read", '    ("secrets", "label"),\n)', ")"),
    ("a named action's label is read", '("status", "*", "action", "label"), ("status", "*", "actions", "*", "label"),', '("status", "*", "action", "label"),'),
    ("a handoff label is read", '("handoffs", "*", "label"),', '("handoffs", "*"),'),
    ("an enum option's label is read", '("schema", "*", "options", "*", "label"), ', '("schema", "*", "options", "*"), '),
    ("a list item's enum option label is read", '("schema", "*", "items", "*", "options", "*", "label"), ', '("schema", "*", "items", "*", "options", "*"), '),
    ("every admitted manifest key is classified", '("license",), ("icon",), ("kinds",)', '("license",), ("kinds",)'),
    ("a field problem status name is classified as data", '("schema", "*", "problem"), ', ''),
    ("setup blocker keys are classified as data", '    ("schema", "*", "blockedBySetup"),\n', ''),
    ("a hold flag is classified as data", '("hyprland", "binds", "*", "hold"), ', ''),
    ("a tap flag is classified as data", '("hyprland", "binds", "*", "tap"), ', ''),
    ("a clause after or", "|\\b(?:or|then)\\s+)(", ")("),
    ("inline code past a dot", "[.!?;](?=[^\\s`])|", ""),
    ("the TUI scripts' drawn text", "                findings.append((\"instruction\", path, line_of(code, call.start()), excerpt))", "                pass"),
    ("the core's TUI scripts", "    if core and os.path.isdir(bin_dir):", "    if False:"),
    ("a whole-line comment is not read", "    code = blank(read(path), SH_COMMENT)", "    code = read(path)"),
    ("a command the verb takes after or", "            named = any(first_word(word) in heads for word in ALTERNATIVE.findall(rest))", "            named = False"),
    ("the heads floor", "if len(heads) < HEADS_FLOOR or any(h not in heads for h in REQUIRED_HEADS):", "if False:"),
    ("the page-reference rule", "        findings.append((\"page-reference\", path, where, excerpt))", "        pass"),
    ("a manifest string's page reference", "                pages.append((path, where, excerpt))", "                pass"),
    ("a string literal's page reference", "                    pages.append((path, line, excerpt))", "                    pass"),
    ("a literal target needs a plugin directory", "            if target.group(1) not in targets:", "            if False:"),
    ("a tab target needs a plugin directory", r'(?:/(Settings|Details)/([^\s()/$]+)|/[^\s()/$]+)?\)', r'\)'),
    ("a field target needs a plugin directory", r'/(Settings|Details)/([^\s()/$]+)|', r''),
    # Where a tab places a row is the page's judges' rule (bin/lib/page-rows.js,
    # Steps.js), which their own suites pin; the check holds a reference to
    # the rows of the tab it names.
    ("a field target needs a row of its tab", "if target.group(3) not in rows.get(target.group(1), {}).get(target.group(2), []):", "if False:"),
    ("a field target reads the rows of its own tab", ".get(target.group(2), []):", '.get("Settings", []):'),
    ("a terminal line is not a page link", "            words += 1\n", '            words += 1\n            for excerpt in page_references(word.group(0)[1:-1]):\n                findings.append(("page-reference", path, line_of(code, call.start()), excerpt))\n'),
    ("a page reference's words are a link", "    plain = blank(text, PAGE_LINK)", "    plain = text"),
    ("a manifest link's words are a link", "        plain = plain.replace(linked, \" \" * len(linked))", "        pass"),
]


def rooted_check_source():
    source = open(CHECK, encoding="utf-8").read()
    needle = 'REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))'
    rooted = source.replace(needle, "REPO = " + repr(REPO))
    if rooted == source:
        return None, "controls: the check's REPO line was not found to root the copies"
    return rooted, None


def write_check_copy(tmp, text):
    scripts = os.path.join(tmp, "scripts")
    os.makedirs(scripts)
    os.makedirs(os.path.join(tmp, "bin"))
    shutil.copy(os.path.join(HERE, "qml_source.py"), scripts)
    os.symlink(os.path.join(REPO, "bin", "vgshell-scan"), os.path.join(tmp, "bin", "vgshell-scan"))
    path = os.path.join(scripts, "check-user-commands.py")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    return path


def mutant_is_caught(mutant):
    if fields_unclassified(mutant):
        return True
    return first_row_failure(mutant) is not None


def control_failure(rooted, control):
    label, needle, replacement = control
    count = rooted.count(needle)
    if count != 1:
        return f"control {label}: the text to replace occurs {count} times, want 1"
    with tempfile.TemporaryDirectory() as tmp:
        mutant = write_check_copy(tmp, rooted.replace(needle, replacement))
        if label == "the file-reference rule":
            # Removing only the refusal must let the same bare citation
            # through the real manifest/source entry point. The row below
            # then proves the suite rejects that lost protection.
            with tempfile.TemporaryDirectory() as tree:
                done = run(mutant, build(tree, {"Service.qml": qml('    Label { text: "Open AGENTS.md." }')}))
            if done.returncode != 0:
                return f"control {label}: bare fixture did not pass with the rule removed: exit {done.returncode}: {done.stdout.strip()}"
        if label == "the heads floor":
            # A copy that reads no bin/ and no manager must be refused by
            # the floor; without it, the copy passes on too few heads.
            with open(mutant, encoding="utf-8") as fh:
                text = fh.read()
            text = text.replace("heads = set(manager_heads())", "heads = set()").replace('os.listdir(os.path.join(REPO, "bin"))', "[]")
            with open(mutant, "w", encoding="utf-8") as fh:
                fh.write(text)
            with tempfile.TemporaryDirectory() as tree:
                done = run(mutant, build(tree, {}))
            if done.returncode != 0:
                return f"control {label}: the copy without the floor still refused a tree read against too few heads: {done.stdout.strip()}"
            return None
        if not mutant_is_caught(mutant):
            return f"control {label}: the rows passed on a copy without it"
    return None


def controls_failures(rooted):
    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as executor:
        failures = executor.map(lambda control: control_failure(rooted, control), CONTROLS)
        return [failure for failure in failures if failure]


def heads_floor_failures(rooted):
    # The floor itself: the unmodified check refuses a head set its
    # extractors lost.
    starved = rooted.replace("heads = set(manager_heads())", "heads = set()").replace('os.listdir(os.path.join(REPO, "bin"))', "[]")
    with tempfile.TemporaryDirectory() as tmp:
        mutant = write_check_copy(tmp, starved)
        with tempfile.TemporaryDirectory() as tree:
            done = run(mutant, build(tree, {}))
    if done.returncode != 2 or "an extractor is broken" not in done.stdout:
        return [f"the heads floor: want unreadable with exit 2 on a lost extractor, got exit {done.returncode}: {done.stdout.strip()}"]
    return []


def main():
    failures = []
    rooted, error = rooted_check_source()
    if error:
        failures.append(error)
        rooted_tasks = []
    else:
        rooted_tasks = [
            lambda: controls_failures(rooted),
            lambda: heads_floor_failures(rooted),
        ]
    tasks = [
        lambda: rows_hold(CHECK),
        lambda: fields_unclassified(CHECK),
        repository_shell_failures,
        unreadable_json_failures,
        missing_root_failures,
        plugin_argument_failures,
        plugin_target_failures,
    ] + rooted_tasks
    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as executor:
        futures = [executor.submit(task) for task in tasks]
        for future in futures:
            failures.extend(future.result())
    for line in failures:
        print("FAIL " + line)
    if failures:
        print(f"test-check-user-commands: failing={len(failures)}")
        return 1
    print(f"test-check-user-commands: ok rows={len(ROWS)} controls={len(CONTROLS)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
