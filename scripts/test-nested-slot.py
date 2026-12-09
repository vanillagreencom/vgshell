#!/usr/bin/env python3
# loads: scripts/nested-slot.sh -- the controls read the slot script beside them
# loads: scripts/run-unit.sh -- the launcher controls copy the starter into their fixture
# loads: scripts/main-run.sh -- the wrapper refusal check copies the batch launcher into its fixture
"""Drive the production gate with private kernel readings and FIFO barriers.

No host load is generated or real slot taken. The copied wrapper keeps its
admission logic. Its children wait on explicit release messages from the test.
"""
from contextlib import contextmanager
import fcntl
from hashlib import sha256
import json
import os
from pathlib import Path
import select
import shlex
import signal
import subprocess
import sys
import tempfile
import time


SCRIPTS = Path(__file__).resolve().parent
SOURCE = (SCRIPTS / "nested-slot.sh").read_text()


def replace_once(source, old, new):
    assert source.count(old) == 1, old
    return source.replace(old, new)


class SlotFixture:
    def __init__(self, root, source, width, track_slot):
        self.root = root
        self.processes = {}
        self.env = {
            "PATH": str(root / "bin") + ":/usr/bin:/bin",
            "NESTED_SLOTS": str(width),
            "XDG_RUNTIME_DIR": str(root),
            "VGS_TEST_RUN": "1",
        }
        (root / "bin").mkdir()
        self.load("7.99")
        self.clock(100)
        (root / "cgroup").write_text("0::/user@1000.service/agents.slice/test.service\n")
        self.wrapper = root / "nested-slot.sh"
        self.wrapper.write_text(
            replace_once(source, "dir=/home/method/dev/vgshell/tmp/nested-slots",
                         "dir=" + shlex.quote(str(root / "slots")))
            .replace("/proc/loadavg", str(root / "load"))
            .replace("/proc/self/cgroup", str(root / "cgroup"))
            .replace("/proc/uptime", str(root / "uptime"))
        )
        self.barrier = root / "barrier.py"
        self.barrier.write_text(
            "#!/usr/bin/python3\nimport os, sys\n"
            "fd = os.open(os.environ['SLOT_TEST_FIFO'], os.O_RDWR)\n"
            "print('waiting' if sys.argv[0].endswith('/sleep') else 'started', flush=True)\n"
            "os.read(fd, 1)\n"
        )
        self.barrier.chmod(0o755)
        (root / "bin/sleep").symlink_to(self.barrier)
        if track_slot:
            flock = root / "bin/flock"
            flock.write_text(
                '#!/bin/bash\n/usr/bin/flock "$@" || exit "$?"\n'
                'case $(readlink "/proc/self/fd/${!#}") in\n'
                '  */slot-*.lock) lock=slot ;;\n'
                '  */full.lock) lock=full ;;\n'
                '  *) exit 0 ;;\n'
                'esac\n'
                'for reading in load uptime; do\n'
                '  if [[ -f $reading.at-$lock ]]; then\n'
                '    mv -f "$reading.at-$lock" "$reading" || exit "$?"\n'
                '  fi\n'
                'done\n'
            )
            flock.chmod(0o755)

    def load(self, value, *, at_lock=None):
        self._replace_reading("load", value + " 0 0 1/1 1\n" if value else "", at_lock)

    def clock(self, seconds, *, at_lock=None):
        self._replace_reading("uptime", f"{seconds}.00 0.00\n", at_lock)

    def _replace_reading(self, name, value, at_lock):
        if at_lock:
            name += f".at-{at_lock}"
        new = self.root / (name + ".new")
        new.write_text(value)
        new.replace(self.root / name)

    def start(self, name, *options, full=False, command=None):
        fifo = self.root / (name + ".fifo")
        os.mkfifo(fifo)
        env = self.env | {"SLOT_TEST_FIFO": str(fifo), "NESTED_FULL_LOCK": str(int(full))}
        self.processes[name] = subprocess.Popen(
            ["/usr/bin/bash", str(self.wrapper), *options, "--", *(command or [sys.executable, str(self.barrier)])],
            cwd=self.root, env=env, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, start_new_session=True,
        )

    def event(self, name):
        proc = self.processes[name]
        ready, _, _ = select.select([proc.stdout], [], [], 5)
        assert ready, f"{name} did not report admission progress"
        observed = proc.stdout.readline().decode().strip()
        if not observed and proc.poll() is not None:
            observed = proc.stderr.read().decode()
        return observed

    def expect(self, name, event):
        observed = self.event(name)
        assert observed == event, f"{name}: expected {event}, observed {observed}"

    def release(self, name):
        fd = os.open(self.root / (name + ".fifo"), os.O_WRONLY | os.O_NONBLOCK)
        with os.fdopen(fd, "wb") as fifo:
            fifo.write(b"x")

    def finish(self, name):
        self.release(name)
        proc = self.processes[name]
        _, stderr = proc.communicate(timeout=5)
        assert proc.returncode == 0, stderr.decode()
        return stderr

    def record_duration(self, key, start, end):
        name = f"{key}-{start}"
        self.clock(start)
        self.start(name, "--tests", key)
        self.expect(name, "started")
        self.clock(end)
        self.finish(name)

    def finish_cleanly(self):
        assert not list((self.root / "slots/queue").iterdir()), "ticket leaked"

    def close(self):
        for proc in self.processes.values():
            if proc.poll() is None:
                # Stop the queue barrier as well as the wrapper, and let the
                # wrapper stop and join any command it admitted.
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                proc.communicate(timeout=5)


@contextmanager
def fixture(source=SOURCE, width=1, track_slot=False):
    with tempfile.TemporaryDirectory(prefix="nested-slot-") as directory:
        world = SlotFixture(Path(directory), source, width, track_slot)
        try:
            yield world
        finally:
            world.close()


def admission(source, reading, held, rise_at_slot=False):
    with fixture(source, track_slot=rise_at_slot) as world:
        world.load(reading)
        if rise_at_slot:
            world.load("8.00", at_lock="slot")
        world.start("run")
        if held:
            world.expect("run", "waiting")
            world.load("7.99")
            world.release("run")
        world.expect("run", "started")
        world.finish("run")
        world.finish_cleanly()


