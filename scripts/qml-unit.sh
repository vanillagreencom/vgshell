#!/usr/bin/env bash
# Run the QML unit tests: every scripts/qml-tests/tst_*.qml under
# qmltestrunner on the offscreen platform, against the shipped qs.Ui and
# qs.Commons files. The tests need Qt and no Wayland session.
#
# Usage: scripts/qml-unit.sh [--offscreen|--shaders] [--ui DIR] [--commons DIR] [--core DIR] [--tests DIR] [TEST...]
#   --offscreen    run only offscreen tests
#   --shaders      run only shader tests (default: both groups)
#   --ui DIR       the qs.Ui module to test (default: shell/Ui); the control
#                  points it at a mutated copy
#   --commons DIR  the qs.Commons files (default: shell/Commons)
#   --core DIR     the qs.Core files (default: shell/Core)
#   --tests DIR    the test directory (default: scripts/qml-tests)
#   TEST           one or more test files to run instead of the directory
#
# The import root is built in a temporary directory: qs/Ui links to the
# module under test with an offscreen ModalDialog interface; qs/Commons
# holds the shipped Theme.qml, Tokens.js,
# ThemeLogic.js, Glass.js, Inset.js, SessionLockState.js, WatchedFile.qml,
# Paths.qml, TextList.js, DesktopLaunch.js and Timestamp.js with the Duration.js it
# imports, under a qmldir of their own, beside a
# stand-in ThemeSource that takes a document from the UnitTheme singleton of
# the qs.Unit module and calls the shipped accept; a stand-in Quickshell
# module supplies the Singleton and Scope types, a PopupWindow that
# positions nothing, a ScriptModel that follows the packaged Quickshell
# pin's keyed reconciliation and subsequent value refresh, a
# LazyLoader that builds its component while active, a Variants that builds
# one delegate per model entry, a DesktopEntries whose
# application list a test replaces and a Quickshell singleton whose env
# answers "env:NAME" for every variable but the bundled font paths, so
# Paths names directories under it, a QsWindow
# singleton whose window a test names, and a stand-in
# Quickshell.Io a FileView and Process the test finishes by hand, since the real
# modules' plugins do not load outside the shell. qs/Core holds the shipped
# core files the tests drive, the Config singleton among them, whose two
# files are read through those stand-in views, and the PluginStatus
# singleton, beside stand-in Registry,
# Capabilities, Notices and Compositor singletons, the last recording the key
# capture's requests, and
# a stand-in Quickshell.Hyprland supplies GlobalShortcut, a Hyprland
# singleton whose events a test emits and a HyprlandFocusGrab whose commits
# a test reads. Beside UnitTheme, qs.Unit holds
# UnitCase, the TestCase a test uses to wait for a drawn frame, and
# UnitPaths, the directory of the module under test, and UnitQt, whose
# VERSION is the runner's Qt version as the qmlformat beside the runner
# reports it, or null when that read fails. Nothing under the repository
# is written.
#
# A test file fails on any warning or error it logs, console.warn and
# console.error included, unless a declaration in that file expects it:
#   // expected-log: <message> -- <reason>
# in the comment block directly above `function <name>(`. It covers the
# lines qmltestrunner attributes to that function (`::<name>(`) whose
# message holds <message> as a literal substring: a log line holds
# absolute file:// paths and quotes, and a literal needs no escaping.
# Several may stack above one function. A declaration that matches no line
# of its function in the run fails the file as stale:
#   qml-unit: unexpected-log file=<name> line=<log line>
#   qml-unit: expected-log unmatched file=<name> line=<n> message=<message>
# A declaration with no reason, or with no function under its block, is
# refused (exit 2). A warning or error logged outside a test function, at
# load or at teardown, has no declaration and always fails. QtTest drops
# those from its log, so the run forces Qt's own handler to stderr and
# marks their level with QT_MESSAGE_PATTERN, which also adds `warning: ` or
# `critical: ` to the message of an attributed line. Debug and info lines
# are not judged, and no declaration excuses a script error.
#
# A test file fails when its code calls waitForRendering. QtTest's wait is
# for a new frame swap and a window with its state drawn schedules none, so
# the bare wait fails under host load with no product change. A test waits
# through UnitCase.renderedFrame, which asks the window for the frame first.
# A comment may name the call. One call is excused, by file and function:
# the one in test_the_rendered_wait_answers_on_a_settled_window of
# tst_rendered_frame.qml, which finds a window settled.
#   qml-unit: bare-wait file=<name> line=<n>
#
# The offscreen platform holds two screens: `one` at scale 1, where a test's
# own window opens, and `two` at scale 2, where a test opens a window to
# draw at 2x. `two` lies far below `one`, so a test window wider than `one`
# stays on it. The screen's `dpr` key alone reports the ratio and
# still draws at scale 1, so QT_SCREEN_SCALE_FACTORS sets it; a run under
# qmltestrunner 6.11.2 drew a half-pixel step as one device pixel there.
#
# Every test runs the QML engine mode the shell runs: each
# `//@ pragma Env QV4_<NAME> = <VALUE>` line of the repository's
# shell/shell.qml, read at each run, sets that variable for qmltestrunner, so
# its garbage collector is the shell's. An Env pragma with no `=` or no
# variable name is refused (exit 2):
#   qml-unit: refused: pragma=unparsed file=<path> line=<n>
#
# The shader tests, which read pixels a MultiEffect draws, run on the xcb
# platform under xvfb-run, which picks the first display whose
# /tmp/.X<n>-lock is absent and only then starts Xvfb, so two runs at once
# can pick one display and the second Xvfb fails. The world has private /tmp, so
# every run holds /tmp/.vgshell-qml-unit-xvfb.lock with flock for its whole
# xvfb-run call, and a missing flock is not measured like a missing Xvfb.
#
# The shader tests draw with software GL, which aborts where no render
# node is visible, as in a confined lane. The run reads the node as the
# nested sandbox does, through scripts/smoke/render-node.sh. With none, it
# starts no shader test and no Xvfb, runs the rest and prints once:
#   qml-unit: status=not-measured missing=render-node
#
# QML_UNIT_RUNNER names the qmltestrunner binary; unset, the one on PATH
# or under /usr/lib/qt6/bin is used. Exit 0 when every test passed, 1 when
# one failed, logged an unexpected line or could not load, 2 on a refusal,
# 77 when no runner was found or, with no other failure, no render node:
#   qml-unit: status=not-measured missing=qmltestrunner
# loads: scripts/qml-tests/stand-ins/* -- the runner copies every stand-in it lists
set -euo pipefail

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
ui="$repo/shell/Ui"
commons="$repo/shell/Commons"
core="$repo/shell/Core"
tests="$repo/scripts/qml-tests"
files=()
group=all
argv=("$@")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --offscreen) group=offscreen; shift ;;
    --shaders) group=shaders; shift ;;
    --ui) ui="$(readlink -f -- "$2")"; shift 2 ;;
    --commons) commons="$(readlink -f -- "$2")"; shift 2 ;;
    --core) core="$(readlink -f -- "$2")"; shift 2 ;;
    --tests) tests="$(readlink -f -- "$2")"; shift 2 ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    -*) printf 'qml-unit: refused: argument=%s\n' "$1" >&2; exit 2 ;;
    *) files+=("$(readlink -f -- "$1")"); shift ;;
  esac
