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
        self.pressure("0.00")
        self.desk("echo false")
        self.clock(100)
        # No gate reads the load average. A high one stands in every case so
        # that a load check fails them all.
        (root / "load").write_text("64.00 64.00 64.00 1/1 1\n")
        (root / "cgroup").write_text("0::/user@1000.service/agents.slice/test.service\n")
        self.wrapper = root / "nested-slot.sh"
        # An unmatched path would reach the live queue, host or shell.
        source = replace_once(source, "dir=/home/method/dev/vgshell/tmp/nested-slots",
                              "dir=" + shlex.quote(str(root / "slots")))
        source = replace_once(source, "/proc/pressure/cpu", str(root / "pressure"))
        source = replace_once(source, "/usr/bin/vgshell", str(root / "bin/vgshell"))
        source = replace_once(source, "/proc/uptime", str(root / "uptime"))
        assert "/proc/self/cgroup" in source
        self.wrapper.write_text(source.replace("/proc/self/cgroup", str(root / "cgroup"))
                                .replace("/proc/loadavg", str(root / "load")))
        shell = root / "bin/vgshell"
        shell.write_text('#!/bin/bash\nprintf "%s\\n" "$WAYLAND_DISPLAY $*" >>desk-calls\n. ./desk\n')
        shell.chmod(0o755)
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
                'for reading in pressure uptime; do\n'
                '  if [[ -f $reading.at-$lock ]]; then\n'
                '    mv -f "$reading.at-$lock" "$reading" || exit "$?"\n'
                '  fi\n'
                'done\n'
            )
            flock.chmod(0o755)

    def pressure(self, avg60, *, avg10="0.00", at_lock=None):
        self._replace_reading("pressure", f"some avg10={avg10} avg60={avg60} avg300=0.00 total=1\n"
                              "full avg10=0.00 avg60=0.00 avg300=0.00 total=0\n", at_lock)

    def desk(self, answer):
        """Set the shell commands that the stand-in answers the lock call with."""
        self._replace_reading("desk", answer + "\n", None)

    def desk_calls(self):
        calls = self.root / "desk-calls"
        lines = calls.read_text().splitlines() if calls.exists() else []
        assert set(lines) <= {"wayland-1 ipc call shell locked"}, lines
        return len(lines)

    def holds(self, name):
        """The queue log's holds of one run, without the fields each line carries."""
        log = self.root / "slots/log"
        lines = [line.split() for line in log.read_text().splitlines()] if log.exists() else []
        mine = f"pid={self.processes[name].pid}"
        return [" ".join(f for f in line[2:] if not f.startswith(("at=", "pid=", "cwd=")))
                for line in lines if line[1] == "held" and mine in line]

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


IN_USE, LOCKED = "echo false", "echo true"
UNREAD = "cause=pressure-unread"


def over(pressure, limit):
    return f"cause=cpu-pressure pressure={pressure} limit={limit}"


# NAME: (avg60, desk answer, logged hold or None, lock calls per try)
PRESSURE_CASES = {
    "no pressure": ("0.00", IN_USE, None, 0),
    "under the limit in use": ("4.99", IN_USE, None, 0),
    "at the limit in use": ("5.00", IN_USE, over("5.00", 5), 1),
    "locked at the limit in use": ("5.00", LOCKED, None, 1),
    "under the locked limit": ("19.99", LOCKED, None, 1),
    "at the locked limit": ("20.00", LOCKED, over("20.00", 20), 1),
    "failed lock answer": ("5.00", "echo true; exit 69", over("5.00", 5), 1),
    "odd lock answer": ("5.00", "echo true; echo true", over("5.00", 5), 1),
    "empty lock answer": ("5.00", ":", over("5.00", 5), 1),
    "slow lock answer": ("5.00", "trap '' TERM; echo true; while :; do /usr/bin/sleep 0.05; done",
                         over("5.00", 5), 1),
    "malformed pressure": ("unknown", LOCKED, UNREAD, 0),
    "empty pressure": (None, LOCKED, UNREAD, 0),
}


def admission(source, reading, answer, hold, calls, *, rise_at_slot=False):
    with fixture(source, track_slot=rise_at_slot) as world:
        world.desk(answer)
        if rise_at_slot:
            world.pressure(reading, at_lock="slot")
        elif reading is None:
            (world.root / "pressure").write_text("")
        else:
            world.pressure(reading)
        world.start("run")
        if hold:
            world.expect("run", "waiting")
            world.release("run")
            world.expect("run", "waiting")
            assert world.desk_calls() == 2 * calls, world.desk_calls()
            world.pressure("4.99")
            world.release("run")
        world.expect("run", "started")
        if not hold:
            assert world.desk_calls() == calls, world.desk_calls()
        world.finish("run")
        # Two holds for one cause leave one line in the queue log.
        assert world.holds("run") == ([hold] if hold else []), world.holds("run")
        world.finish_cleanly()


