#!/usr/bin/env python3
"""Apply one startup control to its owned sandbox copy before QML loads.

Usage: startup-controls.py CONTROL SANDBOX. Exit 0 publishes the control.
Exit 2 refuses an unsafe copy or a missing, ambiguous or unchanged target.

startup-controls.py --jarvis-launchers CHECKOUT TREE FIXTURE_ROOT prepares
the Jarvis Process commands in an owned smoke or generated-test copy.
startup-controls.py --jarvis-launcher-value SITE reads one such QML value on stdin.
"""

import argparse
from dataclasses import replace
from functools import partial
import json
import os
from pathlib import Path
import stat
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mutation_core import (
    AssignmentStatement, Binding, Refused, apply_edits, canonical_parts,
    direct_functions, located_assignment, located_binding, mutate_file,
    mutate_named_tree, owned, qml_object, unique, value_span,
)
from qml_controls import OBJECT_ID
from qml_source import blank_comments


STARTUP_CONTROLS = {
    "harness-layer-no-left": Binding(
        "shell/Hosts/OverlaySurface.qml", "Instantiator", "model", "surface.inputItems.slice(1)", "inputRegions",
    ),
    "harness-layer-no-right": Binding(
        "shell/Hosts/OverlaySurface.qml", "Instantiator", "model", "surface.inputItems.slice(0, 1)", "inputRegions",
    ),
    "harness-layer-no-mask": Binding(
        "shell/Hosts/OverlaySurface.qml", "PanelWindow", "mask", "inputAll ? null : null", "surface",
    ),
    "harness-layer-no-ancestors": Binding(
        "shell/Hosts/OverlaySurface.qml", "Region", "lineage", "[modelData]", "inputPart",
    ),
    "harness-voice-frame": (
        Binding(
            "shell/Ui/feedback/VoiceOrb.qml", "FrameAnimation", "running",
            "root.visible && root.active && true\n"
            "                 && root.Window.window !== null && root.Window.window.visible\n"
            "                 && root.Window.window.visibility !== Window.Minimized",
            "driver",
        ),
        AssignmentStatement(
            "shell/Ui/feedback/VoiceOrb.qml", "FrameAnimation", "onTriggered", "state.phase",
            "(state.phase + frameTime * 1000 * 2 * Math.PI / Math.max(1, Theme.voiceOrb.period)) % (2 * Math.PI)",
            "driver", in_binding=True,
        ),
    ),
}


JARVIS_PLUGIN = "shell/plugins/vgs.jarvis/"
JARVIS_LAUNCHERS = {
    "service": Binding(JARVIS_PLUGIN + "Service.qml", "Process", "command", None, "child"),
    "keys": Binding(JARVIS_PLUGIN + "Keys.qml", "Process", "command", None, "probe"),
    "local": Binding(JARVIS_PLUGIN + "LocalRuntime.qml", "Item", "command", None, "root"),
    "tier": Binding(JARVIS_PLUGIN + "LocalTier.qml", "Item", "command", None, "root"),
    "clone": Binding(JARVIS_PLUGIN + "CloneRuntime.qml", "LocalRuntime", "command", None),
    "browser": Binding(JARVIS_PLUGIN + "BrowserRuntime.qml", "LocalRuntime", "command", None),
    "accounts": AssignmentStatement(
        JARVIS_PLUGIN + "Accounts.qml", "Item", "refresh", "probe.command", None, "root", array_literal=True,
    ),
    "models": AssignmentStatement(
        JARVIS_PLUGIN + "Accounts.qml", "Item", "readList", "lister.command", None, "root",
    ),
}

JARVIS_LAYOUTS = {
    "jarvis-world": ("repo",),
    "jarvis-installed-world": ("read-only-prefix", "usr", "share", "vgshell"),
}


def jarvis_tree(checkout, tree, root):
    target = canonical_parts(tree)
    parts = canonical_parts(root)
    if len(parts) < 2:
        raise Refused("unsafe-path=jarvis-fixture-root")
    arena, leaf = parts[:-1], parts[-1]
    if leaf in JARVIS_LAYOUTS:
        world = canonical_parts(os.environ.get("VGSHELL_WORLD_ROOT", ""))
        if (not world or arena[:-1] != (*world, "tmp") or not arena[-1].startswith("vgshell-smoke.")
                or target != (*arena, *JARVIS_LAYOUTS[leaf])):
            raise Refused("unsafe-path=jarvis-smoke-layout")
        protected_depth = len(world)
    elif leaf == "generated scratch's" and arena[-1].startswith("je-") and target == (*arena, "generated-tree"):
        private = os.lstat(Path("/", *arena))
        if not stat.S_ISDIR(private.st_mode) or private.st_uid != os.getuid() or private.st_mode & 0o077:
            raise Refused("unsafe-path=jarvis-generated-arena")
        protected_depth = len(arena)
    else:
        raise Refused("unsafe-path=jarvis-fixture-layout")
    source = canonical_parts(checkout)
    if Path("/", *source) != Path(__file__).resolve().parents[2]:
        raise Refused("unsafe-path=jarvis-checkout")
    if target == source[:len(target)]:
        raise Refused("unsafe-path=jarvis-fixture-overlaps-checkout")
    root_info = os.lstat(root)
    if not stat.S_ISDIR(root_info.st_mode) or not owned(root_info):
        raise Refused("unsafe-path=jarvis-fixture-root")
    return protected_depth, target


