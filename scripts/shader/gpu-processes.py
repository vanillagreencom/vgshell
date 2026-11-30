#!/usr/bin/env python3
"""Own a shader run's GPU readings: the device it measures, the host trace
of foreign GPU load, and each scene's device-wide utilization and clocks.

`run DIRECTORY FENCE [OPTIONS] -- COMMAND ...` starts the fence as a child
and supplies the trace path to COMMAND. `window FILE START_MS END_MS` reads
only complete JSONL records in that inclusive epoch-ms interval. It prints
the mean load and a JSON array of foreign GPU peers on separate lines.
`device STEM` samples the device every 500 ms into STEM.gpu-samples until
its input closes, then writes the peak utilization to STEM.gpu-peak and the
clock record to STEM.gpu-clock and prints the mean utilization, each
`unmeasured` when unread.

The measured device is the GPU scripts/smoke/gpu-fence.sh leaves a scene
(D144): home's NVIDIA, its amdgpu hidden, or px13's one amdgpu. NVIDIA is
read through nvidia-smi; amdgpu through the DRM usage stats in each
client's fdinfo and the device's sysfs files.
"""
import json
import os
from pathlib import Path
import re
import signal
from statistics import median
import subprocess
import sys
import tempfile
import threading
import time

SYSFS = Path("/sys")
PROC = Path("/proc")
PCI_ADDRESS = re.compile(r"[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]")
# The clock record's state field: NVIDIA's P-state, or amdgpu's DPM
# performance level, which has no P-state.
STATES = {"nvidia": ("pstates", rb"P[0-9]+"), "amdgpu": ("dpm", rb"[a-z_]+")}


def epoch_ms():
    return time.time_ns() // 1_000_000


def measured_device(sysfs=SYSFS):
    """("nvidia", ADDRESS) where a device is bound to NVIDIA's driver, else
    ("amdgpu", ADDRESS) for the host's one amdgpu device. A host with
    neither, or with several amdgpu devices and no NVIDIA, raises OSError:
    no fence rule says which of them a scene draws on."""
    def bound(driver):
        try:
            return sorted(entry.name for entry in (sysfs / "bus/pci/drivers" / driver).iterdir()
                          if PCI_ADDRESS.fullmatch(entry.name))
        except FileNotFoundError:
            return []

    if nvidia := bound("nvidia"):
        return "nvidia", nvidia[0]
    amdgpu = bound("amdgpu")
    if len(amdgpu) != 1:
        raise OSError(f"device=unknown nvidia=0 amdgpu={len(amdgpu)}")
    return "amdgpu", amdgpu[0]


def cgroup(path):
    """Read the unified hierarchy. An exited or unreadable PID is not own."""
    try:
        for line in path.read_text().splitlines():
            if line.startswith("0::/"):
                return line[3:]
    except (OSError, UnicodeError):
        pass
    return None


def process_row(pid, load, command, own_cgroup, pid_cgroup):
    """[pid, load, own, command, unit]: own when the PID's cgroup is the
    run's or below it; unit is the nearest service or scope."""
    group = pid_cgroup(pid)
    prefix = own_cgroup.rstrip("/") + "/"
    own = group is not None and (group == own_cgroup or group.startswith(prefix))
    unit = next((part for part in reversed(group.split("/")) if part.endswith((".service", ".scope"))),
                "") if group is not None else ""
    return [pid, load, own, command, unit]


def load_record(epoch, rows):
    return {
        "epoch_ms": epoch,
        "foreign_pct": sum(load for _, load, own, _, _ in rows if not own),
        "own_pct": sum(load for _, load, own, _, _ in rows if own),
        "processes": rows,
    }


def blocks(lines, own_cgroup, pid_cgroup, clock=epoch_ms):
    """Split `nvidia-smi pmon -s u -d 1 -o DT` by timestamp or header.

    NVIDIA's Process Monitoring docs describe the SM column and "-" values.
    The VGS-2619 RTX 5090 probe also saw a blank command column.
    https://docs.nvidia.com/deploy/nvidia-smi/#process-monitoring
    """
    stamp = None
    rows = []
    for line in lines:
        if not line.endswith("\n"):
            raise ValueError("pmon=partial-line")
        line = line.strip()
        if not line:
            continue
        if line.startswith("#"):
            if stamp is not None:
                yield load_record(clock(), rows)
                stamp, rows = None, []
            continue
        fields = line.split(maxsplit=11)
        if (len(fields) < 11 or not re.fullmatch(r"[0-9]{8}", fields[0])
                or not re.fullmatch(r"[0-9]{2}:[0-9]{2}:[0-9]{2}", fields[1])):
            raise ValueError("pmon=unreadable-row")
        if stamp is not None and stamp != fields[:2]:
            yield load_record(clock(), rows)
            rows = []
        stamp = fields[:2]
        pid, sm = fields[3], fields[5]
        if pid == "-" and sm == "-":
            continue
        if not re.fullmatch(r"[0-9]+", pid) or not re.fullmatch(r"[0-9]{1,3}|-", sm):
            raise ValueError("pmon=unreadable-pid-or-sm")
        sm = 0 if sm == "-" else int(sm)
        if sm > 100:
            raise ValueError("pmon=sm-out-of-range")
        rows.append(process_row(int(pid), sm, fields[11] if len(fields) == 12 else "", own_cgroup, pid_cgroup))
    if stamp is not None:
        yield load_record(clock(), rows)