def short_burst():
    with fixture() as world:
        world.pressure("4.99", avg10="90.00")
        world.start("run")
        world.expect("run", "started")
        world.finish("run")
        world.finish_cleanly()


def desk_leftover():
    """A process that the lock call leaves behind holds no lock of the queue."""
    with fixture() as world:
        os.mkfifo(world.root / "leftover")
        # The leftover ends when the test closes this end.
        with open(world.root / "leftover", "r+b", buffering=0):
            world.pressure("5.00")
            world.desk("exec 3<leftover; setsid /usr/bin/cat <&3 & echo true")
            world.start("killed", full=True)
            world.expect("killed", "started")
            # A killed gate releases its locks only by closing them.
            world.processes["killed"].kill()
            world.processes["killed"].wait(timeout=5)
            world.release("killed")
            world.pressure("0.00")
            world.start("next", full=True)
            world.expect("next", "started")
            world.finish("next")
            world.finish_cleanly()


def full_run_cap():
    with fixture(width=5) as world:
        world.start("first")
        world.expect("first", "started")
        world.start("second", "--run-kind", "validation")
        world.expect("second", "started")
        assert world.desk_calls() == 0, "a lock call under the cap"
        world.start("third", "--run-kind", "validation")
        world.expect("third", "waiting")
        world.release("third")
        world.expect("third", "waiting")
        assert world.desk_calls() == 2, world.desk_calls()
        assert world.holds("third") == ["cause=full-runs active=2 limit=2"], world.holds("third")
        world.start("short", "--tests", "rows:settings")
        world.expect("short", "started")
        world.finish("short")

        # The later full run tries first with the desk locked. It keeps its
        # place and leaves the call to the run ahead of it.
        world.desk(LOCKED)
        world.start("fourth")
        world.expect("fourth", "waiting")
        assert world.desk_calls() == 2, world.desk_calls()
        # One answer serves the cap and the pressure limit of one try.
        world.pressure("19.99")
        world.release("third")
        world.expect("third", "started")
        assert world.desk_calls() == 3, world.desk_calls()
        world.release("fourth")
        world.expect("fourth", "started")
        world.start("fifth", "--owner-fault")
        world.expect("fifth", "started")
        world.finish("fifth")

        # Four finish after an unlock. The next starts when fewer than two run.
        world.pressure("0.00")
        world.desk(IN_USE)
        world.start("fault", "--owner-fault")
        world.expect("fault", "waiting")
        for name in ("first", "second"):
            world.finish(name)
            world.release("fault")
            world.expect("fault", "waiting")
        world.finish("third")
        world.release("fault")
        world.expect("fault", "started")
        world.finish("fault")
        world.finish("fourth")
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


@contextmanager
def failing_validation(world, name):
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
    # Test the executor's own group, not the separate validator group whose
    # teardown belongs to orch-runtime.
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
        "    sys.exit(subprocess.call(['scripts/validate']))\n"
    )
    runtime.chmod(0o755)
    world.start(name, command=[str(runtime), "validate", "entry", "--foreground"])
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


def assert_stopped(world, name, validator_fd):
    proc = world.processes[name]
    proc.wait(timeout=5)
    assert select.select([validator_fd], [], [], 0)[0], "gate released before the validator exited"
    _, stderr = proc.communicate(timeout=5)
    assert proc.returncode == 143, (name, proc.returncode, stderr.decode())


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


def gate_interrupt(source=SOURCE):
    with fixture(source) as world:
        with failing_validation(world, "validation") as (launcher_fd, validator_fd):
            ticket, = (world.root / "slots/queue").glob("ticket-*")
            # The gate's foreground group gets the terminal's Ctrl-C.
            world.processes["validation"].send_signal(signal.SIGINT)
            assert_owned_stop(world, launcher_fd)
            assert_lease_held(ticket)
            world.release("validation")
            assert_stopped(world, "validation", validator_fd)
        world.finish_cleanly()


STOP_CASES = {case.__name__: case for case in (gate_interrupt,)}