def exclusive_order(source=SOURCE, options=("--exclusive",)):
    with fixture(source, width=3) as world:
        world.start("running")
        world.expect("running", "started")
        world.start("exclusive", *options)
        world.expect("exclusive", "waiting")
        world.start("later", "--tests", "rows:settings")
        world.expect("later", "waiting")

        world.finish("running")
        # The later waiter checks first, with every slot open.
        world.release("later")
        world.expect("later", "waiting")
        world.release("exclusive")
        world.expect("exclusive", "started")
        world.release("later")
        world.expect("later", "waiting")
        world.finish("exclusive")
        world.release("later")
        world.expect("later", "started")
        world.finish("later")
        world.finish_cleanly()


def wait_for_marker(path):
    limit = time.monotonic() + 5
    while not path.is_dir():
        assert time.monotonic() < limit, f"missing {path.parent.name}/{path.name}"
        time.sleep(0.02)


def window_driver(world, attempt):
    attempt.mkdir()
    return [
        "/usr/bin/bash", "-c",
        'printf "%s\n" "$1" >"$NESTED_SLOT_WINDOW/attempt" && exec "$2"',
        "fake-driver", str(attempt), str(world.barrier),
    ]


def worker_fault_source(source):
    return replace_once(
        source, '  window_loop "$window_owner" {gate}>&-',
        '  (export SLOT_TEST_WORKER="$SLOT_TEST_FIFO"; window_loop "$window_owner";'
        ' status=$?; printf "worker-exit=%s\\n" "$status"; exit "$status") {gate}>&-',
    )


@contextmanager
def failing_validation(world, name, attempt, route):
    attempt.mkdir()
    validator = world.root / "scripts/validate"
    validator.parent.mkdir()
    validator.write_text(
        "#!/usr/bin/python3\n"
        "import os, signal\n"
        "from pathlib import Path\n"
        "signal.signal(signal.SIGTERM, lambda *_: Path('validator-stopping').mkdir(exist_ok=True))\n"
        "fd = os.open(os.environ['SLOT_TEST_FIFO'], os.O_RDWR)\n"
        "Path('command-pids').write_text(f'{os.getppid()} {os.getpid()}')\n"
        "print('started', flush=True)\n"
        "os.read(fd, 1)\n"
    )
    validator.chmod(0o755)
    if route == "attached":
        # Test the executor's own group, not the separate validator group
        # whose teardown belongs to orch-runtime.
        runtime = world.root / ".agents/skills/orch/scripts/orch-runtime"
        runtime.parent.mkdir(parents=True)
        runtime.write_text(
            "#!/usr/bin/python3\n"
            "import os, subprocess, sys\n"
            "from pathlib import Path\n"
            "args = sys.argv[1:]\n"
            "if args == ['validate', 'entry', '--stop', '--worktree', os.getcwd()]:\n"
            "    Path('worktree-stop').mkdir()\n"
            "    print('state=stopped units=0 groups=1')\n"
            "else:\n"
            "    assert args[:3] == ['validate', 'entry', '--foreground'], args\n"
            "    Path(os.environ['NESTED_SLOT_WINDOW'], 'attempt').write_text(args[3] + '\\n')\n"
            "    sys.exit(subprocess.call(['scripts/validate']))\n"
        )
        runtime.chmod(0o755)
        command = [str(runtime), "validate", "entry", "--foreground", str(attempt)]
    else:
        command = [
            "/usr/bin/bash", "-c",
            'printf "%s\\n" "$1" >"$NESTED_SLOT_WINDOW/attempt"; "$2"; status=$?; exit "$status"',
            "full-launcher", str(attempt), str(validator),
        ]
    world.start(name, command=command)
    world.expect(name, "started")
    launcher, validator_pid = map(int, (world.root / "command-pids").read_text().split())
    launcher_fd = os.pidfd_open(launcher)
    validator_fd = os.pidfd_open(validator_pid)
    try:
        yield launcher_fd, validator_fd
    finally:
        # A red gate may leave its validator holding the output pipes.
        if not select.select([validator_fd], [], [], 0)[0]:
            world.release(name)
            assert select.select([validator_fd], [], [], 5)[0], "fixture validator did not exit"
        os.close(validator_fd)
        os.close(launcher_fd)


def assert_stopped(world, name, validator_fd, *, worker_failed=True):
    proc = world.processes[name]
    proc.wait(timeout=5)
    assert select.select([validator_fd], [], [], 0)[0], "gate released before the validator exited"
    stdout, stderr = proc.communicate(timeout=5)
    assert proc.returncode == (2 if worker_failed else 143), (name, proc.returncode, stderr.decode())
    assert (b"cause=slot-worker-exited status=2" in stderr) == worker_failed, (name, stderr.decode())
    assert b"heartbeat" not in stdout, (name, stdout.decode())


def assert_lease_held(ticket):
    with ticket.open("rb") as lease:
        try:
            fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
    raise AssertionError("gate released the lease during command teardown")


def assert_owned_stop(world, launcher_fd):
    stopped = world.root / "validator-stopping"
    unrelated = world.root / "worktree-stop"
    limit = time.monotonic() + 5
    while not stopped.is_dir():
        assert not unrelated.is_dir(), "gate attempted a worktree-wide stop"
        assert time.monotonic() < limit, "gate did not TERM its command group"
        time.sleep(0.02)
    assert not unrelated.is_dir(), "gate attempted a worktree-wide stop"
    assert select.select([launcher_fd], [], [], 5)[0], "launcher did not exit on TERM"