def clients(address, proc=PROC):
    """{client id: (pid, busy ns)} for each DRM client of the amdgpu device
    at ADDRESS, from the DRM usage stats each open file's fdinfo carries
    (https://docs.kernel.org/gpu/drm-usage-stats.html). A duplicated or
    shared file shows one `drm-client-id` in every holder; its time counts
    once, for the first PID read. Busy time is the gfx and compute engines,
    which run on the shader array. A process whose fdinfo the run's user
    cannot read, another user's or one that exited, is not counted."""
    found = {}
    for entry in sorted(proc.iterdir(), key=lambda path: path.name):
        if not entry.name.isdigit():
            continue
        try:
            infos = sorted((entry / "fdinfo").iterdir(), key=lambda path: path.name)
        except OSError:
            continue
        for info in infos:
            try:
                text = info.read_text()
            except (OSError, UnicodeError):
                continue
            fields = dict(line.split(":", 1) for line in text.splitlines() if ":" in line)
            if fields.get("drm-driver", "").strip() != "amdgpu" or fields.get("drm-pdev", "").strip() != address:
                continue
            client = fields.get("drm-client-id", "").strip()
            busy = 0
            for engine in ("drm-engine-gfx", "drm-engine-compute"):
                if engine in fields:
                    value = re.fullmatch(r"\s*([0-9]+) ns\s*", fields[engine])
                    if value is None:
                        raise ValueError(f"fdinfo=unreadable-engine pid={entry.name} key={engine}")
                    busy += int(value[1])
            if not client.isdigit():
                raise ValueError(f"fdinfo=unreadable-client pid={entry.name}")
            found.setdefault(int(client), (int(entry.name), busy))
    return found