done

runner="${QML_UNIT_RUNNER:-}"
if [[ -z $runner ]]; then
  if ! runner="$(command -v qmltestrunner)"; then
    runner=/usr/lib/qt6/bin/qmltestrunner
  fi
fi
if [[ -z $runner || ! -x $runner ]]; then
  echo "qml-unit: status=not-measured missing=qmltestrunner"
  exit 77
fi
# No process the runner starts may open an amdgpu node, so the run goes on
# only where none is visible: scripts/smoke/gpu-fence.sh.
"$repo/scripts/smoke/gpu-fence.sh" --check || exec "$repo/scripts/smoke/gpu-fence.sh" "$self" "${argv[@]}"

# Read as Quickshell reads its pragmas (src/launch/launch.cpp at 2b4501a,
# the pin in packaging/arch/vgshell-quickshell/PKGBUILD): each trimmed line
# before the first that starts with `import`, an Env pragma split at its
# first `=` with both sides trimmed; Quickshell refuses to start on one with
# no `=`. Only QV4_ variables are applied: the rest set the shell's own
# session, which a test does not run.
engine_settings="$(python3 - "$repo/shell/shell.qml" <<'PY'
import re, sys

path = sys.argv[1]
try:
    lines = open(path, encoding="utf-8").read().splitlines()
