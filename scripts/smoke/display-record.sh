# Sourced by scripts/sandbox-shots.sh, scripts/smoke/harness.sh and
# scripts/test-smoke-display-record.sh; defines display_record_program, the
# display recorder the harness runs. The program opens with
# scripts/smoke/socket_ends.py, the reader the shell stop shares with
# scripts/smoke/leaks.sh.
set -euo pipefail

# The harness runs this program as one of its owned process groups. Linux
# notifications wake readers of owned original logs. It never writes
# producer logs. The record limit is a storage policy, not a measured budget.
display_record_program() {
  cat -- "${BASH_SOURCE[0]%/*}/socket_ends.py"
  cat <<'PY'
import collections
import array
import contextlib
import ctypes
import fcntl
import json
import math
import os
import pathlib
import re
import resource
import selectors
import select
import signal
import shutil
import socket
import stat
import struct
import subprocess
import sys
import termios
import time

CAP_EVENTS = 65536
CAP_BYTES = 67108864
CAP_LINE = 1048576
CAP_STREAMS = 128
# A cleanup helper's parent SIGKILLs it this many seconds after the
# operation's own deadline, so the helper's escalation and finally run first.
REAP_MARGIN = 1
OPERATION_COMMANDS = {"anr-cleanup", "row-acquire", "row-release", "row-verify-bus", "row-stop-shells", "row-close-added", "stop-process", "stop-shell-owner", "close-reporter", "native-acquire", "native-close"}
PREFIX = b"VGS_DISPLAY_EVENT "
IN_MODIFY = 0x00000002
IN_ATTRIB = 0x00000004
IN_CLOSE_WRITE = 0x00000008
IN_MOVED_TO = 0x00000080
IN_CREATE = 0x00000100
IN_MOVE_SELF = 0x00000800
IN_DELETE_SELF = 0x00000400
IN_UNMOUNT = 0x00002000
IN_Q_OVERFLOW = 0x00004000
IN_IGNORED = 0x00008000
# Public Linux inotify API, verified against the Linux man-pages project:
# https://man7.org/linux/man-pages/man7/inotify.7.html
# Events coalesce and identify neither the writer nor its clock. Watches
# only wake an offset reader; they are never write counts or PID evidence.
LIBC = ctypes.CDLL(None, use_errno=True)
LIBC.inotify_init1.argtypes = [ctypes.c_int]
LIBC.inotify_add_watch.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32]
LIBC.inotify_rm_watch.argtypes = [ctypes.c_int, ctypes.c_int]

def checked(value):
    if value < 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error))
    return value

def wait_scan_receipt(directory, pid, bound_ms):
    # The caller owns the empty directory and pid. The watcher uses the
    # same inotify delivery as the recorder, with the shell's pidfd and
    # the caller's pipe lifetime keeping the wait inside this request.
    deadline = time.monotonic() + int(bound_ms) / 1000
    ready = pathlib.Path(directory) / "ready"
    with contextlib.ExitStack() as stack, selectors.DefaultSelector() as selector:
        notify = checked(LIBC.inotify_init1(os.O_CLOEXEC | os.O_NONBLOCK))
        stack.callback(os.close, notify)
        # Qt can link an unnamed temporary file into a fresh destination
        # or rename a named temporary file. The event only wakes the
        # reader, which opens the completed ready path below.
        # https://github.com/qt/qtbase/blob/v6.12.1/src/corelib/io/qtemporaryfile.cpp
        checked(LIBC.inotify_add_watch(notify, os.fsencode(directory), IN_CREATE | IN_MOVED_TO))
        owner = os.pidfd_open(int(pid))
        stack.callback(os.close, owner)
        selector.register(notify, selectors.EVENT_READ, "ready")
        selector.register(owner, selectors.EVENT_READ, "shell-exited")
        selector.register(sys.stdin, selectors.EVENT_READ, "caller-ended")
        print("armed", flush=True)
        while True:
            events = {key.data for key, _ in selector.select(max(0, deadline - time.monotonic()))}
            if not events or time.monotonic() >= deadline:
                raise ValueError("completion-deadline")
            if "caller-ended" in events:
                return
            if "shell-exited" in events:
                raise ValueError("shell-exited")
            os.read(notify, 65536)
            try:
                record = json.loads(ready.read_bytes())
            except FileNotFoundError:
                continue
            if (record["token"] != ready.parent.name or str(record["pid"]) != pid
                    or any(type(record[key]) is not int for key in ("generation", "revision", "completedMs"))
                    or not isinstance(record["error"], str)):
                raise ValueError("completion-unbound")
            print("ready", record["token"], pid, record["generation"], record["revision"],
                  record["completedMs"], time.time_ns() // 1000, json.dumps(record["error"]), flush=True)
            return

def finite_number(value):
    return type(value) in (int, float) and (type(value) is int or math.isfinite(value))

def probe_float(text):
    value = float(text)
    if not math.isfinite(value):
        raise ValueError("non-finite Probe number")
    return value

def probe_constant(text):
    raise ValueError("non-JSON Probe constant: " + text)

def process_completion(value):
    return (isinstance(value, dict) and type(value.get("code")) is int
            and type(value.get("status")) is int)

def process_binding(pid):
    # Identity snapshots, never event history. Linux starttime is field22
    # in boot-relative ticks; stdout is fd1. Read around the descriptor
    # snapshot to refuse a changed process. These are not helper identities.
    # https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html
    # https://man7.org/linux/man-pages/man5/proc_pid_fd.5.html
    if not re.fullmatch(r"[1-9][0-9]*", pid):
        raise ValueError("owner-pid-invalid")
    path = pathlib.Path("/proc") / pid
    try:
        before = (path / "stat").read_text().rsplit(")", 1)[1].split()
        if before[0] in ("Z", "X", "x"):
            return dict(status="ended", startTicks=before[19])
        stdout = (path / "fd/1").stat()
        after = (path / "stat").read_text().rsplit(")", 1)[1].split()
        if before[19] != after[19]:
            return dict(status="changed")
        return dict(status="live", startTicks=after[19], stdout=[stdout.st_dev, stdout.st_ino])
    except FileNotFoundError:
        return dict(status="gone") if not path.exists() else dict(status="unavailable", error="identity-component-missing")
    except (OSError, IndexError, ValueError) as error:
        return dict(status="unavailable", error=str(error))

def descriptor_flags(pid, number):
    info = (pathlib.Path("/proc") / str(pid) / "fdinfo" / str(number)).read_text()
    fields = dict(line.split(":", 1) for line in info.splitlines() if ":" in line)
    return int(fields.get("flags", ""), 8)

# The executables shell_answers in scripts/smoke/harness.sh accepts as the
# shell; Nix's .quickshell-wrapped exceeds comm's 15 bytes, so the stop
# reads /proc/<pid>/exe, not comm.
SHELL_EXECUTABLES = {"qs", "quickshell", ".quickshell-wrapped"}

def executable_name(pid):
    # None for a process that has ended: a zombie's exe link is gone.
    try:
        return os.path.basename(os.readlink(f"/proc/{pid}/exe"))
    except FileNotFoundError:
        return None

def socket_inodes(pid, handle, deadline):
    # The socket inodes in PID's descriptor table, which the stat of a
    # /proc/<pid>/fd link gives, or None when the process HANDLE, its held
    # pidfd, holds has ended by the end of the read, so the table read is
    # that generation's. https://man7.org/linux/man-pages/man5/proc_pid_fd.5.html
    found = set()
    try:
        entries = list((pathlib.Path("/proc") / str(pid) / "fd").iterdir())
    except FileNotFoundError:
        return None
    for entry in entries:
        if time.monotonic() >= deadline:
            raise ValueError("row-shell-ends-deadline:" + str(pid))
        try:
            value = entry.stat()
        except FileNotFoundError:
            continue
        if stat.S_ISSOCK(value.st_mode):
            found.add(value.st_ino)
    return None if select.select([handle], [], [], 0)[0] else found

def survivor_description(pid, holds):
    # The fields that tell apart where a holder was forked: a pre-exec fork
    # of qs keeps qs's session and process group and threads=1, while
    # QProcess::startDetached's child has its own session after setsid and
    # /dev/null as fd 0; the state, wait channel and signal masks show where
    # it is stuck. https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html
    # https://man7.org/linux/man-pages/man5/proc_pid_status.5.html
    proc = pathlib.Path("/proc") / str(pid)
    def read(path, text=True):
        try:
            return path.read_text().strip() if text else path.read_bytes()
        except OSError as error:
            return "unreadable:" + type(error).__name__
    words = [f"survivor pid={pid}", "holds=" + ",".join(str(inode) for inode in sorted(holds))]
    state = read(proc / "stat").rsplit(")", 1)[-1].split()
    if len(state) > 19:
        words.append(f"ppid={state[1]} pgrp={state[2]} sid={state[3]} threads={state[17]} start={state[19]} state={state[0]}")
    else:
        words.append("stat=unreadable")
    words.append("wchan=" + (read(proc / "wchan") or "0"))
    status = dict(line.split(":", 1) for line in read(proc / "status").splitlines() if ":" in line)
    for field in ("SigBlk", "SigPnd", "ShdPnd", "CoreDumping"):
        words.append(field.lower() + "=" + status.get(field, "unread").strip())
    try:
        words.append("fd0=" + os.readlink(proc / "fd/0"))
    except FileNotFoundError:
        words.append("fd0=closed")
    except OSError as error:
        words.append("fd0=unreadable:" + type(error).__name__)
    argv = read(proc / "cmdline", text=False)
    if isinstance(argv, bytes):
        argv = argv.rstrip(b"\0").replace(b"\0", b" ").decode(errors="replace")
    words.append("argv=[" + argv[:300] + "]")
    return " ".join(words)

def holder_exiting(pid):
    # Whether PID's one thread is already in the kernel's exit: PF_EXITING
    # (0x4, include/linux/sched.h) in the flags field, which do_exit sets
    # before it drops the mm and closes descriptors and never clears, with
    # num_threads 1. A leader that exited while another thread runs keeps
    # its descriptors through that thread and reads False, as does an
    # unreadable stat. https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html
    try:
        fields = (pathlib.Path("/proc") / str(pid) / "stat").read_text().rsplit(")", 1)[1].split()
        return int(fields[6]) & 0x4 != 0 and fields[17] == "1"
    except (OSError, IndexError, ValueError):
        return False

@contextlib.contextmanager
def socket_name(path):
    # sun_path holds 108 bytes (unix(7)), and the record directory under a
    # long checkout path exceeds it. The directory's /proc/self/fd link names
    # the same directory in a few bytes (proc_pid_fd(5)).
    path = pathlib.Path(path)
    directory = os.open(path.parent, os.O_PATH | os.O_DIRECTORY | os.O_CLOEXEC)
    try:
        yield f"/proc/self/fd/{directory}/{path.name}"
    finally:
        os.close(directory)

class OperationFailure(RuntimeError):
    pass

def request(path, command, *args):
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as client:
        with socket_name(path) as name:
            client.connect(name)
        client.sendall(json.dumps([command, *args]).encode())
        reply = json.loads(client.recv(CAP_LINE))
        if not reply["ok"]:
            if reply.get("operation"):
                raise OperationFailure(reply["error"])
            raise RuntimeError(reply["error"])
        return reply.get("value", "ok")

def read_record(path):
    # A killed writer can leave no terminal or an incomplete final JSON
    # line. Retention and downstream readers must never promote either.
    try:
        with open(path, "rb") as file:
            data = file.read(CAP_BYTES + CAP_LINE + 1)
        if len(data) > CAP_BYTES + CAP_LINE:
            return dict(localRecord="incomplete", problems=["record:overflow"])
        if not data.endswith(b"\n"):
            return dict(localRecord="incomplete", problems=["record:partial-final-record"])
        events = [json.loads(line) for line in data.splitlines()]
        if not events or events[-1].get("kind") != "terminal":
            return dict(localRecord="incomplete", problems=["record:terminal-missing"])
        return events[-1]["data"]
    except (OSError, ValueError, KeyError, TypeError) as error:
        return dict(localRecord="incomplete", problems=["record:unreadable"], error=str(error))

def retain_record(directory, sandbox, runtime, home):
    destination = pathlib.Path(directory)
    roots = ((pathlib.Path(sandbox), "logs/sandbox", "*.log"),
             (pathlib.Path(runtime) / "hypr", "logs/hypr", "*"),
             (pathlib.Path(runtime) / "quickshell", "logs/quickshell", "*"),
             (pathlib.Path(home) / ".config", "configuration", "*"),
             (pathlib.Path(home) / ".local/state/vgshell/hypr", "layer", "*"),
             (pathlib.Path(home) / ".local/state/vgshell/display-trials", "display-trials", "*"))
    problems = []
    for root, target, pattern in roots:
        for path in root.rglob(pattern):
            # Runtime directories also contain sockets and symlinks to the
            # same log. Copy owned regular files only, after producers end.
            if path.is_symlink() or not path.is_file():
                continue
            output = destination / target / path.relative_to(root)
            try:
                output.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, output)
            except OSError as error:
                problems.append(dict(path=str(path), error=str(error)))
    (destination / "retention.json").write_text(json.dumps(dict(
        state="incomplete" if problems else "complete", problems=problems)) + "\n")