def jarvis_commands(checkout, root):
    fixture = Path(root)
    scripts = Path(checkout) / "scripts"
    jarvis = scripts / "fixtures/jarvis"
    status = scripts / "fixtures/jarvis-setup/status.py"
    tree = 'Quickshell.shellDir + "/.."'

    def literal(*arguments):
        return [json.dumps(str(argument)) for argument in arguments]

    launcher = literal(scripts / "lib/jarvis-env.sh", fixture / "standins")
    prefix = literal("env", "JARVIS_TEST_SCRATCH_ROOT=" + root, "bash")
    reader = [*launcher, '"--"']
    accounts = [*literal("node", jarvis / "accounts-world.js"), "program", *literal(fixture / "account-mode"), tree]
    commands = {
        "service": [*literal(fixture / "lease.sh"), *launcher, "root.daemon", tree],
        "keys": [*reader, *literal("node", jarvis / "keys-world.js"), "root.program", *literal(fixture / "key-mode")],
        "local": [*reader, *literal("python3", status, fixture / "local-mode")],
        "tier": [*reader, *literal("python3", status, "--choices", fixture / "local-tiers.json")],
        "clone": [*reader, *literal("python3", status, "--clone", fixture / "clone-status.json")],
        "browser": [*reader, *literal("node", jarvis / "browser-status.js", fixture / "browser-mode")],
        "accounts": [*reader, *accounts, "JSON.stringify(Providers.keyPresence(name => Quickshell.env(name)))"],
        "models": [*reader, *accounts, '"models"', "wanted"],
    }
    return {site: "[" + ", ".join([*prefix, *arguments]) + "]" for site, arguments in commands.items()}


def jarvis_has_models(text):
    code = blank_comments(text, literals=False)
    locator = JARVIS_LAUNCHERS["models"]
    block, owner = qml_object(text, code, locator)
    methods = direct_functions(code, block, locator.member, owner)
    processes = [
        child for child in block.children
        if child.type == "Process" and OBJECT_ID.findall(child.own_text()) == ["lister"]
    ]
    if not methods and not processes:
        return False
    unique(methods, owner + ".readList")
    unique(processes, owner + ".Process#lister")
    return True


def jarvis_apply(commands, site, text):
    mutation = replace(JARVIS_LAUNCHERS[site], replacement=commands[site])
    result = apply_edits((mutation,), text)
    if site == "accounts" and jarvis_has_models(text):
        models = replace(JARVIS_LAUNCHERS["models"], replacement=commands["models"])
        result = apply_edits((models,), result)
    return result


def prepare_jarvis(checkout, tree, root):
    protected_depth, target = jarvis_tree(checkout, tree, root)
    commands = jarvis_commands(checkout, root)
    for site, mutation in JARVIS_LAUNCHERS.items():
        if site == "models":
            continue
        written = mutate_file(protected_depth, target, mutation.file, partial(jarvis_apply, commands, site),
                              optional=site in ("service", "tier", "clone"))
        if site == "service" and not written:
            return


def jarvis_launcher_value(site, text):
    mutation = JARVIS_LAUNCHERS[site]
    code = blank_comments(text, literals=False)
    if isinstance(mutation, Binding):
        head, stop, location = located_binding(text, code, mutation)
    else:
        head, stop, _, location = located_assignment(text, code, mutation)
    start, stop = value_span(code, head.end(), stop, location)
    return text[start:stop]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    jarvis = parser.add_mutually_exclusive_group()
    jarvis.add_argument("--jarvis-launchers", nargs=3, metavar=("CHECKOUT", "TREE", "FIXTURE_ROOT"))
    jarvis.add_argument("--jarvis-launcher-value", choices=JARVIS_LAUNCHERS, metavar="SITE")
    parser.add_argument("name", nargs="?", choices=STARTUP_CONTROLS)
    parser.add_argument("sandbox", nargs="?")
    args = parser.parse_args()
    fixture = args.jarvis_launchers is not None or args.jarvis_launcher_value is not None
    if fixture and (args.name is not None or args.sandbox is not None):
        parser.error("fixture mode takes no mutation name or sandbox")
    if not fixture and (args.name is None or args.sandbox is None):
        parser.error("mutation name and sandbox are required")
    try:
        if args.jarvis_launchers is not None:
            prepare_jarvis(*args.jarvis_launchers)
        elif args.jarvis_launcher_value is not None:
            source = sys.stdin.buffer.read().decode("utf-8")
            print(jarvis_launcher_value(args.jarvis_launcher_value, source))
        else:
            mutate_named_tree(os.environ.get("VGSHELL_WORLD_ROOT", ""), args.sandbox,
                              args.name, STARTUP_CONTROLS[args.name])
    except (OSError, ValueError) as error:
        name = args.name or "jarvis-launchers"
        print(f"smoke-mutation: refused name={name} {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