def window_lock_error_stops_heartbeat(source=SOURCE):
    source = replace_once(
        source, '    touch -h -- "$attempt/window-queued"',
        '    printf "heartbeat\\n"\n    touch -h -- "$attempt/window-queued"',
    )
    source = worker_fault_source(source)
    for probe, lock in (
        ("admission", "admission.lock"),
        ("extra-slot", "slot-2.lock"),
        ("original-slot", "slot-1.lock"),
    ):
        with fixture(source, width=2) as world:
            attempt = world.root / "error-attempt"
            world.env["SLOT_TEST_ERROR_LOCK"] = str(world.root / "slots" / lock)
            flock = world.root / "bin/flock"
            flock.write_text(
                '#!/bin/bash\n'
                'if [[ -n ${SLOT_TEST_WORKER:-} && $1 == -n &&\n'
                '      $(readlink "/proc/self/fd/${@: -1}") == "$SLOT_TEST_ERROR_LOCK" ]]; then\n'
                '  : > error-injected\n'
                '  exit 65\n'
                'fi\n'
                'exec /usr/bin/flock "$@"\n'
            )
            flock.chmod(0o755)
            with failing_validation(world, probe, attempt, "full") as (launcher_fd, validator_fd):
                (attempt / "window-request").mkdir()
                world.expect(probe, "worker-exit=2")
                assert (world.root / "error-injected").is_file(), probe
                assert not (attempt / "window-held").exists(), probe
                assert_owned_stop(world, launcher_fd)
                world.release(probe)
                assert_stopped(world, probe, validator_fd)
            world.finish_cleanly()


def worker_loss(route, phase, source=SOURCE):
    with fixture(worker_fault_source(source), width=2 if phase == "yielded" else 1) as world:
        attempt = world.root / "validation-attempt"
        flock = world.root / "bin/flock"
        flock.write_text(
            '#!/bin/bash\n'
            'if [[ ${SLOT_TEST_WORKER:-} == "$PWD/validation.fifo" && $1 == -n &&\n'
            '      -f fault && $(readlink "/proc/self/fd/${@: -1}") == "$PWD/slots/admission.lock" ]]; then\n'
            '  exit 65\n'
            'fi\n'
            'exec /usr/bin/flock "$@"\n'
        )
        flock.chmod(0o755)
        with failing_validation(world, "validation", attempt, route) as (launcher_fd, validator_fd):
            queue = world.root / "slots/queue"
            ticket, = queue.glob("ticket-*")
            parked = queue / f"parked-{ticket.name}"
            if phase == "yielded":
                request = world.root / "request-attempt"
                world.start("request", "--tests", "rows:settings", command=window_driver(world, request))
                world.expect("request", "started")
                (request / "window-request").mkdir()
                wait_for_marker(request / "window-queued")
                (attempt / "boundary-1").mkdir()
                wait_for_marker(attempt / "boundary-1/queued")
                assert ticket.samefile(queue / f"yielded-{ticket.name}")
                wait_for_marker(request / "window-held")

            (world.root / "fault").touch()
            if phase == "before-parking":
                (attempt / "window-request").mkdir()
            world.expect("validation", "worker-exit=2")
            assert_owned_stop(world, launcher_fd)
            if phase == "yielded":
                (request / "window-done").mkdir()
                wait_for_marker(request / "window-released")
                world.finish("request")

            assert_lease_held(ticket)
            assert parked.is_dir() == (phase == "yielded")
            world.start("contender")
            world.expect("contender", "waiting")
            assert world.processes["validation"].poll() is None, "gate exited during validator teardown"
            world.release("validation")
            assert_stopped(world, "validation", validator_fd)
            world.release("contender")
            world.expect("contender", "started")
            world.finish("contender")
        world.finish_cleanly()


def gate_interrupt(source=SOURCE):
    with fixture(source) as world:
        attempt = world.root / "validation-attempt"
        with failing_validation(world, "validation", attempt, "attached") as (launcher_fd, validator_fd):
            ticket, = (world.root / "slots/queue").glob("ticket-*")
            # The gate's foreground group gets the terminal's Ctrl-C.
            world.processes["validation"].send_signal(signal.SIGINT)
            assert_owned_stop(world, launcher_fd)
            assert_lease_held(ticket)
            world.release("validation")
            assert_stopped(world, "validation", validator_fd, worker_failed=False)
        world.finish_cleanly()


def row_boundary_handoff(source=SOURCE):
    with fixture(source, width=2) as world:
        holder = world.root / "holder-attempt"
        request = world.root / "request-attempt"
        world.start("holder", "--run-kind", "validation", command=window_driver(world, holder))
        world.expect("holder", "started")
        world.start("request", "--tests", "rows:settings", command=window_driver(world, request))
        world.expect("request", "started")
        (request / "window-request").mkdir()
        wait_for_marker(request / "window-queued")
        world.start("contender")
        world.expect("contender", "waiting")

        boundary = holder / "boundary-1"
        boundary.mkdir()
        wait_for_marker(boundary / "queued")
        wait_for_marker(request / "window-held")
        assert not (holder / "boundary-1-ready").exists(), "holder resumed inside exclusive window"
        world.release("contender")
        world.expect("contender", "waiting")

        (request / "window-done").mkdir()
        wait_for_marker(request / "window-released")
        wait_for_marker(holder / "boundary-1-ready")
        assert world.processes["holder"].poll() is None, "handoff ended the holder"
        stderr = world.finish("request")
        reading, = [line for line in stderr.splitlines() if b"window=open-split wait_ms=" in line]
        assert int(reading.split(b"wait_ms=", 1)[1].split()[0]) >= 0
        world.finish("holder")
        world.release("contender")
        world.expect("contender", "started")
        world.finish("contender")
        world.finish_cleanly()


STOP_AND_HANDOFF_CASES = {
    case.__name__: case
    for case in (window_lock_error_stops_heartbeat, gate_interrupt, row_boundary_handoff)
}
WORKER_LOSS_CASES = {
    f"worker_loss_{route}_{phase}": (route, phase)
    for route in ("attached", "full")
    for phase in ("before-parking", "yielded")
}

# Usage: test-nested-slot.py CASE [GATE_SCRIPT] runs one stop or handoff case.
if len(sys.argv) > 1:
    case = sys.argv[1]
    source = Path(sys.argv[2]).read_text() if len(sys.argv) > 2 else SOURCE
    if case in STOP_AND_HANDOFF_CASES:
        STOP_AND_HANDOFF_CASES[case](source)
    else:
        worker_loss(*WORKER_LOSS_CASES[case], source=source)
    print("  ok    admission " + case)
    sys.exit(0)