def complete_record(directory, finalizer_errors):
    root = pathlib.Path(directory)
    summary = read_record(root / "events.jsonl")
    problems = list(summary.get("problems", []))
    if finalizer_errors != "0":
        problems.append("finalizer:failed")
    if (root / "request-failed").exists():
        problems.append("control:client-request-failed")
    try:
        retention = json.loads((root / "retention.json").read_text())
        if retention["state"] != "complete":
            problems.append("retention:incomplete")
    except (OSError, ValueError, KeyError, TypeError):
        problems.append("retention:unavailable")
    summary["problems"] = problems
    if problems:
        summary["localRecord"] = "incomplete"
    (root / "completeness.json").write_text(json.dumps(summary) + "\n")
    (root / "finalization.json").write_text(json.dumps(dict(
        state="failed" if finalizer_errors != "0" else "finished", errors=finalizer_errors)) + "\n")

class Record:
    def __init__(self, directory, outcome_authority=None):
        self.directory = pathlib.Path(directory)
        self.output = (self.directory / "events.jsonl").open("xb", buffering=0)
        self.selector = selectors.DefaultSelector()
        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        with socket_name(self.directory / "control") as name:
            self.server.bind(name)
        self.server.listen()
        self.selector.register(self.server, selectors.EVENT_READ, ("control", None))
        self.sequences = collections.Counter()
        self.receipts = 0
        self.bytes = 0
        self.events = 0
        self.problems = set()
        self.streams = {}
        self.next_stream = 0
        self.log_watches = {}
        self.log_history = {}
        self.registrations = {}
        self.launches = []
        self.owner_contexts = {}
        self.shell_owners = {}
        self.layer_stops = {}
        self.layer_signature = None
        self.nested_wayland = None
        self.layer_bound = None
        self.next_context = 0
        self.scope = None
        self.display_registration = None
        self.read_bytes = collections.Counter()
        self.notify_fd = None
        try:
            self.notify_fd = checked(LIBC.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC))
            self.selector.register(self.notify_fd, selectors.EVENT_READ, ("notify", None))
        except OSError as error:
            self.problems.add("notification:unavailable:" + str(error))
        self.probe_states = {}
        self.probe_sequences = {}
        self.shell_pids = {}
        self.observations = set()
        self.fact_counts = collections.Counter()
        self.request_counts = collections.Counter()
        self.monitor_counts = collections.Counter()
        self.bound = False
        self.configure_seen = False
        self.stopping = False
        self.closed = False
        self.stop_reason = "interrupted"
        self.outcome_authority = outcome_authority
        self.input_span = None
        self.anr_root = None
        self.anr_runtime = None
        self.anr_compositor = None
        self.anr_rows = []
        self.anr_incidents = []
        self.anr_handles = {}
        self.row_handles = {}
        self.native_handles = {}
        self.next_native = 0
        self.anr_bytes = 0
        self.emit("recorder", "arm", {
            "schema": "vgs.display-record.v1", "run": self.directory.name,
            "capacityEvents": CAP_EVENTS, "capacityBytes": CAP_BYTES,
            "capacityLineBytes": CAP_LINE, "capacityStreams": CAP_STREAMS,
            "terminalReserve": "one terminal outside ordinary event/byte caps; bounded by CAP_LINE reader allowance",
            "probeLimits": {"eventsIncludingTerminal": 4096, "aggregateJsonUtf16Chars": 16777216, "terminalReserveJsonChars": 4096},
            "clocks": {"receiptRealtimeNs": "time.time_ns CLOCK_REALTIME",
                       "receiptMonotonicNs": "time.monotonic_ns CLOCK_MONOTONIC",
                       "probeRealtimeMs": "Date.now from Probe; wall clock can change",
                       "wayland": "raw libwayland diagnostic timestamp; consulted formatter uses wrapping realtime microseconds; no conversion or clock calibration"},
            "order": "receipt sequence orders reader delivery only; sourceSequence preserves each input stream; no cross-stream causal order",
            "limits": "socket2 has no producer timestamp, replay, arm acknowledgement or terminal marker; upstream loss is unobservable; inotify coalesces and has no writer PID or write timestamp; independent writers and seek/overwrite history cannot be proved absent; notification and buffering delay receipt; collection consumes CPU and disk bandwidth",
            "logHistory": "single acquired original regular-log writer inherited by actual launch; byte offsets preserve local order; reuse requires prior local owner end and new empty acquisition; unexpected truncate, replacement or notification overflow make history incomplete; close-write is context only; ordinary readers do not end observation",
            "diagnosticBinding": "owned nested launch original regular log with WAYLAND_DEBUG=client; diagnostic text has no connection identity; inherited child diagnostic output is not independently attributed",
            "validity": "collector terminal describes local receipt only; completeness.json also requires successful finalization and retention",
            "helperLaunchIdentity": "unresolved separate input"})
        with (self.directory / "ready").open("w") as ready:
            ready.write("ready\n")

    def emit(self, source, kind, data, terminal=False):
        self.sequences[source] += 1
        self.receipts += 1
        event = dict(receiptSequence=self.receipts, source=source,
                     sourceSequence=self.sequences[source], kind=kind,
                     receiptRealtimeNs=time.time_ns(), receiptMonotonicNs=time.monotonic_ns(), data=data)
        if self.input_span is not None and source == self.input_span["source"]:
            event["inputFileBytes"] = self.input_span
        text = (json.dumps(event, separators=(",", ":")) + "\n").encode()
        if terminal and len(text) > CAP_LINE:
            # A terminal has a finite reserved allowance. Lost summary
            # detail cannot become a complete record.
            event["data"] = dict(localRecord="incomplete", problems=["terminal:overflow"],
                                 observationCost=data.get("observationCost"),
                                 detail="terminal summary exceeded reserved line capacity")
            text = (json.dumps(event, separators=(",", ":")) + "\n").encode()
        if not terminal and (self.events >= CAP_EVENTS or self.bytes + len(text) > CAP_BYTES):
            self.problems.add("overflow")
            return
        self.output.write(text)
        self.bytes += len(text)
        self.events += 1

    def subscribe(self, source, path):
        if len(self.streams) >= CAP_STREAMS:
            raise ValueError("capacity-streams")
        sock = socket.socket(socket.AF_UNIX)
        try:
            sock.connect(path)
        except OSError as error:
            sock.close()
            self.problems.add(source + ":missing")
            self.emit(source, "missing", {"path": path, "error": str(error)})
            return
        sock.setblocking(False)
        self.streams[sock] = dict(source=source, buffer=b"", kind="ipc", log=None, clipped=False, ended=False)
        self.selector.register(sock, selectors.EVENT_READ, ("stream", sock))
        self.emit(source, "connected", {"socket": path, "subscriptionAcknowledgement": "unavailable"})

    def watch_log(self, kind, path, acquired):
        if self.notify_fd is None:
            raise ValueError("notification-unavailable")
        if len(self.streams) >= CAP_STREAMS:
            raise ValueError("capacity-streams")
        if self.next_stream >= CAP_EVENTS:
            raise ValueError("capacity-registrations")
        if not re.fullmatch(r"/proc/[0-9]+/fd/[0-9]+", acquired):
            raise ValueError("log-acquisition-unbound")
        fd = os.open(acquired, os.O_RDONLY | os.O_CLOEXEC)
        try:
            info = os.fstat(fd)
            named = os.stat(path, follow_symlinks=False)
            identity = (info.st_dev, info.st_ino)
            reused = identity in self.log_history
            if not stat.S_ISREG(info.st_mode) or identity != (named.st_dev, named.st_ino):
                raise ValueError("log-identity-ambiguous")
            if identity in self.log_history and not self.log_history[identity]:
                raise ValueError("log-inode-overlap-or-unproved-reuse")
            if info.st_size != 0:
                raise ValueError("log-initial-history-missing")
            wd = checked(LIBC.inotify_add_watch(self.notify_fd, os.fsencode("/proc/self/fd/" + str(fd)),
                         IN_MODIFY | IN_ATTRIB | IN_CLOSE_WRITE | IN_MOVE_SELF | IN_DELETE_SELF))
            if wd in self.log_watches:
                raise ValueError("log-watch-ambiguous")
            self.next_stream += 1
            source = kind + ":log-" + str(self.next_stream)
            registration = dict(key=source, state="pending", fd=fd, kind=kind,
                                path=path, identity=identity, launch=None, required=False)
            self.registrations[source] = registration
            self.streams[fd] = dict(source=source, kind=kind, buffer=b"", clipped=False, ended=False,
                                    path=path, identity=identity, wd=wd, offset=0, valid=True,
                                    registration=registration, log=None)
            self.log_watches[wd] = fd
            self.log_history[identity] = False
            self.emit("harness", "log-binding", dict(source=source, path=path, acquiredWriter=acquired,
                      device=info.st_dev, inode=info.st_ino, offset=0, generation=self.next_stream,
                      reuseBoundary="prior-local-owner-end" if reused else "new-empty-acquisition"))
            return source
        except BaseException:
            os.close(fd)
            raise

    def launched(self, kind, key, pid, path):
        if len(self.launches) >= CAP_EVENTS:
            raise ValueError("capacity-launches")
        registration = None
        tag = "expected-refused"
        if key != "refused":
            registration = self.registrations.get(key)
            if registration is None or registration["state"] != "pending":
                raise ValueError("launch-registration-missing-or-used")
            if registration["kind"] != kind or registration["path"] != path:
                raise ValueError("launch-registration-mismatch")
            tag = "registered"
        else:
            self.problems.add("launch:expected-registration-refused")
        launch = dict(key="launch-" + str(len(self.launches) + 1), tag=tag,
                      pid=pid, kind=kind, registration=key if registration else None,
                      path=path, identity=process_binding(pid), ended=False)
        self.launches.append(launch)
        if registration is not None:
            registration["state"] = "bound"
            registration["launch"] = launch
        self.emit("harness", "actual-launch", launch)

    def resolve_owner(self, pid):
        snapshot = process_binding(pid)
        candidates = [launch for launch in self.launches if launch["pid"] == pid
                      and launch["kind"] == "probe" and not launch["ended"]]
        matched = []
        for launch in candidates:
            original = launch["identity"]
            if snapshot["status"] == "gone":
                matched.append(launch)
            elif snapshot["status"] in ("live", "ended") and original.get("startTicks") == snapshot.get("startTicks"):
                if launch["tag"] == "expected-refused" or snapshot["status"] == "ended":
                    matched.append(launch)
                elif tuple(snapshot["stdout"]) == self.registrations[launch["registration"]]["identity"]:
                    matched.append(launch)
        if len(matched) > 1:
            raise ValueError("owner-generation-ambiguous")
        if matched:
            launch = matched[0]
            return dict(tag=launch["tag"], pid=pid, launch=launch["key"],
                        registration=launch["registration"], snapshot=snapshot)
        if candidates and (snapshot["status"] in ("unavailable", "changed") or
                           any("startTicks" not in launch["identity"] for launch in candidates)):
            self.problems.add("owner:expected-binding-unavailable")
            return dict(tag="expected-unverified", pid=pid, snapshot=snapshot)
        return dict(tag="unobserved-adoption", pid=pid, snapshot=snapshot,
                    reason="no issued Probe registration proves this current runner; snapshots are context only")

    def owner_context(self, pid):
        if self.next_context >= CAP_EVENTS:
            raise ValueError("capacity-owner-contexts")
        context = self.resolve_owner(pid)
        self.next_context += 1
        key = "owner-" + str(self.next_context)
        self.owner_contexts[key] = context
        self.emit("harness", "owner-context", dict(key=key, **context))
        return key

    def end_owner(self, key, pid):
        context = self.owner_contexts.get(key)
        if context is None:
            raise ValueError("owner-context-missing-or-ended")
        if context["pid"] != pid:
            raise ValueError("owner-end-wrong-pid")
        if "stopShell" in context:
            self.shell_owners[context["stopShell"]]["stop"] = key
            context["layerStop"] = self.layers_report(self.layers_query(), context["stopShell"])
            context["layerStop"].update(stop=key, instance=context["stopInstance"])
            context["layerStop"].pop("raw", None)
            context["layerStop"]["layers"] = [l for l in context["layerStop"]["layers"] if str(l["pid"]) == context["stopShell"]]
            for layer in context["layerStop"]["layers"]:
                if len(self.layer_stops) < CAP_EVENTS:
                    self.layer_stops[layer["address"]] = dict(layer, stop=key, instance=context["stopInstance"])
                else:
                    self.problems.add("layers:capacity")
            context["layerStop"]["stillListed"] = (any(str(l["pid"]) == context["stopShell"] for l in context["layerStop"]["layers"])
                                                    if context["layerStop"]["status"] == "read" else "unreadable")
        if context["tag"] == "registered":
            registration = self.registrations[context["registration"]]
            launch = registration["launch"]
            if registration["state"] != "bound" or launch["key"] != context["launch"] or launch["pid"] != pid:
                raise ValueError("owner-end-wrong-generation")
            after = process_binding(pid)
            if after["status"] not in ("gone", "ended"):
                raise ValueError("owner-end-not-ended-or-unavailable")
            if after["status"] == "ended" and after.get("startTicks") != context["snapshot"].get("startTicks"):
                raise ValueError("owner-end-generation-changed")
            fd = registration["fd"]
            self.read_file(fd)
            registration["state"] = "local-ended"
            launch["ended"] = True
            self.emit(registration["key"], "local-owner-end", dict(namespaceRunner=pid,
                      launch=launch["key"], registration=registration["key"],
                      action="stop_shell instance-lock wait and runner wait/reap",
                      limit="local observation end; not proof that every inherited writer exited",
                      layerStop=context.get("layerStop", {"status": "unobserved"}),
                      offset=self.streams[fd]["offset"]))
            if not registration["required"]:
                self.retire_log(fd, "local-owner-end")
        elif context["tag"] == "unobserved-adoption":
            self.emit("harness", "unobserved-adoption-end", context)
        elif context["tag"] in ("expected-refused", "expected-unverified"):
            self.problems.add("owner:expected-observation-unavailable")
            self.emit("harness", "expected-observation-unavailable", context)
            if context["tag"] == "expected-refused":
                for launch in self.launches:
                    if launch["key"] == context["launch"]:
                        launch["ended"] = True
        else:
            raise ValueError("owner-context-invalid-state")
        del self.owner_contexts[key]

    def layers_query(self):
        # Advisory native query by this observer. Its serial wait and child
        # cost are outside terminal observationCost's collector-only claim.
        if self.layer_signature is None or self.layer_bound is None:
            return "unreadable:unbound-compositor"
        try:
            result = subprocess.run(["hyprctl", "-i", self.layer_signature, "-j", "layers"],
                env={k: os.environ[k] for k in ("PATH", "XDG_RUNTIME_DIR") if k in os.environ},
                capture_output=True, timeout=self.layer_bound, check=False)
            return result.stdout.decode() if result.returncode == 0 else "unreadable:hyprctl-exit=" + str(result.returncode)
        except (OSError, ValueError, TypeError, subprocess.TimeoutExpired) as error:
            return "unreadable:" + str(error)

    def anr_clients(self, bound):
        if bound <= 0:
            raise ValueError("anr-clients-deadline")
        result = subprocess.run(["hyprctl", "-i", self.layer_signature, "-j", "clients"],
            env={k: os.environ[k] for k in ("PATH", "XDG_RUNTIME_DIR") if k in os.environ},
            capture_output=True, timeout=min(bound, self.anr_bound), check=False)
        if result.returncode:
            raise ValueError("anr-clients-exit=" + str(result.returncode))
        clients = json.loads(result.stdout)
        if not isinstance(clients, list) or any(not isinstance(c, dict)
                or any(not isinstance(c.get(key), str) for key in ("address", "class", "title"))
                or type(c.get("pid")) is not int for c in clients):
            raise ValueError("anr-clients-shape")
        return clients

    def anr_span(self, path):
        # Freeze the receipt-centered span now, before later rows append.
        # These are byte offsets and receipt times, not missed-ping times.
        report = dict(path=str(path), status="unavailable")
        data = b""
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
            with os.fdopen(fd, "rb") as stream:
                actual = pathlib.Path("/proc/self/fd/" + str(fd)).resolve()
                if not any(actual.is_relative_to(root) for root in self.anr_sources):
                    raise ValueError("span-outside-owned-root")
                info = os.fstat(stream.fileno())
                if not stat.S_ISREG(info.st_mode):
                    raise ValueError("not-regular")
                length = min(info.st_size, CAP_LINE, max(0, CAP_BYTES - self.anr_bytes))
                start = max(0, info.st_size - length)
                stream.seek(start)
                data = stream.read(length)
                self.anr_bytes += len(data)
                report.update(status="captured" if data else "empty-or-capacity", start=start,
                              end=start + len(data), sourceBytes=info.st_size,
                              clipped=start > 0, device=info.st_dev, inode=info.st_ino)
        except (OSError, ValueError) as error:
            report["error"] = str(error)
        return report, data

    def anr_owned_handle(self, pid):
        if pid == self.anr_compositor["pid"]:
            raise ValueError("dialog-is-compositor")
        fd = os.pidfd_open(pid)
        try:
            # clients names the dialog PID but exposes no launch owner.
            # Hyprutils 0.14.3 runAsync double-forks; ancestry is lost.
            # AsyncDialogBox holds the read end of this dialog's stdout
            # pipe. Compare both endpoints in the bound generations;
            # pidfd signalling cannot target a subsequently reused PID.
            # https://github.com/hyprwm/hyprutils/blob/v0.14.3/src/os/Process.cpp
            # https://github.com/hyprwm/Hyprland/blob/v0.56.2/src/helpers/AsyncDialogBox.cpp
            # https://man7.org/linux/man-pages/man5/proc_pid_fdinfo.5.html
            original = process_binding(str(pid))
            compositor_pid = str(self.anr_compositor["pid"])
            before = process_binding(compositor_pid)
            stdout = (pathlib.Path("/proc") / str(pid) / "fd/1").stat()
            pipe = (stdout.st_dev, stdout.st_ino)
            if not stat.S_ISFIFO(stdout.st_mode) or descriptor_flags(pid, 1) & os.O_ACCMODE != os.O_WRONLY:
                raise ValueError("dialog-stdout-not-write-pipe")
            peer = None
            for entry in (pathlib.Path("/proc") / compositor_pid / "fd").iterdir():
                try:
                    first = entry.stat()
                    if (first.st_dev, first.st_ino) != pipe:
                        continue
                    flags = descriptor_flags(compositor_pid, entry.name)
                    after = entry.stat()
                except FileNotFoundError:
                    continue
                if (flags & os.O_ACCMODE == os.O_RDONLY
                        and (after.st_dev, after.st_ino) == pipe):
                    peer = int(entry.name)
                    break
            compositor = process_binding(compositor_pid)
            if (peer is None or original.get("status") != "live" or before.get("status") != "live"
                    or compositor.get("status") != "live"
                    or before.get("startTicks") != self.anr_compositor["identity"].get("startTicks")
                    or compositor.get("startTicks") != before.get("startTicks")
                    or tuple(original.get("stdout", ())) != pipe
                    or process_binding(str(pid)).get("startTicks") != original.get("startTicks")):
                raise ValueError("dialog-identity-unproved")
            original["dialogPipe"] = dict(device=pipe[0], inode=pipe[1], compositorFd=peer)
            return fd, original
        except BaseException:
            os.close(fd)
            raise

    def anr_save(self, incident, row):
        folder = self.anr_root / "rows" / (row + ".anr") / str(incident["id"])
        if "evidence" not in incident:
            folder.parent.mkdir(parents=True, exist_ok=True)
            folder.mkdir()
        for name, data in incident.pop("pendingSpans", {}).items():
            (folder / name).write_bytes(data)
        incident["evidence"] = str(folder)
        (folder / "incident.json").write_text(json.dumps(incident) + "\n")

    def anr_client_state(self, incident, clients):
        expected = incident.get("dialog", {}).get("pid")
        matched = any(c.get("class") == "hyprland-dialog" and c.get("address") == incident["address"]
                      and (expected is None or c.get("pid") == expected) for c in clients)
        if not matched:
            return "absent"
        if expected is None:
            return "unavailable"
        try:
            current = process_binding(str(expected))
        except ValueError:
            return "unavailable"
        if current.get("status") in ("gone", "ended"):
            return "ended"
        original = incident.get("identity", {}).get("startTicks")
        if current.get("status") != "live" or original is None or current.get("startTicks") is None:
            return "unavailable"
        return "same" if current["startTicks"] == original else "replaced"

    def anr_observe(self, address, appearance="openwindow", clients=None):
        if self.anr_root is None:
            return
        address = "0x" + address.removeprefix("0x")
        if clients is not None and any(i["address"] == address and not i.get("closed")
                and self.anr_client_state(i, clients) in ("same", "ended", "unavailable") for i in self.anr_incidents):
            return
        if len(self.anr_incidents) >= CAP_EVENTS:
            raise ValueError("anr-incident-capacity")
        self.anr_prune_rows()
        incident = dict(id=len(self.anr_incidents) + 1, address=address,
                        appearance=appearance, receiptRealtimeNs=time.time_ns(),
                        receiptMonotonicNs=time.monotonic_ns(), signature=self.layer_signature,
                        row=self.anr_rows[-1]["row"] if self.anr_rows else None,
                        target=dict(attribution="unavailable"), ownership="unproved", spans=[])
        self.anr_incidents.append(incident)
        pending = {}
        paths = [(self.anr_runtime / "hypr" / self.layer_signature / "hyprland.log", "compositor.log"),
                 (self.anr_root / "hyprland.log", "compositor-launch.log")]
        for path, name in paths:
            span, data = self.anr_span(path)
            if name == "compositor.log":
                span["logging"] = "enabled" if (self.anr_runtime / "compositor-logs").exists() else "disabled"
            incident["spans"].append(dict(span, file=name))
            pending[name] = data
        incident["pendingSpans"] = pending
        try:
            clients = self.anr_clients(self.anr_bound) if clients is None else clients
            if any(i is not incident and i["address"] == address and not i.get("closed")
                    and self.anr_client_state(i, clients) in ("same", "ended", "unavailable") for i in self.anr_incidents):
                assert self.anr_incidents[-1] is incident
                self.anr_incidents.pop()
                self.anr_bytes -= sum(len(data) for data in pending.values())
                return
            incident["clients"] = clients
            dialogs = [c for c in clients if c.get("address") == address and c.get("class") == "hyprland-dialog"]
            if len(dialogs) != 1:
                raise ValueError("dialog-client-unavailable")
            dialog = dialogs[0]
            incident["dialog"] = dialog
            pid = dialog["pid"]
            incident["identity"] = process_binding(str(pid))
            fd, identity = self.anr_owned_handle(pid)
            self.anr_handles[incident["id"]] = fd
            incident.update(ownership="compositor-dialog-pipe", identity=identity)
            argv = (pathlib.Path("/proc") / str(pid) / "cmdline").read_bytes().split(b"\0")
            argv = [word.decode(errors="replace") for word in argv if word]
            incident["argv"] = argv
            # Hyprland 0.56.2 AsyncDialogBox passes description only, not
            # the target PID. ANRManager keeps that PID in its callback:
            # https://github.com/hyprwm/Hyprland/blob/v0.56.2/src/managers/ANRManager.cpp
            description = argv[argv.index("--text") + 1] if "--text" in argv else ""
            candidates = [c for c in clients if c.get("class") != "hyprland-dialog"
                          and c.get("class") and c.get("title")
                          and description.startswith("An application " + c["title"] + " - " + c["class"] + " is not responding.")]
            incident["target"] = dict(attribution="inferred" if len(candidates) == 1 else "unavailable",
                                      candidates=candidates)
        except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.TimeoutExpired) as error:
            incident["unavailable"] = str(error)
        if incident["row"] is not None:
            self.anr_save(incident, incident["row"])
        # The durable incident keeps raw spans; the receipt names its file.
        self.emit("recorder", "anr-dialog", {k: v for k, v in incident.items() if k != "pendingSpans"})

    def anr_prune_rows(self):
        # A planted row can end its subshell without reaching its boundary.
        # Retire only ended generations, never another live row's context.
        while self.anr_rows:
            context = self.anr_rows[-1]
            current = process_binding(context["pid"])
            if current.get("status") == "live" and current.get("startTicks") == context["identity"].get("startTicks"):
                break
            if current.get("status") not in ("live", "gone", "ended"):
                raise ValueError("anr-row-owner-unreadable")
            self.anr_rows.pop()

    def anr_boundary(self, phase, row, owner):
        if self.anr_root is None or not re.fullmatch(r"[a-z0-9-]+", row):
            raise ValueError("anr-boundary-unbound-or-invalid")
        self.drain()
        if not any(s["source"] == "nested-ipc" and not s["ended"] for s in self.streams.values()):
            raise ValueError("anr-events-unavailable")
        self.anr_prune_rows()
        if phase == "begin":
            pending = [i for i in self.anr_incidents if i["row"] is None]
            for incident in pending:
                incident["row"] = row
                incident["appearance"] = "between-rows"
                self.anr_save(incident, row)
            identity = process_binding(owner)
            if identity.get("status") != "live":
                raise ValueError("anr-row-owner-unavailable")
            self.anr_rows.append(dict(row=row, pid=owner, identity=identity))
        elif (phase != "end" or not self.anr_rows or self.anr_rows[-1]["row"] != row
              or self.anr_rows[-1]["pid"] != owner):
            raise ValueError("anr-boundary-order")
        try:
            return self.anr_row_report(row)
        finally:
            if phase == "end":
                self.anr_rows.pop()

    def anr_row_report(self, row):
        clients = self.anr_clients(self.anr_bound)
        for client in clients:
            if client.get("class") == "hyprland-dialog":
                self.anr_observe(client["address"], "boundary-only", clients)
        # Begin handles dialogs present before row commands. End also
        # latches appearances which disappeared before the final snapshot.
        reports = []
        for incident in self.anr_incidents:
            if incident["row"] == row and not incident.get("reported"):
                incident["reported"] = True
                self.anr_save(incident, row)
                reports.append(incident)
        return reports

    def anr_cleanup(self, row):
        clients = self.anr_clients(self.anr_bound)
        reports = []
        for incident in self.anr_incidents:
            if incident["row"] != row or incident.get("closed"):
                continue
            state = self.anr_client_state(incident, clients)
            fd = self.anr_handles.pop(incident["id"], None)
            try:
                if state == "absent":
                    incident["cleanup"] = "already-closed"
                    incident["closed"] = True
                elif state == "replaced":
                    incident["cleanup"] = "replaced-generation"
                    incident["closed"] = True
                elif state == "ended":
                    incident["cleanup"] = "stale-client"
                elif state == "unavailable":
                    incident["cleanup"] = "identity-unavailable"
                elif state == "same" and fd is None:
                    incident["cleanup"] = "ownership-unproved"
                elif state == "same":
                    try:
                        signal.pidfd_send_signal(fd, signal.SIGTERM)
                    except ProcessLookupError:
                        pass
                    deadline = time.monotonic() + self.anr_bound
                    while self.anr_client_state(incident, self.anr_clients(deadline - time.monotonic())) not in ("absent", "replaced"):
                        if time.monotonic() >= deadline:
                            raise ValueError("dialog-window-remains")
                        time.sleep(0.05)
                    incident["cleanup"] = "removed"
                    incident["closed"] = True
                else:
                    raise ValueError("anr-client-state=" + state)
            except (OSError, ValueError, TypeError, subprocess.TimeoutExpired) as error:
                incident["cleanup"] = "failed:" + str(error)
            finally:
                if fd is not None:
                    os.close(fd)
            self.anr_save(incident, row)
            reports.append(incident)
        if any(not incident.get("closed") for incident in reports):
            raise ValueError("anr-cleanup-incomplete:" + json.dumps(reports))
        return reports

    def row_acquire(self, directory, owner, runner, shell):
        if directory in self.row_handles:
            raise ValueError("row-context-repeated")
        root = pathlib.Path(directory)
        clients = json.loads((root / "clients").read_text())
        layers = json.loads((root / "layers.raw").read_text())
        pids = {str(c["pid"]) for c in clients if c["mapped"]}
        pids.update(str(l["pid"]) for m in layers.values() for level in m["levels"].values() for l in level if l["pid"] != -1)
        bus = dict(line.split() for line in (root / "bus-pids").read_text().splitlines())
        pids.update(bus.values())
        pids.update(p for p in (runner, shell) if p)
        held = {}
        try:
            for pid in pids:
                fd = os.pidfd_open(int(pid))
                identity = process_binding(pid)
                if identity.get("status") != "live" or select.select([fd], [], [], 0)[0]:
                    os.close(fd)
                    raise ValueError("row-entry-owner-ended:" + pid)
                held[pid] = (fd, identity)
            self.row_handles[directory] = dict(held=held, bus=bus, owner=owner, runner=runner, shell=shell)
        except BaseException:
            for fd, _ in held.values():
                os.close(fd)
            raise

    def row_release(self, directory):
        context = self.row_handles.pop(directory)
        for fd, _ in context["held"].values():
            os.close(fd)

    def row_verify_bus(self, directory, current_file):
        context = self.row_handles[directory]
        current_bus = dict(line.split() for line in pathlib.Path(current_file).read_text().splitlines())
        relations = dict(line.rstrip().split(" ", 1) for line in (pathlib.Path(directory) / "bus-names").read_text().splitlines())
        for name, relation in relations.items():
            if relation.startswith("run:"):
                pid = context["bus"][name]
                fd, identity = context["held"][pid]
                if current_bus.get(name) != pid or select.select([fd], [], [], 0)[0] or process_binding(pid) != identity:
                    raise ValueError("row-bus-owner-ended:" + name)

    def native_acquire(self, pid, owner, log):
        # The launching Bash supplies its own child and original output log.
        # Keep the pidfd before observing mapping; an ended acquisition owns
        # no signal right, even when its numeric PID has since been reused.
        if len(self.native_handles) >= CAP_EVENTS:
            raise ValueError("native-owner-capacity")
        handle = None
        try:
            try:
                handle = os.pidfd_open(int(pid))
            except ProcessLookupError:
                pass
            identity = process_binding(pid)
            if handle is not None and not select.select([handle], [], [], 0)[0]:
                try:
                    parent = (pathlib.Path("/proc") / pid / "stat").read_text().rsplit(")", 1)[1].split()[1]
                    output = pathlib.Path(log).stat()
                    if parent != owner or identity.get("stdout") != [output.st_dev, output.st_ino]:
                        raise ValueError("native-owner-unproved:" + pid)
                    if identity.get("status") != "live":
                        raise ValueError("native-owner-unreadable:" + pid)
                except (FileNotFoundError, ValueError):
                    if not select.select([handle], [], [], 0)[0]:
                        raise
            if handle is not None and select.select([handle], [], [], 0)[0]:
                os.close(handle)
                handle = None
            self.next_native += 1
            token = str(self.next_native)
            self.native_handles[token] = dict(pid=pid, owner=owner, handle=handle, identity=identity)
            return token
        except BaseException:
            if handle is not None:
                os.close(handle)
            raise

    def native_stop(self, token):
        native = self.native_handles[token]
        handle = native["handle"]
        if handle is None or select.select([handle], [], [], 0)[0]:
            return
        self.stop_process(native["pid"], native["owner"], native["identity"], orderly=5, root_handle=handle)

    def native_close(self, token, bound):
        if token not in self.native_handles:
            raise ValueError("native-owner-unacquired:" + token)
        self.bounded_cleanup("native_stop", (token,), bound)
        native = self.native_handles[token]
        if native["handle"] is not None and not select.select([native["handle"]], [], [], 0)[0]:
            raise ValueError("native-owner-survived:" + token)
        self.native_handles.pop(token)
        if native["handle"] is not None:
            os.close(native["handle"])

    def stop_process(self, pid, root, expected=None, detached=False, orderly=None, root_handle=None):
        # Acquire before reading ancestry and retain through exit. A stopped
        # parent cannot fork or reparent its children during acquisition.
        # An orderly stop sends one TERM to the root alone and waits up to
        # `orderly` seconds on its pidfd, as `kill -TERM` and the lock wait
        # did, so the root ends its own children. A stop that froze the tree
        # first left a stopped shell's surfaces listed after it exited (cause
        # not identified). The tree is acquired and forced only when the root
        # outlives that wait, within what remains of the operation's one
        # deadline (bounded_cleanup), and then the stop answers "forced".
        deadline = self.operation_deadline
        if orderly is not None:
            try:
                handle = os.dup(root_handle) if root_handle is not None else os.pidfd_open(int(pid))
            except ProcessLookupError:
                return
            try:
                identity = process_binding(str(pid))
                if identity.get("status") in ("gone", "ended") or select.select([handle], [], [], 0)[0]:
                    return
                if expected is not None and identity.get("startTicks") != expected.get("startTicks"):
                    raise ValueError("row-owner-generation-changed:" + str(pid))
                with contextlib.suppress(ProcessLookupError):
                    signal.pidfd_send_signal(handle, signal.SIGTERM)
                if select.select([handle], [], [], max(0, min(float(orderly), deadline - time.monotonic())))[0]:
                    return
            finally:
                os.close(handle)
        held = []
        def acquire(child, parent=None):
            if time.monotonic() >= deadline:
                raise ValueError("row-owner-acquisition-timeout")
            try:
                fd = os.dup(root_handle) if child == pid and root_handle is not None else os.pidfd_open(int(child))
            except ProcessLookupError:
                return
            identity = process_binding(str(child))
            try:
                if parent is None and expected is not None and identity.get("status") == "live" and identity.get("startTicks") != expected.get("startTicks"):
                    raise ValueError("row-owner-generation-changed:" + str(child))
                if identity.get("status") in ("gone", "ended") or select.select([fd], [], [], 0)[0]:
                    os.close(fd)
                    return
                cursor = str(child)
                seen = set()
                while cursor != root:
                    if cursor in seen or cursor == "1" or time.monotonic() >= deadline:
                        # The world owns a private PID namespace (D112).
                        # Detached descendants may lose ancestry, but cannot
                        # cross that namespace while this pidfd is held.
                        proc = pathlib.Path("/proc")
                        if detached:
                            child_ns, root_ns = ((proc / p / "ns/pid").stat() for p in (str(child), root))
                            if (child_ns.st_dev, child_ns.st_ino) == (root_ns.st_dev, root_ns.st_ino):
                                break
                        raise ValueError("row-owner-outside-run:" + str(child))
                    seen.add(cursor)
                    state = (pathlib.Path("/proc") / cursor / "stat").read_text().rsplit(")", 1)[1].split()
                    if parent is not None and cursor == str(child) and state[1] != str(parent):
                        raise ValueError("row-owner-parent-changed")
                    cursor = state[1]
                command = (pathlib.Path("/proc") / str(child) / "comm").read_text().strip()
                if command in {"claude", "codex", "copilot", "pi"}:
                    raise ValueError("row-owner-agent:" + str(child))
                signal.pidfd_send_signal(fd, signal.SIGSTOP)
                held.append(fd)
                while True:
                    state = (pathlib.Path("/proc") / str(child) / "stat").read_text().rsplit(")", 1)[1].split()[0]
                    if state in ("T", "t", "Z", "X"):
                        break
                    if time.monotonic() >= deadline:
                        raise ValueError("row-owner-stop-timeout")
                    time.sleep(0.01)
                children = (pathlib.Path("/proc") / str(child) / "task" / str(child) / "children").read_text().split()
                for descendant in children:
                    acquire(descendant, child)
            except (ProcessLookupError, FileNotFoundError):
                if fd not in held:
                    os.close(fd)
            except BaseException:
                if fd not in held:
                    os.close(fd)
                raise
        try:
            acquire(pid)
            for fd in held:
                with contextlib.suppress(ProcessLookupError):
                    signal.pidfd_send_signal(fd, signal.SIGTERM)
                    signal.pidfd_send_signal(fd, signal.SIGCONT)
            # The orderly stop's TERM already had its wait.
            grace = time.monotonic() if orderly is not None else min(deadline, time.monotonic() + 5)
            while held and not all(select.select([fd], [], [], 0)[0] for fd in held) and time.monotonic() < grace:
                time.sleep(0.01)
            for fd in held:
                if not select.select([fd], [], [], 0)[0]:
                    with contextlib.suppress(ProcessLookupError):
                        signal.pidfd_send_signal(fd, signal.SIGKILL)
            for fd in held:
                if not select.select([fd], [], [], max(0, deadline - time.monotonic()))[0]:
                    raise ValueError("row-owner-exit-timeout")
            return "forced" if orderly is not None else None
        finally:
            for fd in held:
                with contextlib.suppress(ProcessLookupError):
                    signal.pidfd_send_signal(fd, signal.SIGCONT)
                os.close(fd)

    def stop_shell_owner(self, pid, root, orderly):
        # The runner's stop (stop_process), then the survivor check: a
        # process that still holds one of the stopped shell's own
        # connection ends to the world's servers after the runner exited is
        # killed and named, and the stop answers "survived". A fork of qs
        # that never reached exec holds every descriptor of the shell, and
        # a child that ran exec holds none of these ends: libwayland opens
        # its client socket close-on-exec (wayland 1.26.0
        # src/wayland-client.c:1179 connect_to_socket, src/wayland-os.c:74
        # wl_os_socket_cloexec) and so does libdbus (dbus 1.16.2
        # dbus/dbus-sysdeps-unix.c:972 _dbus_connect_unix_socket, :243
        # _dbus_open_socket). The answer is the stop's word, then one line
        # per survivor, or the one line `survivor-check=not-run reason=R`
        # when no shell's table was read, R naming what was read instead:
        # runner-gone, the runner's pidfd or /proc entry; shell-gone, the
        # shell's own; shell-reparented, a listed qs child whose parent is
        # no longer the runner; shell-exec-changed, one no longer running
        # qs; no-shell, a runner whose children hold no single qs, as
        # during a relaunch backoff. It all runs within the operation's one
        # deadline.
        try:
            runner = os.pidfd_open(int(pid))
        except ProcessLookupError:
            return "stopped\nsurvivor-check=not-run reason=runner-gone"
        try:
            identity = self.shell_runner_identity(pid, root, runner)
            if identity is None:
                return "stopped\nsurvivor-check=not-run reason=runner-gone"
            unread = None
            try:
                ends = self.shell_ends(pid, runner)
            except (OSError, ValueError) as error:
                # A table refused, not gone, or the deadline spent: the
                # runner is still stopped, and the stop answers unproved
                # after it.
                ends, unread = None, "row-shell-ends-unread:" + pid + ":" + type(error).__name__ + ":" + str(error)
            word = self.stop_process(pid, root, identity, detached=True, orderly=orderly) or "stopped"
            if unread:
                raise ValueError(unread)
            if isinstance(ends, str):
                return word + "\nsurvivor-check=not-run reason=" + ends
            survivors = self.stop_survivors(ends)
            return "\n".join(["survived", *survivors]) if survivors else word
        finally:
            os.close(runner)

    def shell_runner_identity(self, pid, root, runner):
        # The runner's identity to stop it by, or None when it is gone. A
        # runner start_shell launched has a registration; `vgshell restart`
        # creates a detached runner without one, and its private
        # instance-lock descriptor is the run's ownership proof. An observed
        # PID alone grants no right to stop it.
        owners = [owner for owner in self.shell_owners.values() if "identity" in owner and
                  (owner.get("runner") == pid or owner.get("pid") == pid)]
        current = process_binding(pid)
        if current.get("status") in ("gone", "ended") or select.select([runner], [], [], 0)[0]:
            return None
        if owners:
            owner = owners[-1]
            identity = owner["identity"] if pid == owner["pid"] else owner["runnerIdentity"]
            if current.get("startTicks") != identity.get("startTicks"):
                raise ValueError("row-owner-generation-changed:" + pid)
            return identity
        lock = (self.anr_runtime / "vgshell.lock").stat()
        namespace, own_namespace = ((pathlib.Path("/proc") / p / "ns/pid").stat() for p in (pid, root))
        if (namespace.st_dev, namespace.st_ino) != (own_namespace.st_dev, own_namespace.st_ino):
            raise ValueError("row-runner-namespace-unproved:" + pid)
        descriptors = pathlib.Path("/proc") / pid / "fd"
        deadline = self.operation_deadline
        owns = False
        for descriptor in descriptors.iterdir():
            if time.monotonic() >= deadline:
                raise ValueError("row-runner-acquisition-timeout:" + pid)
            try:
                value = descriptor.stat()
            except FileNotFoundError:
                continue
            if (value.st_dev, value.st_ino) == (lock.st_dev, lock.st_ino):
                owns = True
                break
        if not owns or select.select([runner], [], [], 0)[0] or process_binding(pid) != current:
            raise ValueError("row-runner-lock-unproved:" + pid)
        return current

    def shell_ends(self, pid, runner):
        # The socket inodes in the shell's descriptor table, read before its
        # TERM, or a not-run reason. The shell is the runner itself when the
        # runner execs qs in place, else the runner's one child running qs,
        # taken while the runner's pidfd RUNNER is held, bound to a pidfd of
        # its own and checked to still be the runner's child, so no saved
        # shell pid is read.
        if executable_name(pid) in SHELL_EXECUTABLES:
            ends = socket_inodes(pid, runner, self.operation_deadline)
            return "shell-gone" if ends is None else ends
        try:
            children = (pathlib.Path("/proc") / pid / "task" / pid / "children").read_text().split()
        except FileNotFoundError:
            return "runner-gone"
        shells = [child for child in children if executable_name(child) in SHELL_EXECUTABLES]
        if select.select([runner], [], [], 0)[0]:
            return "runner-gone"
        if len(shells) != 1:
            return "no-shell"
        try:
            handle = os.pidfd_open(int(shells[0]))
        except ProcessLookupError:
            return "shell-gone"
        try:
            try:
                parent = (pathlib.Path("/proc") / shells[0] / "stat").read_text().rsplit(")", 1)[1].split()[1]
            except FileNotFoundError:
                return "shell-gone"
            if parent != pid:
                return "shell-reparented"
            if executable_name(shells[0]) not in SHELL_EXECUTABLES:
                return "shell-exec-changed"
            ends = socket_inodes(shells[0], handle, self.operation_deadline)
            return "shell-gone" if ends is None else ends
        finally:
            os.close(handle)

    def stop_survivors(self, ends):
        # After the runner exited: every process holding one of ENDS, the
        # stopped shell's socket inodes, whose peer is a connection the
        # nested compositor or a bus of the world accepted. An end whose
        # peer is no connection one of those servers accepted is outside
        # the set; the servers hold the accepted ends, other inodes. Each
        # holder is bound to a pidfd, its table read again under it, and
        # only a holder that still holds one of ENDS is described, killed
        # through that pidfd and waited for. The world's init reaps it.
        # A holder the kernel is already ending is no survivor: a managed
        # Process child the patched Quickshell forked just before the TERM
        # gets its parent-death SIGKILL when qs dies, and under UseVFork it
        # tears down qs's whole shared mm before it closes the descriptors
        # it took (VGS-2544). Its exit is waited for on that pidfd, it is
        # not named, and the close proof below still decides.
        # An end ss still lists open after those kills, one whose holder
        # ss names no process for (a descriptor in flight in a unix
        # message, or a table ss cannot read) or one a holder took after
        # the first read, is a connection the stop could not prove closed,
        # and the stop refuses naming it.
        if self.nested_wayland is None or self.anr_runtime is None:
            raise ValueError("row-shell-servers-unbound")
        servers = {"wayland": self.nested_wayland, "dbus": str(self.anr_runtime / "bus"),
                   "system-bus": str(self.anr_runtime / "system-bus")}
        def open_ends():
            try:
                table = socket_ends_read(servers, self.remaining())
            except SocketEndsUnreadable as error:
                raise ValueError("row-shell-ends-unreadable:" + str(error)) from error
            return {inode: (server, pids) for inode, (server, pids) in table.items() if inode in ends and pids != []}
        found = open_ends()
        if not found:
            return []
        holders = {}
        for inode, (_, pids) in found.items():
            for holder in pids or ():
                holders.setdefault(holder, set()).add(inode)
        survivors, killed = [], []
        for holder in sorted(holders):
            if self.remaining() <= 0:
                raise ValueError("row-shell-survivor-deadline")
            try:
                handle = os.pidfd_open(holder)
            except ProcessLookupError:
                continue
            try:
                held = socket_inodes(holder, handle, self.operation_deadline)
                if not held or not held & ends:
                    continue
                if holder_exiting(holder):
                    if not select.select([handle], [], [], self.remaining())[0]:
                        raise ValueError("row-shell-survivor-exit-timeout:" + str(holder))
                    continue
                description = survivor_description(holder, held & ends)
                if select.select([handle], [], [], 0)[0]:
                    continue
                with contextlib.suppress(ProcessLookupError):
                    signal.pidfd_send_signal(handle, signal.SIGKILL)
                if not select.select([handle], [], [], self.remaining())[0]:
                    raise ValueError("row-shell-survivor-exit-timeout:" + str(holder))
                survivors.append(description)
                killed.append(str(holder))
            finally:
                os.close(handle)
        still = open_ends()
        if still:
            raise ValueError("row-shell-end-open:" + ",".join(
                f"{server}:{inode}:holders=" + ("unnamed" if pids is None else "+".join(map(str, pids)))
                for inode, (server, pids) in sorted(still.items())) + (" killed=" + ",".join(killed) if killed else ""))
        return survivors

    def bounded_cleanup(self, operation, args, bound):
        # A parent deadline also bounds a helper that never reaches its
        # own poll. Handles and immutable row context stay with this owner.
        # One deadline per operation, the caller's bound: every bounded call
        # in the helper uses what remains of it, and the parent's SIGKILL
        # lands REAP_MARGIN after it, so the helper's own escalation, keyed
        # cause and SIGCONT finally run before that backstop.
        deadline = time.monotonic() + float(bound)
        read_fd, write_fd = os.pipe2(os.O_CLOEXEC)
        child = os.fork()
        if child == 0:
            os.close(read_fd)
            signal.signal(signal.SIGTERM, signal.SIG_DFL)
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            self.operation_deadline = deadline
            try:
                # A word the operation answers comes back after "=".
                value = getattr(self, operation)(*args)
                result = b"ok" if value is None else b"=" + value.encode()
            except BaseException as error:
                result = (type(error).__name__ + ":" + str(error)).encode()[:2048]
            os.write(write_fd, result)
            os._exit(0)
        os.close(write_fd)
        handle = os.pidfd_open(child)
        try:
            timed_out = not select.select([handle], [], [], max(0, deadline + REAP_MARGIN - time.monotonic()))[0]
            if timed_out:
                with contextlib.suppress(ProcessLookupError):
                    signal.pidfd_send_signal(handle, signal.SIGKILL)
                if not select.select([handle], [], [], 1)[0]:
                    raise ValueError("row-cleanup-helper-unreapable:" + operation)
            os.waitpid(child, 0)  # The held child generation has exited.
            result = b"".join(iter(lambda: os.read(read_fd, 65536), b""))
            if timed_out or not (result == b"ok" or result.startswith(b"=")):
                raise ValueError("row-cleanup=" + operation + " result=" + ("deadline" if timed_out else result.decode(errors="replace")))
            return result[1:].decode() if result.startswith(b"=") else None
        finally:
            os.close(handle)
            os.close(read_fd)

    def row_stop_shells(self, directory, root):
        # Recorded shell generations survive row replacements. A stale PID
        # can identify no current owner, even when its old layer is listed.
        for pid, owner in self.shell_owners.items():
            if "identity" not in owner:
                continue
            current = process_binding(pid)
            if current.get("status") in ("gone", "ended"):
                continue
            if current.get("startTicks") != owner["identity"].get("startTicks"):
                # An ended historical shell grants no claim on a new user
                # of its PID. Any stale mapped layer still fails comparison.
                continue
            self.stop_process(pid, root, owner["identity"])

    def row_close_added(self, directory, root, shell, shell_class, reporter_class):
        context = self.row_handles[directory]
        before = json.loads((pathlib.Path(directory) / "clients").read_text())
        retained = {(c["address"], str(c["pid"])) for c in before if c["mapped"]}
        clients = self.anr_clients(self.remaining())
        completed = set()
        for client in clients:
            pid = str(client["pid"])
            if not client["mapped"] or (client["address"], pid) in retained or pid == shell or pid in completed:
                continue
            if pid in context["held"]:
                raise ValueError("row-added-client-entry-owner:" + pid)
            identity = self.row_candidate_identity(pid, client.get("class") in (shell_class, reporter_class))
            self.stop_process(pid, root, identity, detached=True)
            completed.add(pid)
        if self.remaining() <= 0:
            raise ValueError("row-layers-deadline")
        result = subprocess.run(["hyprctl", "-i", self.layer_signature, "-j", "layers"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=self.remaining())
        if result.returncode:
            raise ValueError("row-layers-unreadable")
        baseline = json.loads((pathlib.Path(directory) / "layers.raw").read_text())
        entry = {(l["address"], str(l["pid"])) for m in baseline.values() for level in m["levels"].values() for l in level if l["pid"] != -1}
        for monitor in json.loads(result.stdout).values():
            for level in monitor["levels"].values():
                for layer in level:
                    pid = str(layer["pid"])
                    if pid in ("-1", shell) or (layer["address"], pid) in entry or pid in completed:
                        continue
                    if pid in context["held"]:
                        raise ValueError("row-added-layer-entry-owner:" + pid)
                    identity = self.row_candidate_identity(pid)
                    self.stop_process(pid, root, identity, detached=True)
                    completed.add(pid)

    def close_reporter(self, pid, root, shell_class, reporter_class):
        # An expected crash's reporter window, closed only on the reporter
        # proof row_close_added uses: a mapped client of the shell's or
        # Quickshell's class whose process descends from, or inherited the
        # log of, a recorded shell launch.
        clients = [c for c in self.anr_clients(self.remaining()) if str(c["pid"]) == pid and c["mapped"]]
        if not clients or any(c.get("class") not in (shell_class, reporter_class) for c in clients):
            raise ValueError("reporter-client-unmatched:" + pid)
        identity = self.row_candidate_identity(pid, True)
        self.stop_process(pid, root, identity, detached=True)

    def remaining(self):
        return max(0.0, self.operation_deadline - time.monotonic())

    def row_candidate_identity(self, pid, reporter=False):
        identity = process_binding(pid)
        if identity.get("status") != "live":
            raise ValueError("row-client-owner-unavailable:" + pid)
        cursor, seen = pid, set()
        while cursor not in seen and cursor != "1" and self.remaining() > 0:
            seen.add(cursor)
            observed = process_binding(cursor)
            for launch in self.launches:
                if launch["kind"] != "probe":
                    continue
                original = launch["identity"]
                if launch["pid"] == cursor and original.get("startTicks") == observed.get("startTicks"):
                    return identity
                # Quickshell's detached crash reporter inherits its log fd.
                # Only reporter candidates may use that issued-log proof.
                if reporter and original.get("stdout") == identity.get("stdout"):
                    return identity
            try:
                cursor = (pathlib.Path("/proc") / cursor / "stat").read_text().rsplit(")", 1)[1].split()[1]
            except FileNotFoundError:
                break
        raise ValueError("row-client-owner-unproved:" + pid)

    def layers_report(self, raw, current, probe="[]"):
        report = dict(status="read", layers=[], raw=raw)
        try:
            hosts = json.loads(probe)
            host_keys = {(h["screen"], h["namespace"]) for h in hosts}
        except (ValueError, KeyError, TypeError, AttributeError):
            host_keys = set()
            report["probeStatus"] = "unreadable"
        try:
            for screen, monitor in json.loads(raw).items():
                for level in monitor["levels"].values():
                    for layer in level:
                        if layer["pid"] == -1:
                            continue
                        pid, address = str(layer["pid"]), layer["address"]
                        snapshot = process_binding(pid)
                        owner = self.shell_owners.get(pid, {"status": "unobserved"})
                        stopped = self.layer_stops.get(address, {})
                        if str(stopped.get("pid")) != pid:
                            stopped = {}
                        original = stopped.get("instance", {}).get("snapshot", {})
                        if snapshot.get("startTicks") and original.get("startTicks") and snapshot["startTicks"] != original["startTicks"]:
                            stopped = {}
                        identity = owner.get("identity", {})
                        reused = snapshot.get("startTicks") is not None and identity.get("startTicks") is not None and snapshot["startTicks"] != identity["startTicks"]
                        if reused:
                            owner = dict(status="pid-reused", pid=pid, previous=owner)
                        report["layers"].append(dict(address=address, namespace=layer["namespace"], screen=screen, pid=layer["pid"],
                            liveness=snapshot, instance=stopped.get("instance", owner), stop=stopped.get("stop", owner.get("stop", "none")),
                            identityMatch="changed" if reused else "unavailable" if not identity else "matched-or-ended",
                            hostOwner=pid == current and (screen, layer["namespace"]) in host_keys,
                            ownershipMismatch=pid != current and (screen, layer["namespace"]) in host_keys))
        except (ValueError, KeyError, TypeError, AttributeError) as error:
            report.update(status="unreadable", error=type(error).__name__)
        return report

    def layer_close(self, line):
        # https://wiki.hypr.land/IPC/: layer events name only a namespace.
        # This snapshot proves later address absence, not a causal close.
        namespace = line.split(b">>", 1)[1].decode(errors="replace")
        pending = [l for l in self.layer_stops.values() if l["namespace"] == namespace]
        if not pending:
            return
        close_receipt = self.receipts
        report = self.layers_report(self.layers_query(), "")
        self.emit("nested-ipc", "layer-close-snapshot", dict(closeReceipt=close_receipt, **report))
        snapshot_receipt = self.receipts
        if report["status"] != "read":
            return
        present = {l["address"] for l in report["layers"]}
        for layer in report["layers"]:
            prior = self.layer_stops.get(layer["address"])
            if prior and (layer["pid"] != prior["pid"] or layer["stop"] != prior["stop"] or layer["identityMatch"] == "changed"):
                self.emit("nested-ipc", "layer-generation-changed", dict(previous=prior, current=layer))
                del self.layer_stops[layer["address"]]
        gone = [l for l in pending if l["address"] not in present]
        for layer in gone:
            self.emit("nested-ipc", "layer-close-join", dict(layer, closeEvent=line.decode(errors="replace"),
                closeReceipt=close_receipt, snapshotReceipt=snapshot_receipt,
                closeAttribution="ambiguous" if len(gone) > 1 else "address-absent-after-namespace-close",
                limit="subsequent snapshot absence; no address-bearing close or client-exit proof; unseen close/reopen unresolved"))
            del self.layer_stops[layer["address"]]

    def require_display(self, pid, qs_pid):
        if self.scope is None or not self.scope["displayRequired"]:
            raise ValueError("display-scope-unbound")
        context = self.resolve_owner(pid)
        if context["tag"] != "registered" or self.shell_pids.get(qs_pid) != context["registration"]:
            raise ValueError("display-registration-missing")
        key = context["registration"]
        if self.display_registration is not None and self.display_registration != key:
            raise ValueError("display-registration-ambiguous")
        self.display_registration = key
        self.registrations[key]["required"] = True
        self.emit("harness", "required-display-registration", dict(registration=key, runner=pid, qs=qs_pid))

    def set_scope(self, role, caller, argc, *words):
        if self.scope is not None:
            raise ValueError("scope-repeated")
        if role not in ("display-smoke", "smoke-context", "first-bar-context", "shader-context", "screenshot-context"):
            raise ValueError("scope-unknown")
        argc = int(argc)
        if argc < 0 or argc > len(words):
            raise ValueError("scope-argv-invalid")
        rows = list(words[argc:])
        expected = role == "display-smoke"
        if expected != ("displays-modes" in rows):
            raise ValueError("scope-selection-mismatch")
        self.scope = dict(role=role, caller=caller, argv=list(words[:argc]), selectedRows=rows,
                          displayRequired=expected,
                          factsNotRequested=[] if expected else ["trial-acceptance", "phase-token-deadline", "queue-completion", "layer-reload"],
                          scopeSource="declared caller and canonical row selection, before producer launch")
        self.emit("harness", "declared-scope", self.scope)

    def close_window(self, status, origin):
        if self.closed:
            self.emit("harness", "window-already-closed", dict(originalStatus=status, origin=origin))
            return
        self.drain()
        for state in self.streams.values():
            if state["buffer"] or state["clipped"]:
                self.problems.add(state["source"] + ":partial-at-window-end")
        self.emit("harness", "window-end", dict(originalStatus=status, origin=origin))
        self.closed = True

    def retire_log(self, fd, reason):
        state = self.streams.pop(fd)
        registration = state["registration"]
        self.emit(state["source"], "local-stream-end", dict(reason=reason, offset=state["offset"],
                  partialBytes=len(state["buffer"]), required=registration["required"]))
        if state["buffer"] or state["clipped"]:
            self.problems.add(state["source"] + ":partial-final-record")
        self.log_history[state["identity"]] = registration["state"] == "local-ended" and state["valid"]
        registration["state"] = "final-ended" if reason == "final-producer-group-teardown" else "local-ended"
        registration["fd"] = None
        self.log_watches.pop(state["wd"], None)
        LIBC.inotify_rm_watch(self.notify_fd, state["wd"])
        os.close(fd)
        self.sequences.pop(state["source"], None)

    def notifications(self, limit=65536):
        try:
            packet = os.read(self.notify_fd, limit)
        except BlockingIOError:
            return 0
        self.read_bytes["notifications"] += len(packet)
        at = 0
        while at < len(packet):
            wd, mask, cookie, length = struct.unpack_from("iIII", packet, at)
            at += 16 + length
            self.notification(wd, mask, cookie)
        return len(packet)

    def notification(self, wd, mask, cookie):
        if mask & IN_Q_OVERFLOW:
            self.problems.add("notification:overflow")
            self.emit("recorder", "notification-overflow", {"history": "lost; no reconstruction"})
        fd = self.log_watches.get(wd)
        if fd is None:
            return
        state = self.streams[fd]
        if mask & (IN_MOVE_SELF | IN_DELETE_SELF | IN_UNMOUNT | IN_IGNORED):
            state["valid"] = False
            self.problems.add(state["source"] + ":replacement-or-watch-lost")
        if mask & IN_CLOSE_WRITE:
            self.emit(state["source"], "close-write-notification", {
                "writerIdentity": "unavailable; does not end local observation"})
        self.read_file(fd)

    def read_file(self, fd):
        state = self.streams[fd]
        info = os.fstat(fd)
        try:
            named = os.stat(state["path"], follow_symlinks=False)
            if (named.st_dev, named.st_ino) != state["identity"]:
                raise ValueError("replaced")
        except (OSError, ValueError):
            state["valid"] = False
            self.problems.add(state["source"] + ":replacement-or-watch-lost")
        if info.st_size < state["offset"]:
            state["valid"] = False
            self.problems.add(state["source"] + ":truncated-history")
        # Snapshot once. A continuously writing producer cannot extend
        # this read. File EOF is temporary, never a completion event.
        remaining = info.st_size - state["offset"]
        while state["valid"] and remaining > 0:
            data = os.read(fd, min(remaining, 65536))
            if not data:
                state["valid"] = False
                self.problems.add(state["source"] + ":truncated-history")
                break
            state["offset"] += len(data)
            remaining -= len(data)
            self.read_bytes["files"] += len(data)
            self.consume(state, data)

    def control(self):
        client, _ = self.server.accept()
        with client:
            command = None
            try:
                packet, _, flags, _ = client.recvmsg(CAP_LINE)
                if flags & socket.MSG_TRUNC:
                    raise ValueError("control-truncated")
                command, *args = json.loads(packet)
                value = "ok"
                if command == "log":
                    value = self.watch_log(*args)
                elif command == "launched":
                    self.launched(*args)
                elif command == "owner-context":
                    value = self.owner_context(*args)
                elif command == "owner-end":
                    self.end_owner(*args)
                elif command == "require-display":
                    self.require_display(*args)
                elif command == "scope":
                    self.set_scope(*args)
                elif command == "read":
                    self.drain()
                    value = dict(activeStreams=len(self.streams), registrations=self.next_stream,
                                 streams=[dict(source=s["source"], path=s.get("path"), offset=s.get("offset"),
                                               registration=s["registration"]["key"] if "registration" in s else None,
                                               state=s["registration"]["state"] if "registration" in s else "ipc",
                                               required=s["registration"]["required"] if "registration" in s else False)
                                          for s in self.streams.values()],
                                 problems=sorted(self.problems))
                elif command == "bind":
                    signature, path, pid, wayland = args
                    if self.bound:
                        raise ValueError("ambiguous-nested-binding")
                    self.bound = True
                    self.layer_signature = signature
                    self.nested_wayland = wayland
                    self.emit("harness", "nested-binding", dict(signature=signature, socket=path,
                              namespacePid=pid, waylandSocket=wayland))
                    self.subscribe("nested-ipc", path)
                    self.anr_compositor = dict(pid=int(pid), identity=process_binding(pid))
                elif command == "anr-arm":
                    sandbox, runtime, bound = args
                    if (not self.bound or self.anr_root is not None
                            or not any(s["source"] == "nested-ipc" and not s["ended"] for s in self.streams.values())):
                        raise ValueError("anr-arm-unbound-or-repeated")
                    self.anr_root, self.anr_runtime = pathlib.Path(sandbox), pathlib.Path(runtime)
                    self.anr_sources = (self.anr_root.resolve(), self.anr_runtime.resolve())
                    self.anr_bound = float(bound)
                elif command == "anr-row":
                    value = json.dumps(self.anr_boundary(*args))
                elif command == "anr-cleanup":
                    value = json.dumps(self.anr_cleanup(*args))
                elif command == "row-acquire":
                    self.row_acquire(*args)
                elif command == "row-release":
                    self.row_release(*args)
                elif command == "row-verify-bus":
                    self.row_verify_bus(*args)
                elif command == "row-stop-shells":
                    self.bounded_cleanup("row_stop_shells", args, self.anr_bound)
                elif command == "row-close-added":
                    self.bounded_cleanup("row_close_added", args, self.anr_bound)
                elif command == "stop-process":
                    self.bounded_cleanup("stop_process", args[:2], args[2])
                elif command == "native-acquire":
                    value = self.native_acquire(*args)
                elif command == "native-close":
                    self.native_close(*args)
                elif command == "stop-shell-owner":
                    # args[2] is the orderly TERM wait; the forced kill gets a
                    # bound of its own as long, after it.
                    orderly = float(args[2])
                    value = self.bounded_cleanup("stop_shell_owner", (args[0], args[1], orderly), 2 * orderly) or "stopped"
                elif command == "close-reporter":
                    self.bounded_cleanup("close_reporter", args, self.anr_bound)
                elif command == "mark":
                    if args[0] in ("display-request", "display-reply"):
                        self.request_counts[args[0]] += 1
                    if args[0] == "shell-identity":
                        if len(self.shell_owners) >= CAP_EVENTS:
                            raise ValueError("layers:owner-capacity")
                        self.shell_owners[args[2]] = dict(runner=args[1], pid=args[2], tree=args[3], log=args[4], identity=process_binding(args[2]), runnerIdentity=process_binding(args[1]))
                        context = self.resolve_owner(args[1])
                        if context["tag"] == "registered":
                            self.shell_pids[args[2]] = context["registration"]
                        self.emit("harness", "shell-observation-context", context)
                    if args[0] == "stop-shell" and args[1] in self.owner_contexts and args[2]:
                        context = self.owner_contexts[args[1]]
                        owner = self.shell_owners.get(args[2], {})
                        snapshot = process_binding(args[2])
                        known = owner.get("runner") == context["pid"] and owner.get("identity", {}).get("startTicks") is not None
                        known = known and (snapshot["status"] == "gone" or owner["identity"]["startTicks"] == snapshot.get("startTicks"))
                        context.update(stopShell=args[2], stopInstance=dict(owner if known else {},
                            pid=args[2], instanceLog=args[3] if known and args[3] else None,
                            instanceLogStatus="bound" if known and args[3] else "unavailable",
                            instanceLogReason=None if known and args[3] else "no recorded shell generation binds the supplied instance log",
                            binding=context["tag"], snapshot=snapshot))
                        self.shell_owners[args[2]] = context["stopInstance"]
                        self.layer_bound = float(args[4]) if args[4] else None
                    if args[0] == "display-request":
                        self.emit("harness", "outgoing-display-request", dict(operation=args[1], argument=args[2]))
                    elif args[0] == "display-reply":
                        self.emit("harness", "display-request-reply", dict(operation=args[1], clientExit=args[2], reply=args[3]))
                    else:
                        self.emit("harness", "boundary", args)
                elif command == "probe-state":
                    self.emit("harness", "probe-state", json.loads(args[0]))
                elif command == "layer-reading":
                    directory, current = args
                    root = pathlib.Path(directory)
                    raw = (root / "layers.raw").read_text()
                    report = self.layers_report(raw, current, (root / "layers.probe").read_text())
                    self.emit("harness", "layer-reading", dict(directory=directory, **report))
                    value = json.dumps(report)
                elif command == "close":
                    self.close_window(*args)
                elif command == "stop":
                    self.stop_reason = args[0]
                    self.stopping = True
                else:
                    raise ValueError("unknown-command")
                client.sendall(json.dumps(dict(ok=True, value=value)).encode())
            except (OSError, ValueError, TypeError) as error:
                # Restoration is a row operation, not collection integrity
                # or a second product verdict. Its caller keeps the failure.
                operation = command in OPERATION_COMMANDS
                if not operation:
                    self.problems.add("control:" + str(error))
                client.sendall(json.dumps(dict(ok=False, error=str(error), operation=operation)).encode())

    def line(self, state, line):
        self.input_span = dict(source=state["source"], start=state["line_start"],
                               end=state["byte_cursor"]) if "path" in state else None
        try:
            self.parse_line(state, line)
        finally:
            self.input_span = None

    def parse_line(self, state, line):
        if self.closed:
            return
        source = state["source"]
        kind = state["kind"]
        if kind == "probe":
            at = line.find(PREFIX)
            if at < 0:
                return
            try:
                # Probe's encoder emits every JSON data type. Envelope
                # metadata is separate from event-specific fact fields.
                # https://docs.python.org/3.14/library/json.html#json.loads
                value = json.loads(line[at + len(PREFIX):], parse_float=probe_float,
                                   parse_constant=probe_constant)
                if (not isinstance(value, dict) or value["schema"] != "VGS-1714.display-event.v1"
                        or not isinstance(value["instance"], str) or not value["instance"]
                        or type(value["sequence"]) is not int or value["sequence"] < 1
                        or not finite_number(value["realtimeMs"])
                        or not isinstance(value["producer"], str) or not value["producer"]
                        or not isinstance(value["kind"], str) or not value["kind"] or "data" not in value):
                    raise ValueError("invalid Probe envelope")
            except (KeyError, TypeError, ValueError, RecursionError):
                self.problems.add(source + ":probe-unparsed")
                self.emit(source, "unparsed", line.decode(errors="replace"))
                return
            instance = value["instance"]
            if instance not in self.probe_states and len(self.probe_states) >= CAP_STREAMS:
                self.problems.add("probe:capacity-instances")
                return
            if value["sequence"] != self.probe_sequences.get(instance, 0) + 1:
                self.problems.add("probe:sequence-gap:" + instance)
            self.probe_sequences[instance] = value["sequence"]
            registration = state["registration"]["key"]
            prior = self.probe_states.get(instance)
            if prior is not None and prior["kind"] in ("stopped", "missing", "interrupted", "overflow"):
                self.problems.add("probe:event-after-terminal:" + instance)
            if prior is not None and prior["registration"] != registration:
                self.problems.add("probe:instance-generation-ambiguous:" + instance)
            self.probe_states[instance] = dict(kind=value["kind"], registration=registration)
            self.observations.add((registration, instance, value["producer"], value["kind"]))
            self.fact_counts[(registration, value["producer"], value["kind"])] += 1
            data = value["data"]
            target = (value["producer"], value["kind"])
            valid_fact = True
            if target == ("MonitorState", "trialStateChanged"):
                valid_fact = (isinstance(data, dict) and isinstance(data.get("phase"), str)
                              and isinstance(data.get("token"), str) and finite_number(data.get("deadline"))
                              and isinstance(data.get("failure"), str))
                if valid_fact:
                    self.fact_counts[(registration, "fact", "trial-state-publication")] += 1
                    if data["phase"] == "arming":
                        self.fact_counts[(registration, "fact", "accepted-state-publication")] += 1
            elif target == ("Compositor", "completionChanged"):
                valid_fact = (isinstance(data, dict) and "completion" in data
                              and (data["completion"] is None or process_completion(data["completion"])))
                if valid_fact and data["completion"] is not None:
                    self.fact_counts[(registration, "fact", "queue-process-completion")] += 1
            elif target == ("HyprlandLayer.reloader", "exited"):
                valid_fact = process_completion(data)
                if valid_fact:
                    self.fact_counts[(registration, "fact", "reloader-exit")] += 1
            if not valid_fact:
                self.problems.add(source + ":probe-fact-payload-invalid:" + ":".join(target))
            self.emit(source, "probe-observation", value)
        elif kind == "wayland":
            # Preserve the actual diagnostic text and direction. Requests
            # prove only a client request, never acceptance or presentation.
            if not re.search(rb"(?:xdg_(?:wm_base|toplevel|surface)|wl_(?:compositor|surface|output)).*(?:configure|ack_configure|get_xdg_surface|get_toplevel|create_surface|enter\(|leave\(|destroy\()", line):
                return
            if b"xdg_toplevel" in line and b".configure(" in line and b" -> " not in line:
                self.configure_seen = True
            self.emit(source, "outgoing-request" if b" -> " in line else "incoming-observation",
                      line.decode(errors="replace"))
        else:
            name = line.split(b">>", 1)[0]
            relevant = (name.startswith((b"monitor", b"openwindow", b"closewindow", b"movewindow"))
                        or name in (b"configreloaded", b"focusedmon", b"moveworkspace", b"moveworkspacev2", b"openlayer", b"closelayer"))
            if relevant:
                if name.startswith(b"monitor"):
                    self.monitor_counts[source] += 1
                self.emit(source, "ipc-observation", line.decode(errors="replace"))
                if name == b"openwindow" and source == "nested-ipc":
                    fields = line.split(b">>", 1)[1].decode(errors="replace").split(",", 3)
                    if len(fields) == 4 and fields[2] == "hyprland-dialog":
                        self.anr_observe(fields[0])
                elif name == b"closewindow" and source == "nested-ipc":
                    address = "0x" + line.split(b">>", 1)[1].decode().strip().removeprefix("0x")
                    for incident in self.anr_incidents:
                        if incident["address"] == address:
                            # socket2 carries no PID/generation here. A
                            # current client snapshot can already be newer.
                            incident["closeObserved"] = True
                if name == b"closelayer":
                    self.layer_close(line)

    def read(self, stream, limit=65536):
        state = self.streams[stream]
        if state["ended"]:
            return False
        try:
            data = os.read(stream if isinstance(stream, int) else stream.fileno(), limit)
        except BlockingIOError:
            return False
        if not data:
            if not self.closed:
                self.problems.add(state["source"] + ":unexpected-eof")
                self.emit(state["source"], "unexpected-eof", {"partialBytes": len(state["buffer"])})
            if state["buffer"] or state["clipped"]:
                self.problems.add(state["source"] + ":partial-final-record")
            self.emit(state["source"], "local-stream-end", dict(reason="socket-eof", windowClosed=self.closed))
            self.selector.unregister(stream)
            del self.streams[stream]
            stream.close()
            return False
        self.consume(state, data)
        self.read_bytes["sockets"] += len(data)
        return len(data)

    def consume(self, state, data):
        if self.closed:
            # Keep the acquired reader through group teardown. Later bytes
            # are read volume only, outside the recorded observation window.
            return
        # Long original log lines stay intact in their original file.
        # No clipped value becomes an observation.
        for part in data.splitlines(keepends=True):
            if not state["buffer"] and not state["clipped"]:
                state["line_start"] = state.get("byte_cursor", 0)
            state["byte_cursor"] = state.get("byte_cursor", 0) + len(part)
            if state["clipped"]:
                if part.endswith(b"\n"):
                    state["clipped"] = False
                continue
            if len(state["buffer"]) + len(part) > CAP_LINE:
                self.problems.add(state["source"] + ":truncated")
                state["buffer"] = b""
                state["clipped"] = not part.endswith(b"\n")
                continue
            state["buffer"] += part
            if part.endswith(b"\n"):
                self.line(state, state["buffer"].rstrip(b"\r\n"))
                state["buffer"] = b""

    def drain(self):
        if self.notify_fd is not None:
            queued = array.array("i", [0])
            fcntl.ioctl(self.notify_fd, termios.FIONREAD, queued, True)
            remaining = queued[0]
            while remaining > 0:
                consumed = self.notifications(min(remaining, 65536))
                if not consumed:
                    break
                remaining -= consumed
        for stream, state in list(self.streams.items()):
            if "path" in state:
                self.read_file(stream)
                continue
            if state["ended"]:
                continue
            # Snapshot the kernel's queued byte count. A busy socket
            # cannot extend this drain with later arrivals. FIONREAD is a
            # Linux pipe/socket read, inside the existing Linux sandbox.
            queued = array.array("i", [0])
            try:
                fd = stream if isinstance(stream, int) else stream.fileno()
                fcntl.ioctl(fd, termios.FIONREAD, queued, True)
                remaining = queued[0]
                while remaining > 0:
                    consumed = self.read(stream, min(remaining, 65536))
                    if not consumed:
                        break
                    remaining -= consumed
            except OSError as error:
                self.problems.add(state["source"] + ":drain-unavailable")
                self.emit(state["source"], "drain-unavailable", str(error))

    def run(self):
        signal.signal(signal.SIGTERM, lambda *_: self.interrupt("signal-TERM"))
        signal.signal(signal.SIGINT, lambda *_: self.interrupt("signal-INT"))
        signal.signal(signal.SIGHUP, lambda *_: self.interrupt("signal-HUP"))
        try:
            while not self.stopping:
                for key, _ in self.selector.select():
                    kind, stream = key.data
                    if kind == "control":
                        self.control()
                    elif kind == "notify":
                        self.notifications()
                    else:
                        self.read(stream)
            # Drain only bytes already available at stop. socket2 supplies
            # no flush acknowledgement, so later delivery remains unknown.
            self.drain()
        finally:
            for directory in list(self.row_handles):
                self.row_release(directory)
            for native in self.native_handles.values():
                if native["handle"] is not None:
                    os.close(native["handle"])
            self.native_handles.clear()
            for fd in self.anr_handles.values():
                os.close(fd)
            self.anr_handles.clear()
            local_finish = self.stop_reason in ("world-exit:0", "world-exit:1", "world-exit:77") if self.outcome_authority else self.stop_reason == "normal"
            if not local_finish:
                self.problems.add("interrupted:" + self.stop_reason)
            if not self.closed:
                self.problems.add("window-end:missing")
            if not self.bound:
                self.problems.add("nested-binding:missing")
            if not any(registration["kind"] == "wayland" and registration["launch"] is not None
                       for registration in self.registrations.values()):
                self.problems.add("wayland-producer:missing")
            if self.scope is None:
                self.problems.add("scope:missing")
            expected = self.scope is not None and self.scope["displayRequired"]
            required_instances = []
            if expected:
                if self.display_registration is None:
                    self.problems.add("display-registration:missing")
                for instance, state in self.probe_states.items():
                    if state["registration"] == self.display_registration:
                        required_instances.append(instance)
                if not required_instances:
                    self.problems.add("probe:missing")
                for instance in required_instances:
                    registration = self.probe_states[instance]["registration"]
                    seen = {(producer, kind) for key, identity, producer, kind in self.observations
                            if key == registration and identity == instance}
                    if ("Probe", "arm") not in seen:
                        self.problems.add("probe:arm-missing:" + instance)
                    for producer in ("MonitorState", "Compositor", "HyprlandLayer", "HyprlandLayer.reloader", "Quickshell/Hyprland"):
                        if (producer, "initial-sample") not in seen:
                            self.problems.add("probe:producer-missing:" + producer)
                    if self.probe_states[instance]["kind"] != "stopped":
                        self.problems.add("probe:interrupted:" + instance)
                    if self.shell_pids.get(instance.split("/", 1)[0]) != registration:
                        self.problems.add("probe:launch-unbound:" + instance)
            # Occurrence is not collection integrity. Public producers can
            # report zero changes after a refusal or an unchanged input.
            facts = {}
            for label, producer, kind in (("phase-token-deadline", "fact", "trial-state-publication"),
                                           ("trial-acceptance-publication", "fact", "accepted-state-publication"),
                                           ("queue-completion", "fact", "queue-process-completion"),
                                           ("actual-layer-reload", "fact", "reloader-exit")):
                observed = self.fact_counts[(self.display_registration, producer, kind)]
                facts[label] = dict(status="scope-unavailable" if self.scope is None else "not-requested" if not expected else "observed" if observed else "not-observed",
                                    observationCount=observed,
                                    limit="initial samples are not historical events; zero observations prove no product success; reloader exit is command exit, not successful configuration application")
            facts["outgoing-display-requests-and-replies"] = dict(
                status="scope-unavailable" if self.scope is None else "not-requested" if not expected else "observed" if self.request_counts["display-request"] and self.request_counts["display-reply"] else "not-observed",
                counts=dict(self.request_counts), limit="outgoing requests/replies are not incoming acceptance or completion")
            facts["public-wayland-configure"] = dict(status="observed" if self.configure_seen else "not-observed",
                limit="owned launch diagnostic output only; protocol connection identity unresolved")
            facts["nested-monitor-ipc"] = dict(status="observed" if self.monitor_counts["nested-ipc"] else "not-observed",
                observationCount=self.monitor_counts["nested-ipc"], limit="public socket2 receipt only; no upstream delivery acknowledgement")
            for registration in self.registrations.values():
                if registration["state"] == "pending":
                    self.problems.add("registration:launch-missing:" + registration["key"])
            for stream, state in list(self.streams.items()):
                if state["buffer"] or state["clipped"]:
                    self.problems.add(state["source"] + ":partial-final-record")
                if "path" in state:
                    self.retire_log(stream, "final-producer-group-teardown")
                else:
                    stream.close()
            # Prefix counters and RUSAGE_SELF are sampled here, before
            # terminal serialization/write. Linux ru_maxrss is peak KiB.
            # https://docs.python.org/3/library/resource.html
            # https://man7.org/linux/man-pages/man2/getrusage.2.html
            usage = resource.getrusage(resource.RUSAGE_SELF)
            cost = dict(samplePoint="after final drains and stream-end records, before terminal serialization",
                        prefixRecordEvents=self.events, prefixRecordBytes=self.bytes,
                        readBytes=dict(self.read_bytes), userCpuSeconds=usage.ru_utime,
                        systemCpuSeconds=usage.ru_stime, peakResidentKiB=usage.ru_maxrss,
                        scope="collector process threads only; excludes children, terminal serialization/write, exit and retention",
                        productLatencyAndObserverEffect="unmeasured")
            self.emit("recorder", "terminal", dict(localRecord="complete" if not self.problems else "incomplete",
                      problems=sorted(self.problems), stopReason=self.stop_reason,
                      declaredScope=self.scope, requiredDisplayRegistration=self.display_registration,
                      factAvailability=facts,
                      displayOutcome="scope-unavailable" if self.scope is None else "not-requested" if not expected else "facts-observed" if not self.problems and all(f["status"] == "observed" for f in facts.values()) else "not-established",
                      observationCost=cost,
                      upstreamDelivery="unknown: no socket2 acknowledgement or terminal marker",
                      configureAttribution="owned launch output stream only; protocol connection identity unresolved",
                      productResult=dict(authority=self.outcome_authority, scope="driver-owned managed attempt; this terminal contains local collection facts") if self.outcome_authority else "separate original smoke verdict"), terminal=True)
            self.output.close()
            self.server.close()
            self.selector.close()
            if self.notify_fd is not None:
                os.close(self.notify_fd)

    def interrupt(self, reason):
        self.stop_reason = reason
        self.stopping = True
        raise SystemExit(1)

if __name__ == "__main__":
    if sys.argv[1] == "serve":
        Record(sys.argv[2], *sys.argv[3:]).run()
    elif sys.argv[1] == "read":
        print(json.dumps(read_record(sys.argv[2])))
    elif sys.argv[1] == "retain":
        retain_record(*sys.argv[2:])
    elif sys.argv[1] == "complete":
        complete_record(*sys.argv[2:])
    elif sys.argv[1] == "wait-scan":
        try:
            wait_scan_receipt(*sys.argv[2:])
        except (OSError, ValueError, TypeError, KeyError) as error:
            print("failed", str(error), flush=True)
            sys.exit(1)
    else:
        try:
            print(request(sys.argv[2], *sys.argv[3:]))
        except OperationFailure as error:
            print("display-record: operation=failed cause=" + str(error), file=sys.stderr)
            sys.exit(74)
        except (OSError, ValueError, RuntimeError) as error:
            print("display-record: unavailable=" + str(error), file=sys.stderr)
            sys.exit(1)
PY
}