def engine_rows(before, after, elapsed_ns, own_cgroup, pid_cgroup, command):
    """Each client PID's share of the interval its engines were busy, in
    whole percent rounded half up. A client first read after BEFORE opened
    within the interval, so all its time is the interval's. Engines run
    at once, so a sum past 100 reads 100."""
    busy = {}
    for client, (pid, total) in after.items():
        start = before[client][1] if client in before else 0
        busy[pid] = busy.get(pid, 0) + max(0, total - start)
    return [process_row(pid, min(100, (200 * ns + elapsed_ns) // (2 * elapsed_ns)), command(pid),
                        own_cgroup, pid_cgroup)
            for pid, ns in sorted(busy.items())]


def comm(pid):
    try:
        return (PROC / str(pid) / "comm").read_text().strip()
    except (OSError, UnicodeError):
        return ""


def capture(source, output, own_cgroup):
    with source:
        try:
            for block in blocks(source, own_cgroup, lambda pid: cgroup(Path(f"/proc/{pid}/cgroup"))):
                print(json.dumps(block), file=output, flush=True)
        except (OSError, ValueError) as error:
            print(f"shader-cost: gpu-processes=unavailable cause={error}", file=sys.stderr)


def capture_engines(address, output, own_cgroup, done):
    """One record a second, as pmon writes, until DONE is set."""
    try:
        before, start = clients(address), time.monotonic_ns()
        while not done.wait(1):
            after, now = clients(address), time.monotonic_ns()
            rows = engine_rows(before, after, now - start, own_cgroup,
                               lambda pid: cgroup(PROC / str(pid) / "cgroup"), comm)
            print(json.dumps(load_record(epoch_ms(), rows)), file=output, flush=True)
            before, start = after, now
    except (OSError, ValueError) as error:
        print(f"shader-cost: gpu-processes=unavailable cause={error}", file=sys.stderr)


def send(child, sig):
    # A pidfd binds the signal to the direct child that only this thread
    # waits on. Neither the fence nor pmon inherits the descriptor.
    if child.returncode is not None:
        return
    try:
        fd = os.pidfd_open(child.pid)
    except ProcessLookupError:
        return
    except OSError:
        # An unreaped direct child still reserves its PID.
        child.send_signal(sig)
        return
    try:
        signal.pidfd_send_signal(fd, sig)
    except ProcessLookupError:
        pass
    finally:
        os.close(fd)


def stop_sampler(sampler, reader):
    send(sampler, signal.SIGTERM)
    try:
        sampler.wait(timeout=1)
    except subprocess.TimeoutExpired:
        send(sampler, signal.SIGKILL)
        sampler.wait()
    if reader is not None:
        reader.join()
    else:
        sampler.stdout.close()


def start_trace(trace, own, sysfs):
    """Start the measured device's foreign-load trace; return its stop."""
    kind, address = measured_device(sysfs)
    if kind == "amdgpu":
        done = threading.Event()
        worker = threading.Thread(target=capture_engines, args=(address, trace, own, done))
        worker.start()
        return lambda: (done.set(), worker.join())
    sampler = subprocess.Popen(
        ["stdbuf", "-oL", "nvidia-smi", "pmon", "-s", "u", "-d", "1", "-o", "DT"],
        stdout=subprocess.PIPE, stdin=subprocess.DEVNULL, text=True, encoding="utf-8", errors="replace")
    try:
        worker = threading.Thread(target=capture, args=(sampler.stdout, trace, own))
        worker.start()
    except RuntimeError:
        stop_sampler(sampler, None)
        raise
    return lambda: stop_sampler(sampler, worker)


def run(directory, command, sysfs=SYSFS):
    """Keep the trace producer in the fence's outer cgroup and PID view."""
    stopped = None

    def request_stop(signum, _frame):
        nonlocal stopped
        if stopped is None:
            stopped = signum

    for signum in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(signum, request_stop)

    trace = stop_trace = None
    try:
        # The outer shell execs this driver, so /proc/self is still the run
        # owner. The fence changes the PID view but does not move cgroups.
        try:
            own = cgroup(Path("/proc/self/cgroup"))
            if own is None:
                raise OSError("own-cgroup-unreadable")
            directory.mkdir(parents=True, exist_ok=True)
            trace = tempfile.NamedTemporaryFile(
                mode="w", dir=directory, delete=False, suffix=".jsonl",
                prefix=f"gpu-processes-{epoch_ms()}-{os.getpid()}-")
            print(f"shader-cost: gpu-processes={trace.name}", flush=True)
            split = command.index("--") + 1
            command = [*command[:split], "env", f"VGS_SHADER_GPU_PROCESSES={trace.name}", *command[split:]]
            # A trace no sampler writes stays empty, so every window over
            # it reads unmeasured.
            stop_trace = start_trace(trace, own, sysfs)
        except (OSError, RuntimeError) as error:
            print(f"shader-cost: gpu-processes=unavailable cause={error}", file=sys.stderr)
        if stopped is not None:
            return 128 + stopped
        fence = subprocess.Popen(command)
        forwarded = False
        while True:
            if stopped is not None and not forwarded:
                forwarded = True
                send(fence, stopped)
                if stop_trace is not None:
                    stop_trace()
                    stop_trace = None
            try:
                status = fence.wait(timeout=0.1)
                return status if status >= 0 else 128 - status
            except subprocess.TimeoutExpired:
                continue
    finally:
        if stop_trace is not None:
            stop_trace()
        if trace is not None:
            trace.close()


def window(path, start, end):
    """Round half up using integer math; an absent reading is never zero."""
    total = count = 0
    peers = set()
    try:
        with path.open() as records:
            for line in records:
                if not line.endswith("\n"):
                    # The outside writer may be appending its next record.
                    break
                record = json.loads(line)
                epoch, load = record["epoch_ms"], record["foreign_pct"]
                if type(epoch) is not int or type(load) is not int or load < 0:
                    return "unmeasured", []
                if start <= epoch <= end:
                    total += load
                    count += 1
                    for pid, share, own, command, unit in record["processes"]:
                        if share > 0 and not own:
                            name = command or f"pid:{pid}"
                            peers.add(f"{name}@{unit}" if unit else name)
    except (OSError, ValueError, TypeError, KeyError):
        return "unmeasured", []
    return ((2 * total + count) // (2 * count), sorted(peers)) if count else ("unmeasured", [])


def dpm_current(path):
    """The current level's clock in a pp_dpm_* file, the line amdgpu marks
    with `*` (https://docs.kernel.org/gpu/amdgpu/thermal.html)."""
    for line in path.read_text().splitlines():
        if (match := re.fullmatch(r"[0-9]+: ([1-9][0-9]*)Mhz \*", line.strip())):
            return match[1]
    return "unread"


def amdgpu_sample(device):
    """One row in nvidia-smi's query order: utilization, shader clock,
    memory clock and the DPM performance level."""
    try:
        return ", ".join((
            (device / "gpu_busy_percent").read_text().strip(),
            dpm_current(device / "pp_dpm_sclk"), dpm_current(device / "pp_dpm_mclk"),
            (device / "power_dpm_force_performance_level").read_text().strip())) + "\n"
    except (OSError, UnicodeError):
        return "unread\n"


def sample_amdgpu(samples, device, control):
    """Write a row at once and every 500 ms until CONTROL closes."""
    done = threading.Event()

    def sample():
        while True:
            samples.write(amdgpu_sample(device).encode())
            samples.flush()
            if done.wait(0.5):
                return

    worker = threading.Thread(target=sample)
    worker.start()
    try:
        control.read()
    finally:
        done.set()
        worker.join()
    return True


def sample_nvidia(samples, control):
    """Run nvidia-smi's 500 ms query loop until CONTROL closes; true when
    it ran until stopped."""
    # NVIDIA's query loop reports device-wide utilization, not layer cost:
    # https://docs.nvidia.com/deploy/nvidia-smi/ (Selective Query Options).
    sampler = subprocess.Popen(
        ["stdbuf", "-oL", "nvidia-smi", "--query-gpu=utilization.gpu,clocks.sm,clocks.mem,pstate",
         "--format=csv,noheader,nounits", "-lms", "500"],
        stdin=subprocess.DEVNULL, stdout=samples)
    try:
        fd = os.pidfd_open(sampler.pid)
    except OSError:
        # This process is the only waiter; the unreaped child still owns
        # its pid even if pidfd acquisition fails.
        sampler.kill()
        sampler.wait()
        raise
    try:
        try:
            control.read()
        finally:
            try:
                signal.pidfd_send_signal(fd, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                status = sampler.wait(timeout=1)
            except subprocess.TimeoutExpired:
                try:
                    signal.pidfd_send_signal(fd, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                sampler.wait()
                status = None
    finally:
        os.close(fd)
    return status in (0, -signal.SIGTERM)


def summary(raw, kind):
    """(mean, peak, clock record) of the sample rows; a field any row
    leaves unread is `unmeasured`, never zero."""
    mean = peak = clock = "unmeasured"
    rows = [line.split(b",", 1) for line in raw.splitlines()]
    utilization = [row[0].strip() for row in rows]
    if utilization and all(re.fullmatch(rb"[0-9]{1,3}", value) and int(value) <= 100
                           for value in utilization):
        values = list(map(int, utilization))
        count = len(values)
        # Add half before truncating, without floating-point ties.
        mean = (2 * sum(values) + count) // (2 * count)
        peak = max(values)
    key, state = STATES[kind]
    clocks = [match.groups() for row in rows if len(row) == 2 and
              (match := re.fullmatch(rb"\s*([1-9][0-9]*)\s*,\s*([1-9][0-9]*)\s*,\s*(" + state + rb")\s*", row[1]))]
    if clocks:
        core, memory, states = zip(*clocks)
        core, memory = list(map(int, core)), list(map(int, memory))
        seen = b",".join(sorted(set(states))).decode("ascii")
        clock = (f"clock_sm={min(core)}/{median(core):g}/{max(core)} "
                 f"clock_mem={min(memory)}/{max(memory)} {key}={seen} clock_samples={len(clocks)}")
    return mean, peak, clock


def device(stem, control, sysfs=SYSFS):
    """Sample the measured device for one scene until CONTROL closes."""
    raw = Path(f"{stem}.gpu-samples")
    mean = peak = clock = "unmeasured"
    try:
        kind, address = measured_device(sysfs)
        with raw.open("wb") as samples:
            if kind == "amdgpu":
                stopped = sample_amdgpu(samples, sysfs / "bus/pci/drivers/amdgpu" / address, control)
            else:
                stopped = sample_nvidia(samples, control)
        if stopped:
            mean, peak, clock = summary(raw.read_bytes(), kind)
    except OSError as error:
        print(error, file=sys.stderr)
        # Keep the control pipe open until the caller closes its end.
        control.read()
    Path(f"{stem}.gpu-peak").write_text(f"{peak}\n")
    Path(f"{stem}.gpu-clock").write_text(f"{clock}\n")
    print(mean)


if __name__ == "__main__":
    verb, path, *args = sys.argv[1:]
    if verb == "run":
        sys.exit(run(Path(path), args))
    if verb == "window":
        mean, peers = window(Path(path), *map(int, args))
        print(mean)
        print(json.dumps(peers, separators=(",", ":")))
    elif verb == "device":
        device(path, sys.stdin.buffer)
    else:
        sys.exit(f"gpu-processes: refused verb={verb}")