def window_parking_handoff(source=SOURCE):
    source = replace_once(
        source, '    flock -u "$fd" || return 2\n',
        '    flock -u "$fd" || return 2\n'
        '    SLOT_TEST_FIFO="$PWD/parking.fifo" "$PWD/barrier.py"\n',
    )
    source = replace_once(
        source, 'flock "$gate" || exit 2\n# Allocate',
        'if ! flock -n "$gate"; then\n'
        '  printf "admission-held\\n"\n'
        '  flock "$gate" || exit 2\n'
        'fi\n# Allocate',
    )
    with fixture(source, width=3) as world:
        attempt = world.root / "handoff-attempt"
        os.mkfifo(world.root / "parking.fifo")
        world.start("validation", command=window_driver(world, attempt))
        world.expect("validation", "started")
        world.start("running", "--tests", "rows:settings")
        world.expect("running", "started")
        (attempt / "window-request").mkdir()
        world.expect("validation", "started")  # Parking barrier after unlock.
        assert not (attempt / "window-queued").exists()

        world.start("contender", "--tests", "rows:settings")
        world.expect("contender", "admission-held")
        world.release("parking")
        wait_for_marker(attempt / "window-queued")
        world.expect("contender", "waiting")
        world.finish("running")
        wait_for_marker(attempt / "window-held")
        (attempt / "window-done").mkdir()
        wait_for_marker(attempt / "window-released")
        world.release("contender")
        world.expect("contender", "started")
        world.finish("contender")
        world.finish("validation")
        world.finish_cleanly()


def window_drains_ordinary_runs(source=SOURCE):
    with fixture(source, width=2) as world:
        attempt = world.root / "window-attempt"
        world.start("validation", command=window_driver(world, attempt))
        world.expect("validation", "started")
        running = "ordinary-0"
        world.start(running, "--tests", "rows:settings")
        world.expect(running, "started")
        (attempt / "window-request").mkdir()
        wait_for_marker(attempt / "window-queued")
        assert not (attempt / "window-held").exists()

        repeats = ("ordinary-1", "ordinary-2")
        waiting = []
        for name in repeats:
            # Each repeat bids before the previous holder gives up its place,
            # so admitting it leaves the window no gap in which to win.
            world.start(name, "--tests", "rows:settings")
            event = world.event(name)
            if event == "started":
                world.finish(running)
                running = name
            else:
                assert event == "waiting", (name, event)
                waiting.append(name)
        if running == "ordinary-0":
            world.finish(running)
        wait_for_marker(attempt / "window-held")
        assert tuple(waiting) == repeats, "ordinary run started during window drain"
        (attempt / "window-done").mkdir()
        wait_for_marker(attempt / "window-released")
        for name in waiting:
            world.release(name)
            world.expect(name, "started")
            world.finish(name)
        world.finish("validation")
        world.finish_cleanly()


def open_split_upgrades(source=SOURCE):
    with fixture(source, width=2) as world:
        left, right = (world.root / name for name in ("left-attempt", "right-attempt"))
        for name, attempt in (("left", left), ("right", right)):
            world.start(name, "--tests", "rows:settings", command=window_driver(world, attempt))
            world.expect(name, "started")
        (left / "window-request").mkdir()
        wait_for_marker(left / "window-queued")
        assert not (left / "window-held").exists()

        (right / "window-request").mkdir()
        wait_for_marker(right / "window-queued")
        contenders = (("left", left), ("right", right))
        limit = time.monotonic() + 5
        while not any((attempt / "window-held").is_dir() for _, attempt in contenders):
            assert time.monotonic() < limit, "neither upgrade was granted"
            time.sleep(0.02)
        first, second = sorted(contenders, key=lambda run: not (run[1] / "window-held").is_dir())
        assert not (second[1] / "window-held").exists()
        world.start("after-window", "--tests", "rows:settings")
        world.expect("after-window", "waiting")
        (first[1] / "window-done").mkdir()
        wait_for_marker(first[1] / "window-released")
        assert not (second[1] / "window-held").exists()
        world.finish(first[0])
        wait_for_marker(second[1] / "window-held")
        world.release("after-window")
        world.expect("after-window", "waiting")
        (second[1] / "window-done").mkdir()
        wait_for_marker(second[1] / "window-released")
        world.release("after-window")
        world.expect("after-window", "started")
        world.finish("after-window")
        world.finish(second[0])
        world.finish_cleanly()


def exclusive_waits_for_parked(source=SOURCE):
    with fixture(source, width=2) as world:
        attempt = world.root / "parked-attempt"
        world.start("validation", command=window_driver(world, attempt))
        world.expect("validation", "started")
        # Hold one slot without a ticket so the parked validation cannot
        # take all slots, even though admission sees no ordinary holder.
        with (world.root / "slots/slot-2.lock").open("w") as second_slot:
            fcntl.flock(second_slot, fcntl.LOCK_EX)
            (attempt / "window-request").mkdir()
            wait_for_marker(attempt / "window-queued")
            world.start("standalone", "--tests", "rows:open-split")
            world.expect("standalone", "waiting")
            (attempt / "window-done").mkdir()
            wait_for_marker(attempt / "window-released")
            world.release("standalone")
            world.expect("standalone", "waiting")
            world.finish("validation")
        world.release("standalone")
        world.expect("standalone", "started")
        world.finish("standalone")
        world.finish_cleanly()


def owner_fault():
    with fixture(width=2) as world:
        world.start("running")
        world.expect("running", "started")
        world.start("exclusive", "--exclusive")
        world.expect("exclusive", "waiting")
        # Urgent is a property of the request, not a gate permission.
        world.start("urgent", "--item", "VGS-1", "--tests", "urgent-selection")
        world.expect("urgent", "waiting")
        world.start("fault", "--owner-fault")
        world.expect("fault", "started")
        world.finish("fault")
        world.finish("running")
        world.release("exclusive")
        world.expect("exclusive", "started")
        world.start("fault-during-exclusive", "--owner-fault")
        world.expect("fault-during-exclusive", "waiting")
        world.finish("exclusive")
        world.release("urgent")
        world.expect("urgent", "waiting")
        world.release("fault-during-exclusive")
        world.expect("fault-during-exclusive", "started")
        world.finish("fault-during-exclusive")
        world.release("urgent")
        world.expect("urgent", "started")
        world.finish("urgent")
        world.finish_cleanly()