except OSError as error:
    print(f"qml-unit: refused: pragma-file=unreadable file={path} error={error.strerror}", file=sys.stderr)
    sys.exit(2)
for number, raw in enumerate(lines, 1):
    line = raw.strip()
    if line.startswith("import"):
        break
    if not line.startswith("//@ pragma "):
        continue
    pragma = line[len("//@ pragma "):].strip()
    if not pragma.startswith("Env "):
        continue
    name, separator, value = pragma[len("Env "):].partition("=")
    name, value = name.strip(), value.strip()
    if not separator or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
        print(f"qml-unit: refused: pragma=unparsed file={path} line={number}", file=sys.stderr)
        sys.exit(2)
    if name.startswith("QV4_"):
        print(f"{name}={value}")
PY
)" || exit 2
engine_environment=()
[[ -z $engine_settings ]] || mapfile -t engine_environment <<<"$engine_settings"

root="$(mktemp -d "$TMPDIR/qml-unit.XXXXXX")"
trap 'rm -rf -- "${root:?}"' EXIT
imports="$root/imports"
mkdir -p "$imports/qs/Commons" "$imports/qs/Core" "$imports/qs/Unit" "$imports/Quickshell/Io" "$imports/Qt/labs/folderlistmodel" "$root/home" "$root/runtime"
chmod 700 "$root/runtime"
printf '{"screens": [{"name": "one", "x": 0, "y": 0, "width": 800, "height": 600, "logicalDpi": 96, "logicalBaseDpi": 96}, {"name": "two", "x": 0, "y": 20000, "width": 1600, "height": 1200, "logicalDpi": 96, "logicalBaseDpi": 96}]}\n' >"$root/screens.json"
# A plugin's footer test builds the real Displays pane offscreen. Its
# inactive modal still resolves its window imports, so only this interface
# is replaced. The nested Displays row tests the actual modal host.
mkdir -p "$imports/qs/Ui"
for entry in "$ui"/*; do
  [[ ${entry##*/} == qmldir ]] && continue
  ln -s -- "$entry" "$imports/qs/Ui/${entry##*/}"
done
sed 's@^ModalDialog 1.0 overlay/ModalDialog.qml$@ModalDialog 1.0 UnitModalDialog.qml@' "$ui/qmldir" >"$imports/qs/Ui/qmldir"
cp -- "$tests/stand-ins/ModalDialog.qml" "$imports/qs/Ui/UnitModalDialog.qml"
# The list is the part of qs.Commons these modules host: the module's own
# qmldir names Time and Workspaces too, whose Quickshell types do not load
# outside the shell, and a type a linked file names is resolved when that
# file compiles.
for file in Theme.qml Tokens.js ThemeLogic.js Glass.js Inset.js SettingValues.js SetupState.js SessionLockState.js ClearingInset.qml WatchedFile.qml AnchorTracker.qml Paths.qml DesktopLaunch.js AccountDirectories.js AppSearch.js Reply.js PageReference.js TuiArguments.js Duration.js Timestamp.js TextList.js; do
  [[ -f $commons/$file ]] || { printf 'qml-unit: refused: missing=%s\n' "$commons/$file" >&2; exit 2; }
  ln -s -- "$commons/$file" "$imports/qs/Commons/$file"
