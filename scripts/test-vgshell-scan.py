#!/usr/bin/env python3
"""One temp tree per row for bin/vgshell-scan. Each listing row plants files
under a throwaway directory, removes permission bits where the row says so,
runs the scanner on the named base with the row's options, and asserts the
JSON elements it prints (the dir, either a text entry or the start of the
error, and the failing path where the row names one) plus the exit status.
The revision rows then read the scanner twice over one tree and compare
revisions, snapshots and pruning. The read-count rows require one open per
manifest and one listing per PATH directory shared by the core and plugins.
The probe rows read each plugin's `missing` list with a stub PATH. The D-Bus rows
run it against a private dbus-daemon and read owned, activatable and absent
names; their controls answer every name present and ignore activatable names.
The library rows use private directories and an inert shared library file.
Clock's location rows exercise the helper on synthetic APs, replies and map
results without a bus, network, installed library or system clock change.
The command probe control runs rows against a copy of the scanner that finds every command. The core
rows probe a --core requirements file beside a plugin; their control reads
that file as a manifest. The version rows run --versions with a PATH of
stub programs and read each command's line, or null with the cause its
stderr line names; one row runs a copy whose bound is one second against a
program that never ends. Their controls keep every line, pass no argument,
read a failed command, hand down the whole environment, start in the
scanner's directory, run a path and leave the stalled program alone. The
version lifetime rows fork a long-lived program from a read, then kill the
scanner or let the read answer, and require the fork gone within the group
owner's grace; their control runs a copy that starts each read in its own
session with a parent-death signal alone and requires the fork to survive. The core watch rows run --watch-core with bounded
pipe reads and prove edits to core files and new directories produce one
changed revision while the top-level plugins directory is neither watched
nor hashed; each runs with a pacman-conf stand-in naming a private package
database that holds no lock. The transaction rows hold that database's
lock across a core edit made by one rename, and require one pending line at
once, nothing more while the lock stays, then the revision of the tree as
the transaction left it; a held transaction that leaves the tree as armed
must lift the hold with the armed revision and keep watching. Further rows
remove the lock between the watcher's read and its watch, end a same-file
reinstall between the watcher's hash and its lock read, run with no
pacman-conf, a failing one or an unreadable lock, and require the revision
at once. Their controls ignore the lock, skip the read after the watch,
hold on an unreadable lock, print no pending line, report the hash taken
before the lock read and keep the hold after a reinstall. The URL rows publish a snapshot under a root whose
path needs quoting, and run a scan in a child interpreter that reports
whether urllib.request was imported; their controls quote nothing and spell
the URL through pathlib's as_uri. Permission rows need a uid that
permissions bind; under euid 0 the script reports status=not-measured and
exits 77 instead of passing vacuously."""
import importlib.machinery
import importlib.util
import contextlib
import fcntl
import io
import json
import os
import pathlib
import select
import shlex
import signal
import shutil
import subprocess
import struct
import sys
import tempfile
import time
from unittest import mock

SCAN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "vgshell-scan")
MANIFEST = '{"id": "acme.widget"}'
ENV = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C"}
# listing rows: name, files {relative path: text or bytes}, modes {relative path: mode}, base (relative),
# want [(dir, "text" | "error:<prefix>"[, failing path])], options, links {relative path: target}
ROWS = [
    ("absent base is skipped", {}, {}, "plugins", []),
    ("absent base under --require-base is an error", {}, {}, "plugins", [("plugins", "error:cannot list: ", "plugins")], ["--require-base"]),
    ("base that is a file is an error", {"plugins": "x"}, {}, "plugins", [("plugins", "error:cannot list: ")]),
    ("plugin dir without a manifest is skipped", {"plugins/a/Widget.qml": ""}, {}, "plugins", []),
    ("entry that is a file is skipped", {"plugins/README": ""}, {}, "plugins", []),
    ("readable manifest is a text entry", {"plugins/a/manifest.json": MANIFEST}, {}, "plugins", [("plugins/a", "text")]),
    ("plugin dir without its search bit is an error", {"plugins/a/manifest.json": MANIFEST, "plugins/b/manifest.json": MANIFEST}, {"plugins/a": 0o000}, "plugins",
     [("plugins/a", "error:cannot read manifest: ", "plugins/a/manifest.json"), ("plugins/b", "text")]),
    ("manifest without read permission is an error", {"plugins/a/manifest.json": MANIFEST}, {"plugins/a/manifest.json": 0o000}, "plugins",
     [("plugins/a", "error:cannot read manifest: ", "plugins/a/manifest.json")]),
    ("base without permission bits is an error", {"plugins/a/manifest.json": MANIFEST}, {"plugins": 0o000}, "plugins", [("plugins", "error:cannot list: ")]),
    ("inaccessible ancestor of the base is an error", {"root/plugins/a/manifest.json": MANIFEST}, {"root": 0o000}, "root/plugins", [("root/plugins", "error:cannot list: ")]),
    ("unreadable source file inside a plugin names the file", {"plugins/a/manifest.json": MANIFEST, "plugins/a/lib/Helper.qml": ""}, {"plugins/a/lib/Helper.qml": 0o000}, "plugins",
     [("plugins/a", "error:cannot read source: ", "plugins/a/lib/Helper.qml")]),
    ("unreadable directory inside a plugin names the directory", {"plugins/a/manifest.json": MANIFEST, "plugins/a/lib/Helper.qml": ""}, {"plugins/a/lib": 0o000}, "plugins",
     [("plugins/a", "error:cannot read source: ", "plugins/a/lib")]),
    ("a directory as manifest is a manifest read error", {"plugins/a/manifest.json/file": ""}, {}, "plugins",
     [("plugins/a", "error:cannot read manifest: ", "plugins/a/manifest.json")]),
    ("a dangling manifest symlink is skipped", {}, {}, "plugins", [], [], {"plugins/a/manifest.json": "absent"}),
    ("manifest that is not UTF-8 is an error", {"plugins/a/manifest.json": b"\xff{}"}, {}, "plugins", [("plugins/a", "error:manifest is not UTF-8: ", "plugins/a/manifest.json")]),
    ("symbolic link cycle inside a plugin is an error", {"plugins/a/manifest.json": MANIFEST}, {}, "plugins", [("plugins/a", "error:cannot read source: directory cycle", "plugins/a/loop")], [], {"plugins/a/loop": "."}),
    ("entry that is neither a file nor a directory is an error", {"plugins/a/manifest.json": MANIFEST}, {}, "plugins", [("plugins/a", "error:cannot read source: not a regular file", "plugins/a/null")], [], {"plugins/a/null": "/dev/null"}),
    ("a symbolic link to a file is read as that file", {"plugins/a/manifest.json": MANIFEST, "shared/Helper.qml": "Item {}"}, {}, "plugins", [("plugins/a", "text")], [], {"plugins/a/Helper.qml": "../../shared/Helper.qml"}),
]


def element_kind(element):
    if "text" in element:
        return "text"
    return "error:" + element["error"]


def matches(got, want):
    if len(got) != len(want):
        return False
    for (got_dir, got_kind, got_path), want_row in zip(got, want):
        want_dir, want_kind = want_row[0], want_row[1]
        if got_dir != want_dir:
            return False
        if want_kind == "text" and got_kind != "text":
            return False
        if want_kind != "text" and not got_kind.startswith(want_kind):
            return False
        if len(want_row) == 3 and got_path != want_row[2]:
            return False
    return True