def owner_fault_at_next_slot():
    with fixture() as world:
        world.start("running")
        world.expect("running", "started")
        world.start("ordinary")
        world.expect("ordinary", "waiting")
        world.start("fault", "--owner-fault")
        world.expect("fault", "waiting")

        world.finish("running")
        world.release("ordinary")
        world.expect("ordinary", "waiting")
        world.release("fault")
        world.expect("fault", "started")
        world.finish("fault")
        world.release("ordinary")
        world.expect("ordinary", "started")
        world.finish("ordinary")
        world.finish_cleanly()


def short_run_reserve():
    with fixture(width=2) as world:
        world.record_duration("trace:settings", 100, 700)
        world.record_duration("long-selection", 700, 1301)
        world.record_duration("rows:theme", 1301, 1302)
        world.start("running")
        world.expect("running", "started")
        world.start("long", "--tests", "long-selection")
        world.expect("long", "waiting")
        world.start("unrecorded", "--tests", "trace:theme")
        world.expect("unrecorded", "waiting")
        world.start("short", "--tests", "trace:settings")
        world.expect("short", "started")
        world.start("next-short", "--tests", "trace:settings")
        world.expect("next-short", "waiting")

        world.finish("running")
        world.release("next-short")
        world.expect("next-short", "waiting")
        world.release("long")
        world.expect("long", "started")

        world.clock(1902)
        world.finish("short")
        world.release("unrecorded")
        world.expect("unrecorded", "waiting")
        world.release("next-short")
        world.expect("next-short", "started")
        world.finish("next-short")
        world.finish("long")
        world.release("unrecorded")
        world.expect("unrecorded", "started")
        world.finish("unrecorded")
        world.finish_cleanly()


def cold_capture_reserve(source=SOURCE):
    with fixture(source, width=2) as world:
        world.record_duration("slow-capture", 100, 701)
        world.start("running", "--run-kind", "validation")
        world.expect("running", "started")
        world.start("unrecorded-validation", "--run-kind", "validation")
        world.expect("unrecorded-validation", "waiting")
        world.start("slow-capture", "--run-kind", "capture", "--tests", "slow-capture")
        world.expect("slow-capture", "waiting")
        world.start("first-capture", "--run-kind", "capture", "--tests", "first-capture")
        world.expect("first-capture", "started")

        world.finish("running")
        world.release("unrecorded-validation")
        world.expect("unrecorded-validation", "started")
        world.finish("first-capture")
        world.finish("unrecorded-validation")
        world.release("slow-capture")
        world.expect("slow-capture", "started")
        world.finish("slow-capture")
        world.finish_cleanly()


def cold_rows_reserve(source=SOURCE):
    with fixture(source, width=2) as world:
        item = ("--item", "VGS-1")
        world.record_duration("rows:slow", 100, 701)
        world.start("running", *item, "--run-kind", "validation")
        world.expect("running", "started")
        world.start("earlier-validation", "--run-kind", "validation")
        world.expect("earlier-validation", "waiting")
        for name, options in (
            ("batch", ("--tests", "rows:settings,bar")),
            ("slow", ("--tests", "rows:slow")),
            ("same-item", (*item, "--tests", "rows:other")),
        ):
            world.start(name, *options)
            world.expect(name, "waiting")
        world.start("first-row", "--tests", "rows:settings")
        world.expect("first-row", "started")

        world.finish("running")
        world.release("batch")
        world.expect("batch", "waiting")
        world.release("earlier-validation")
        world.expect("earlier-validation", "started")
        world.finish("first-row")
        world.finish("earlier-validation")
        for name in ("batch", "slow", "same-item"):
            world.release(name)
            world.expect(name, "started")
            world.finish(name)
        world.finish_cleanly()


def capture_beside_validation(source=SOURCE):
    with fixture(source, width=3) as world:
        item = ("--item", "VGS-1")
        capture = (*item, "--run-kind", "capture")
        world.start("validation", *item, "--run-kind", "validation")
        world.expect("validation", "started")
        world.start("another-item")
        world.expect("another-item", "started")
        world.start("first-capture", *capture, "--tests", "first-capture")
        world.expect("first-capture", "started")

        world.finish("another-item")
        world.start("second-capture", *capture, "--tests", "second-capture")
        world.expect("second-capture", "waiting")
        world.start("second-validation", *item, "--run-kind", "validation")
        world.expect("second-validation", "waiting")
        world.finish("first-capture")
        world.release("second-capture")
        world.expect("second-capture", "started")
        world.finish("second-capture")
        world.finish("validation")
        world.release("second-validation")
        world.expect("second-validation", "started")
        world.finish("second-validation")
        world.finish_cleanly()


def predict():
    with fixture(width=3, track_slot=True) as world:
        # Train with the same gate and distinct tests. The second long
        # reading supersedes the first.
        for key, start, end in [
            ("long", 100, 130), ("long", 130, 155), ("medium", 155, 168),
            ("short", 168, 178), ("equal", 178, 199), ("near", 199, 219),
        ]:
            world.record_duration(key, start, end)

        world.clock(220)
        world.start("long", "--tests", "long")
        world.expect("long", "started")
        world.start("medium", "--tests", "medium")
        world.expect("medium", "started")
        world.start("exclusive", "--exclusive")
        world.expect("exclusive", "waiting")
        world.clock(224)
        for name, key in (("unrecorded", "rows:settings"), ("equal", "equal")):
            world.start(name, "--tests", key)
            world.expect(name, "waiting")
        # Near fits at the queue decision. The full lock advances the clock
        # so the predicted end now equals long's, and it must wait.
        world.clock(225, at_lock="full")
        world.start("near", "--tests", "near", full=True)
        world.expect("near", "waiting")
        # Short ends after medium and before long. Equality with long is
        # rejected, which also proves that the latest long sample won.
        world.start("short", "--tests", "short")
        world.expect("short", "started")
        world.clock(235)
        world.finish("short")
        world.finish("medium")
        world.clock(246)
        world.release("unrecorded")
        world.expect("unrecorded", "waiting")
        world.release("equal")
        world.expect("equal", "started")
        world.finish("long")
        # The admitted run outlasts its own forecast. It must not admit near,
        # even though near's sample is shorter.
        world.clock(268)
        world.release("near")
        world.expect("near", "waiting")
        world.finish("equal")
        world.release("exclusive")
        world.expect("exclusive", "started")
        world.finish("exclusive")
        for key in ("unrecorded", "near"):
            world.release(key)
            world.expect(key, "started")
            world.finish(key)
        world.finish_cleanly()