done
cp -- "$tests/stand-ins/ThemeSource.qml" "$imports/qs/Commons/ThemeSource.qml"
cp -- "$tests/stand-ins/Time.qml" "$imports/qs/Commons/Time.qml"
printf 'module qs.Commons\nsingleton Theme 1.0 Theme.qml\ninternal ThemeSource ThemeSource.qml\nsingleton Time 1.0 Time.qml\nInset 1.0 Inset.js\nSettingValues 1.0 SettingValues.js\nSessionLockState 1.0 SessionLockState.js\nClearingInset 1.0 ClearingInset.qml\nWatchedFile 1.0 WatchedFile.qml\nAnchorTracker 1.0 AnchorTracker.qml\nsingleton Paths 1.0 Paths.qml\nDesktopLaunch 1.0 DesktopLaunch.js\nAccountDirectories 1.0 AccountDirectories.js\nReply 1.0 Reply.js\nPageReference 1.0 PageReference.js\nTuiArguments 1.0 TuiArguments.js\nDuration 1.0 Duration.js\nTimestamp 1.0 Timestamp.js\nTextList 1.0 TextList.js\n' >"$imports/qs/Commons/qmldir"
printf 'SetupState 1.0 SetupState.js\nAppSearch 1.0 AppSearch.js\n' >>"$imports/qs/Commons/qmldir"
for file in Notifier.qml Config.qml PluginStatus.qml HandoffRegistry.qml TuiRecords.qml SystemSteps.qml ThemeRunner.qml SessionLock.qml ShortcutRegistry.qml KeyCapture.qml HyprlandLayer.qml HyprlandState.qml HyprlandState.js HyprctlReader.qml MonitorState.qml PluginLogic.js ConfigLogic.js Pads.js PackageManagers.js PackageReview.js MonitorLogic.js HyprlandLayer.js Dispatch.js; do
  [[ -f $core/$file ]] || { printf 'qml-unit: refused: missing=%s\n' "$core/$file" >&2; exit 2; }
  ln -s -- "$core/$file" "$imports/qs/Core/$file"
