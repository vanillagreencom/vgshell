#!/usr/bin/env python3
# loads: scripts/nested-slot.sh -- the controls read the slot script beside them
"""Drive the production gate with private kernel readings and FIFO barriers.

No host load is generated or real slot taken. The copied wrapper keeps its
admission logic. Its children wait on explicit release messages from the test.
"""
from contextlib import contextmanager
import os
from pathlib import Path
import select
import shlex
import signal
import subprocess
import sys
import tempfile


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
                'if [[ $(readlink "/proc/self/fd/${!#}") == */slot-*.lock ]]; then\n'
                '  for reading in load uptime; do\n'
                '    if [[ -f $reading.at-slot ]]; then\n'
                '      mv -f "$reading.at-slot" "$reading" || exit "$?"\n'
                '    fi\n'
                '  done\n'
                'fi\n'
            )
            flock.chmod(0o755)

    def load(self, value, *, at_slot=False):
        self._replace_reading("load", value + " 0 0 1/1 1\n" if value else "", at_slot)

    def clock(self, seconds, *, at_slot=False):
        self._replace_reading("uptime", f"{seconds}.00 0.00\n", at_slot)

    def _replace_reading(self, name, value, at_slot):
        if at_slot:
            name += ".at-slot"
        new = self.root / (name + ".new")
        new.write_text(value)
        new.replace(self.root / name)

    def start(self, name, *options, full=False):
        fifo = self.root / (name + ".fifo")
        os.mkfifo(fifo)
        env = self.env | {"SLOT_TEST_FIFO": str(fifo), "NESTED_FULL_LOCK": str(int(full))}
        self.processes[name] = subprocess.Popen(
            ["/usr/bin/bash", str(self.wrapper), *options, "--", sys.executable, str(self.barrier)],
            cwd=self.root, env=env, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, start_new_session=True,
        )

    def expect(self, name, event):
        proc = self.processes[name]
        ready, _, _ = select.select([proc.stdout], [], [], 5)
        assert ready, f"{name} did not reach {event}"
        observed = proc.stdout.readline().decode().strip()
        if not observed and proc.poll() is not None:
            observed = proc.stderr.read().decode()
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

    def finish_cleanly(self):
        assert not list((self.root / "slots/queue").iterdir()), "ticket leaked"

    def close(self):
        for proc in self.processes.values():
            if proc.poll() is None:
                # Each live wrapper still owns its fixture process group.
                os.killpg(proc.pid, signal.SIGKILL)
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
            world.load("8.00", at_slot=True)
        world.start("run")
        if held:
            world.expect("run", "waiting")
            world.load("7.99")
            world.release("run")
        world.expect("run", "started")
        world.finish("run")
        world.finish_cleanly()


def exclusive_order(source=SOURCE):
    with fixture(source, width=2) as world:
        world.start("running")
        world.expect("running", "started")
        world.start("exclusive", "--exclusive")
        world.expect("exclusive", "waiting")
        world.start("later")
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
        world.expect("urgent", "started")
        world.finish("urgent")
        world.release("fault-during-exclusive")
        world.expect("fault-during-exclusive", "started")
        world.finish("fault-during-exclusive")
        world.finish_cleanly()


def predict():
    with fixture(width=3, track_slot=True) as world:
        # Train with the same gate and distinct tests. The second long
        # reading supersedes the first.
        for key, start, end in [
            ("long", 100, 130), ("long", 130, 155), ("medium", 155, 168),
            ("short", 168, 178), ("equal", 178, 199), ("near", 199, 219),
        ]:
            sample = key + str(start)
            world.clock(start)
            world.start(sample, "--tests", key)
            world.expect(sample, "started")
            world.clock(end)
            world.finish(sample)

        world.clock(220)
        world.start("long", "--tests", "long")
        world.expect("long", "started")
        world.start("medium", "--tests", "medium")
        world.expect("medium", "started")
        world.start("exclusive", "--exclusive")
        world.expect("exclusive", "waiting")
        world.clock(224)
        for key in ("unrecorded", "equal"):
            world.start(key, "--tests", key)
            world.expect(key, "waiting")
        # Near fits at the queue decision. The slot lock advances the clock
        # so the predicted end now equals long's, and it must wait.
        world.clock(225, at_slot=True)
        world.start("near", "--tests", "near")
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
        world.finish("long")
        world.release("exclusive")
        world.expect("exclusive", "started")
        world.finish("exclusive")
        for key in ("unrecorded", "equal", "near"):
            world.release(key)
            world.expect(key, "started")
            world.finish(key)
        world.finish_cleanly()


def width_and_item():
    with fixture(width=2) as world:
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

for case in (exclusive_order, owner_fault, predict, width_and_item):
    case()
    print("  ok    admission " + case.__name__)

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
mutant = replace_once(SOURCE, 'if [[ -n $first_exclusive && $record_kind != owner-fault ]]; then',
                      "if false; then")
try:
    exclusive_order(mutant)
except AssertionError as error:
    assert str(error) == "later: expected waiting, observed started", error
    print("  ok    control: first-come first-served without exclusivity fails admission")
else:
    raise AssertionError("first-come first-served without exclusivity passed admission")