def plant(tmp, files, links=None):
    for rel, text in files.items():
        path = os.path.join(tmp, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as fh:
            fh.write(text if isinstance(text, bytes) else text.encode("utf-8"))
    for rel, target in (links or {}).items():
        path = os.path.join(tmp, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        os.symlink(target, path)


def scan(*args, script=SCAN, env=ENV):
    return subprocess.run([sys.executable, script, *args], capture_output=True, text=True, check=False, env=env)


def run_row(name, files, modes, base, want, options=(), links=None):
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, files, links)
        try:
            for rel, mode in modes.items():
                os.chmod(os.path.join(tmp, rel), mode)
            proc = scan(*options, os.path.join(tmp, base))
        finally:
            for rel in modes:
                os.chmod(os.path.join(tmp, rel), 0o755)
        try:
            elements = json.loads(proc.stdout)
        except ValueError:
            elements = None
        got = None if elements is None else [(os.path.relpath(e["dir"], tmp), element_kind(e), os.path.relpath(e["path"], tmp) if "path" in e else None) for e in elements]
        good = proc.returncode == 0 and got is not None and matches(got, want)
        return report(name, good, f" (exit={proc.returncode} got={got})\n{proc.stdout}{proc.stderr}")


def report(name, good, detail=""):
    print(("  ok    " if good else "  FAIL  ") + name + ("" if good else detail))
    return good


def one_entry(proc):
    """The single element a clean scan of one plugin prints, or None."""
    if proc.returncode != 0:
        return None
    elements = json.loads(proc.stdout)
    if len(elements) != 1 or "error" in elements[0]:
        return None
    return elements[0]


def revision_rows():
    """Revisions, snapshots and pruning, read back from one tree the rows edit in place."""
    results = []
    with tempfile.TemporaryDirectory() as tmp:
        base = os.path.join(tmp, "plugins")
        plugin = os.path.join(base, "a")
        root = os.path.join(tmp, "snapshots")
        plant(tmp, {"plugins/a/manifest.json": MANIFEST, "plugins/a/Widget.qml": "import QtQuick\nItem {}\n", "plugins/a/lib/Helper.qml": "Item {}\n", "plugins/a/.git/HEAD": "ref: refs/heads/main\n"})
        first = one_entry(scan(base))
        again = one_entry(scan(base))
        results.append(report("the same bytes give the same revision", first is not None and again is not None and first["revision"] == again["revision"] and first["text"] == MANIFEST, f"\n{first}\n{again}"))
        with open(os.path.join(plugin, ".git", "HEAD"), "w", encoding="utf-8") as fh:
            fh.write("ref: refs/heads/other\n")
        results.append(report("a change under .git keeps the revision", one_entry(scan(base))["revision"] == first["revision"]))
        with open(os.path.join(plugin, "lib", "Helper.qml"), "w", encoding="utf-8") as fh:
            fh.write("Item { property int edited: 1 }\n")
        second = one_entry(scan(base))
        results.append(report("an edit to a sibling file changes the revision and keeps the manifest text", second["revision"] != first["revision"] and second["text"] == MANIFEST))
        os.chmod(os.path.join(plugin, "Widget.qml"), 0o755)
        third = one_entry(scan(base))
        results.append(report("an executable bit changes the revision", third["revision"] not in (first["revision"], second["revision"])))

        published = one_entry(scan("--snapshot-dir", root, base))
        snapshot = os.path.join(root, third["revision"])
        results.append(report("a snapshot is published under its revision and named by loadUrl", published["loadUrl"] == pathlib.Path(snapshot).as_uri() and os.path.isdir(snapshot)))
        try:
            with open(os.path.join(snapshot, "lib", "Helper.qml"), "rb") as fh:
                helper = fh.read()
            same_bytes = helper == b"Item { property int edited: 1 }\n"
            executable = os.access(os.path.join(snapshot, "Widget.qml"), os.X_OK) and not os.access(os.path.join(snapshot, "manifest.json"), os.X_OK)
            no_git = not os.path.exists(os.path.join(snapshot, ".git"))
        except OSError as exc:
            same_bytes = executable = no_git = False
            print(f"        snapshot unreadable: {exc}")
        results.append(report("the snapshot holds every source file's bytes and executable bit and no .git", same_bytes and executable and no_git))

        with open(os.path.join(plugin, "Widget.qml"), "w", encoding="utf-8") as fh:
            fh.write("import QtQuick\nItem { property int v: 2 }\n")
        fourth = one_entry(scan("--snapshot-dir", root, "--retain", third["revision"], base))
        listed = sorted(os.listdir(root))
        results.append(report("a retained revision survives the scan that publishes the next one", listed == sorted([third["revision"], fourth["revision"]]), f"\n{listed}"))
        os.mkdir(os.path.join(root, ".writing-stale"))
        fifth = one_entry(scan("--snapshot-dir", root, base))
        listed = sorted(os.listdir(root))
        results.append(report("a scan with no error prunes unretained revisions and half-written trees", fifth["revision"] == fourth["revision"] and listed == [fourth["revision"]], f"\n{listed}"))

        with open(os.path.join(plugin, "lib", "Helper.qml"), "w", encoding="utf-8") as fh:
            fh.write("Item { property int edited: 3 }\n")
        os.chmod(os.path.join(plugin, "lib", "Helper.qml"), 0o000)
        try:
            failed = scan("--snapshot-dir", root, base)
        finally:
            os.chmod(os.path.join(plugin, "lib", "Helper.qml"), 0o644)
        elements = json.loads(failed.stdout) if failed.returncode == 0 else []
        listed = sorted(os.listdir(root))
        results.append(report("a scan with an error publishes nothing and prunes nothing", len(elements) == 1 and "error" in elements[0] and listed == [fourth["revision"]], f"\n{failed.stdout}\n{listed}"))
        results.append(report("a retained revision that is not on disk is not an error", one_entry(scan("--snapshot-dir", root, "--retain", "0" * 64, base)) is not None))
        refused = scan("--retain", "x", base)
        results.append(report("--retain without --snapshot-dir is refused", refused.returncode == 2 and refused.stdout == ""))
    return results


def migration_rows(script=SCAN, quiet=False):
    results = []
    for name, files, modes, expected in [
        ("executable migration entry", {"migrate": "#!/bin/sh\nexit 0\n"}, {"migrate": 0o755}, True),
        ("non-executable migration entry", {"migrate": "exit 0\n"}, {}, False),
        ("absent migration entry", {}, {}, False),
        ("nested migration executable", {"bin/migrate": "exit 0\n"}, {"bin/migrate": 0o755}, False),
    ]:
        with tempfile.TemporaryDirectory() as tmp:
            plant(tmp, {"plugins/a/manifest.json": MANIFEST, **{"plugins/a/" + key: value for key, value in files.items()}})
            for relative, mode in modes.items():
                os.chmod(os.path.join(tmp, "plugins/a", relative), mode)
            entry = one_entry(scan("--snapshot-dir", os.path.join(tmp, "snapshots"), os.path.join(tmp, "plugins"), script=script))
            good = entry is not None and (entry.get("migrate") is True if expected else "migrate" not in entry)
            if good and expected:
                published = os.path.join(tmp, "snapshots", entry["revision"], "migrate")
                good = os.access(published, os.X_OK) and pathlib.Path(published).read_text() == files["migrate"]
            results.append(good if quiet else report(name, good, str(entry)))
    return results


def requirement(command):
    return {"command": command, "purpose": "p"}


# probe rows: name, {plugin dir: manifest text}, {plugin dir: missing list}.
# The stub PATH holds `here` (executable) and `inert` (not executable).
PROBE_ROWS = [
    ("a declared command on PATH is not missing", {"a": {"id": "acme.a", "requirements": [requirement("here")]}}, {"a": []}),
    ("a declared command absent from PATH is missing", {"a": {"id": "acme.a", "requirements": [requirement("gone")]}}, {"a": ["gone"]}),
    ("a file without its executable bit is missing", {"a": {"id": "acme.a", "requirements": [requirement("inert")]}}, {"a": ["inert"]}),
    ("missing keeps declaration order and names a command once", {"a": {"id": "acme.a", "requirements": [requirement("zeta"), requirement("here"), requirement("alpha"), requirement("zeta")]}}, {"a": ["zeta", "alpha"]}),
    ("two plugins declaring one command both report it", {"a": {"id": "acme.a", "requirements": [requirement("gone")]}, "b": {"id": "acme.b", "requirements": [requirement("gone"), requirement("here")]}}, {"a": ["gone"], "b": ["gone"]}),
    ("a manifest without requirements misses nothing", {"a": {"id": "acme.a"}}, {"a": []}),
    ("requirements that are not a list miss nothing", {"a": {"id": "acme.a", "requirements": {"command": "gone"}}}, {"a": []}),
    ("an entry without a string command is not probed", {"a": {"id": "acme.a", "requirements": ["gone", {"command": 3}, {"purpose": "p"}]}}, {"a": []}),
    ("a manifest that is not JSON misses nothing", {"a": "{not json"}, {"a": []}),
]


DBUS_ROWS = [
    ("an owned session bus name is present", {"a": {"id": "acme.a", "requirements": [{"dbus": {"bus": "session", "name": "org.vgshell.Owned"}, "purpose": "p"}]}}, {"a": []}, "owned"),
    ("an activatable session bus name is present", {"a": {"id": "acme.a", "requirements": [{"dbus": {"bus": "session", "name": "org.vgshell.Activatable"}, "purpose": "p"}]}}, {"a": []}, "activatable"),
    ("an unowned non-activatable session bus name is missing", {"a": {"id": "acme.a", "requirements": [{"dbus": {"bus": "session", "name": "org.vgshell.Missing"}, "purpose": "p"}]}}, {"a": ["org.vgshell.Missing"]}, "plain"),
    ("a failed bus probe reports the D-Bus name missing", {"a": {"id": "acme.a", "requirements": [{"dbus": {"bus": "session", "name": "org.vgshell.Missing"}, "purpose": "p"}]}}, {"a": ["org.vgshell.Missing"]}, "failed"),
]


def probe_rows(script=SCAN, quiet=False):
    """Each probe row's verdict, run against SCRIPT."""
    results = []
    for name, manifests, want in PROBE_ROWS:
        with tempfile.TemporaryDirectory() as tmp:
            files = {os.path.join("plugins", d, "manifest.json"): (m if isinstance(m, str) else json.dumps(m)) for d, m in manifests.items()}
            files["stubs/here"] = "#!/bin/sh\n"
            files["stubs/inert"] = "#!/bin/sh\n"
            plant(tmp, files)
            os.chmod(os.path.join(tmp, "stubs", "here"), 0o755)
            os.chmod(os.path.join(tmp, "stubs", "inert"), 0o644)
            proc = scan(os.path.join(tmp, "plugins"), script=script, env={"PATH": os.path.join(tmp, "stubs"), "LC_ALL": "C"})
            try:
                got = {os.path.basename(e["dir"]): e.get("missing") for e in json.loads(proc.stdout)}
            except (ValueError, KeyError):
                got = None
            good = proc.returncode == 0 and got == want
            results.append(good if quiet else report(name, good, f" (exit={proc.returncode} got={got})\n{proc.stderr}"))
    return results


def mutant_control(label, needle, replacement, rows):
    """The rows ROWS(script, quiet) runs must fail on a copy of the scanner
    with NEEDLE, which occurs once, replaced by REPLACEMENT."""
    with open(SCAN, encoding="utf-8") as fh:
        source = fh.read()
    if source.count(needle) != 1:
        return report(f"control: {needle!r} occurs once in the scanner", False, f" (count={source.count(needle)})")
    with tempfile.TemporaryDirectory() as tmp:
        mutant = scanner_copy(tmp, source.replace(needle, replacement))
        return report(f"control: {label}", not all(rows(mutant, quiet=True)))


def probe_control():
    """The probe rows must fail on a copy of the scanner that answers every
    command present."""
    return mutant_control("the probe rows fail on a scanner that finds every command",
                          "probed[name] = command_present(name, probed)", "probed[name] = True", probe_rows)


def nm_vpn_rows(script=SCAN, quiet=False):
    """The scanner reads private directories through the same disposable
    source-copy boundary as its other file and timing controls."""
    service = "org.freedesktop.NetworkManager.openvpn"
    keyfile = "[VPN Connection]\nname=openvpn\nservice=" + service + "\n"
    rows = [
        ("no directory", {}, False),
        ("installed under usr/lib", {"lib/plugin.name": keyfile}, True),
        ("installed under etc", {"etc/plugin.name": keyfile}, True),
        ("another service", {"lib/plugin.name": keyfile.replace("openvpn", "vpnc")}, False),
        ("another extension", {"lib/plugin.conf": keyfile}, False),
        ("another section", {"lib/plugin.name": keyfile.replace("VPN Connection", "libnm")}, False),
        ("DEFAULT is an ordinary group", {"lib/plugin.name": "[DEFAULT]\nservice=" + service + "\n[VPN Connection]\nname=openvpn\n"}, False),
        ("whitespace and CRLF", {"etc/plugin.name": keyfile.replace("service=", "service = ").replace("\n", "\r\n")}, True),
        ("a malformed file beside the installed one", {"lib/broken.name": "not a keyfile", "etc/plugin.name": keyfile}, True),
    ]
    source = pathlib.Path(script).read_text()
    needle = 'NM_VPN_DIRECTORIES = ("/usr/lib/NetworkManager/VPN", "/etc/NetworkManager/VPN")'
    assert source.count(needle) == 1
    results = []
    for name, files, present in rows:
        with tempfile.TemporaryDirectory() as tmp:
            requirement = {"nmVpn": {"service": service, "label": "OpenVPN plugin"}, "purpose": "p"}
            plant(tmp, {"plugins/a/manifest.json": json.dumps({"id": "acme.a", "requirements": [requirement]}), **files})
            # The copy sits in a bin/ of its own: its lib/ link would take
            # the fixture's lib/ directory.
            os.mkdir(os.path.join(tmp, "bin"))
            target = scanner_copy(os.path.join(tmp, "bin"), source.replace(needle, "NM_VPN_DIRECTORIES = " + repr((os.path.join(tmp, "lib"), os.path.join(tmp, "etc")))))
            entry = one_entry(scan(os.path.join(tmp, "plugins"), script=target))
            good = entry is not None and entry["missing"] == ([] if present else [service])
            results.append(good if quiet else report("nmVpn: " + name, good, str(entry)))
    return results


def library_rows(script=SCAN, quiet=False):
    """A regular file establishes presence even when it cannot be loaded.
    A refused manifest reaches the scanner before the judge rejects it."""
    library = "libVGSFixture.so.6"
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        module = scanner_module(script)
        module.LIBRARY_DIRECTORIES = (str(root / "private"),)
        plant(tmp, {"private/" + library: "inert", "outside/" + library: "outside",
                    "private/libDirectory.so.6/entry": ""})
        rows = [
            ("regular file", library, []),
            ("missing version", "libVGSFixture.so.5", ["libVGSFixture.so.5"]),
            ("directory", "libDirectory.so.6", ["libDirectory.so.6"]),
            ("relative path", "../outside/" + library, ["../outside/" + library]),
            ("absolute path", str(root / "outside" / library), [str(root / "outside" / library)]),
            ("wildcard", "libVGS*.so.6", ["libVGS*.so.6"]),
            ("embedded NUL", library + "\0", [library + "\0"]),
        ]
        results = []
        for name, key, expected in rows:
            text = json.dumps({"requirements": [{"library": key, "optional": True, "purpose": "Map"}]})
            got = module.missing_requirements(text, {}, {})
            good = got == expected
            results.append(good if quiet else report("library: " + name, good, str(got)))
        return results


def clock_location_rows():
    """Feed Clock the documented D-Bus property layout and BeaconDB JSON.
    No live transport is needed to exercise the disclosure and accuracy rules."""
    path = pathlib.Path(SCAN).resolve().parents[1] / "shell/plugins/vgs.clock/locate.py"
    with mock.patch.object(sys, "dont_write_bytecode", True):
        helper = scanner_module(str(path))
    results = []

    def point(mac, name=b"visible", seen=999):
        return {"HwAddress": (b"s", mac), "Ssid": (b"ay", name), "LastSeen": (b"i", seen)}

    first, second = "00:11:22:33:44:55", "04:AA:BB:CC:DD:EE"
    # a{sv} with an ay, y, s and signed i, including inter-entry padding.
    entries = bytearray()
    for key, kind, data in [
        (b"Ssid", b"ay", struct.pack("<I", 7) + b"visible"),
        (b"Strength", b"y", b"\x39"),
        (b"HwAddress", b"s", struct.pack("<I", 17) + first.encode() + b"\0"),
        (b"LastSeen", b"i", struct.pack("<i", 999)),
    ]:
        entries.extend(bytes(-len(entries) % 8))
        entries.extend(struct.pack("<I", len(key)) + key + b"\0" + bytes([len(kind)]) + kind + b"\0")
        if kind != b"y":
            entries.extend(bytes(-len(entries) % 4))
        entries.extend(data)
    ap_body = struct.pack("<I", len(entries)) + bytes(4) + entries
    wire = scanner_module(SCAN).dbus_wire
    # One ethernet adapter, one Wi-Fi adapter, one cached AP. Keep the
    # production body packing and parsing and replace the socket boundary.
    def paths(*values):
        data = bytearray()
        for value in values:
            data.extend(bytes(-len(data) % 4))
            data.extend(wire.pack_string(value))
        return struct.pack("<I", len(data)) + data

    with mock.patch.object(wire, "connect") as connect, mock.patch.object(wire, "call") as call:
        call.side_effect = [paths("/eth", "/wifi"), b"\x01u\0\0\x01\0\0\0",
                            b"\x01u\0\0\x02\0\0\0", paths("/ap"), ap_body]
        decoded = helper.access_points(wire)
        results.append(report("Clock reads cached Wi-Fi access points on the system bus",
                              connect.call_args.args[0] == "system"
                              and [item.args[2] for item in call.call_args_list]
                              == ["GetDevices", "Get", "Get", "GetAccessPoints", "GetAll"]
                              and call.call_args_list[-2].args[7] == "/wifi"
                              and call.call_args_list[-1].args[7] == "/ap"))
    points = decoded + [point(second), point(second.lower()), point("02:11:22:33:44:55"),
              point("01:11:22:33:44:55"), point("00:00:00:00:00:00"), point("invalid"),
              point("08:11:22:33:44:55", b""), point("0c:11:22:33:44:55", b"x_nomap"),
              point("10:11:22:33:44:55", seen=-1), point("14:11:22:33:44:55", seen=879),
              point("18:11:22:33:44:55", seen=1001)]
    request = helper.request_body(points, 1000)
    body = json.loads(request)
    results.append(report("Clock sends only distinct eligible addresses with IP fallback disabled", body == {
        "wifiAccessPoints": [{"macAddress": first}, {"macAddress": second.lower()}],
        "considerIp": False, "fallbacks": {"ipf": False},
    }))
    try:
        helper.request_body(points + [point(second, b"private_nomap")], 1000)
    except helper.Unavailable as exc:
        results.append(report("Clock refuses a single eligible address", str(exc) == "wifi"))
    else:
        results.append(report("Clock refuses a single eligible address", False))

    valid = {"location": {"lat": 40, "lng": -73}, "accuracy": 1000}
    with mock.patch.object(helper.http.client, "HTTPSConnection") as transport:
        connection = transport.return_value
        reply = connection.getresponse.return_value.__enter__.return_value
        reply.status = 200
        reply.length = 0
        reply.getheader.return_value = "application/json"
        reply.read.return_value = json.dumps(valid).encode()
        got = helper.locate(request, "0.1.4")
        args = connection.request.call_args.args
        results.append(report("Clock posts once to BeaconDB with its version", got == (40, -73, 1000)
                              and transport.call_args.args == ("api.beacondb.net",)
                              and connection.request.call_count == 1
                              and args[:3] == ("POST", "/v1/geolocate", request)
                              and args[3]["User-Agent"] == "VGS/0.1.4"))
        for status, data in [(302, reply.read.return_value), (200, b" " * 4096 + reply.read.return_value)]:
            reply.status = status
            reply.read.return_value = data
            try:
                helper.locate(request, "0.1.4")
            except helper.Unavailable as exc:
                good = str(exc) == "unknown"
            else:
                good = False
            results.append(report("Clock rejects redirect or oversized reply " + str(status), good))
    results.append(report("Clock accepts a Wi-Fi fix at 1 km",
                          helper.position(json.dumps(valid).encode()) == (40, -73, 1000)))
    for name, reply in [
        ("fallback", dict(valid, fallback="ipf")), ("missing accuracy", {"location": valid["location"]}),
        ("poor accuracy", dict(valid, accuracy=1001)), ("zero accuracy", dict(valid, accuracy=0)),
        ("boolean", dict(valid, accuracy=True)), ("nonfinite", dict(valid, accuracy=float("nan"))),
        ("longitude", dict(valid, location={"lat": 40, "lng": 181})),
        ("latitude", dict(valid, location={"lat": -91, "lng": -73})), ("malformed", []),
    ]:
        try:
            helper.position(json.dumps(reply).encode())
        except helper.Unavailable as exc:
            results.append(report("Clock rejects " + name, str(exc) == "unknown"))
        else:
            results.append(report("Clock rejects " + name, False))
    lookup = mock.Mock(return_value=b"America/New_York")
    results.append(report("Clock samples the accuracy circle",
                          helper.zone_at(lookup, 40, -73, 1000) == "America/New_York"
                          and lookup.call_count == 9))
    lookup.side_effect = [b"America/New_York", b"America/Chicago"]
    try:
        helper.zone_at(lookup, 40, -73, 1000)
    except helper.Unavailable as exc:
        results.append(report("Clock refuses a zone boundary", str(exc) == "ambiguous"))
    else:
        results.append(report("Clock refuses a zone boundary", False))
    with mock.patch.object(helper, "load_map", side_effect=AssertionError("live lookup")), \
            mock.patch.object(helper.signal, "alarm"), mock.patch.object(sys, "argv", ["locate.py", "/lib", "0.1.4"]):
        for env in [{"VGS_TEST_RUN": "1"}, {"VGS_TEST_RUN": ""}, {"VGSHELL_WORLD_ROOT": "/world"}]:
            with mock.patch.dict(os.environ, env, clear=True):
                try:
                    helper.main()
                except helper.Unavailable as exc:
                    good = str(exc) == "scan"
                else:
                    good = False
                results.append(report("Clock refuses a missing sandbox fixture " + str(env), good))

    # Replace both transports before clearing the test marker. Exercise the
    # helper's stage-specific errors without connecting to a bus or server.
    with mock.patch.dict(os.environ, {}, clear=True), mock.patch.dict(sys.modules, {"dbus_wire": wire}), \
            mock.patch.object(sys, "argv", ["locate.py", "/lib", "0.1.4"]), \
            mock.patch.object(sys, "path", sys.path.copy()), mock.patch.object(sys, "dont_write_bytecode", True), \
            mock.patch.object(helper.signal, "alarm"), mock.patch.object(helper.signal, "signal") as install, \
            mock.patch.object(helper, "load_map", return_value=lookup), \
            mock.patch.object(wire, "connect") as connect, mock.patch.object(helper, "locate") as post:
        def timeout(*args):
            install.call_args.args[1](helper.signal.SIGALRM, None)

        for name, failure in [("unavailable", OSError()), ("timeout", timeout)]:
            connect.side_effect = failure
            try:
                helper.main()
            except helper.Unavailable as exc:
                good = str(exc) == "scan" and not post.called
            else:
                good = False
            results.append(report("Clock distinguishes a NetworkManager " + name + " from insufficient points", good))
    return results


def scanner_module(script):
    loader = importlib.machinery.SourceFileLoader("vgshell_scan_under_test", script)
    spec = importlib.util.spec_from_loader("vgshell_scan_under_test", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def path_listing_rows(script=SCAN):
    module = scanner_module(script)
    with tempfile.TemporaryDirectory() as tmp:
        core = [requirement(name) for name in ("present", "absent", "inert", "directory", "link", "searchable")]
        plugin = [requirement(name) for name in ("absent", "local", "./local", "bin/inert", "later", "searchable")]
        plant(tmp, {
            "core.json": json.dumps(core),
            "plugins/a/manifest.json": json.dumps({"requirements": plugin}),
            "bin/present": "", "bin/inert": "", "bin/directory/file": "", "local": "", "more/later": "",
            "search-only/searchable": "",
        }, {"bin/link": "present"})
        with contextlib.chdir(tmp):
            for executable in ("bin/present", "local", "more/later", "search-only/searchable"):
                os.chmod(executable, 0o755)
            path = os.pathsep.join(("bin", "missing", "more", "search-only", "bin", "search-only", "", ""))
            out = []
            os.chmod("search-only", 0o111)
            try:
                with mock.patch.dict(os.environ, {"PATH": path}), \
                        mock.patch.object(module.os, "listdir", wraps=os.listdir) as listed:
                    probed, buses = {}, {}
                    module.scan_core("core.json", out, probed, buses)
                    module.scan_base("plugins", out, False, None, probed, buses)
            finally:
                os.chmod("search-only", 0o755)
            expected_dirs = [".", "bin", "missing", "more", "search-only"]
            directories = [call.args[0] for call in listed.call_args_list if call.args[0] in expected_dirs]
            with mock.patch.dict(os.environ, {"PATH": ""}):
                empty = module.missing_requirements(json.dumps([requirement("local"), requirement("./local")]), {}, {}, core=True)
        missing = [entry.get("missing") for entry in out]
        return [
            report("PATH probes find commands in search-only directories and preserve exact missing names",
                   missing == [["absent", "inert", "directory"], ["absent", "bin/inert"]], str(missing)),
            report("an empty PATH does not search the current directory", empty == ["local"], str(empty)),
            report("core and plugins share one listing attempt per PATH directory",
                   sorted(directories) == expected_dirs, str(directories)),
        ]


def manifest_open_rows(script=SCAN):
    module = scanner_module(script)
    with tempfile.TemporaryDirectory() as tmp:
        base = os.path.join(tmp, "plugins")
        plant(tmp, {"plugins/a/manifest.json": MANIFEST, "shared": MANIFEST + "\r\n"},
              {"plugins/b/manifest.json": "../../shared"})
        out = []
        with mock.patch.object(module, "open", wraps=open, create=True) as opened:
            module.scan_base(base, out, False, None, {}, {})
        paths = [os.path.relpath(call.args[0], base) for call in opened.call_args_list]
        texts = [MANIFEST, MANIFEST + "\r\n"]
        expected = [(text, module.source_revision([("manifest.json", False, text.encode("utf-8"))])) for text in texts]
        got = [(entry.get("text"), entry.get("revision")) for entry in out]
        return [
            report("manifest text and revision describe the same bytes", got == expected, str(got)),
            report("each plugin manifest is opened once per scan", paths == ["a/manifest.json", "b/manifest.json"], str(paths)),
        ]


def drm_driver_rows(script=SCAN, quiet=False):
    """Read real fixture uevents through the scanner's production scan path.
    The shared command probe remains independent of the driver reading."""
    rows = [
        ("NVIDIA driver", {"card0/device/uevent": "DRIVER=nvidia\n"}, "present", None),
        ("other drivers", {"card0/device/uevent": "DRIVER=i915\n", "card1/device/uevent": "DRIVER=amdgpu\n"}, "absent", None),
        ("empty completed enumeration", {}, "absent", None),
        ("manufacturer alone is not the driver", {"card0/device/uevent": "PCI_ID=10DE:2684\nDRIVER=nouveau\n"}, "absent", None),
        ("connectors are not cards", {"card0-DP-1/device/uevent": "DRIVER=nvidia\n", "card0/device/uevent": "DRIVER=i915\n"}, "absent", None),
        ("all card numbers are read", {"card0/device/uevent": "DRIVER=i915\n", "card12/device/uevent": "DRIVER=nvidia\n"}, "present", None),
        ("unreadable root", {}, "unknown", "."),
        ("partial card read", {"card0/device/uevent": "DRIVER=nvidia\n", "card1/device/uevent": "DRIVER=i915\n"}, "unknown", "card0/device/uevent"),
        ("NVIDIA match after unreadable card", {"card0/device/uevent": "DRIVER=i915\n", "card1/device/uevent": "DRIVER=nvidia\n"}, "present", "card0/device/uevent"),
        ("vanished card input", {"card0/device/other": "", "card1/device/uevent": "DRIVER=i915\n"}, "unknown", None),
        ("invalid UTF-8 card input", {"card0/device/uevent": b"\xff", "card1/device/uevent": "DRIVER=i915\n"}, "unknown", None),
    ]
    results = []
    for name, files, state, unreadable in rows:
        with tempfile.TemporaryDirectory() as tmp:
            module = scanner_module(script)
            root = os.path.join(tmp, "drm")
            os.mkdir(root)
            optional = {"command": "nvidia-smi", "optional": True, "drmDriver": "nvidia", "purpose": "GPU readings"}
            manifests = {owner: {"id": "acme." + owner, "requirements": [optional]} for owner in ("a", "b")}
            manifests["plain"] = {"id": "acme.plain", "requirements": [requirement("nvidia-smi")]}
            plant(tmp, {
                **{"plugins/" + owner + "/manifest.json": json.dumps(manifest) for owner, manifest in manifests.items()},
                **{"drm/" + path: value for path, value in files.items()},
            })
            os.mkdir(os.path.join(tmp, "stubs"))
            out = []
            stderr = io.StringIO()
            try:
                if unreadable is not None:
                    os.chmod(root if unreadable == "." else os.path.join(root, unreadable), 0o000)
                with mock.patch.object(module, "DRM_DIRECTORY", root), \
                        mock.patch.dict(os.environ, {"PATH": os.path.join(tmp, "stubs")}), \
                        mock.patch.object(module.os, "listdir", wraps=os.listdir) as listed, \
                        contextlib.redirect_stderr(stderr):
                    module.scan_base(os.path.join(tmp, "plugins"), out, False, None, {}, {})
            finally:
                if unreadable is not None:
                    os.chmod(root if unreadable == "." else os.path.join(root, unreadable), 0o755)
            entries = {os.path.basename(entry["dir"]): entry for entry in out}
            facts = [entries[owner].get("drmDrivers", {}).get("nvidia") for owner in ("a", "b")]
            good = set(entries) == set(manifests) and all(isinstance(fact, dict) and fact.get("state") == state for fact in facts) and facts[0] == facts[1]
            if state == "unknown":
                failed_path = os.path.join(root, "card0", "device", "uevent") if unreadable != "." else root
                good = good and all(isinstance(fact.get("reason"), str) and failed_path in fact["reason"] for fact in facts)
                good = good and stderr.getvalue().count("drm-driver=nvidia probe=unavailable cause=") == 1
            else:
                good = good and facts == [{"state": state}] * 2 and stderr.getvalue() == ""
            good = good and all(entry.get("missing") == ["nvidia-smi"] for entry in entries.values())
            good = good and "drmDrivers" not in entries["plain"] and listed.call_args_list.count(mock.call(root)) == 1
            results.append(good if quiet else report("drm driver: " + name, good, str(out) + stderr.getvalue()))
    return results


def listing_lifetime_rows(script=SCAN, quiet=False):
    """Settings removes its page-link fixture while scans may enumerate it.
    Interpose after the real listdir, before scan_base can stat the entry."""
    module = scanner_module(script)
    results = []
    rows = [("removed", []), ("unsearchable", [("plugins/acme.page-link", "error:cannot stat: ", "plugins/acme.page-link")])]
    for state, want in rows:
        with tempfile.TemporaryDirectory() as tmp:
            base = os.path.join(tmp, "plugins")
            plugin = os.path.join(base, "acme.page-link")
            plant(tmp, {"plugins/acme.page-link/manifest.json": MANIFEST})
            listdir = os.listdir

            def listed(path):
                names = listdir(path)
                assert path == base and names == ["acme.page-link"]
                if state == "removed":
                    shutil.rmtree(plugin)
                else:
                    os.chmod(base, 0o000)
                return names

            out = []
            try:
                with mock.patch.object(module.os, "listdir", side_effect=listed):
                    module.scan_base(base, out, False, None, {}, {})
            finally:
                os.chmod(base, 0o755)
            got = [(os.path.relpath(e["dir"], tmp), element_kind(e), os.path.relpath(e["path"], tmp)) for e in out]
            good = matches(got, want)
            results.append(good if quiet else report("listed plugin: " + state, good, str(out)))
    return results


def start_dbus_daemon(tmp):
    daemon = shutil.which("dbus-daemon")
    if daemon is None:
        return None, None
    service_dir = os.path.join(tmp, "services")
    os.makedirs(service_dir)
    with open(os.path.join(service_dir, "org.vgshell.Activatable.service"), "w", encoding="utf-8") as fh:
        fh.write("[D-BUS Service]\nName=org.vgshell.Activatable\nExec=/bin/false\n")
    address = "unix:path=" + os.path.join(tmp, "bus")
    config = os.path.join(tmp, "dbus.conf")
    with open(config, "w", encoding="utf-8") as fh:
        fh.write(f"""<busconfig>
  <type>session</type>
  <listen>{address}</listen>
  <servicedir>{service_dir}</servicedir>
  <policy context="default">
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
    <allow own="*"/>
  </policy>
</busconfig>
""")
    proc = subprocess.Popen([daemon, "--nofork", "--print-address", "--config-file", config], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    printed = proc.stdout.readline().strip()
    if not printed:
        kill_process(proc)
        raise RuntimeError("dbus-daemon printed no address")
    return proc, printed


def connect_scanner_bus(module, address):
    """A connection on ADDRESS through the wire module the scanner MODULE
    loads, bin/lib/dbus_wire.py, and the session address it replaced."""
    old = os.environ.get("DBUS_SESSION_BUS_ADDRESS")
    os.environ["DBUS_SESSION_BUS_ADDRESS"] = address
    try:
        return module.dbus_wire.connect("session", time.monotonic() + 2), old
    except Exception:
        if old is None:
            os.environ.pop("DBUS_SESSION_BUS_ADDRESS", None)
        else:
            os.environ["DBUS_SESSION_BUS_ADDRESS"] = old
        raise


def request_name(module, sock, name):
    wire = module.dbus_wire
    wire.call(sock, 2, "RequestName", time.monotonic() + 2, "su", wire.pack_body("su", [name, 0]))


def dbus_rows(script=SCAN, quiet=False):
    daemon = shutil.which("dbus-daemon")
    if daemon is None:
        message = "dbus-daemon-missing"
        return [True if quiet else report("D-Bus rows are not measured", True, f" ({message})")]
    results = []
    for name, manifests, want, mode in DBUS_ROWS:
        # This fixture binds a Unix socket, so use the world's short runtime.
        with tempfile.TemporaryDirectory(dir=os.path.join(os.environ["XDG_RUNTIME_DIR"], "owned")) as tmp:
            files = {os.path.join("plugins", d, "manifest.json"): json.dumps(m) for d, m in manifests.items()}
            plant(tmp, files)
            proc = owner = old_address = None
            try:
                if mode == "failed":
                    address = "unix:path=" + os.path.join(tmp, "missing-bus")
                else:
                    proc, address = start_dbus_daemon(tmp)
                if mode == "owned":
                    module = scanner_module(script)
                    owner, old_address = connect_scanner_bus(module, address)
                    request_name(module, owner, "org.vgshell.Owned")
                env = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C", "DBUS_SESSION_BUS_ADDRESS": address, "DBUS_SYSTEM_BUS_ADDRESS": address}
                scan_proc = scan(os.path.join(tmp, "plugins"), script=script, env=env)
                try:
                    got = {os.path.basename(e["dir"]): e.get("missing") for e in json.loads(scan_proc.stdout)}
                except (ValueError, KeyError):
                    got = None
                failed_line = "vgshell-scan: bus=session probe=failed" in scan_proc.stderr
                good = scan_proc.returncode == 0 and got == want and (mode != "failed" or failed_line)
                results.append(good if quiet else report(name, good, f" (exit={scan_proc.returncode} got={got})\n{scan_proc.stderr}"))
            finally:
                if owner is not None:
                    owner.close()
                if old_address is not None:
                    os.environ["DBUS_SESSION_BUS_ADDRESS"] = old_address
                elif mode == "owned":
                    os.environ.pop("DBUS_SESSION_BUS_ADDRESS", None)
                if proc is not None:
                    kill_process(proc)
    return results


def dbus_controls():
    daemon = shutil.which("dbus-daemon")
    if daemon is None:
        print("test-vgshell-scan: status=not-measured reason=dbus-daemon-missing")
        return [False]
    return [
        mutant_control("the D-Bus rows fail on a scanner that marks every bus name present",
                       'present = bus_cache[bus] is not None and name in bus_cache[bus]',
                       'present = True', dbus_rows),
        mutant_control("the D-Bus rows fail on a scanner that ignores activatable names",
                       'return owned | activatable',
                       'return owned', dbus_rows),
    ]


# core rows: name, the --core file's text (None: no file), {plugin dir:
# manifest}, want as the first element's kind and its missing list or error
# prefix, then {plugin dir: missing list}. The stub PATH is the probe rows'.
CORE_ROWS = [
    ("the core's absent command is missing and comes first", json.dumps([requirement("gone"), requirement("here")]), {"a": {"id": "acme.a", "requirements": [requirement("gone")]}},
     ("core", ["gone"]), {"a": ["gone"]}),
    ("the core's list of present commands misses nothing", json.dumps([requirement("here")]), {}, ("core", []), {}),
    ("a core file that is no list misses nothing", json.dumps({"requirements": [requirement("gone")]}), {}, ("core", []), {}),
    ("an absent core file is an error element", None, {"a": {"id": "acme.a", "requirements": [requirement("gone")]}},
     ("error", "cannot read core requirements: "), {"a": ["gone"]}),
]


def core_rows(script=SCAN, quiet=False):
    """Each core row's verdict, run against SCRIPT."""
    results = []
    for name, core, manifests, want_core, want_plugins in CORE_ROWS:
        with tempfile.TemporaryDirectory() as tmp:
            files = {os.path.join("plugins", d, "manifest.json"): json.dumps(m) for d, m in manifests.items()}
            files["stubs/here"] = "#!/bin/sh\n"
            if core is not None:
                files["requirements.json"] = core
            plant(tmp, files)
            os.chmod(os.path.join(tmp, "stubs", "here"), 0o755)
            proc = scan("--core", os.path.join(tmp, "requirements.json"), os.path.join(tmp, "plugins"), script=script, env={"PATH": os.path.join(tmp, "stubs"), "LC_ALL": "C"})
            try:
                elements = json.loads(proc.stdout)
                first = elements[0]
                got_core = ("error", first["error"][:len(want_core[1])]) if "error" in first else ("core" if first["core"].endswith("requirements.json") and "text" in first else "?", first["missing"])
                got_plugins = {os.path.basename(e["dir"]): e["missing"] for e in elements[1:]}
            except (ValueError, KeyError, IndexError):
                got_core, got_plugins = None, None
            good = proc.returncode == 0 and got_core == want_core and got_plugins == want_plugins
            results.append(good if quiet else report(name, good, f" (exit={proc.returncode} core={got_core} plugins={got_plugins})\n{proc.stderr}"))
    return results


def core_control():
    """The core rows must fail on a copy of the scanner that reads the core
    file as a manifest."""
    return mutant_control("the core rows fail on a scanner that reads the core list as a manifest",
                          "missing_requirements(text, probed, bus_cache, core=True)", "missing_requirements(text, probed, bus_cache)", core_rows)


# core watch rows use --watch-core as a long-running process. Every pipe
# read has a parent deadline and kills the child on timeout.
WATCH_TREE = {"shell/shell.qml": "ShellRoot {}", "shell/Ui/Card.qml": "Item {}\n", "shell/Ui/plugins/Deep.qml": "Item {}\n",
              "shell/plugins/a/manifest.json": MANIFEST, "shell/plugins/a/Widget.qml": "Item {}\n"}


# pacman-conf stand-ins, by the answer each gives to `pacman-conf DBPath`.
PACMAN_CONF = {
    "database": "#!/bin/sh\nprintf '%s/\\n' {database}\n",
    "failing": "#!/bin/sh\necho 'error: config file /etc/pacman.conf could not be read: No such file or directory' >&2\nexit 1\n",
}


def watch_env(tmp, conf="database"):
    """The environment of a watcher in TMP: a PATH of one stand-in
    directory, holding the pacman-conf CONF names, or none when CONF is
    None. The database stand-in names TMP/db, which holds no lock."""
    stubs = os.path.join(tmp, "stubs")
    os.makedirs(stubs)
    os.makedirs(os.path.join(tmp, "db"))
    if conf is not None:
        path = os.path.join(stubs, "pacman-conf")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(PACMAN_CONF[conf].replace("{database}", shlex.quote(os.path.join(tmp, "db"))))
        os.chmod(path, 0o755)
    return {"PATH": stubs, "LC_ALL": "C"}


def start_watch(source, script, env):
    return subprocess.Popen([sys.executable, script, "--watch-core", source], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)


def kill_process(proc):
    if proc.poll() is None:
        proc.kill()
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait(timeout=2)


def read_revision(proc, timeout=2):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        ready, _, _ = select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))
        if not ready:
            break
        line = proc.stdout.readline()
        if line == "":
            break
        try:
            revision = json.loads(line)["revision"]
        except (ValueError, KeyError, TypeError):
            return None
        if isinstance(revision, str) and len(revision) == 64:
            return revision
        return None
    kill_process(proc)
    return None


def wait_success(proc, timeout=2):
    try:
        return proc.wait(timeout=timeout) == 0
    except subprocess.TimeoutExpired:
        kill_process(proc)
        return False


def fresh_revision(source, script):
    with tempfile.TemporaryDirectory() as tmp:
        proc = start_watch(source, script, watch_env(tmp))
        revision = read_revision(proc)
        kill_process(proc)
    return revision


def append_text(path, text):
    with open(path, "a", encoding="utf-8") as fh:
        fh.write(text)


def watch_rows(script=SCAN, quiet=False):
    results = []
    core_edit = "Item { property int core: 1 }\n"
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, WATCH_TREE)
        source = os.path.join(tmp, "shell")
        proc = start_watch(source, script, watch_env(tmp))
        armed = read_revision(proc)
        append_text(os.path.join(source, "Ui", "Card.qml"), "Item { property int edited: 1 }\n")
        changed = read_revision(proc)
        good = armed is not None and changed is not None and changed != armed and wait_success(proc)
        results.append(good if quiet else report("an append to an existing core file prints a new revision and exits", good, f" (armed={armed} changed={changed})"))
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, WATCH_TREE)
        source = os.path.join(tmp, "shell")
        proc = start_watch(source, script, watch_env(tmp))
        armed = read_revision(proc)
        os.makedirs(os.path.join(source, "New"))
        with open(os.path.join(source, "New", "Type.qml"), "w", encoding="utf-8") as fh:
            fh.write("Item {}\n")
        append_text(os.path.join(source, "Ui", "Card.qml"), core_edit)
        changed = read_revision(proc)
        with tempfile.TemporaryDirectory() as expect_tmp:
            plant(expect_tmp, WATCH_TREE)
            append_text(os.path.join(expect_tmp, "shell", "Ui", "Card.qml"), core_edit)
            expected = fresh_revision(os.path.join(expect_tmp, "shell"), script)
        good = armed is not None and changed is not None and changed == expected and wait_success(proc)
        results.append(good if quiet else report("an added file in a new subdirectory is ignored by the armed hash set", good, f" (armed={armed} changed={changed} expected={expected})"))
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, WATCH_TREE)
        source = os.path.join(tmp, "shell")
        proc = start_watch(source, script, watch_env(tmp))
        armed = read_revision(proc)
        os.remove(os.path.join(source, "Ui", "Card.qml"))
        changed = read_revision(proc)
        good = armed is not None and changed is not None and changed != armed and wait_success(proc)
        results.append(good if quiet else report("removing an existing core file prints a new revision and exits", good, f" (armed={armed} changed={changed})"))
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, WATCH_TREE)
        source = os.path.join(tmp, "shell")
        proc = start_watch(source, script, watch_env(tmp))
        armed = read_revision(proc)
        append_text(os.path.join(source, "plugins", "a", "Widget.qml"), "Item { property int pluginOnly: 1 }\n")
        append_text(os.path.join(source, "Ui", "Card.qml"), core_edit)
        changed = read_revision(proc)
        with tempfile.TemporaryDirectory() as expect_tmp:
            plant(expect_tmp, WATCH_TREE)
            append_text(os.path.join(expect_tmp, "shell", "Ui", "Card.qml"), core_edit)
            expected = fresh_revision(os.path.join(expect_tmp, "shell"), script)
        good = armed is not None and changed == expected and wait_success(proc)
        results.append(good if quiet else report("an edit under top-level plugins is neither watched nor hashed", good,
                                                 f" (armed={armed} changed={changed} expected={expected})"))
    with tempfile.TemporaryDirectory() as tmp:
        missing = os.path.join(tmp, "absent")
        proc = scan("--watch-core", missing, script=script)
        good = proc.returncode == 1 and proc.stdout == "" and proc.stderr.startswith("vgshell-scan: core-watch=failed")
        results.append(good if quiet else report("an absent core watch directory fails with a stable key", good, f" (exit={proc.returncode})\n{proc.stderr}"))
    return results