def capture_during_overrun(*, queue_unrecorded=False, source=SOURCE):
    with fixture(source, width=2) as world:
        for start, end in ((100, 700), (700, 760)):
            world.clock(start)
            name = f"training-{start}"
            world.start(name, "--run-kind", "validation")
            world.expect(name, "started")
            world.clock(end)
            world.finish(name)
        world.record_duration("gallery", 760, 1000)

        world.clock(1000)
        world.start("validation", "--run-kind", "validation")
        world.expect("validation", "started")
        world.start("exclusive", "--exclusive")
        world.expect("exclusive", "waiting")
        world.clock(1601)
        if queue_unrecorded:
            world.start("unrecorded", "--run-kind", "capture", "--tests", "settings")
            world.expect("unrecorded", "waiting")
        world.start("capture", "--run-kind", "capture", "--tests", "gallery")
        world.expect("capture", "started")
        world.clock(1841)
        world.finish("capture")

        world.finish("validation")
        world.release("exclusive")
        world.expect("exclusive", "started")
        world.finish("exclusive")
        if queue_unrecorded:
            world.release("unrecorded")
            world.expect("unrecorded", "started")
            world.finish("unrecorded")
        world.finish_cleanly()


def width_and_item():
    with fixture(width=3) as world:
        world.start("one", "--item", "VGS-1", full=True)
        world.expect("one", "started")
        world.start("same-item", "--item", "VGS-1")
        world.expect("same-item", "waiting")
        world.start("another-full", "--item", "VGS-2", full=True)
        world.expect("another-full", "waiting")
        world.start("two", "--item", "VGS-3")
        world.expect("two", "started")
        world.start("three", "--item", "VGS-4")
        world.expect("three", "waiting")
        world.finish("one")
        world.release("same-item")
        world.expect("same-item", "started")
        world.finish("same-item")
        world.release("three")
        world.expect("three", "waiting")
        world.release("another-full")
        world.expect("another-full", "started")
        world.finish("another-full")
        world.release("three")
        world.expect("three", "started")
        world.finish("three")
        world.finish("two")
        world.finish_cleanly()


def slice_check():
    with fixture() as world:
        check = ["/usr/bin/bash", world.wrapper, "--check-slice"]
        allowed = subprocess.run(check, cwd=world.root, env=world.env, capture_output=True, text=True, timeout=5)
        assert allowed.returncode == 0, allowed.stderr
        (world.root / "cgroup").write_text("0::/user@1000.service/session.slice/test.service\n")
        refused = subprocess.run(check, cwd=world.root, env=world.env, capture_output=True, text=True, timeout=5)
        assert refused.returncode == 2 and "cause=outside-agents-slice" in refused.stderr, refused
        assert not (world.root / "slots").exists(), "slice check touched the queue"


for name, reading, held, rise_at_slot in [
    ("below limit", "7.99", False, False),
    ("at limit", "8.00", True, False),
    ("incident load", "11409.27", True, False),
    ("unreadable load", "", True, False),
    ("malformed load", "unknown", True, False),
    ("load rises while taking a slot", "7.99", True, True),
]:
    admission(SOURCE, reading, held, rise_at_slot)
    print("  ok    admission " + name)

capture_during_overrun()
print("  ok    admission recorded 240-second capture fits beside an overrunning validation")
capture_during_overrun(queue_unrecorded=True)
print("  ok    admission unrecorded capture waits while a recorded capture fits")

for case in (
    exclusive_order, window_drains_ordinary_runs, window_parking_handoff, *STOP_AND_HANDOFF_CASES.values(),
    open_split_upgrades, exclusive_waits_for_parked,
    owner_fault, owner_fault_at_next_slot, short_run_reserve,
    cold_capture_reserve, cold_rows_reserve, capture_beside_validation, predict, width_and_item, slice_check,
):
    case()
    print("  ok    admission " + case.__name__)

for name, arguments in WORKER_LOSS_CASES.items():
    worker_loss(*arguments)
    print("  ok    admission " + name)

for key in ("rows:open-split", "trace:open-split"):
    exclusive_order(options=("--tests", key))
    print("  ok    admission exclusive " + key)

mutant = replace_once(SOURCE, '    flock -u "$fd" || return 2', '    : # retain the ordinary slot')
try:
    open_split_upgrades(mutant)
except AssertionError as error:
    assert str(error) == "neither upgrade was granted", error
    print("  ok    control: upgrades that keep their slots block each other")
else:
    raise AssertionError("an upgrade that keeps its ordinary slot passed")

mutant = replace_once(SOURCE, "load_ready() {", "load_ready() { return 0; ")
try:
    admission(mutant, "11409.27", True)
except AssertionError as error:
    assert str(error) == "run: expected waiting, observed started", error
    print("  ok    control: a missing load gate fails admission")
else:
    raise AssertionError("missing load gate passed admission")

# Restore the old gate's ability to fill a spare slot, while keeping the
# exclusive request queued so the observation checks only the drain rule.
mutant = replace_once(
    SOURCE,
    'if [[ -n $first_exclusive && $record_kind != owner-fault ]]; then needs_forecast=1; fi',
    'if [[ -n $first_exclusive && $record_kind != owner-fault ]]; then needs_forecast=0; fi',
)
try:
    exclusive_order(mutant)
except AssertionError as error:
    assert str(error) == "later: expected waiting, observed started", error
    print("  ok    control: first-come first-served without exclusivity fails admission")
else:
    raise AssertionError("first-come first-served without exclusivity passed admission")

mutant = replace_once(
    SOURCE,
    "duration > 0 && now + duration < longest_end",
    "now + duration < longest_end",
)
try:
    capture_during_overrun(queue_unrecorded=True, source=mutant)
except AssertionError as error:
    assert str(error) == "unrecorded: expected waiting, observed started", error
    print("  ok    control: treating a missing sample as zero admits an unrecorded capture")
else:
    raise AssertionError("an unrecorded capture passed the drain control")

