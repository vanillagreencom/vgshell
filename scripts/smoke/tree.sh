# Sourced by scripts/sandbox-shots.sh, scripts/smoke/harness.sh,
# scripts/test-qml-smoke.sh and scripts/test-sandbox-shots.sh: export a
# revision's product tree.

# tree_export CHECKOUT REV DIR: extract the product tree and its
# installer files into DIR. Non-zero when git or tar fails.
tree_export() {
  local checkout="$1" rev="$2" dir="$3" package=() at
  # The Jarvis base package a revision holds: none before VGS-1195, the
  # jarvis skill until VGS-1542, then the package's home render. The
  # mailbox library the package's settings reader sources rides with it,
  # where the revision holds one. git archive refuses a path the revision
  # lacks.
  for at in .agents/skills/jarvis packaging/jarvis-home .agents/skills/mailbox/scripts/lib; do
    ! git -C "$checkout" cat-file -e "$rev:$at" 2>/dev/null || package+=("$at")
  done
  git -C "$checkout" archive "$rev" shell bin config themes "${package[@]}" VERSION LICENSE README.md | tar -x -C "$dir"
}

# tree_harness_copy CHECKOUT TARGET TREE: make the sandbox copy the smoke
# harness runs. TREE is the product tree under test. CHECKOUT supplies the
# packaging, smoke scripts and documentation. TREE supplies its own VERSION.
tree_harness_copy() {
  python3 - "$1" "$2" "$3" <<'PY'
import os, pathlib, shutil, stat, sys
source, target, tree = map(pathlib.Path, sys.argv[1:])
for directory in ("shell", "bin", "config", "themes"):
    shutil.copytree(tree / directory, target / directory)
shutil.copytree(source / "packaging", target / "packaging")
# The base package Jarvis copies into a home folder (backend/Core.js), the
# revision's own: without it Jarvis refuses every home folder as
# home=package. A tree exported from before VGS-1195 holds none. The
# mailbox library a ready home copies beside the package
# (scripts/fixtures/jarvis/home.js) comes from the same tree, so a tree
# that holds none gets none.
for package in map(pathlib.Path, (".agents/skills/jarvis", "packaging/jarvis-home", ".agents/skills/mailbox/scripts/lib")):
    shutil.rmtree(target / package, ignore_errors=True)
    if (tree / package).is_dir():
        shutil.copytree(tree / package, target / package)
shutil.copytree(source / "scripts", target / "scripts")
for file_name in ("VERSION", "LICENSE", "README.md"):
    origin = (tree if file_name == "VERSION" else source) / file_name
    shutil.copyfile(origin, target / file_name)
# Nix store inputs have read-only modes. Instrumentation edits this owned
# copy, while the input and any links outside the copy stay untouched.
for directory, _, files in os.walk(target, followlinks=False):
    owned = pathlib.Path(directory)
    owned.chmod(owned.stat().st_mode | stat.S_IWUSR)
    for name in files:
        owned = pathlib.Path(directory, name)
        mode = owned.lstat().st_mode
        if not stat.S_ISLNK(mode):
            owned.chmod(mode | stat.S_IWUSR)
PY
}

# Restore the one exported install's managed engine using the runtime's
# identity owner. The sandbox copy has no .git, so its identity is a release.
tree_harness_engine() { # TREE TARGET DATA_HOME
  local tree="$1" target="$2" data="$3" engine root
  [[ -d $tree/.engines ]] || return 0
  local engines=("$tree/.engines/"*)
  [[ ${#engines[@]} -eq 1 && -e ${engines[0]}/bin/qs ]] || return 1
  engine="$(readlink -f -- "${engines[0]}")" || return
  root="$(node - "$target/bin/lib/engine.js" "$data" "$target" <<'JS'
process.stdout.write(require(process.argv[2]).rootFor(process.argv[3], process.argv[4]));
JS
)" || return
  mkdir -p -- "${root%/*}"
  ln -s -- "$engine" "$root"
}

# tree_smoke_observer CHECKOUT TARGET [archive|omit-collector]: make the probe
# entry in an owned runtime tree, including an installed prefix before its snapshot.
# Archive mode reads configuration through the old revision's public state.
# Omit-collector mode regenerates only the entry in a copy of a named tree.
tree_smoke_observer() {
  python3 - "$1" "$2" "${3:-named}" <<'PY'
import pathlib, sys

source, target = map(pathlib.Path, sys.argv[1:3])
mode = sys.argv[3]
if mode not in ("named", "archive", "omit-collector"):
    sys.exit(f"smoke observer: unknown mode={mode}")
omit_collector = mode == "omit-collector"
if omit_collector and target.is_symlink():
    sys.exit(f"smoke observer: control tree is a symlink: {target}")
directory = target.resolve(strict=True) / "shell"
entry = directory / "shell.qml"
product = directory / "SmokeProduct.qml"
probe = directory / "Probe.qml"
if directory.is_symlink() or entry.is_symlink() or not entry.is_file():
    sys.exit(f"smoke observer: product entry is not a regular file in the owned shell directory: {entry}")
for path in (product, probe):
    if omit_collector:
        if path.is_symlink() or not path.is_file():
            sys.exit(f"smoke observer: control source is not a regular file: {path}")
    elif path.exists() or path.is_symlink():
        sys.exit(f"smoke observer: destination already exists: {path}")

# Quickshell 0.3.1 parses instance pragmas only in the entry file, before
# the first trimmed line starting with import (src/launch/launch.cpp).
# https://quickshell.org/docs/v0.3.1/guide/advanced/#instance-pragmas
pragmas = []
collector_directives = []
for raw in (product if omit_collector else entry).read_bytes().splitlines(keepends=True):
    line = raw.decode("utf-8-sig").strip()
    if line.startswith("import"):
        break
    if line.startswith("//@ pragma "):
        if omit_collector:
            directive = line.removeprefix("//@ pragma ")
            env_name, separator, _ = directive.partition("=")
            if separator and env_name.split() == ["Env", "QV4_GC_TIMELIMIT"]:
                collector_directives.append(len(pragmas))
        pragmas.append(raw)

entry_body = '''import Quickshell

SmokeProduct {
    id: product
    Probe {
        productShell: product
        archivedTree: %s
    }
}
''' % ("true" if mode == "archive" else "false")
body = entry_body.encode("ascii")
if omit_collector:
    if len(collector_directives) != 1:
        sys.exit(f"smoke observer: expected one collector directive, found {len(collector_directives)}")
    if entry.read_bytes() != b"".join(pragmas) + body:
        sys.exit(f"smoke observer: expected a generated named entry: {entry}")
    del pragmas[collector_directives[0]]
    staged_entry = directory / "shell.qml.next"
    with staged_entry.open("xb") as output:
        output.write(b"".join(pragmas) + body)
    staged_entry.replace(entry)
    sys.exit(0)

probe_bytes = (source / "scripts/smoke/Probe.qml").read_bytes()
entry.rename(product)
with probe.open("xb") as output:
    output.write(probe_bytes)
with entry.open("xb") as output:
    output.write(b"".join(pragmas) + body)
PY
}