def watches_inode(pid, path):
    """Whether process PID holds an inotify watch on PATH's inode. The
    kernel prints each watch in /proc/PID/fdinfo as `inotify wd:%x ino:%lx
    sdev:%x` (fs/notify/fdinfo.c). sdev is the superblock's device, which
    on btrfs differs from the subvolume's st_dev (Linux 7.3.3 run in
    VGS-2359), so the inode alone is matched: every watch a row's watcher
    holds is on one temporary tree."""
    ino = f" ino:{os.stat(path).st_ino:x} "
    try:
        names = os.listdir(f"/proc/{pid}/fdinfo")
    except OSError:
        return False
    for name in names:
        try:
            with open(f"/proc/{pid}/fdinfo/{name}", encoding="ascii") as fh:
                lines = fh.read().splitlines()
        except OSError:
            continue
        if any(line.startswith("inotify ") and ino in line for line in lines):
            return True
    return False


def read_entry(proc, timeout=2):
    """The next line the watcher prints, parsed, or None, killing it, when
    none comes by TIMEOUT."""
    if select.select([proc.stdout], [], [], timeout)[0]:
        line = proc.stdout.readline()
        if line != "":
            try:
                return json.loads(line)
            except ValueError:
                return None
    kill_process(proc)
    return None


def replace_text(path, text):
    """PATH's bytes become TEXT through one rename from beside the watched
    tree, one inotify event, as pacman's own extraction raises: no trailing
    event can wake a watcher that wrongly waits."""
    scratch = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(path))), "replace.tmp")
    with open(scratch, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.replace(scratch, path)


def gone_by(path, timeout=2):
    """True once PATH no longer exists, the probe's acknowledgement."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if not os.path.lexists(path):
            return True
        time.sleep(0.01)
    return False


def tree_revision(script, edit):
    """The revision of WATCH_TREE with Card.qml's bytes EDIT, or as planted
    with None."""
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, WATCH_TREE)
        if edit is not None:
            with open(os.path.join(tmp, "shell", "Ui", "Card.qml"), "w", encoding="utf-8") as fh:
                fh.write(edit)
        return fresh_revision(os.path.join(tmp, "shell"), script)


# The watch is the watcher's acknowledgement that it saw the change and the
# lock. This real-clock window covers only a watcher that would print after
# arming it; the order before the watch needs no window.
HELD_QUIET_SECONDS = 0.2

# Runs the watcher in a child interpreter with one seam patched. VANISH
# removes the package lock just before the watcher watches the lock's
# directory: a transaction that ends between the watcher's first read of
# the lock and its watch. REINSTALL puts Card.qml's planted bytes back and
# removes the lock as the watcher asks for the lock's path: a transaction
# that reinstalls the same files and ends after the watcher's hash and
# before its read of the lock.
PROBE = """
import importlib.machinery, importlib.util, os, sys
script, source, lock, seam, planted = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("vgshell_scan_under_test", script)
spec = importlib.util.spec_from_loader("vgshell_scan_under_test", loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
add = module.inotify_add
def add_after_unlock(libc, ctypes, fd, path, *rest):
    if path == os.path.dirname(lock) and os.path.lexists(lock):
        os.unlink(lock)
    return add(libc, ctypes, fd, path, *rest)
lock_path = module.package_lock_path
def path_after_reinstall():
    os.replace(planted, os.path.join(source, "Ui", "Card.qml"))
    os.unlink(lock)
    return lock_path()
if seam == "vanish":
    module.inotify_add = add_after_unlock
else:
    module.package_lock_path = path_after_reinstall
sys.exit(module.watch_core(source))
"""

# rows printed at once: name, pacman-conf stand-in (None: none on PATH),
# mode of the package database directory (None: unchanged), and the start
# of the one stderr line the watcher must print ("" for none). Mode 0o400
# leaves the directory readable, so its watch arms, but not searchable, so
# the lock cannot be read.
AT_ONCE_ROWS = [
    ("with no pacman-conf on PATH a core change is printed at once", None, None, ""),
    ("a failing pacman-conf prints a core change at once with its cause", "failing", None, "vgshell-scan: package-lock=unread cause=exit=1"),
    ("an unreadable package lock prints a core change at once with its cause", "database", 0o400, "vgshell-scan: package-lock=unread cause=stat="),
]


def locked_tree(tmp, conf="database"):
    """(source, env, database, lock) of WATCH_TREE planted in TMP with the
    package lock held."""
    plant(tmp, WATCH_TREE)
    env = watch_env(tmp, conf)
    database = os.path.join(tmp, "db")
    lock = os.path.join(database, "db.lck")
    with open(lock, "x", encoding="ascii"):
        pass
    return os.path.join(tmp, "shell"), env, database, lock


def transaction_rows(script=SCAN, quiet=False):
    results = []

    def row(name, good, detail):
        results.append(good if quiet else report(name, good, detail))

    planted = WATCH_TREE["shell/Ui/Card.qml"]
    core_edit = planted + "Item { property int core: 1 }\n"
    later_edit = core_edit + "Item { property int later: 1 }\n"
    reinstalled_later = planted + "Item { property int later: 1 }\n"
    armed_want = tree_revision(script, None)
    core_want = tree_revision(script, core_edit)
    later_want = tree_revision(script, later_edit)
    reinstalled_want = tree_revision(script, reinstalled_later)

    with tempfile.TemporaryDirectory() as tmp:
        source, env, database, lock = locked_tree(tmp)
        card = os.path.join(source, "Ui", "Card.qml")
        proc = start_watch(source, script, env)
        armed = read_revision(proc)
        replace_text(card, core_edit)
        first = read_entry(proc)
        watching = watches_inode(proc.pid, database)
        replace_text(card, later_edit)
        silent = not select.select([proc.stdout], [], [], HELD_QUIET_SECONDS)[0]
        os.remove(lock)
        last = read_entry(proc)
        good = (armed == armed_want and first == {"revision": core_want, "pending": True} and watching and silent
                and last == {"revision": later_want} and wait_success(proc))
        row("a core change under a held package lock is printed pending at once and settled after the lock goes, as the transaction left it",
            good, f" (first={first} watching={watching} silent={silent} last={last} want={later_want})")

    with tempfile.TemporaryDirectory() as tmp:
        source, env, database, lock = locked_tree(tmp)
        card = os.path.join(source, "Ui", "Card.qml")
        proc = start_watch(source, script, env)
        armed = read_revision(proc)
        replace_text(card, core_edit)
        first = read_entry(proc)
        replace_text(card, planted)
        os.remove(lock)
        settled = read_entry(proc)
        replace_text(card, reinstalled_later)
        last = read_entry(proc)
        good = (armed == armed_want and first == {"revision": core_want, "pending": True} and settled == {"revision": armed_want}
                and last == {"revision": reinstalled_want} and wait_success(proc))
        row("a held transaction that leaves the core as armed lifts the hold and the watch goes on", good,
            f" (first={first} settled={settled} last={last})")

    with tempfile.TemporaryDirectory() as tmp:
        source, env, database, lock = locked_tree(tmp)
        proc = subprocess.Popen([sys.executable, "-I", "-c", PROBE, script, source, lock, "vanish", ""],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
        armed = read_revision(proc)
        replace_text(os.path.join(source, "Ui", "Card.qml"), core_edit)
        last = read_entry(proc)
        good = armed == armed_want and last == {"revision": core_want} and not os.path.lexists(lock) and wait_success(proc)
        row("a package lock removed before its watch is armed lets the change print", good, f" (armed={armed} last={last})")

    with tempfile.TemporaryDirectory() as tmp:
        source, env, database, lock = locked_tree(tmp)
        restore = os.path.join(tmp, "planted.tmp")
        with open(restore, "w", encoding="utf-8") as fh:
            fh.write(planted)
        proc = subprocess.Popen([sys.executable, "-I", "-c", PROBE, script, source, lock, "reinstall", restore],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
        armed = read_revision(proc)
        replace_text(os.path.join(source, "Ui", "Card.qml"), core_edit)
        reinstalled = gone_by(lock)
        replace_text(os.path.join(source, "Ui", "Card.qml"), reinstalled_later)
        last = read_entry(proc)
        good = armed == armed_want and reinstalled and last == {"revision": reinstalled_want} and wait_success(proc)
        row("a transaction that ends between the watcher's hash and its lock read is reported as it left the core", good,
            f" (reinstalled={reinstalled} last={last} want={reinstalled_want})")

    for name, conf, mode, want_stderr in AT_ONCE_ROWS:
        with tempfile.TemporaryDirectory() as tmp:
            source, env, database, lock = locked_tree(tmp, conf)
            try:
                if mode is not None:
                    os.chmod(database, mode)
                proc = start_watch(source, script, env)
                armed = read_revision(proc)
                replace_text(os.path.join(source, "Ui", "Card.qml"), core_edit)
                last = read_entry(proc)
                exited = wait_success(proc)
                stderr = proc.stderr.read()
            finally:
                os.chmod(database, 0o755)
            lines = stderr.splitlines()
            stderr_good = lines == [] if want_stderr == "" else len(lines) == 1 and lines[0].startswith(want_stderr)
            good = armed == armed_want and last == {"revision": core_want} and exited and stderr_good
            row(name, good, f" (armed={armed} last={last})\n{stderr}")
    return results


def transaction_controls():
    """The transaction rows fail on a watcher that never asks for the lock,
    one that skips the read after arming the lock's watch, one that holds
    on a lock it cannot read, one that prints no pending line, one that
    reports the hash taken before the lock read, and one that leaves the
    hold on after a transaction that left the core as armed."""
    return [
        mutant_control("the transaction rows fail on a watcher that ignores the package lock",
                       'program = shutil.which("pacman-conf")', "program = None", transaction_rows),
        mutant_control("the transaction rows fail on a watcher that does not read the lock again after arming its watch",
                       "        watched = True\n        if not package_lock_present(lock):\n            return False, watched\n", "        watched = True\n", transaction_rows),
        mutant_control("the transaction rows fail on a watcher that holds on an unreadable lock",
                       '        package_lock_unread(f"stat={exc.strerror} path={lock}")\n        return None\n',
                       '        package_lock_unread(f"stat={exc.strerror} path={lock}")\n        return True\n', transaction_rows),
        mutant_control("the transaction rows fail on a watcher that prints no pending line under a held lock",
                       'print(json.dumps({"revision": changed, "pending": True}), flush=True)', "pass", transaction_rows),
        mutant_control("the transaction rows fail on a watcher that reports the hash taken before its lock read",
                       "                try:\n                    changed, removed = armed_core_revision(directory, armed_paths)\n                except OSError:\n                    continue\n                if not removed and changed == armed:\n                    pending = core_settled_as_armed(armed, pending)\n                    continue\n",
                       "", transaction_rows),
        mutant_control("the transaction rows fail on a watcher that keeps the hold after a transaction left the core as armed",
                       '    if pending:\n        print(json.dumps({"revision": armed}), flush=True)\n', "", transaction_rows),
    ]


def watch_controls():
    """The watch rows fail when the watcher hashes no core file, hashes the
    plugins directory too, or lets additions enter the armed hash set."""
    return [
        mutant_control("the watch rows fail on a watcher that hashes no core file", "files = list(source_files(directory, skip=(\"plugins\",)))", "files = []", watch_rows),
        mutant_control("the watch rows fail on a watcher that hashes plugins with the core", "files = list(source_files(directory, skip=(\"plugins\",)))", "files = list(source_files(directory))", watch_rows),
        mutant_control("the watch rows fail on a watcher that lets additions count", "return source_revision(files), changed", "return source_revision(source_files(directory, skip=(\"plugins\",))), changed", watch_rows),
    ]


# A snapshot root whose path holds every character class the URL must
# quote: a space, a percent sign that reads as an escape, a fragment mark
# and a non-ASCII letter.
AWKWARD_ROOT = "snap shots %41 #1 \u00e9"

# Runs the scanner as its own entry point would, then prints on stderr
# whether urllib.request is loaded and the scanner's exit status.
IMPORT_PROBE = """
import json, runpy, sys
script = sys.argv[1]
sys.argv = [script, *sys.argv[2:]]
status = 0
try:
    runpy.run_path(script, run_name="__main__")
except SystemExit as exc:
    status = exc.code
sys.stderr.write(json.dumps({"status": status, "urllib.request": "urllib.request" in sys.modules}) + "\\n")
"""


def url_spelling_rows(script=SCAN, quiet=False):
    """The URL spelling row, run against SCRIPT: pathlib's as_uri, which the
    scanner must not call, is the oracle."""
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, {"plugins/a/manifest.json": MANIFEST})
        root = os.path.join(tmp, AWKWARD_ROOT)
        entry = one_entry(scan("--snapshot-dir", root, os.path.join(tmp, "plugins"), script=script))
        want = None if entry is None else pathlib.Path(os.path.join(root, entry["revision"])).as_uri()
        good = entry is not None and entry.get("loadUrl") == want
        return [good if quiet else report("loadUrl spells a root that needs quoting as pathlib's as_uri does", good, f" (got={entry and entry.get('loadUrl')} want={want})")]


def url_import_rows(script=SCAN, quiet=False):
    """The import row, run against SCRIPT in a child interpreter."""
    with tempfile.TemporaryDirectory() as tmp:
        plant(tmp, {"plugins/a/manifest.json": MANIFEST})
        base = os.path.join(tmp, "plugins")
        # -I keeps the child's imports to the interpreter's own: no user
        # site directory and no PYTHON* variable.
        proc = subprocess.run([sys.executable, "-I", "-c", IMPORT_PROBE, script, "--snapshot-dir", os.path.join(tmp, "snapshots"), base],
                              capture_output=True, text=True, check=False, env={"PATH": os.environ.get("PATH", ""), "LC_ALL": "C"})
        try:
            probe = json.loads(proc.stderr.splitlines()[-1])
            published = [e for e in json.loads(proc.stdout) if "loadUrl" in e]
        except (ValueError, IndexError):
            probe, published = None, []
        good = proc.returncode == 0 and probe is not None and probe["status"] == 0 and len(published) == 1 and probe["urllib.request"] is False
        return [good if quiet else report("a scan that publishes a snapshot leaves urllib.request unimported", good, f" (probe={probe} published={len(published)})\n{proc.stderr}")]


def url_quote_control():
    """The URL spelling row must fail on a scanner that quotes nothing."""
    return mutant_control("the URL spelling row fails on a scanner that quotes nothing",
                          'return "file://" + urllib.parse.quote(path, encoding=sys.getfilesystemencoding(), errors=sys.getfilesystemencodeerrors())',
                          'return "file://" + path', url_spelling_rows)


def url_import_control():
    """The import row must fail on a scanner that imports urllib.request
    when it publishes a snapshot. The mutant imports the module itself, so
    the control holds on every Python, whatever as_uri imports there."""
    return mutant_control("the import row fails on a scanner that imports urllib.request",
                          "    return file_url(os.path.abspath(destination))",
                          "    import urllib.request\n    return file_url(os.path.abspath(destination))", url_import_rows)


# version rows: name, the commands asked for, the answer per command, and
# the cause each failed read's stderr line names. The stub PATH holds one
# program per name below; `gone` is on no PATH.
VERSION_STUBS = {
    "named": 'echo "named 0.9.1"\necho "built 2026"\n',
    "bare": 'echo 1.2.3\n',
    "argued": 'echo "$#:$1"\n',
    "fails": 'echo 9.9.9\nexit 3\n',
    "silent": '',
    "counted": 'echo x >>"$0.count"\necho 1.0.0\n',
    "placed": 'echo "${SECRET-unset}|$LC_ALL|$(pwd)"\n',
    "stalled": 'while :; do :; done\n',
}
VERSION_TOOLS = ("env", "setpriv", "python3", "sleep")
VERSION_FORK_SECONDS = "3183"
VERSION_ROWS = [
    ("a version is the first line the command prints", ["named", "bare"], {"named": "named 0.9.1", "bare": "1.2.3"}, {}),
    ("the command is asked with --version alone", ["argued"], {"argued": "1:--version"}, {}),
    ("a command that exits non-zero has no reading", ["fails", "bare"], {"fails": None, "bare": "1.2.3"}, {"fails": "exit=3"}),
    ("a command that prints nothing has no reading", ["silent"], {"silent": None}, {"silent": "empty"}),
    ("a command on no PATH has no reading", ["gone"], {"gone": None}, {"gone": "absent"}),
    ("a path is never run", ["/bin/true"], {"/bin/true": None}, {"/bin/true": "name"}),
    ("a command named twice is read once", ["counted", "counted"], {"counted": "1.0.0"}, {}),
    ("a read gets the selected environment and starts in HOME", ["placed"], {"placed": "unset|C|{home}"}, {}),
]


def version_env(tmp):
    return {"PATH": os.path.join(tmp, "stubs") + os.pathsep + os.path.join(tmp, "tools"), "HOME": os.path.join(tmp, "home"), "SECRET": "leaked", "LC_ALL": "en_US.UTF-8"}


def version_scan(tmp, commands, script):
    return subprocess.run([sys.executable, script, "--versions", *commands], capture_output=True, text=True, check=False, env=version_env(tmp), cwd=tmp, timeout=8)


def plant_version_stubs(tmp):
    plant(tmp, {os.path.join("stubs", name): "#!/bin/sh\n" + body for name, body in VERSION_STUBS.items()})
    for name in VERSION_STUBS:
        os.chmod(os.path.join(tmp, "stubs", name), 0o755)
    os.mkdir(os.path.join(tmp, "home"))
    # The programs that start each read's group owner, its interpreter and
    # the program a lifetime stub forks, alone in their own PATH directory,
    # so no stub name finds a host program.
    os.mkdir(os.path.join(tmp, "tools"))
    for name in VERSION_TOOLS:
        os.symlink(shutil.which(name), os.path.join(tmp, "tools", name))


def scanner_copy(tmp, source):
    """A disposable scanner at TMP/vgshell-scan holding SOURCE, beside the
    library directory the scanner loads helpers from."""
    copy = os.path.join(tmp, "vgshell-scan")
    with open(copy, "w", encoding="utf-8") as fh:
        fh.write(source)
    os.symlink(os.path.join(os.path.dirname(os.path.realpath(SCAN)), "lib"), os.path.join(tmp, "lib"))
    return copy


def version_rows(script=SCAN, quiet=False):
    """Each version row's verdict, run against SCRIPT, then the stalled
    read: a copy of SCRIPT whose bound is one second answers null for the
    program that never ends, and ends itself inside the test's own bound."""
    results = []
    for name, commands, want, causes in VERSION_ROWS:
        with tempfile.TemporaryDirectory() as tmp:
            plant_version_stubs(tmp)
            proc = version_scan(tmp, commands, script)
            try:
                got = json.loads(proc.stdout)
            except ValueError:
                got = None
            expected = {command: line if line is None else line.replace("{home}", os.path.realpath(os.path.join(tmp, "home"))) for command, line in want.items()}
            named = all(f"version=unread command={command} cause={cause}" in proc.stderr for command, cause in causes.items())
            counted = name != "a command named twice is read once" or open(os.path.join(tmp, "stubs", "counted.count"), encoding="utf-8").read() == "x\n"
            good = proc.returncode == 0 and got == expected and named and counted
            results.append(good if quiet else report("versions: " + name, good, f" (exit={proc.returncode} got={got})\n{proc.stderr}"))
    with open(script, encoding="utf-8") as fh:
        source = fh.read()
    with tempfile.TemporaryDirectory() as tmp:
        plant_version_stubs(tmp)
        short = scanner_copy(tmp, source.replace("VERSION_SECONDS = 10\n", "VERSION_SECONDS = 1\n"))
        try:
            proc = version_scan(tmp, ["stalled", "bare"], short)
            good = source.count("VERSION_SECONDS = 10\n") == 1 and proc.returncode == 0 and json.loads(proc.stdout) == {"stalled": None, "bare": "1.2.3"} and "command=stalled cause=timeout=1" in proc.stderr
            detail = f" (exit={proc.returncode})\n{proc.stdout}{proc.stderr}"
        except subprocess.TimeoutExpired:
            good, detail = False, " (the scan outlived the stalled program's bound)"
        results.append(good if quiet else report("versions: a program that never ends is killed at the bound, and the others are read", good, detail))
    return results


# version lifetime rows: name, the stub's body, and whether the scanner is
# killed while the read runs or left to finish. Each stub forks a `sleep`
# into the read's group and records its pid, so the row can watch the fork
# rather than the stub the scanner started.
VERSION_FORK = "sleep " + VERSION_FORK_SECONDS
VERSION_LIFETIME_ROWS = [
    ("a read whose scanner is killed ends its forked program",
     f'{VERSION_FORK} &\necho $! >"$0.pid"\nwait\n', True),
    ("a read that answers and leaves a forked program running ends it",
     f'{VERSION_FORK} >/dev/null 2>&1 &\necho $! >"$0.pid"\necho 2.0.0\n', False),
]
# The group owner's grace (bin/lib/owned-group.py, as the scanner starts it)
# and one second of margin for a loaded host.
VERSION_FORK_BOUND = 6


def version_fork(path):
    """A pidfd for the `sleep` whose pid PATH records, or None when that
    process is gone. The fork runs the stub until it executes `sleep`, so
    its command line is polled while the pidfd holds it; a pid reused
    before the pidfd was taken never reads as `sleep` and times out."""
    with open(path, encoding="utf-8") as fh:
        pid = int(fh.read())
    try:
        fd = os.pidfd_open(pid)
    except ProcessLookupError:
        return None
    deadline = time.monotonic() + 5
    while not select.select([fd], [], [], 0)[0] and time.monotonic() < deadline:
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as fh:
                if fh.read() == VERSION_FORK.replace(" ", "\0").encode() + b"\0":
                    return fd
        except FileNotFoundError:
            break
        time.sleep(0.01)
    os.close(fd)
    return None


def version_lifetime(script=SCAN):
    """Each lifetime row's outcome against SCRIPT: `ended` when the fork is
    gone within VERSION_FORK_BOUND seconds of the scanner's end, `survived`
    when it is not, `unreached` when the read never forked or answered."""
    outcomes = []
    for name, body, killed in VERSION_LIFETIME_ROWS:
        with tempfile.TemporaryDirectory() as tmp:
            plant_version_stubs(tmp)
            stub = os.path.join(tmp, "stubs", "forker")
            plant(tmp, {os.path.join("stubs", "forker"): "#!/bin/sh\n" + body})
            os.chmod(stub, 0o755)
            recorded = stub + ".pid"
            fd = None
            proc = None
            try:
                if killed:
                    proc = subprocess.Popen([sys.executable, script, "--versions", "forker"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=version_env(tmp), cwd=tmp)
                    deadline = time.monotonic() + 5
                    while time.monotonic() < deadline and not (os.path.exists(recorded) and pathlib.Path(recorded).read_text(encoding="utf-8").endswith("\n")):
                        time.sleep(0.02)
                    fd = version_fork(recorded) if os.path.exists(recorded) else None
                    if fd is None:
                        outcomes.append((name, "unreached"))
                        continue
                    proc.kill()
                    proc.wait(timeout=5)
                else:
                    answered = version_scan(tmp, ["forker"], script)
                    if answered.returncode != 0 or json.loads(answered.stdout) != {"forker": "2.0.0"} or not os.path.exists(recorded):
                        outcomes.append((name, "unreached"))
                        continue
                    fd = version_fork(recorded)
                    if fd is None:
                        outcomes.append((name, "ended"))
                        continue
                outcomes.append((name, "ended" if select.select([fd], [], [], VERSION_FORK_BOUND)[0] else "survived"))
            finally:
                if proc is not None:
                    kill_process(proc)
                if fd is not None:
                    if not select.select([fd], [], [], 0)[0]:
                        signal.pidfd_send_signal(fd, signal.SIGKILL)
                        select.select([fd], [], [], 5)
                    os.close(fd)
    return outcomes


def version_lifetime_rows():
    return [report("versions: " + name, outcome == "ended", f" ({outcome})") for name, outcome in version_lifetime()]


# A read start with no group owner: its own session, and a parent-death
# signal on the direct child alone.
VERSION_OWNER_START = """                ["env", "--default-signal=TERM,INT,HUP", "setpriv", "--pdeathsig", "TERM", "--",
                 owner, str(os.getpid()), "5", program, "--version"],
                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                env=environment, cwd=os.environ.get("HOME") or "/", start_new_session=True)"""
VERSION_SESSION_START = """                [program, "--version"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                env=environment, cwd=os.environ.get("HOME") or "/", start_new_session=True,
                preexec_fn=lambda: __import__("ctypes").CDLL(None).prctl(1, signal.SIGKILL, 0, 0, 0))"""


def version_lifetime_control():
    """Every lifetime row's fork must survive a copy of the scanner that
    starts each read in its own session with a parent-death signal alone."""
    with open(SCAN, encoding="utf-8") as fh:
        source = fh.read()
    if source.count(VERSION_OWNER_START) != 1:
        return report("control: the owned read start occurs once in the scanner", False, f" (count={source.count(VERSION_OWNER_START)})")
    with tempfile.TemporaryDirectory() as tmp:
        mutant = scanner_copy(tmp, source.replace(VERSION_OWNER_START, VERSION_SESSION_START))
        outcomes = version_lifetime(mutant)
        return report("control: a read in its own session leaves its forked program running", all(outcome == "survived" for _, outcome in outcomes), f" ({outcomes})")


def version_controls():
    return [
        mutant_control("the version rows fail on a scanner that keeps every line", "out[name] = lines[0].strip()[:VERSION_LINE_MAX]", "out[name] = heads[name].decode()", version_rows),
        mutant_control("the version rows fail on a scanner that asks with no argument", 'program, "--version"]', "program]", version_rows),
        mutant_control("the version rows fail on a scanner that reads a failed command", "if child.returncode != 0:", "if False:", version_rows),
        mutant_control("the version rows fail on a scanner that hands down its whole environment", "environment = {name: os.environ[name] for name in VERSION_ENVIRONMENT if name in os.environ}", "environment = dict(os.environ)", version_rows),
        mutant_control("the version rows fail on a scanner that reads from its own directory", 'cwd=os.environ.get("HOME") or "/"', "cwd=None", version_rows),
        mutant_control("the version rows fail on a scanner that runs a path",
                       'if os.sep in name:\n            unread(name, "name")',
                       'if False:\n            unread(name, "name")', version_rows),
        mutant_control("the version rows fail on a scanner that leaves a stalled program running", "os.killpg(child.pid, signal.SIGKILL)", "pass", version_rows),
    ]


SNAPSHOT_BARRIER = r'''
import os, runpy, signal, sys
namespace = runpy.run_path(sys.argv[1])
main = namespace["main"]
mode, root, base = sys.argv[2:]
if mode == "removed":
    original = os.open
    def opened(path, flags, *args, **kwargs):
        fd = original(path, flags, *args, **kwargs)
        if path == root:
            print("ready", file=sys.stderr, flush=True)
            sys.stdin.buffer.read(1)
        return fd
    os.open = opened
else:
    original = main.__globals__["publish_source"]
    def publishing(*args):
        print("ready", file=sys.stderr, flush=True)
        if mode == "owner":
            signal.pause()
        else:
            sys.stdin.buffer.read(1)
        return original(*args)
    main.__globals__["publish_source"] = publishing
sys.exit(main([sys.argv[1], "--snapshot-dir", root, base]))
'''


def snapshot_lifetime_rows(script=SCAN, quiet=False):
    results = []
    for mode in ("writing", "removed", "owner"):
        with tempfile.TemporaryDirectory() as tmp:
            plant(tmp, {"plugins/a/manifest.json": MANIFEST})
            root = os.path.join(tmp, "sources")
            os.mkdir(root)
            fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
            command = [sys.executable, "-I", "-c", SNAPSHOT_BARRIER, script, mode, root, os.path.join(tmp, "plugins")]
            owner_fd = None
            if mode == "removed":
                fcntl.flock(fd, fcntl.LOCK_EX)
            if mode == "owner":
                supervisor = 'import subprocess,sys; p=subprocess.Popen(sys.argv[1:],stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL); print(p.pid,file=sys.stderr,flush=True); sys.stdin.buffer.read(1)'
                command = [sys.executable, "-I", "-c", supervisor, *command]
            proc = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ENV, bufsize=0)
            try:
                ready = select.select([proc.stderr], [], [], 5)[0]
                line = proc.stderr.readline() if ready else b""
                if mode == "owner" and line.strip().isdigit():
                    owner_fd = os.pidfd_open(int(line))
                    ready = select.select([proc.stderr], [], [], 5)[0]
                    line = proc.stderr.readline() if ready else b""
                good = line == b"ready\n"
                if good and mode == "writing":
                    try:
                        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        good = False
                    except BlockingIOError:
                        pass
                    fcntl.flock(fd, fcntl.LOCK_UN)
                elif good and mode == "removed":
                    shutil.rmtree(root)
                    fcntl.flock(fd, fcntl.LOCK_UN)
                elif good and mode == "owner":
                    proc.terminate()
                    proc.wait(timeout=5)
                    good = bool(select.select([owner_fd], [], [], 5)[0])
                    if good:
                        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        good = os.listdir(root) == []
                if mode != "owner":
                    stdout, stderr = proc.communicate(b"x", timeout=5)
                    if mode == "removed":
                        entries = json.loads(stdout)
                        good = good and not os.path.exists(root) and len(entries) == 1 and "error" in entries[0]
                    else:
                        good = good and proc.returncode == 0 and bool(json.loads(stdout)[0].get("loadUrl"))
                results.append(good if quiet else report(f"snapshot lifetime: {mode}", good))
            finally:
                kill_process(proc)
                if owner_fd is not None:
                    if not select.select([owner_fd], [], [], 0)[0]:
                        signal.pidfd_send_signal(owner_fd, signal.SIGKILL)
                        select.select([owner_fd], [], [], 5)
                    os.close(owner_fd)
                os.close(fd)
    return results


def snapshot_lifetime_controls():
    return [
        mutant_control("snapshot writers must hold their root lock", "fcntl.flock(snapshot_fd, fcntl.LOCK_EX)", "pass", snapshot_lifetime_rows),
        mutant_control("a queued scan cannot recreate a removed root", "not os.path.samestat(os.fstat(snapshot_fd), os.stat(args.snapshot_dir))", "False", snapshot_lifetime_rows),
        mutant_control("a snapshot writer stops with its parent", "libc = ctypes.CDLL(None, use_errno=True)\n            if not set_parent_death_signal(libc, ctypes, parent_pid):", "libc = ctypes.CDLL(None, use_errno=True)\n            if False:", snapshot_lifetime_rows),
    ]


def main():
    if os.geteuid() == 0:
        print("status=not-measured reason=euid-0")
        return 77
    if shutil.which("dbus-daemon") is None:
        print("test-vgshell-scan: status=not-measured reason=dbus-daemon-missing")
        return 77
    results = [run_row(*row) for row in ROWS]
    results += listing_lifetime_rows()
    results.append(mutant_control("listing lifetime rows reject the old cannot-stat error for a removed plugin",
                                  "        except FileNotFoundError:\n            # Plugin removal can finish after listdir returned its name.\n            continue\n", "", listing_lifetime_rows))
    results += revision_rows()
    results += manifest_open_rows()
    results += migration_rows()
    results.append(mutant_control("migration entry discovery", 'entry["migrate"] = True', 'pass', migration_rows))
    results += probe_rows()
    results += path_listing_rows()
    results.append(probe_control())
    results += drm_driver_rows()
    results.append(mutant_control("the DRM rows reject the original scan without driver facts",
                                  'return {"nvidia": probed[key]}', 'return {}', drm_driver_rows))
    results += nm_vpn_rows()
    results += library_rows()
    results.append(mutant_control("the library rows reject treating a missing file as present",
                                  "present = probed[key]", "present = True", library_rows))
    results += clock_location_rows()
    results.append(mutant_control("the VPN rows reject treating a missing plugin as present",
                                  'present = name in probed[("nmVpn",)]', 'present = True', nm_vpn_rows))
    results += dbus_rows()
    results += dbus_controls()
    results += core_rows()
    results.append(core_control())
    results += watch_rows()
    results += watch_controls()
    results += transaction_rows()
    results += transaction_controls()
    results += version_rows()
    results += version_controls()
    results += version_lifetime_rows()
    results.append(version_lifetime_control())
    results += snapshot_lifetime_rows()
    results += snapshot_lifetime_controls()
    results += url_spelling_rows()
    results += url_import_rows()
    results.append(url_quote_control())
    results.append(url_import_control())
    if all(results):
        print("test-vgshell-scan: ok")
        return 0
    print("test-vgshell-scan: failing")
    return 1


if __name__ == "__main__":
    sys.exit(main())