ITEM = "VGS-2831"
REFUSED = "requires-other-row"
ACCEPTED = "example,other-example"

STAND_IN = """\
#!/usr/bin/python3
import json, os, sys
from pathlib import Path

tool = Path(sys.argv[0]).name
args = sys.argv[1:]
with Path(os.environ['FIXTURE_EVENTS']).open('a') as events:
    print(json.dumps([tool, os.getcwd(), args]), file=events)
if tool == 'qml-smoke.sh':
    sys.exit(0 if args == ['--rows', 'example,other-example', '--list-rows'] else 2)
"""



class Fixture:
    def __init__(self, root):
        self.root = root
        self.lanes = root / "lanes"
        self.tree = self.lanes / ITEM.lower()
        self.tmp = self.tree / "tmp"
        self.tmp.mkdir(parents=True)
        self.starter = root / "commands/run-unit.sh"
        self.starter.parent.mkdir()
        self.slot = self.starter.with_name("nested-slot.sh")
        self.slot.touch()
        self.events = root / "events.jsonl"
        tools = root / "bin"
        tools.mkdir()
        # Keep real service tools out of PATH even if a launch command changes.
        for tool in ("date", "dirname", "git", "mkdir", "readlink", "realpath", "sha256sum"):
            (tools / tool).symlink_to(Path("/usr/bin") / tool)
        self.smoke = self.tree / "scripts/qml-smoke.sh"
        setup = self.tree / ".agents/skills/orch/scripts/setup"
        self.runtime = setup.with_name("orch-runtime")
        for stand_in in (tools / "systemd-run", self.smoke, setup, self.runtime):
            stand_in.parent.mkdir(parents=True, exist_ok=True)
            stand_in.write_text(STAND_IN)
            stand_in.chmod(0o755)
        self.env = {
            "PATH": str(tools),
            "HOME": str(root),
            "XDG_CONFIG_HOME": str(root / "config"),
            "XDG_DATA_HOME": str(root / "data"),
            "XDG_STATE_HOME": str(root / "state"),
            "XDG_CACHE_HOME": str(root / "cache"),
            "GIT_CONFIG_NOSYSTEM": "1",
            "VGS_TEST_RUN": "1",
            "FIXTURE_EVENTS": str(self.events),
        }
        self.git("init", "-q", "--template=")
        self.source = replace_once(
            (SCRIPTS / "run-unit.sh").read_text(),
            "base_root=/home/method/dev/.worktrees/vgshell",
            "base_root=" + shlex.quote(str(self.lanes)),
        )

    def git(self, *args):
        return subprocess.run(
            ["/usr/bin/git", *args], cwd=self.tree, env=self.env,
            check=True, capture_output=True, text=True, timeout=10,
        ).stdout.strip()

    def commit(self, subject):
        self.git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                 "commit", "-q", "--allow-empty", "-m", subject)
        return self.git("rev-parse", "HEAD")

    def run(self, kind, tree, *args, source=None, **flags):
        self.starter.write_text(self.source if source is None else source)
        self.events.write_text("")
        result = subprocess.run(
            ["/usr/bin/bash", self.starter, kind, ITEM, tree, *args],
            cwd=self.root, env=self.env | flags, capture_output=True, text=True, timeout=10,
        )
        return result, [json.loads(line) for line in self.events.read_text().splitlines()]

    def assert_service(self, result, event, *args):
        assert result.returncode == 0, result.stderr
        tool, _, argv = event
        assert tool == "systemd-run", event
        command_start = argv.index("/usr/bin/bash")
        options = argv[:command_start]
        assert {
            "--user", "--slice=agents.slice", "--collect", "--expand-environment=no",
            "--setenv=NESTED_SLOTS=4", "--setenv=NESTED_SLOT_HELD=0",
            f"--working-directory={self.tree}",
        }.issubset(options), options
        unit = options[options.index("--unit") + 1]
        assert unit.startswith(f"{ITEM}-"), unit
        assert result.stdout.strip() == f"unit={unit}", result.stdout
        assert argv[command_start:] == ["/usr/bin/bash", str(self.slot), "--item", ITEM, *args], argv


def assert_rows_refused(result, events, tree, out):
    assert result.returncode == 2, "run accepted a refused row selection"
    assert events == [["qml-smoke.sh", str(tree), ["--rows", REFUSED, "--list-rows"]]], events
    assert not out.exists(), out


def check_rows(world):
    out = world.tmp / "row log"
    result, events = world.run("rows", world.tree, ACCEPTED, out,
                               RUN_UNIT_EXCLUSIVE="1", RUN_UNIT_OWNER_FAULT="1")
    preflight, service = events
    assert preflight == ["qml-smoke.sh", str(world.tree), ["--rows", ACCEPTED, "--list-rows"]], preflight
    world.assert_service(result, service, "--tests", f"rows:{ACCEPTED}", "--exclusive", "--owner-fault",
                         "--", str(world.smoke), "--rows", ACCEPTED, "--log-dir", str(out))

    out = world.tmp / "refused"
    result, events = world.run("rows", world.tree, REFUSED, out)
    assert_rows_refused(result, events, world.tree, out)

    # Preserve the real preflight and ignore only its failure on the copy.
    check = 'scripts/qml-smoke.sh --rows "$rows" --list-rows >/dev/null)'
    mutant = replace_once(world.source, check, check + " || true")
    result, events = world.run("rows", world.tree, REFUSED, out, source=mutant)
    assert result.returncode == 0 and events[-1][0] == "systemd-run", (result, events)
    try:
        assert_rows_refused(result, events, world.tree, out)
    except AssertionError as error:
        assert str(error) == "run accepted a refused row selection", error
        print("  ok    control: ignoring row refusal fails the Home starter check")
    else:
        raise AssertionError("ignoring row refusal passed the Home starter check")