# Usage: test-nested-slot.py CASE [GATE_SCRIPT] runs one stop case.
if len(sys.argv) > 1:
    case = sys.argv[1]
    source = Path(sys.argv[2]).read_text() if len(sys.argv) > 2 else SOURCE
    STOP_CASES[case](source)
    print("  ok    admission " + case)
    sys.exit(0)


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
        world.start("unrecorded", "--tests", "selftest:local")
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
        world.record_duration("trace:slow", 701, 1302)
        world.start("running", *item, "--run-kind", "validation")
        world.expect("running", "started")
        world.start("earlier-validation", "--run-kind", "validation")
        world.expect("earlier-validation", "waiting")
        for name, options in (
            ("batch", ("--tests", "rows:settings,bar")),
            ("slow", ("--tests", "rows:slow")),
            ("slow-trace", ("--tests", "trace:slow")),
            ("same-item", (*item, "--tests", "rows:other")),
        ):
            world.start(name, *options)
            world.expect(name, "waiting")
        world.start("first-row", "--tests", "rows:settings")
        world.expect("first-row", "started")
        world.finish("first-row")
        world.start("first-trace", "--tests", "trace:settings,bar")
        world.expect("first-trace", "started")

        world.finish("running")
        world.release("batch")
        world.expect("batch", "waiting")
        world.release("earlier-validation")
        world.expect("earlier-validation", "started")
        world.finish("first-trace")
        world.finish("earlier-validation")
        for name in ("batch", "slow", "slow-trace", "same-item"):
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


for name, case in PRESSURE_CASES.items():
    # Only the slow answer meets the bound, so a busy host cannot cut the others.
    slow = name == "slow lock answer"
    admission(replace_once(SOURCE, "timeout -k 1 5 ", "timeout -k 0.2 1 ") if slow else SOURCE, *case)
    print("  ok    admission " + name)
admission(SOURCE, "5.00", IN_USE, over("5.00", 5), 1, rise_at_slot=True)
print("  ok    admission pressure rises while taking a slot")

capture_during_overrun()
print("  ok    admission recorded 240-second capture fits beside an overrunning validation")
capture_during_overrun(queue_unrecorded=True)
print("  ok    admission unrecorded capture waits while a recorded capture fits")

for case in (
    short_burst, desk_leftover, full_run_cap, exclusive_order, *STOP_CASES.values(),
    owner_fault, owner_fault_at_next_slot, short_run_reserve,
    cold_capture_reserve, cold_rows_reserve, capture_beside_validation, predict, width_and_item, slice_check,
):
    case()
    print("  ok    admission " + case.__name__)

mutant = replace_once(SOURCE, "(( 10#${pressure%.*} >= limit ))", "(( 0 ))")
try:
    admission(mutant, *PRESSURE_CASES["at the limit in use"])
except AssertionError as error:
    assert str(error) == "run: expected waiting, observed started", error
    print("  ok    control: a missing pressure gate fails admission")
else:
    raise AssertionError("missing pressure gate passed admission")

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
            "--setenv=NESTED_SLOT_HELD=0",
            f"--working-directory={self.tree}",
        }.issubset(options), options
        # The gate's own default is the one width.
        assert not any("NESTED_SLOTS" in option for option in options), options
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


def check_named_work(world):
    """Work bounded by its arguments names itself, or the gate counts it as a full run."""
    test = world.tree / "scripts/qml-tests/tst_example.qml"
    test.parent.mkdir()
    test.touch()
    smoke, measure = (str(world.tree / "scripts" / name) for name in ("qml-smoke.sh", "measure-shader.sh"))
    out = str(world.tmp / "calibration.json")
    for kind, args, key, command in (
        ("qmlunit", ("example",), "qmlunit:example", (str(world.tree / "scripts/qml-unit.sh"), str(test))),
        ("firstbar", ("3",), "firstbar:3", (smoke, "--first-bar-runs", "3")),
        ("measure", ("glass",), "measure:glass", (measure, "--shader", "glass")),
        ("calibrate", ("glass", out, "2"), "calibrate:glass:2",
         (measure, "--shader", "glass", "--calibrate", out, "--runs", "2")),
    ):
        result, events = world.run(kind, world.tree, *args)
        assert events, result.stderr
        world.assert_service(result, events[-1], "--tests", key, "--", *command)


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
    for case in (check_rows, check_trace, check_tree_and_output, check_validate, check_named_work, check_shots, check_laneshots, check_selftest):
        case(world)
        print(f"  ok    Home starter {case.__name__}")
    check_batch_refuses_wrapper(world)
    print("  ok    Home batch refuses a supplied wrapper before launching")