done
cp -- "$tests/stand-ins/ShortcutRegistryInputs.qml" "$imports/qs/Core/Registry.qml"
cp -- "$tests/stand-ins/ShortcutCapabilities.qml" "$imports/qs/Core/Capabilities.qml"
cp -- "$tests/stand-ins/KeyCaptureCompositor.qml" "$imports/qs/Core/Compositor.qml"
cp -- "$tests/stand-ins/Notices.qml" "$imports/qs/Core/Notices.qml"
printf 'module qs.Core\nsingleton Notifier 1.0 Notifier.qml\nsingleton Config 1.0 Config.qml\nsingleton PluginStatus 1.0 PluginStatus.qml\nTuiRecords 1.0 TuiRecords.qml\nSystemSteps 1.0 SystemSteps.qml\nThemeRunner 1.0 ThemeRunner.qml\nSessionLock 1.0 SessionLock.qml\nShortcutRegistry 1.0 ShortcutRegistry.qml\nKeyCapture 1.0 KeyCapture.qml\nHyprlandState 1.0 HyprlandState.qml\nHyprctlReader 1.0 HyprctlReader.qml\nMonitorState 1.0 MonitorState.qml\nsingleton Registry 1.0 Registry.qml\nsingleton Capabilities 1.0 Capabilities.qml\nsingleton Compositor 1.0 Compositor.qml\nsingleton Notices 1.0 Notices.qml\nPluginLogic 1.0 PluginLogic.js\nConfigLogic 1.0 ConfigLogic.js\nPackageManagers 1.0 PackageManagers.js\nMonitorLogic 1.0 MonitorLogic.js\nHyprlandLayer 1.0 HyprlandLayer.qml\nLayerLogic 1.0 HyprlandLayer.js\nDispatch 1.0 Dispatch.js\n' >"$imports/qs/Core/qmldir"
cp -- "$tests/stand-ins/UnitTheme.qml" "$tests/stand-ins/UnitCase.qml" "$imports/qs/Unit/"
printf 'HandoffRegistry 1.0 HandoffRegistry.qml\n' >>"$imports/qs/Core/qmldir"
# Where the module under test is, for the test that reads its qmldir.
printf '.pragma library\nvar UI_DIR = %s;\n' "$(python3 -c 'import json, sys; print(json.dumps("file://" + sys.argv[1]))' "$ui")" >"$imports/qs/Unit/UnitPaths.js"
# The runner's Qt version, from the qmlformat Qt installs beside it, or
# null when that read fails, so a test that branches on it fails.
qt_version=null
if version_line="$(env -i LC_ALL=C.UTF-8 "$(dirname -- "$(readlink -f -- "$runner")")/qmlformat" --version 2>/dev/null)" \
  && [[ $version_line =~ ^qmlformat\ ([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
  qt_version="\"${BASH_REMATCH[1]}\""
fi
printf '.pragma library\nvar VERSION = %s;\n' "$qt_version" >"$imports/qs/Unit/UnitQt.js"
printf 'module qs.Unit\nsingleton UnitTheme 1.0 UnitTheme.qml\nUnitCase 1.0 UnitCase.qml\nUnitPaths 1.0 UnitPaths.js\nUnitQt 1.0 UnitQt.js\n' >"$imports/qs/Unit/qmldir"
for file in Singleton.qml Scope.qml PopupWindow.qml Edges.qml PopupAdjustment.qml Quickshell.qml QsWindow.qml DesktopEntries.qml ScriptModel.qml LazyLoader.qml Variants.qml Region.qml ElapsedTimer.qml; do
  cp -- "$tests/stand-ins/$file" "$imports/Quickshell/$file"
done
printf 'module Quickshell\nSingleton 1.0 Singleton.qml\nScope 1.0 Scope.qml\nPopupWindow 1.0 PopupWindow.qml\nEdges 1.0 Edges.qml\nPopupAdjustment 1.0 PopupAdjustment.qml\nsingleton Quickshell 1.0 Quickshell.qml\nsingleton QsWindow 1.0 QsWindow.qml\nsingleton DesktopEntries 1.0 DesktopEntries.qml\nScriptModel 1.0 ScriptModel.qml\nLazyLoader 1.0 LazyLoader.qml\nVariants 1.0 Variants.qml\nRegion 1.0 Region.qml\n' >"$imports/Quickshell/qmldir"
printf 'ElapsedTimer 1.0 ElapsedTimer.qml\n' >>"$imports/Quickshell/qmldir"
# The variables the stand-in Quickshell answers as set: the bundled fonts
# Theme.qml loads, the files themselves, since no runner makes the copies
# `vgshell run` names; and VGSHELL_STARTED_AT, the instant `vgshell run`
# starts the shell at, fixed at 5000 ms after the epoch so a case can place
# an update outcome before or after it.
python3 -c 'import json, sys; print(".pragma library\nvar VALUES = " + json.dumps({"VGSHELL_FONT_SANS": sys.argv[1] + "/InterVariable.ttf", "VGSHELL_FONT_MONO": sys.argv[1] + "/JetBrainsMono-Variable.ttf", "VGSHELL_STARTED_AT": "5000"}) + ";")' "$repo/shell/assets/fonts" >"$imports/Quickshell/UnitEnv.js" \
  || { printf 'qml-unit: refused: unit-env=unwritten\n' >&2; exit 2; }
# The shipped notification panel imports this type for hidden media. The
# image-free boundary fixture needs its Rectangle interface only; rounded
# image clipping remains covered by the real shell's notification smoke.
mkdir -p -- "$imports/Quickshell/Widgets"
printf 'import QtQuick\nRectangle { clip: true }\n' >"$imports/Quickshell/Widgets/ClippingRectangle.qml"
printf 'module Quickshell.Widgets\nClippingRectangle 1.0 ClippingRectangle.qml\n' >"$imports/Quickshell/Widgets/qmldir"
printf 'import QtQuick\nImage {}\n' >"$imports/Quickshell/Widgets/IconImage.qml"
printf 'IconImage 1.0 IconImage.qml\n' >>"$imports/Quickshell/Widgets/qmldir"
mkdir -p -- "$imports/Quickshell/Hyprland"
cp -- "$tests/stand-ins/GlobalShortcut.qml" "$imports/Quickshell/Hyprland/GlobalShortcut.qml"
cp -- "$tests/stand-ins/Hyprland.qml" "$imports/Quickshell/Hyprland/Hyprland.qml"
cp -- "$tests/stand-ins/HyprlandFocusGrab.qml" "$imports/Quickshell/Hyprland/HyprlandFocusGrab.qml"
printf 'module Quickshell.Hyprland\nGlobalShortcut 1.0 GlobalShortcut.qml\nHyprlandFocusGrab 1.0 HyprlandFocusGrab.qml\nsingleton Hyprland 1.0 Hyprland.qml\n' >"$imports/Quickshell/Hyprland/qmldir"
# Screen mirroring reads the local links. The test owns the device list.
mkdir -p -- "$imports/Quickshell/Networking"
printf 'pragma Singleton\nimport QtQml\nQtObject { property var devices: ({ values: [] }); property bool wifiEnabled: false }\n' >"$imports/Quickshell/Networking/Networking.qml"
printf 'import QtQml\nQtObject { enum Type { Wifi, Wired } }\n' >"$imports/Quickshell/Networking/DeviceType.qml"
printf 'module Quickshell.Networking\nsingleton Networking 1.0 Networking.qml\nDeviceType 1.0 DeviceType.qml\n' >"$imports/Quickshell/Networking/qmldir"
# Jarvis reads the current default source and tracks its ready/audio fields.
# Tests own these observations; this module connects to no audio service.
mkdir -p -- "$imports/Quickshell/Services/Pipewire"
printf 'pragma Singleton\nimport QtQml\nQtObject { property bool ready: false; property var defaultAudioSource: null }\n' >"$imports/Quickshell/Services/Pipewire/Pipewire.qml"
printf 'import QtQml\nQtObject { property var objects: [] }\n' >"$imports/Quickshell/Services/Pipewire/PwObjectTracker.qml"
printf 'module Quickshell.Services.Pipewire\nsingleton Pipewire 1.0 Pipewire.qml\nPwObjectTracker 1.0 PwObjectTracker.qml\n' >"$imports/Quickshell/Services/Pipewire/qmldir"
for file in FileView.qml Process.qml StdioCollector.qml SplitParser.qml ProcessRegistry.qml FileViewError.qml; do
  cp -- "$tests/stand-ins/$file" "$imports/Quickshell/Io/$file"
done
cp -- "$tests/stand-ins/FolderListModel.qml" "$tests/stand-ins/FolderListRegistry.qml" "$imports/Qt/labs/folderlistmodel/"
printf 'module Quickshell.Io\nFileView 1.0 FileView.qml\nProcess 1.0 Process.qml\nStdioCollector 1.0 StdioCollector.qml\nSplitParser 1.0 SplitParser.qml\nsingleton ProcessRegistry 1.0 ProcessRegistry.qml\nsingleton FileViewError 1.0 FileViewError.qml\n' >"$imports/Quickshell/Io/qmldir"
printf 'module Qt.labs.folderlistmodel\nFolderListModel 1.0 FolderListModel.qml\nsingleton FolderListRegistry 1.0 FolderListRegistry.qml\n' >"$imports/Qt/labs/folderlistmodel/qmldir"

if [[ ${#files[@]} -eq 0 ]]; then
  mapfile -t files < <(find "$tests" -maxdepth 1 -name 'tst_*.qml' | sort)
fi
if [[ ${#files[@]} -eq 0 ]]; then
  printf 'qml-unit: refused: tests=none dir=%s\n' "$tests" >&2
  exit 2
fi

# Judge one file's logged lines against its declarations, as the header
# states. Exit 0 when every line is expected and every declaration matched,
# 1 on a finding, 2 on a refused declaration.
judge_log() { # TEST_FILE OUTPUT_FILE
  python3 - "$1" "$2" <<'PY'
import os, re, sys

test_path, out_path = sys.argv[1], sys.argv[2]
name = os.path.basename(test_path)
DECLARATION = re.compile(r"^\s*//\s*expected-log:(.*)$")
FUNCTION = re.compile(r"^\s*function\s+(\w+)\s*\(")
ATTRIBUTED = re.compile(r"^(?:QWARN  |QCRITICAL): [^( ]*::(\w+)\([^)]*\) (.*)$")
LOGGED = re.compile(r"^(?:QWARN  |QCRITICAL): ")
OUTSIDE = re.compile(r"^(?:warning|critical): ")

lines = open(test_path, encoding="utf-8").read().splitlines()
declarations = []
for index, text in enumerate(lines):
    found = DECLARATION.match(text)
    if not found:
        continue
    message, separator, reason = found.group(1).rpartition(" -- ")
    message, reason = message.strip(), reason.strip()
    if not separator or not message or not reason:
        print(f"qml-unit: refused: expected-log=no-reason file={name} line={index + 1}")
        print("  the declaration reads `// expected-log: <message> -- <reason>`")
        sys.exit(2)
    below = index + 1
    while below < len(lines) and lines[below].lstrip().startswith("//"):
        below += 1
    function = FUNCTION.match(lines[below]) if below < len(lines) else None
    if not function:
        print(f"qml-unit: refused: expected-log=no-function file={name} line={index + 1}")
        print("  the comment block holding the declaration sits directly above a function")
        sys.exit(2)
    declarations.append({"line": index + 1, "message": message, "function": function.group(1), "hits": 0})

status = 0
for line in open(out_path, encoding="utf-8", errors="replace").read().splitlines():
    if not (LOGGED.match(line) or OUTSIDE.match(line)):
        continue
    attributed = ATTRIBUTED.match(line)
    covering = [d for d in declarations if attributed and d["function"] == attributed.group(1) and d["message"] in attributed.group(2)]
    for declaration in covering:
        declaration["hits"] += 1
    if not covering:
        print(f"qml-unit: unexpected-log file={name} line={line}")
        status = 1
for declaration in declarations:
    if declaration["hits"] == 0:
        print(f"qml-unit: expected-log unmatched file={name} line={declaration['line']} message={declaration['message']}")
        status = 1
sys.exit(status)
PY
}

# Print one line for each use of waitForRendering in a test file's code,
# comments aside, except the excused one. Exit 0 when there is none, 1 when
# there is any.
judge_bare_wait() { # TEST_FILE
  python3 - "$1" <<'PY'
import os, re, sys

path = sys.argv[1]
name = os.path.basename(path)
EXCUSED_FILE = "tst_rendered_frame.qml"
EXCUSED_FUNCTION = "test_the_rendered_wait_answers_on_a_settled_window"

text = open(path, encoding="utf-8").read()
# `code` blanks comments, `shape` blanks string contents too, so a brace in
# a string does not count; both keep every offset and newline.
code, shape = list(text), list(text)
i, quote = 0, None
while i < len(text):
    c = text[i]
    if quote:
        if c == "\\":
            shape[i:i + 2] = " " * len(text[i:i + 2])
            i += 2
            continue
        if c == quote or (c == "\n" and quote != "`"):
            quote = None
        elif c != "\n":
            shape[i] = " "
        i += 1
    elif c in "\"'`":
        quote = c
        i += 1
    elif text.startswith("//", i):
        end = text.find("\n", i)
        end = len(text) if end < 0 else end
        code[i:end] = shape[i:end] = " " * (end - i)
        i = end
    elif text.startswith("/*", i):
        end = text.find("*/", i + 2)
        end = len(text) if end < 0 else end + 2
        for j in range(i, end):
            if text[j] != "\n":
                code[j] = shape[j] = " "
        i = end
    else:
        i += 1
code, shape = "".join(code), "".join(shape)

excused = range(0)
if name == EXCUSED_FILE:
    found = re.search(r"\bfunction\s+" + EXCUSED_FUNCTION + r"\s*\(", shape)
    if found:
        start = shape.index("{", found.end())
        depth = 0
        for end in range(start, len(shape)):
            depth += (shape[end] == "{") - (shape[end] == "}")
            if depth == 0:
                break
        excused = range(start, end)

status = 0
for found in re.finditer(r"\bwaitForRendering\b", code):
    if found.start() in excused:
        continue
    print(f"qml-unit: bare-wait file={name} line={code.count(chr(10), 0, found.start()) + 1}")
    status = 1
sys.exit(status)
PY
}

source "$repo/scripts/smoke/render-node.sh"
read_render_node

# Every test file runs in its own process, so a file that fails to load
# names itself, and one file's singleton state never reaches another.
status=0
unmeasured=false
count=0
for file in "${files[@]}"; do
  shader=false
  case ${file##*/} in
    tst_notification_scroll.qml|tst_notification_tray.qml|tst_scroll.qml|tst_settings_window_height.qml|tst_radialbackdrop.qml|tst_jarvis_plates.qml|tst_glasssurface.qml) shader=true ;;
  esac
  if [[ $shader == true ]]; then
    [[ $group != offscreen ]] || continue
  else
    [[ $group != shaders ]] || continue
  fi
  ((count+=1))
  if [[ $shader == true && -z $render_node ]]; then
    [[ $unmeasured == true ]] || echo "qml-unit: status=not-measured missing=render-node"
    unmeasured=true
    continue
  fi
  echo "== $(basename -- "$file")"
  file_status=0
  judge_bare_wait "$file" || file_status=1
  render_command=(env -i)
  render_environment=()
  platform_environment=(QT_QPA_PLATFORM="offscreen:configfile=$root/screens.json" QT_SCREEN_SCALE_FACTORS="one=1;two=2")
  if [[ $shader == true ]]; then
    # Offscreen defaults to Qt's Software renderer, which cannot paint
    # MultiEffect. An isolated X display supplies a software OpenGL
    # context for these shader tests. xvfb-run owns its auth file and
    # display cleanup; no caller display or Wayland socket enters Qt.
    # They draw in xcb windows on that display, not offscreen's: from Qt
    # 6.12.1 (qtbase 1522bd5a) the offscreen GLX context is first made
    # current on its 100x100 stand-in window, and Mesa's software GLX
    # sizes that drawable once and re-reads its size only on a swap, which
    # offscreen never makes, so every read past 100x100 returned zeros.
    # An xcb window swaps each frame. None of these files opens a window
    # on offscreen's 2x screen, and the display's one screen holds the
    # largest test window, 1200x1200.
    for tool in Xvfb xvfb-run xauth flock; do
      if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'qml-unit: status=not-measured file=%s missing=%s\n' "${file##*/}" "$tool"
        exit 77
      fi
    done
    # -o leaves the lock's descriptor out of xvfb-run and its X server.
    render_command=(flock -o /tmp/.vgshell-qml-unit-xvfb.lock xvfb-run --auto-servernum --server-args='-screen 0 1920x1280x24 -nolisten tcp'
      sh -c 'exec env -i DISPLAY="$DISPLAY" XAUTHORITY="$XAUTHORITY" "$@"' qml-unit-shader)
    render_environment=(QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl LIBGL_ALWAYS_SOFTWARE=1)
    platform_environment=(QT_QPA_PLATFORM=xcb)
  fi
  out="$("${render_command[@]}" HOME="$root/home" PATH="/usr/bin:/usr/lib/qt6/bin" LC_ALL=C.UTF-8 \
    "${render_environment[@]}" "${engine_environment[@]}" \
    "${platform_environment[@]}" XDG_RUNTIME_DIR="$root/runtime" QML_XHR_ALLOW_FILE_READ=1 \
    QT_FORCE_STDERR_LOGGING=1 QT_MESSAGE_PATTERN='%{if-warning}warning: %{endif}%{if-critical}critical: %{endif}%{if-category}%{category}: %{endif}%{message}' \
    "$runner" -import "$imports" -input "$file" 2>&1)" || file_status=$?
  # grep exits 1 when every line was filtered, which is the quiet pass.
  filtered=0
  grep -vE '^Totals: [0-9]+ passed, 0 failed|^\*{9} (Start|Finished) testing|^Config: Using QtTest|^PASS   :' <<<"$out" || filtered=$?
  if [[ $filtered -gt 1 ]]; then
    echo "qml-unit: refused: output-filter=$filtered file=$(basename -- "$file")"
    exit 2
  fi
  # A binding that assigned nothing or a script that threw is a defect the
  # assertions may not reach.
  if grep -qE 'Unable to assign|TypeError|ReferenceError|is not a function|Cannot read property' <<<"$out"; then
    echo "qml-unit: warnings file=$(basename -- "$file")"
    file_status=1
  fi
  printf '%s\n' "$out" >"$root/out"
  judged=0
  judge_log "$file" "$root/out" || judged=$?
  case $judged in
    0) ;;
    1) file_status=1 ;;
    *) exit 2 ;;
  esac
  if [[ $file_status -ne 0 ]]; then
    status=1
    echo "qml-unit: failed file=$(basename -- "$file") status=$file_status"
  fi
done
if ((count == 0)); then
  printf 'qml-unit: refused: tests=none group=%s\n' "$group" >&2
  exit 2
fi
[[ $status -eq 0 && $unmeasured == true ]] && exit 77
[[ $status -eq 0 ]] && echo "qml-unit: ok files=$count"
exit "$status"