def check_trace(world):
    runner = world.tmp / "timing" / "trace.sh"
    runner.parent.mkdir()
    runner.write_text("#!/usr/bin/bash\nexit 0\n")
    digest = sha256(runner.read_bytes()).hexdigest()

    result, events = world.run("trace", world.tree, runner, digest)
    assert result.returncode == 2 and not events, (result, events)

    result, events = world.run("trace", world.tree, runner, digest, REFUSED)
    assert result.returncode == 2, result
    assert events == [["qml-smoke.sh", str(world.tree), ["--rows", REFUSED, "--list-rows"]]], events

    result, events = world.run("trace", world.tree, runner, digest, ACCEPTED)
    preflight, service = events
    assert preflight == ["qml-smoke.sh", str(world.tree), ["--rows", ACCEPTED, "--list-rows"]], preflight
    world.assert_service(result, service, "--tests", f"trace:{ACCEPTED}", "--", "/usr/bin/bash", str(runner))


def check_tree_and_output(world):
    outside = world.root / "outside"
    outside.mkdir()
    escape = world.tmp / "escape"
    escape.symlink_to(outside, target_is_directory=True)
    result, events = world.run("rows", world.tree, ACCEPTED, escape / "out")
    assert result.returncode == 2 and not events, (result, events)
    assert not (outside / "out").exists()

    # Keep both the expected lane name and a real checkout behind the alias.
    outside_tree = outside / world.tree.name
    world.tree.rename(outside_tree)
    world.tree.symlink_to(outside_tree, target_is_directory=True)
    try:
        result, events = world.run("rows", world.tree, ACCEPTED, world.tmp / "out")
        assert result.returncode == 2 and not events, (result, events)
        assert not (outside_tree / "tmp/out").exists()
    finally:
        world.tree.unlink()
        outside_tree.rename(world.tree)


def check_validate(world):
    base = world.commit("base")
    changed = world.commit("changed")
    result, events = world.run("validate", world.tree, base, "run-id=fixture:1", f"changed={changed}", "local-voice")
    setup, service = events
    assert setup[0] == "setup", setup
    world.assert_service(result, service, "--run-kind", "validation",
                         "--", str(world.runtime), "validate", "entry", "--foreground",
                         "--worktree", str(world.tree), "--validate-mode", "range", "--base", changed,
                         "--run-id", "fixture:1")


def check_shots(world):
    runner = str(world.tree / "scripts/sandbox-shots.sh")
    cases = (
        ("gallery", (), "shots:gallery::", True, ()),
        ("gallery,settings", (), "shots:gallery,settings::", False, ()),
        ("plugin-pages", (), "shots:plugin-pages:::pages=:info=", False, ()),
        ("plugin-pages", ("pages=vgs.power",), "shots:plugin-pages:::pages=vgs.power:info=", True,
         ("--pages", "vgs.power", "--modes", "dark,light")),
        ("plugin-pages", ("pages=vgs.power,vgs.notifications",),
         "shots:plugin-pages:::pages=vgs.power,vgs.notifications:info=", False,
         ("--pages", "vgs.power,vgs.notifications", "--modes", "dark,light")),
        ("info-dialog", ("mode=dark", "info=vgs.power:displayOffSeconds"),
         "shots:info-dialog:dark::pages=:info=vgs.power:displayOffSeconds", True,
         ("--modes", "dark", "--info", "vgs.power:displayOffSeconds")),
    )
    for index, (selection, options, key, capture, command_options) in enumerate(cases):
        out = world.tmp / f"shots-{index}"
        result, events = world.run("shots", world.tree, selection, out, *options)
        service, = events
        gate = ("--run-kind", "capture") if capture else ()
        world.assert_service(result, service, "--tests", key, *gate,
                             "--", runner, "--out", str(out), *command_options, *selection.split(","))


def check_laneshots(world, source=None):
    runner = world.tmp / "capture" / "sandbox-shots.sh"
    runner.parent.mkdir()
    runner.write_text("#!/usr/bin/bash\nexit 0\n")
    runner.chmod(0o644)
    digest = sha256(runner.read_bytes()).hexdigest()
    revision = world.commit("laneshots")
    out = world.tmp / "laneshots"
    args = (runner, digest, revision, out, "-", "none", "gallery")

    result, events = world.run("laneshots", world.tree, *args, source=source)
    assert result.returncode == 2 and not events, "laneshots queued a sealed runner without execute permission"
    assert not out.exists(), out

    runner.chmod(0o755)
    for output, modes, options in (
        (out, "dark,light", ()),
        (world.tmp / "laneshots-dark", "dark", ("mode=dark",)),
    ):
        result, events = world.run("laneshots", world.tree, runner, digest, revision, output,
                                   "-", "none", "gallery", *options, source=source)
        service, = events
        world.assert_service(
            result, service, "--tests", f"laneshots:gallery:{modes}:none", "--run-kind", "capture", "--",
            "/usr/bin/bash", str(runner), "--out", str(output), "--rev", revision,
            "--modes", modes, "gallery",
        )


def check_selftest(world):
    head = world.commit("selftest")
    out = world.tmp / "selftest.json"
    brain = "cli:" + "0" * 32
    result, events = world.run("selftest", world.tree, head, out, brain, "local", "Fixture speech")
    service, = events
    world.assert_service(
        result, service, "--tests", "selftest:local", "--",
        str(world.tree / "scripts/jarvis-selftest.sh"),
        "--tts", "Fixture speech", "--brain", brain, "--voice", "local", "--out", str(out),
    )


def check_batch_refuses_wrapper(world):
    runner = world.tree / "scripts/main-run.sh"
    runner.write_bytes((SCRIPTS / "main-run.sh").read_bytes())
    out = world.tmp / "batch"
    result = subprocess.run(
        ["/usr/bin/bash", runner, "--root", out, "qml", "--", "/usr/bin/printf", "wrapper invoked"],
        cwd=world.tree, env=world.env, capture_output=True, text=True, timeout=10,
    )
    assert result.returncode == 2 and not result.stdout and not out.exists(), result
    assert result.stderr.startswith("main-run: refused: argument=-- reason=wrapper-not-accepted\n"), result.stderr


with tempfile.TemporaryDirectory(prefix="home-run-unit-") as directory:
    world = Fixture(Path(directory).resolve())
    for case in (check_rows, check_trace, check_tree_and_output, check_validate, check_shots, check_laneshots, check_selftest):
        case(world)
        print(f"  ok    Home starter {case.__name__}")
    check_batch_refuses_wrapper(world)
    print("  ok    Home batch refuses a supplied wrapper before launching")
