#!/usr/bin/env python3
# loads: scripts/smoke/* -- the controls run the smoke helpers they name
# loads: scripts/smoke/rows/keyboard.sh -- the timeout controls run the row's real restore callback
"""Control harness.sh IPC/page/poll transports, smoke_row timeout latching and
check reports, and same-world restoration before a successor row."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

HARNESS = Path(__file__).resolve().parent / "smoke/harness.sh"
BASH = shutil.which("bash")
ENV = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C.UTF-8",
       "VGS_TEST_RUN": "1"}
ENV.update({key: os.environ[key] for key in ("TMPDIR", "VGSHELL_WORLD_ROOT")})
source = HARNESS.read_text()
default_bound = re.search(r"(?m)^ipc_call_bound_s=([0-9]+)$", source)
assert default_bound
IPC_CALL_BOUND_S = int(default_bound[1])


def assignment(name):
    found = re.search(r"(?m)^" + name + r"=.*\n", source)
    assert found, name
    return found.group()


def function(name, text=source):
    one_line = re.search(r"(?m)^" + name + r"\(\).*}\n", text)
    if one_line:
        return one_line.group()
    found = re.search(r"(?ms)^" + name + r"\(\).*?^}\n", text)
    assert found, name
    return found.group()


with tempfile.TemporaryDirectory(prefix="smoke-dumps-") as scratch:
    root = Path(scratch)
    helper = root / "helpers.sh"
    helper.write_text(function("py_dumps") + function("py_reply"))
    values = [{"kind": kind, "text": 'é\n"\\' * 40000}
              for kind in ("page", "window", "surface", "card", "items")]
    dumps = [json.dumps(value, ensure_ascii=False, indent=2) for value in values]
    assert all(len(value.encode()) > 128 * 1024 for value in dumps)
    fixture = root / "dumps"
    fixture.write_bytes(b"\0".join(value.encode() for value in dumps) + b"\0")
    runner = '''set -euo pipefail
source "$1"
mapfile -d '' -t dumps < "$2"
py_dumps "${dumps[@]}" <<'PY'
import json,sys
print(json.dumps([json.loads(value) for value in sys.argv[1:]]))
PY
'''

    def run(path):
        return subprocess.run([BASH, "-c", runner, "_", str(path), str(fixture)],
                              env=ENV, capture_output=True, text=True, timeout=30)

    result = run(helper)
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout) == values
    print("smoke-dumps: oversized=read dumps=%d bytes=%d" %
          (len(dumps), len(fixture.read_bytes())))

    # The old exec boundary must fail on the same complete inputs.
    mutant = root / "argv.sh"
    mutant.write_text('py_dumps() { python3 - "$@"; }\n')
    control = run(mutant)
    assert control.returncode == 126, (control.returncode, control.stderr)
    assert not control.stdout
    print("smoke-dumps: control=argv-rejected exit=126")

    result = subprocess.run([BASH, "-c", '''set -euo pipefail
source "$1"
py_dumps '' 'a\nb' <<'PY'
import json,sys
print(json.dumps(sys.argv[1:]))
PY
''', "_", str(helper)], env=ENV, capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout) == ["", "a\nb"]

    invalid = root / "invalid.json"
    invalid.write_text("[" + "x" * 200000)
    result = subprocess.run([BASH, "-c", '''set -euo pipefail
source "$1"
py_reply 'import sys; sys.exit(23)' < "$2"
''', "_", str(helper), str(invalid)], env=ENV, capture_output=True,
                            text=True, timeout=30)
    assert result.returncode == 23, (result.returncode, result.stderr)
    assert result.stderr and len(result.stderr) < 2000
    print("smoke-dumps: empty-and-multiline=kept diagnostic-exit=23")


# Reader time consumes only the expected-failure control's elapsed bound.
# Normal polls keep late successes within their read cap under fleet load.
with tempfile.TemporaryDirectory(prefix="smoke-poll-") as scratch:
    root = Path(scratch)
    helpers = root / "poll.sh"
    poll = function("expect_poll")
    helpers.write_text(function("smoke_poll_tries") + poll)
    fixture = r'''set -euo pipefail
source "$1"
sandbox="$2" mode="$3" read_ms="$4" match_at="$5" fault="$6"
ipc_timeout_log="$sandbox/timeout"
smoke_poll_bound_ms=1000 smoke_control_poll_bound_ms=1000 smoke_poll_scope=0
printf '0\n' >"$sandbox/clock"
printf '0\n' >"$sandbox/reads"
: >"$sandbox/sleeps"
failures=0 passes=0
now_ms() { cat "$sandbox/clock"; }
advance() { printf '%s\n' "$(( $(now_ms) + $1 ))" >"$sandbox/clock"; }
sleep() {
  printf '%s\n' "$1" >>"$sandbox/sleeps"
  local fraction="${1#*.}"
  while ((${#fraction} < 3)); do fraction+=0; done
  advance "$(( ${1%%.*} * 1000 + 10#$fraction ))"
}
reader() {
  local reads=$(( $(<"$sandbox/reads") + 1 ))
  printf '%s\n' "$reads" >"$sandbox/reads"
  advance "$read_ms"
  case "$fault" in
    timeout) : >"$ipc_timeout_log"; printf 'latched\n' >"$ipc_timeout_log" ;;
    stderr) printf 'reader-error\n' >&2 ;;
    coordinate) echo pending; return 17 ;;
    retry) if ((reads == 1)); then echo pending; return 17; fi ;;
  esac
  if ((match_at > 0 && reads >= match_at)); then echo ready; else echo pending; fi
}
ok() { passes=$((passes + 1)); }
fail() { failures=$((failures + 1)); }
reader_stderr() { if [[ -s $2 ]]; then fail; return 1; fi; }
poll_case() {
  local status=0
  [[ $fault != coordinate ]] || coordinate_scope=true
  expect_poll example ready reader || status=$?
  printf '%s %s %s %s %s %s\n' "$passes" "$failures" "$status" "$(<"$sandbox/reads")" "$(wc -l <"$sandbox/sleeps")" "$(now_ms)"
}
case "$mode" in
  normal) poll_case ;;
  control) (poll_case) ;;
  scoped) (smoke_poll_scope=1; poll_case) ;;
  scoped-control) (smoke_poll_scope=1; (poll_case)) ;;
esac
'''

    # mode, reader ms, matching read (0 never matches), fault, expected
    # passes/failures/status/reads/sleeps/clock-ms. All time is injected.
    cases = (
        ("normal", 700, 2, "none", (1, 0, 0, 2, 1, 1600)),
        ("control", 450, 0, "none", (0, 1, 0, 2, 1, 1100)),
        ("control", 300, 0, "none", (0, 1, 0, 2, 2, 1000)),
        ("control", 750, 0, "none", (0, 1, 0, 2, 1, 1700)),
        ("control", 850, 0, "none", (0, 1, 0, 1, 1, 1000)),
        ("control", 1200, 1, "none", (1, 0, 0, 1, 0, 1200)),
        ("control", 1200, 0, "none", (0, 1, 0, 1, 0, 1200)),
        ("normal", 0, 0, "none", (0, 1, 0, 5, 4, 800)),
        ("control", 0, 0, "none", (0, 1, 0, 5, 4, 800)),
        ("scoped", 700, 2, "none", (1, 0, 0, 2, 1, 1600)),
        ("scoped-control", 450, 0, "none", (0, 1, 0, 2, 1, 1100)),
        ("control", 0, 1, "timeout", (0, 0, 124, 1, 0, 0)),
        ("control", 0, 1, "stderr", (0, 1, 0, 1, 0, 0)),
        ("control", 0, 0, "coordinate", (0, 0, 17, 1, 0, 0)),
        ("control", 0, 2, "retry", (1, 0, 0, 2, 1, 200)),
    )

    def run_poll(helper, case, name):
        folder = root / name
        folder.mkdir()
        mode, read_ms, match_at, fault, _ = case
        result = subprocess.run(
            [BASH, "-c", fixture, "_", str(helper), str(folder), mode,
             str(read_ms), str(match_at), fault], env=ENV,
            capture_output=True, text=True, timeout=10)
        assert result.returncode == 0, (case, result.stdout, result.stderr)
        return tuple(map(int, result.stdout.split()))

    for index, case in enumerate(cases):
        actual = run_poll(helpers, case, "case-%d" % index)
        assert actual == case[-1], (case, actual)
    # Preserve reads and assertions; removing only the elapsed control cutoff
    # must repeat the slow reader past its deadline and fail the same case.
    needle = 'if [[ $smoke_poll_control == true ]]; then deadline=$(( $(now_ms) + smoke_control_poll_bound_ms )); fi'
    assert poll.count(needle) == 1
    mutant = root / "no-elapsed-cutoff.sh"
    mutant.write_text(function("smoke_poll_tries") + poll.replace(needle, ":"))
    assert mutant.read_text() != helpers.read_text()
    actual = run_poll(mutant, cases[1], "mutant")
    assert actual != cases[1][-1] and actual[3] == 5, actual
    print("smoke-poll: injected-clock=pass normal-late-success=kept control=slow-reader-rejected")


# The real smoke_row must reject a timeout even when a reader catches its
# status or runs in a command substitution. The call, page loop, poll,
# leak reading and row verdict run their production code against stand-ins.
with tempfile.TemporaryDirectory(prefix="smoke-ipc-") as scratch:
    root = Path(scratch)
    production = root / "production.sh"
    names = ("ipc_call_last", "ipc_failed", "ipc_page", "ipc_via", "ipc",
             "ipc_at", "ipc_timeout_check", "ipc_oversize_check", "smoke_row",
             "reader_stderr", "expect_poll", "now_ms", "world_pressure_path",
             "pressure_some_us", "cpu_some_us", "host_cpu_some_us",
             "cpu_some_pct", "load_average", "smoke_row_mark", "smoke_row_secs")
    production.write_text(default_bound[0] + "\n" + "".join(map(assignment, (
        "smoke_rows_ms", "host_pressure_file"))) + "".join(
        function(name).replace("ipc_call_last()", "case_ipc_call_last()", 1)
        if name == "ipc_call_last" else function(name) for name in names) + assignment("world_pressure_file"))
    stub = root / "qs"
    stub.write_text('''#!/usr/bin/env bash
set -euo pipefail
shift 4
[[ $1 == -- ]] || exit 2
shift
printf '%s|%s\\n' "$1" "$2" >>"$CASE_DIR/calls"
printf '%s\\0' "$@" >"$CASE_DIR/$1.$2.arguments"
if [[ "$1 $2" == "${CASE_BLOCK:-}" ]]; then
  if [[ ${CASE_DEFER:-no} != yes || -e $CASE_DIR/block ]]; then
    rm -f -- "$CASE_DIR/block"
    exec sleep infinity
  fi
fi
case "$1 $2" in
  'shell ping') echo ok; exit ;;
  'shell hide'|'shell reloadConfig') echo ok; exit ;;
  'shell rescanPlugins') echo 'ok scan=7'; exit ;;
  'shell guarded') echo true; exit ;;
  'shell listPlugins')
    if [[ -f $CASE_DIR/plugin-profile ]]; then cat -- "$CASE_DIR/plugin-profile"; else echo paged=7; fi
    exit ;;
  'smoke perScreenLayers') echo '[]'; exit ;;
  # Answer after the timer-wiring bound, within the measured default.
  'smoke reply') sleep 0.3; printf 'noise\\nanswer\\n'; exit ;;
  'smoke failure') echo refused; exit 17 ;;
  'vgs.jarvis invoke') [[ $# == 4 && $3 == show && $4 == "" ]] || exit 2; echo ok; exit ;;
esac
exec sleep infinity
''')
    stub.chmod(0o755)
    neutral_boundary = '''# Use the raw readings without restoring the world in the IPC deadline cases.
leak_plugins() { echo '{"scanned":true,"plugins":[{"id":"vgs.bar","enabled":true}]}'; }
leak_row_start() { leak_reading; leak_starts+=("$leak_last"); }
leak_row_restore() { unset 'leak_starts[-1]'; }
'''
    child = root / "child.sh"
    child.write_text('''set -euo pipefail
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
repo="$1" sandbox="$2" root="$3" want_timeout="$5"
home="$sandbox/home"
mkdir -p "$home"
source "$repo/bin/lib/ipc-reply.sh"
source "$repo/scripts/smoke/verdict.sh"
source "$repo/scripts/smoke/leaks.sh"
source "$4"
leak_bus_names() { echo 'org.freedesktop.DBus run:fixture'; }
''' + neutral_boundary + '''block="" case_defer="$8"
[[ $want_timeout != yes ]] || block="$6 $7"
shell_env=(env -i PATH="$root:$PATH" HOME="$sandbox" XDG_RUNTIME_DIR="$sandbox" CASE_DIR="$sandbox" CASE_BLOCK="$block" CASE_DEFER="$case_defer" VGS_TEST_RUN=1)
printf '%s\\n' "$BASHPID" >"$sandbox/vgshell.lock"
# Only the never-answering stand-in uses the timer-wiring bound. Even a
# timeout case's cleanup answers need the measured default.
ipc_call_last() {
  local ipc_call_bound_s="$ipc_call_bound_s"
  if [[ "$2 $3" == "$block" && ( $case_defer != yes || -e $sandbox/block ) ]]; then
    ipc_call_bound_s=0.1
  fi
  case_ipc_call_last "$@"
}
ipc_last_reply="" ipc_reply_chars=32768 ipc_oversize_log="$sandbox/oversize"
ipc_timeout_log="$sandbox/ipc-timeout.log"
smoke_row_drain_s=5
stop_lock_wait_s=1
display_record_call() { :; }
shell_qs_pid="$BASHPID" timeout_s=1
shell_start_path="$PATH" shell_start_words=()
shim="$sandbox/shim"
mkdir "$shim"
hypr() {
  case "$*" in
    '-j clients') echo '[]' ;;
    '-j descriptions') echo '[{"name":"general:border_size"}]' ;;
    '-j layers') echo '{}' ;;
    '--batch j/getoption general:border_size') echo '{"int":1}' ;;
    'reload config-only') echo ok ;;
    *) return 1 ;;
  esac
}
active_window() { echo '[]'; }
key_submap() { echo default; }
devices_guard() { echo stable; }
devices_check() { return 0; }
rest_pointer() { return 0; }
shell_crash_check() { return 0; }
sink_check() { :; }
# test-qml-smoke.sh holds the quiet-host hold smoke_row takes.
smoke_hold_row() { :; }
row_log_check() { :; }
row_log_tail() { :; }
anr_row_boundary() { :; }
smoke_poll_tries() { smoke_poll_n=50 smoke_poll_control=false; }
ok() { :; }
smoke_row example "$sandbox"
printf 'result failures=%s behaviour=%s\\n' "$failures" "$behaviour_failures"
if [[ $want_timeout == yes ]]; then
  ((failures > 0 && behaviour_failures > 0))
else
  ((failures == 0 && behaviour_failures == 0))
fi
''')
    cases = (
        ("plain", "ipc smoke descendantGeometry window vgs.settings || true", "smoke", "descendantGeometry", "yes"),
        ("substitution", 'got="$(ipc smoke descendantGeometry window vgs.settings || true)"', "smoke", "descendantGeometry", "yes"),
        ("poll", "reader() { ipc smoke descendantGeometry window vgs.settings || true; echo ok; }; expect_poll example ok reader", "smoke", "descendantGeometry", "yes"),
        ("instance", 'ipc_at "$BASHPID" smoke descendantGeometry window vgs.settings || true', "smoke", "descendantGeometry", "yes"),
        ("page", 'got="$(ipc shell listPlugins)" || true', "shell", "page", "yes"),
        ("geometry", "row_class=geometry; ipc smoke descendantGeometry window vgs.settings || true", "smoke", "descendantGeometry", "yes"),
        ("cleanup", 'touch "$sandbox/block"', "smoke", "perScreenLayers", "yes"),
        ("cleanup-reply", ":", "smoke", "perScreenLayers", "no"),
        ("reply", 'got="$(ipc smoke reply)"; [[ $got == answer ]]', "smoke", "reply", "no"),
        ("status", 'status=0; got="$(ipc smoke failure)" || status=$?; [[ $status == 17 && $got == refused ]]', "smoke", "failure", "no"),
        ("literal-show", 'got="$(ipc vgs.jarvis invoke show "")"; [[ $got == ok ]]', "vgs.jarvis", "invoke", "no"),
        ("capture-stage", 'ipc shell setPluginEnabled vgs.capture false || true', "shell", "setPluginEnabled", "yes"),
        ("capture-stage-unavailable", 'ipc shell setPluginEnabled vgs.capture false || true', "shell", "setPluginEnabled", "yes"),
    )

    def ipc_case(helpers, case, parent_bound=6 * IPC_CALL_BOUND_S):
        name, command, target, method, want_timeout = case
        folder = Path(tempfile.mkdtemp(prefix=name + "-", dir=root))
        (folder / "example.sh").write_text(command + "\n")
        if name.startswith("capture-stage"):
            (folder / "example.sh").write_text('rt_dir="$sandbox/runtime" instance_log="$sandbox/runtime/instance.log" shell_log="$sandbox/runtime/launcher.log"\n' + command + "\n")
            runtime = folder / "runtime"
            runtime.mkdir()
            instance = runtime / "instance.log"
            if name == "capture-stage":
                instance.write_bytes(b"x" * (1024 * 1024 + 7) + b'\nVGS_SMOKE_CAPTURE_STAGE {"stage":"drain-enter"}\n')
            else:
                instance.symlink_to("/etc/passwd")
        result = subprocess.run(
            ["timeout", "--signal=KILL", str(parent_bound), BASH, str(child),
             str(HARNESS.parents[2]), str(folder), str(root), str(helpers), want_timeout, target, method,
             "yes" if name == "cleanup" else "no"],
            env=ENV, stdin=subprocess.DEVNULL, capture_output=True, text=True)
        assert result.returncode == 0, (name, result.returncode, result.stdout, result.stderr, str(folder))
        # The overseer compares row windows before changing slot holds.
        assert re.search(r"(?m)^qml-smoke: row-secs row=example secs=[0-9]+ "
                         r"cpu_some_pct=(?:[0-9]+\.[0-9]|unmeasured) "
                         r"host_cpu_some_pct=(?:[0-9]+\.[0-9]|unmeasured) "
                         r"load1=(?:[0-9]+\.[0-9]{2}|unmeasured)$", result.stdout), result.stdout
        # smoke_row consumes this machine-read record to fail the row.
        records = (folder / "rows/example.ipc-timeout.log").read_text().splitlines()
        expected = "ipc-timeout: target=%s function=%s bound_s=0.1" % (target, method)
        assert records == ([expected] if want_timeout == "yes" else []), (name, records)
        calls = (folder / "calls").read_text().splitlines()
        assert calls.count(target + "|" + method) == (2 if method == "perScreenLayers" else 1), (name, calls)
        if name == "literal-show":
            assert (folder / "vgs.jarvis.invoke.arguments").read_bytes() == b"vgs.jarvis\0invoke\0show\0\0", \
                "Show and its empty string argument remain call data"
        if name == "cleanup":
            assert "result failures=1 behaviour=1" in result.stdout, result.stdout
        if name.startswith("capture-stage"):
            retained = list((folder / "rows").glob("example.ipc-stage.*"))
            assert len(retained) == 1, retained
            stage = json.loads((retained[0] / "capture.json").read_text())
            assert stage["bound_s"] == 0.1 and stage["capture_bound_s"] == 5, stage
            instance, launcher = stage["sources"]
            assert launcher["status"] == "unavailable" and launcher["cause"], launcher
            if name == "capture-stage":
                assert instance["status"] == "present" and instance["clipped"] and instance["read_bytes"] == 1024 * 1024, instance
                assert (retained[0] / "instance.stages.log").read_text() == 'VGS_SMOKE_CAPTURE_STAGE {"stage":"drain-enter"}\n'
            else:
                assert instance["status"] == "unavailable" and instance["cause"], instance
                assert not (retained[0] / "instance.stages.log").exists()

    timing = root / "timing.sh"
    timing.write_text(function("smoke_row_secs") + function("smoke_row_mark") + function("cpu_some_pct"))
    result = subprocess.run([BASH, "-c", '''set -euo pipefail
source "$1"
now_ms() { echo 3000; }
cpu_some_us() { echo 1100000; }
host_cpu_some_us() { echo 600000; }
load_average() { echo 12.34; }
smoke_rows_ms=0 smoke_rows_cpu_us=0 smoke_rows_host_us=0
smoke_row_secs example 1000 100000 100000
smoke_rows_ms=0 smoke_rows_cpu_us=0 smoke_rows_host_us=0
smoke_row_secs unread 1000 "" 100000
load_average() { :; }
smoke_rows_ms=0 smoke_rows_cpu_us=0 smoke_rows_host_us=0
smoke_row_secs empty 3000 "" ""
load_average() { echo 12.34; }
# A row run inside another: the outer row's marks are taken at 0 before
# the inner row ends, and its line leaves the inner row's span, stall and
# host stall out.
smoke_rows_ms=0 smoke_rows_cpu_us=0 smoke_rows_host_us=0
o_ms="$(smoke_row_mark "$smoke_rows_ms" 0)" o_cpu="$(smoke_row_mark "$smoke_rows_cpu_us" 0)" o_host="$(smoke_row_mark "$smoke_rows_host_us" 0)"
smoke_row_secs inner 1000 100000 100000
smoke_row_secs outer "$o_ms" "$o_cpu" "$o_host"
''', "_", str(timing)], env=ENV, capture_output=True, text=True,
                            timeout=IPC_CALL_BOUND_S)
    assert result.returncode == 0, result.stderr
    assert result.stdout.splitlines() == [
        "qml-smoke: row-secs row=example secs=2 cpu_some_pct=50.0 host_cpu_some_pct=25.0 load1=12.34",
        "qml-smoke: row-secs row=unread secs=2 cpu_some_pct=unmeasured host_cpu_some_pct=25.0 load1=12.34",
        "qml-smoke: row-secs row=empty secs=0 cpu_some_pct=unmeasured host_cpu_some_pct=unmeasured load1=unmeasured",
        "qml-smoke: row-secs row=inner secs=2 cpu_some_pct=50.0 host_cpu_some_pct=25.0 load1=12.34",
        "qml-smoke: row-secs row=outer secs=1 cpu_some_pct=10.0 host_cpu_some_pct=10.0 load1=12.34",
    ], result.stdout

    check_ok = root / "ok.sh"
    check_ok.write_text(function("ok"))
    verdict = HARNESS.with_name("verdict.sh")

    def check_reporting(path):
        result = subprocess.run([BASH, "-c", '''set -euo pipefail
source "$1"
source "$2"
exec {smoke_check_fd}>&1
smoke_row_name=example
smoke_check_previous=0
ok first
fail second
not_measured example fixture
captured="$(ok captured 2>"$3")"
[[ $captured == '  ok    captured' && ! -s $3 ]]
printf 'counts=%s,%s,%s\\n' "$failures" "$behaviour_failures" "${#not_measured_rows[@]}"
''', "_", str(path), str(check_ok), str(root / "reader-stderr")], env=ENV, capture_output=True, text=True, timeout=30)
        assert result.returncode == 0, result.stderr
        # Structured timing is an instrument, not an outcome that can make a
        # failed or unavailable check pass. No real wait is needed here.
        readings = re.findall(r"(?m)^qml-smoke: check-secs row=example secs=([0-9]+\.[0-9]{6}) "
                              r"outcome=(pass|fail|unmeasured) depth=[01] check=(.+)$", result.stdout)
        assert [row[1:] for row in readings] == [
            ("pass", "first"), ("fail", "second"), ("unmeasured", "example:fixture"), ("pass", "captured"),
        ], result.stdout
        assert "counts=1,1,1" in result.stdout, result.stdout
        assert float(readings[0][0]) > 0, "elapsed-interval-missing"

    check_reporting(verdict)
    control = root / "no-check-interval.sh"
    text = verdict.read_text()
    before = "elapsed=$((ended - smoke_check_previous))"
    assert text.count(before) == 1
    control.write_text(text.replace(before, "elapsed=0"))
    try:
        check_reporting(control)
    except AssertionError as error:
        assert str(error) == "elapsed-interval-missing", error
    else:
        raise AssertionError("check-interval control survived")

    for case in cases:
        ipc_case(production, case)
        print("smoke-ipc: bounded-row=" + case[0])

    literal_control = root / "call-data-unseparated.sh"
    text = production.read_text()
    needle = 'ipc call -- "$@"'
    assert text.count(needle) == 1
    literal_control.write_text(text.replace(needle, 'ipc call "$@"'))
    try:
        ipc_case(literal_control, next(case for case in cases if case[0] == "literal-show"))
    except AssertionError as failure:
        detail = failure.args[0]
        assert isinstance(detail, tuple) and detail[1] == 1, failure
        print("smoke-ipc: control=unseparated-call-data-rejected")
    else:
        raise AssertionError("the literal Show call accepted missing argument separation")

    # Restore the old bound without removing the answering call. The
    # delayed reply must fail specifically at that call.
    short_bound = root / "short-bound.sh"
    text = production.read_text()
    assert text.count(default_bound[0]) == 1
    changed = text.replace(default_bound[0], "ipc_call_bound_s=0.1")
    assert changed != text
    short_bound.write_text(changed)
    reply_case = next(case for case in cases if case[0] == "reply")
    try:
        ipc_case(short_bound, reply_case)
    except AssertionError as failure:
        detail = failure.args[0]
        assert len(detail) == 5 and detail[1] == 1, detail
        records = (Path(detail[4]) / "rows/example.ipc-timeout.log").read_text().splitlines()
        assert records == ["ipc-timeout: target=smoke function=reply bound_s=0.1"], records
        print("smoke-ipc: control=answer-short-bound-rejected\n" + detail[2] + detail[3])
    else:
        raise AssertionError("short bound accepted a delayed answering call")

    mutant_timing = root / "missing-pressure.sh"
    text = production.read_text()
    needle = " cpu_some_pct=%s"
    assert text.count(needle) == 1
    mutant_timing.write_text(text.replace(needle, " pressure=%s"))
    try:
        ipc_case(mutant_timing, cases[0])
    except AssertionError as failure:
        assert isinstance(failure.args[0], str) and "row-secs" in failure.args[0], failure
        print("smoke-row-secs: control=missing-pressure-rejected")
    else:
        raise AssertionError("row timing accepted a missing CPU pressure field")

    # Keep the call intact while removing its deadline. The same row test
    # must reject that disposable implementation at its parent deadline.
    text = production.read_text()
    needle = 'timeout --signal=KILL "$ipc_call_bound_s"'
    assert text.count(needle) == 1
    mutant = root / "unbounded.sh"
    changed = text.replace(needle, "")
    assert changed != text
    mutant.write_text(changed)
    try:
        ipc_case(mutant, cases[0], parent_bound=3)
    except AssertionError as failure:
        detail = failure.args[0]
        assert len(detail) == 5 and detail[1] in (-9, 137), detail
        calls = (Path(detail[4]) / "calls").read_text().splitlines()
        assert "smoke|descendantGeometry" in calls, calls
        print("smoke-ipc: control=unbounded-rejected")
    else:
        raise AssertionError("unbounded production copy passed")

    # Keep timeout handling intact but restore its premature placement.
    needle = '  ipc_timeout_check "$smoke_row_name" || true\n'
    assert text.count(needle) == 1
    before_cleanup = text.replace(needle, "")
    needle = '  leak_row_end "$smoke_row_name" "$smoke_row_dir"\n'
    position = before_cleanup.rindex(needle)
    before_cleanup = before_cleanup[:position] + '  ipc_timeout_check "$smoke_row_name" || true\n' + before_cleanup[position:]
    assert before_cleanup != text
    mutant = root / "premature.sh"
    mutant.write_text(before_cleanup)
    cleanup_case = next(case for case in cases if case[0] == "cleanup")
    try:
        ipc_case(mutant, cleanup_case)
    except AssertionError as failure:
        detail = failure.args[0]
        assert len(detail) == 5 and detail[1] == 1, detail
        assert "result failures=0 behaviour=0" in detail[2], detail
        print("smoke-ipc: control=premature-check-rejected")
    else:
        raise AssertionError("premature timeout check passed")

    # Exercise start-order's snapshot, teardown and holdUntil boundary with
    # the real row runner. Stand-ins own the shell and compositor effects.
    row_source = (HARNESS.parent / "rows/start-order.sh").read_text()
    prefix, _ = row_source.split("# restart_over TREE", 1)
    plant = re.search(r"(?ms)^plant\(\).*?^}\n", row_source)
    assert plant
    restore_helpers = root / "restore-helpers.sh"
    restore_helpers.write_text(production.read_text() + function("expect"))
    observer = root / "world.py"
    observer.write_text('''import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
def state(path):
    if path.is_symlink(): return ["link", str(path.readlink())]
    if path.is_dir(): return ["dir", {p.name: state(p) for p in sorted(path.iterdir())}]
    if path.exists(): return ["file", path.read_text(), path.stat().st_mode & 0o777]
    return ["absent"]
paths = json.loads((root / "paths.json").read_text())
print(json.dumps([state(root / path) for path in paths]))
''')
    restore_child = root / "restore-child.sh"
    setup = '''home="$sandbox/home" dev_state="$sandbox/dev-state" rt_dir="$sandbox"
record_exists() { echo True; }
holder_state() { echo running; }
stop_holder_bound_s=1
stop_shell() {
  if [[ ${start_order_restore_started:-false} == true && $restore_fault == stop ]]; then return 73; fi
  echo stopped >"$sandbox/shell.state"
  rm -f -- "$sandbox/block"
}
start_shell() {
  if [[ ${start_order_restore_started:-false} == true && $restore_fault == start ]]; then return 74; fi
  cat -- "$home/.config/vgshell/shell.json" >"$sandbox/shell.state"
  ipc shell ping >/dev/null
}
default_set_prepare() {
  local path
  for path in "${start_order_paths[@]}"; do
    rm -rf -- "$path"
    echo default >"$path"
  done
}
restore_fault="${9:-none}"
smoke_row start-order "$sandbox"
smoke_row successor "$sandbox"
printf 'restored failures=%s\n' "$failures"
'''
    original_child = child.read_text()
    marker = 'smoke_row example "$sandbox"'
    assert original_child.count(marker) == 1
    restore_child.write_text(original_child.split(marker, 1)[0].replace('mkdir "$shim"', 'mkdir -p "$shim"') + setup)

    def restore_case(row_prefix, fault="none"):
        folder = Path(tempfile.mkdtemp(prefix="restore-", dir=root))
        paths = ["home/.config/vgshell/shell.json",
                 "home/.config/vgshell/plugins/acme.locker",
                 "home/.config/vgshell/plugins/acme.contention",
                 "shim/mise", "shim/docker", "shim/podman", "shim/pacman",
                 "dev-state", "home/.local/state/vgshell/updates/status.json",
                 "shell.state"]
        (folder / "paths.json").write_text(json.dumps(paths))
        for path in paths:
            (folder / path).parent.mkdir(parents=True, exist_ok=True)
        for path in (paths[0], paths[6], paths[8], paths[9]):
            (folder / path).write_text("incoming\n")
        for path in (paths[1], paths[7]):
            (folder / path).mkdir()
            (folder / path / "fixture").write_text("incoming\n")
        (folder / paths[3]).symlink_to("pacman")
        before = subprocess.check_output([shutil.which("python3"), str(observer), str(folder)], env=ENV)
        (folder / "start-order.sh").write_text(row_prefix + plant.group() + '''
stop_shell
default_set_prepare
start_shell "$repo" "$sandbox/default.log"
touch "$sandbox/block"
ipc shell ping || true
plant restart
echo unreachable >"$sandbox/after-plant"
''')
        (folder / "successor.sh").write_text('python3 "$root/world.py" "$sandbox" >"$sandbox/successor.world"\n')
        result = subprocess.run(
            ["timeout", "--signal=KILL", str(6 * IPC_CALL_BOUND_S), BASH, str(restore_child),
             str(HARNESS.parents[2]), str(folder), str(root), str(restore_helpers),
             "yes", "shell", "ping", "yes", fault],
            env=ENV, stdin=subprocess.DEVNULL, capture_output=True, text=True)
        assert (folder / "rows/start-order.ipc-timeout.log").exists(), (result.returncode, result.stdout, result.stderr)
        assert not (folder / "after-plant").exists(), result.stdout
        records = (folder / "rows/start-order.ipc-timeout.log").read_text().splitlines()
        assert records == ["ipc-timeout: target=shell function=ping bound_s=0.1"], records
        assert "ipc-timeout-latched: target=smoke function=holdUntil" in result.stdout, result.stdout
        assert "status=124," in result.stdout, result.stdout
        if fault != "none":
            assert result.returncode == 124, (result.returncode, result.stdout, result.stderr)
            assert not (folder / "successor.world").exists(), result.stdout
        else:
            assert result.returncode == 0, (result.returncode, result.stdout, result.stderr)
            assert (folder / "successor.world").read_bytes() == before, "successor inherited changed world"
            assert "restored failures=0" not in result.stdout, result.stdout
        print("smoke-ipc: restore-case=%s\n%s" % (fault, result.stdout))
        return result

    restore_case(prefix)
    for fault in ("stop", "start"):
        restore_case(prefix, fault)
    print("smoke-ipc: restoration=incoming-world failure=124 failed-restore=ends-run")

    needle = 'smoke_row_abandon=(start_order_restore)\n'
    assert prefix.count(needle) == 1
    pre_fix = prefix.replace(needle, "")
    assert pre_fix != prefix
    try:
        restore_case(pre_fix)
    except AssertionError as failure:
        assert failure.args == ("successor inherited changed world",), failure
        print("smoke-ipc: control=missing-restoration-rejected successor=leaked-world")
    else:
        raise AssertionError("missing start-order restoration passed")

    # Observe the plugin bytes as generic restoration starts and again in
    # the successor. Run the real start, end and post-restoration judges.
    source_child = root / "source-child.sh"
    fixture_prefix = original_child.split(marker, 1)[0]
    assert fixture_prefix.count(neutral_boundary) == 1
    source_child.write_text(fixture_prefix.replace(neutral_boundary, "") + '''
checkout="$repo"
repo="$sandbox/product" rt_dir="$sandbox"
plugin_source="$repo/shell/plugins/acme.fixture/Service.qml"
devices_pid=()
stop_lock_wait_s="$ipc_call_bound_s"
shell_class=fixture shell_reporter_class=fixture-reporter
ipc() { ipc_via "$checkout/bin/vgshell" "$@"; }
theme_idle() { echo idle; }
hypr_config_reload() { :; }
shell_stop() {
  cp -- "$plugin_source" "$sandbox/at-restoration.source" || return
  printf -v "$1" stopped
  shell_qs_pid=""
}
start_shell() {
  [[ $1 == "$repo" ]] || return 1
  shell_qs_pid="$BASHPID"
}
smoke_row source-change "$sandbox"
smoke_row source-successor "$sandbox"
printf 'source-carryover failures=%s\\n' "$failures"
''')
    register = 'smoke_row_abandon=(restore_source)\n'
    source_row = '''restore_source() {
  cp -- "$sandbox/Service-before.qml" "$plugin_source"
}
abort_source() { return 37; }
cp -- "$plugin_source" "$sandbox/Service-before.qml"
''' + register + '''printf 'Item { objectName: "planted" }\\n' >"$plugin_source"
abort_source
: >"$sandbox/after-source-abort"
'''
    incoming = b'Item { objectName: "incoming" }\n'
    planted = b'Item { objectName: "planted" }\n'
    assert source_row.count(register) == 1
    bound = 6 * IPC_CALL_BOUND_S
    def source_fixture(prefix):
        folder = Path(tempfile.mkdtemp(prefix=prefix, dir=root))
        product = folder / "product"
        source_file = product / "shell/plugins/acme.fixture/Service.qml"
        source_file.parent.mkdir(parents=True)
        source_file.write_bytes(incoming)
        helper = product / "scripts/smoke/persisted-inputs.py"
        helper.parent.mkdir(parents=True)
        shutil.copyfile(HARNESS.with_name(helper.name), helper)
        lua = folder / "home/.config/hypr/hyprland.lua"
        lua.parent.mkdir(parents=True)
        lua.write_text("-- incoming compositor config\n")
        (folder / "plugin-profile").write_text('{"scanned":true,"plugins":[{"id":"vgs.bar","enabled":true}]}\n')
        wallpaper = folder / "home/.local/state/vgshell/backgrounds.json"
        wallpaper.parent.mkdir(parents=True)
        wallpaper.write_bytes(b'{}\n')
        return folder

    for label, row, expected in (
        ("missing-registration", source_row.replace(register, ""), planted),
        ("registered", source_row, incoming),
    ):
        folder = source_fixture("source-carryover-")
        (folder / "source-change.sh").write_text(row)
        (folder / "source-successor.sh").write_text(
            'tee "$sandbox/successor.source" <"$plugin_source"\n')
        result = subprocess.run(
            ["timeout", "--signal=KILL", str(bound), BASH, str(source_child),
             str(HARNESS.parents[2]), str(folder), str(root), str(production),
             "no", "shell", "ping", "no"],
            env=ENV, stdin=subprocess.DEVNULL, capture_output=True, text=True)
        print(f"smoke-ipc: source-carryover={label}\n{result.stdout}{result.stderr}")
        assert result.returncode == 0, result
        assert "source-carryover failures=1\n" in result.stdout, result
        assert "restore=begin row=source-change scope=full original-status=37 " in result.stdout, result
        assert (folder / "rows/source-change.ipc-timeout.log").read_bytes() == b"", result
        assert (folder / "Service-before.qml").read_bytes() == incoming, result
        assert not (folder / "after-source-abort").exists(), result
        assert (folder / "at-restoration.source").read_bytes() == expected, result
        assert (folder / "successor.source").read_bytes() == expected, result
        assert (folder / "rows/source-successor.out").read_bytes() == expected, result
        readings = [metadata.parent for metadata in (folder / "leaks").glob("*/persisted-inputs.json")]
        assert len(readings) == 6, readings
        receipts = list((folder / "leaks").glob("*.restore/persisted-restore.json"))
        assert [json.loads(receipt.read_bytes()) for receipt in receipts] == [{"status": "restored"}] * 2, receipts
        assert {reading.joinpath("persisted-backgrounds.json").read_bytes() for reading in readings} == {b'{}\n'}, readings
        assert {reading.joinpath("shim").read_bytes() for reading in readings} == {b""}, readings
        assert {reading.joinpath("options").read_bytes() for reading in readings} == {b'{"int":1}\n'}, readings

    # The original timeout must survive a successful Keyboard cleanup.
    # A timeout in cleanup ends the world, after releasing both disk inputs.
    keyboard = (HARNESS.parent / "rows/keyboard.sh").read_text()
    keyboard_helpers = root / "keyboard-helpers.sh"
    keyboard_helpers.write_text(
        restore_helpers.read_text() + function("release_plugin_control") +
        function("rescan") + function("keyboard_release_control", keyboard) +
        function("keyboard_restore", keyboard))
    keyboard_row = '''keyboard_file="$home/.config/vgshell/shell.json"
keyboard_saved="$sandbox/shell-before-keyboard.json"
keyboard_control_source="$sandbox/keyboard-copy"
keyboard_saved_options=stock
window_count() { echo 0; }
keyboard_panels() { echo 0; }
layer_count() { echo 0; }
scan_landed() { echo landed; }
keyboard_input_options() { echo stock; }
cp -- "$keyboard_file" "$keyboard_saved"
smoke_row_abandon=(keyboard_restore)
ln -sT -- "$keyboard_control_source" "$home/.config/vgshell/plugins/vgs.keyboard"
printf '{"planted":true}\\n' >"$keyboard_file"
touch "$sandbox/block"
'''
    # The QS stand-in triggers the transport timeout. The real runner and
    # Keyboard callback judge it and restore the config and the link.
    for blocked, abort, original, cleanup, successor in (
        ("ping", "ipc shell ping", 124, "", True),
        ("hide", "abort_keyboard() { return 37; }; abort_keyboard", 37, "hide", False),
    ):
        folder = source_fixture("keyboard-restore-")
        config = folder / "home/.config/vgshell/shell.json"
        layer = config.parent / "plugins/vgs.keyboard"
        layer.parent.mkdir(parents=True)
        config.write_bytes(b'{}\n')
        (folder / "keyboard-copy").mkdir()
        (folder / "source-change.sh").write_text(keyboard_row + abort + '\n')
        (folder / "source-successor.sh").write_text(
            '[[ ! -L "$home/.config/vgshell/plugins/vgs.keyboard" ]]\n'
            'cp -- "$home/.config/vgshell/shell.json" "$sandbox/successor.json"\n')
        result = subprocess.run(
            ["timeout", "--signal=KILL", str(bound), BASH, str(source_child),
             str(HARNESS.parents[2]), str(folder), str(root), str(keyboard_helpers),
             "yes", "shell", blocked, "yes"],
            env=ENV, stdin=subprocess.DEVNULL, capture_output=True, text=True)
        print(f"smoke-ipc: keyboard-restore blocked={blocked}\n{result.stdout}{result.stderr}")
        timeout = f"ipc-timeout: target=shell function={blocked} bound_s=0.1\n"
        assert f"restore=begin row=source-change scope=full original-status={original} " in result.stdout, result
        assert config.read_bytes() == b'{}\n' and not layer.is_symlink(), ("keyboard disk inputs leaked", result)
        assert result.returncode == (0 if successor else original), ("keyboard successor verdict", result)
        if successor:
            assert (folder / "successor.json").read_bytes() == b'{}\n', result
            assert f"source-change: {timeout.rstrip()}" in result.stdout, result
        else:
            assert not (folder / "successor.json").exists(), result
            assert f"source-change: abandon: {timeout.rstrip()}" in result.stdout, result
        row_log = folder / "rows/source-change.ipc-timeout.log"
        cleanup_log = folder / "rows/source-change.abandon.ipc-timeout.log"
        assert row_log.read_text() == ("" if cleanup else timeout), result
        assert cleanup_log.read_text() == (timeout if cleanup else ""), result


# The real DNS restore is called in an if condition by Network abandonment.
# Each failed cleanup step leaves what a retry needs. Release precedes
# unlink, a proved stop precedes profile and plugin changes, and a failed
# restart keeps the saved profile without repeating a completed undo.
with tempfile.TemporaryDirectory(prefix="smoke-dns-restore-") as scratch:
    reply = subprocess.run([BASH, "-c", '''
set -euo pipefail
source "$1"
phase=setup
trap 'printf "smoke-dns: failed phase=%s line=%s\\n" "$phase" "$LINENO" >&2' ERR
repo="$2/repo"
home="$2/home"
sandbox="$2/sandbox"
target="$repo/bin/vgshell-system"
saved="$repo/bin/original"
profile="$home/.config/vgshell/shell.json"
saved_profile="$sandbox/saved-profile"
arm="$2/first-arm"
generation="$2/first-probe.fixture"
mkdir -p -- "$repo/bin" "$generation/ack" "${profile%/*}" "$sandbox"
printf 'fixture\\n' >"$target"
printf 'stock\\n' >"$saved"
printf 'staged\\n' >"$profile"
printf 'original\\n' >"$saved_profile"
chmod u+x -- "$target" "$saved"
ln -sT -- "${generation##*/}" "$arm"
system_status_fixture_target="$target"
system_status_fixture_saved="$saved"
system_status_fixture_steps="$2/report"
system_status_fixture_arm="$arm"
system_status_fixture_installed="$(stat -c '%d:%i' -- "$target")"
network_dns_first_generation="$generation"
network_dns_first_saved="$saved_profile"
network_dns_first_undo=undo_plugin
fail() { printf '%s\\n' "$*" >&2; }
stop_shell() { calls+=(stop); [[ $phase != stop ]]; }
user_config_restore() {
  calls+=(profile)
  [[ $phase != profile ]] || return 0
  cp -- "$1" "$profile"
}
undo_plugin() { calls+=(undo); [[ $phase != undo ]]; }
start_shell() { calls+=(start); [[ $phase != restart ]]; }
unlink() {
  [[ $# == 2 && $1 == -- && $2 == "$arm" && -d $generation/release ]] || return 2
  : >"$generation/unlink-attempted"
  return 39
}
restore_refused() {
  calls=()
  status=0
  network_dns_restore || status=$?
  [[ $status == 1 && $network_dns_first_saved == "$saved_profile" ]]
  [[ $system_status_fixture_saved == "$saved" && $(<"$target") == fixture ]]
}
phase=refused-unlink
restore_refused
[[ ${#calls[@]} == 0 && -e $generation/unlink-attempted && -d $generation/release ]]
[[ $network_dns_first_generation == "$generation" && $(readlink -- "$arm") == "${generation##*/}" ]]
unset -f unlink
phase=stop
restore_refused
[[ ${calls[*]} == stop && $(<"$profile") == staged && $network_dns_first_undo == undo_plugin ]]
[[ ! -e $arm && ! -L $arm && -z $network_dns_first_generation ]]
phase=profile
restore_refused
[[ ${calls[*]} == 'stop profile' && $(<"$profile") == staged && $network_dns_first_undo == undo_plugin ]]
phase=undo
restore_refused
[[ ${calls[*]} == 'stop profile undo' && $(<"$profile") == original && $network_dns_first_undo == undo_plugin ]]
phase=restart
restore_refused
[[ ${calls[*]} == 'stop profile undo start' && -z $network_dns_first_undo ]]
phase=retry
calls=()
network_dns_restore
[[ ${calls[*]} == 'stop profile start' && -z $network_dns_first_saved ]]
[[ -z $system_status_fixture_saved && -x $target && $(<"$target") == stock ]]
''', "_", str(HARNESS.with_name("network-dns.sh")), scratch],
        env=ENV, capture_output=True, text=True, timeout=10)
    assert reply.returncode == 0, reply
    print("smoke-dns: arm-unlink=refused probe=released failed-cleanup=retryable retry=restored")
