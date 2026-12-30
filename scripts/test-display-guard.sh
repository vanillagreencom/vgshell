#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
GUARD="$ROOT/bin/vgshell-display-guard"
SCRATCH="$(mktemp -d)" || exit 1
mkdir -p -- "$SCRATCH/bin"
trap 'rm -rf -- "${SCRATCH:?}"' EXIT

cat >"$SCRATCH/bin/hyprctl" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"$HYPRCTL_LOG"
if [[ $* == *"monitors all"* ]]; then
  printf '%s\n' "$HYPRCTL_MONITORS"
else
  printf 'ok\n'
fi
SH
chmod +x "$SCRATCH/bin/hyprctl"

failures=0
check() {
  local name=$1 got=$2 want=$3
  if [[ $got == "$want" ]]; then
    printf '  ok    %s\n' "$name"
  else
    failures=$((failures + 1))
    printf '  FAIL  %s\n        got  %s\n        want %s\n' "$name" "$got" "$want"
  fi
}

export PATH="$SCRATCH/bin:$PATH"
export HYPRCTL_LOG="$SCRATCH/hyprctl.log"
# The fields the read-back compares, as `hyprctl -j monitors all` prints
# them: DP-1 on and mirroring nothing.
ONE='[{"id":0,"name":"DP-1","description":"Dell U2720Q 8YT","width":100,"height":100,"refreshRate":60,"scale":1,"transform":0,"disabled":false,"mirrorOf":"none"}]'
export HYPRCTL_MONITORS=$ONE

# readback RESTORE_JSON MONITORS: the guard's read-back verdict for a
# restore of RESTORE_JSON when Hyprland then lists MONITORS. GUARD_COPY
# runs in place of the guard when set.
readback() {
  : >"$SCRATCH/token"
  HYPRCTL_MONITORS=$2 "${GUARD_COPY:-$GUARD}" "$(date +%s)" "$SCRATCH/token" "sig" 'hl.monitor({ output = "DP-2", scale = 1 })' "$1" | grep -o 'readback=[^ ]*'
}

: >"$SCRATCH/token"
: >"$HYPRCTL_LOG"
"$GUARD" "$(date +%s)" "$SCRATCH/token" "sig" 'hl.monitor({ output = "DP-1", scale = 1 })' '{"DP-1":{"scale":1}}' >"$SCRATCH/revert.out"
check "deadline reverts" "$(wc -l <"$HYPRCTL_LOG")" "2"
check "deadline log" "$(cut -d' ' -f1 <"$SCRATCH/revert.out")" "display-guard:"
check "deadline readback compares" "$(grep -o 'readback=[^ ]*' "$SCRATCH/revert.out")" "readback=match"

: >"$SCRATCH/token"
mv -- "$SCRATCH/token" "$SCRATCH/token.keep"
: >"$HYPRCTL_LOG"
"$GUARD" "$(date +%s)" "$SCRATCH/token" "sig" 'hl.monitor({ output = "DP-1", scale = 1 })' >"$SCRATCH/keep.out"
check "keep wins before deadline" "$(wc -l <"$HYPRCTL_LOG")" "0"
check "keep log" "$(cat "$SCRATCH/keep.out")" "display-guard: token=kept path=$SCRATCH/token"

: >"$SCRATCH/token"
: >"$HYPRCTL_LOG"
(
  "$GUARD" "$(( $(date +%s) + 1 ))" "$SCRATCH/token" "sig" 'hl.monitor({ output = "DP-1", scale = 1 })' >"$SCRATCH/killed-parent.out"
) &
guard_pid=$!
sleep 0.1
wait "$guard_pid"
check "guard outlives its launcher wait" "$(wc -l <"$HYPRCTL_LOG")" "2"

MIRRORED='[{"id":0,"name":"DP-1","description":"Dell U2720Q 8YT","width":100,"height":100,"refreshRate":60,"scale":1,"transform":0,"disabled":false,"mirrorOf":"none"},{"id":1,"name":"DP-2","description":"","width":100,"height":100,"refreshRate":60,"scale":1,"transform":0,"disabled":false,"mirrorOf":"0"}]'
UNMIRRORED=${MIRRORED/\"mirrorOf\":\"0\"/\"mirrorOf\":\"none\"}
OFF=${ONE/\"disabled\":false/\"disabled\":true}
# rows: name|restore JSON|monitors|verdict
while IFS='|' read -r name restore monitors want; do
  check "readback: $name" "$(readback "$restore" "${!monitors}")" "readback=$want"
done <<'ROWS'
a mirror by description matches|{"DP-2":{"mirror":"desc:Dell U2720Q 8YT"}}|MIRRORED|match
a mirror by connector matches|{"DP-2":{"mirror":"DP-1"}}|MIRRORED|match
a mirror Hyprland dropped mismatches|{"DP-2":{"mirror":"DP-1"}}|UNMIRRORED|mismatch
a mirror onto another output mismatches|{"DP-2":{"mirror":"DP-3"}}|MIRRORED|mismatch
a mirror Hyprland kept mismatches a rule with none|{"DP-2":{"scale":1}}|MIRRORED|mismatch
an output left off mismatches a rule that turns it on|{"DP-1":{"scale":1}}|OFF|mismatch
an output off matches a rule that turns it off|{"DP-1":{"disabled":true}}|OFF|match
ROWS

for mutant in never-reverts restores-before-claim ignores-mirror ignores-disabled ignores-kept-mirror; do
  copy="$SCRATCH/$mutant"
  cp -- "$GUARD" "$copy"
  case $mutant in
    never-reverts) python3 - "$copy" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
s = s.replace('hyprctl --instance "$instance" eval "$restore_lua" >/dev/null || eval_status=$?', ': || eval_status=$?')
p.write_text(s)
PY
      ;;
    restores-before-claim) python3 - "$copy" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
s = s.replace('if ! mv -- "$token" "$claim" 2>/dev/null; then', 'hyprctl --instance "$instance" eval "$restore_lua" >/dev/null || true\nif ! mv -- "$token" "$claim" 2>/dev/null; then')
p.write_text(s)
PY
      ;;
    ignores-mirror|ignores-disabled|ignores-kept-mirror) python3 - "$copy" "$mutant" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
needle = {
    "ignores-mirror": 'ok = ok and target is not None and rule["mirror"] in (target["name"], "desc:" + target["description"])',
    "ignores-disabled": 'ok = ok and row.get("disabled") == rule.get("disabled", False)',
    "ignores-kept-mirror": 'ok = ok and row.get("mirrorOf") == "none"',
}[sys.argv[2]]
assert s.count(needle) == 1, needle
p.write_text(s.replace(needle, "pass"))
PY
      ;;
  esac
  chmod +x "$copy"
  case $mutant in
    ignores-mirror)
      check "control $mutant is detected" "$(GUARD_COPY=$copy readback '{"DP-2":{"mirror":"DP-1"}}' "$UNMIRRORED")" "readback=match"
      continue ;;
    ignores-disabled)
      check "control $mutant is detected" "$(GUARD_COPY=$copy readback '{"DP-1":{"scale":1}}' "$OFF")" "readback=match"
      continue ;;
    ignores-kept-mirror)
      check "control $mutant is detected" "$(GUARD_COPY=$copy readback '{"DP-2":{"scale":1}}' "$MIRRORED")" "readback=match"
      continue ;;
  esac
  : >"$SCRATCH/token"
  : >"$HYPRCTL_LOG"
  "$copy" "$(date +%s)" "$SCRATCH/token" "sig" 'hl.monitor({ output = "DP-1", scale = 1 })' >/dev/null
  case $mutant in
    never-reverts) check "control $mutant is detected" "$(grep -c 'eval' "$HYPRCTL_LOG" || true)" "0" ;;
    restores-before-claim) check "control $mutant is detected" "$(grep -c 'eval' "$HYPRCTL_LOG" || true)" "2" ;;
  esac
done

# The lease calls only this compositor stand-in. It owns the mode, and can
# hold an eval after the guard dies to check which process keeps the lock.
mkdir -- "$SCRATCH/lease-bin"
cat >"$SCRATCH/lease-bin/hyprctl" <<'PY'
#!/usr/bin/env python3
import json
import os
import sys
import time
from pathlib import Path

assert sys.argv[1:3] == ["--instance", "fixture"]
root = Path(os.environ["LEASE_FIXTURE"])
state = root / "outputs.json"
if sys.argv[3:] == ["-j", "monitors", "all"]:
    if (root / "unread").exists():
        sys.exit(1)
    print(state.read_text())
    sys.exit(0)
assert len(sys.argv) == 5 and sys.argv[3] == "eval"
operation = sys.argv[4]
assert operation in ("fill", "restore")
with (root / "evals").open("a") as log:
    print(operation, file=log)
if operation == "fill" and (root / "hold").exists():
    (root / "applying").touch()
    until = time.monotonic() + 4
    while not (root / "continue").exists():
        if time.monotonic() >= until:
            sys.exit(1)
        time.sleep(0.01)
values = json.loads(state.read_text())
values[0]["width"] = 1600 if operation == "fill" else 1280
values[0]["height"] = 900 if operation == "fill" else 800
next_state = root / "outputs.next"
next_state.write_text(json.dumps(values))
next_state.replace(state)
print("ok")
PY
chmod +x "$SCRATCH/lease-bin/hyprctl"

python3 - "$GUARD" "$SCRATCH" <<'PY'
import json
import os
import subprocess
import sys
import time
from pathlib import Path

guard = sys.argv[1]
scratch = Path(sys.argv[2])
original = {
    "id": 0, "name": "DP-1", "description": "Test output", "make": "Test",
    "model": "DP", "serial": "original", "width": 1280, "height": 800,
    "refreshRate": 60, "scale": 1, "x": 0, "y": 0, "transform": 0,
    "disabled": False, "mirrorOf": "none",
}
peer = dict(original, id=1, name="DP-2", serial="peer", x=1600)
plan = json.dumps({
    "before": [dict(original, mirrorOf=None)], "output": "DP-1",
    "mode": {"width": 1600, "height": 900, "refresh": 60},
    "apply": "fill", "restore": "restore",
})


def until(condition):
    deadline = time.monotonic() + 5
    while not condition():
        if time.monotonic() >= deadline:
            raise AssertionError("the fixture never acknowledged the operation")
        time.sleep(0.02)


def case(label, scenario):
    root = scratch / label
    root.mkdir()
    state = root / "outputs.json"
    missing = scenario in ("unplug", "replug", "replacement")
    outputs = [original, peer] if missing else [original]
    state.write_text(json.dumps(outputs))
    launch_plan = json.loads(plan)
    launch_plan["before"] = [dict(row, mirrorOf=None) for row in outputs]
    calls = root / "evals"
    calls.touch()
    leases = root / "leases"
    journal = leases / "fixture.journal.json"
    status = leases / "fixture.status.json"
    env = dict(os.environ, PATH=f"{scratch / 'lease-bin'}:{os.environ['PATH']}",
               HYPRLAND_INSTANCE_SIGNATURE="fixture", LEASE_FIXTURE=str(root))

    def args(verb, *extra):
        return [guard, verb, str(leases), "fixture", *extra]

    def command(verb, *extra):
        return subprocess.run(args(verb, *extra), env=env, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True, timeout=5)

    def read_status():
        try:
            return json.loads(status.read_text())["state"]
        except FileNotFoundError:
            return ""

    def recovered(state, code):
        result = command("--lease-recover")
        assert result.returncode == code, result
        expected = {"state": state}
        if state == "absent":
            expected["output"] = "DP-1"
        assert json.loads(result.stdout) == expected, result

    def release():
        result = command("--lease-release", "case")
        assert result.returncode == 0, result

    def checked(state, lease="case"):
        result = command("--lease-check", lease)
        assert result.returncode == 0, result
        report = json.loads(result.stdout)
        assert report["id"] == lease and report["state"] == state, report
        if state == "absent":
            assert report["output"] == "DP-1", report

    if scenario == "early":
        release()
    if scenario == "late":
        checked("refused")
    if scenario == "stale":
        state.write_text(json.dumps([dict(original, x=10)]))
    if scenario == "child":
        (root / "hold").touch()

    # The shell owner's exit comes from its own stdin EOF. Neither test
    # cleanup nor the guard has to signal a process it did not create.
    with subprocess.Popen([sys.executable, "-c", "import sys; sys.stdin.read()"],
                          stdin=subprocess.PIPE) as shell:
        worker = subprocess.Popen(args("--lease", str(shell.pid), "case", json.dumps(launch_plan)),
                                  env=env, stdin=subprocess.DEVNULL)
        try:
            if scenario in ("early", "stale", "late"):
                assert worker.wait(timeout=5) == 1
                assert read_status() == "refused"
                assert not journal.exists()
                assert calls.read_text() == ""
                return
            if scenario == "child":
                until((root / "applying").exists)
                checked("arming")
                checked("busy", "other")
                worker.kill()
                worker.wait(timeout=5)
                try:
                    recovered("busy", 75)
                finally:
                    (root / "continue").touch()
                # The mutating child now owns the lock until the IPC call
                # returns. Recover only once we can prove its readback.
                until(lambda: json.loads(state.read_text())[0]["width"] == 1600)
                until(lambda: command("--lease-recover").returncode == 0)
                checked("released")
            else:
                until(lambda: read_status() == "active")
                checked("active")
                assert json.loads(state.read_text())[0]["width"] == 1600
                if missing:
                    leased = json.loads(state.read_text())[0]
                    state.write_text(json.dumps([peer]))
                    if scenario == "unplug":
                        release()
                        assert worker.wait(timeout=5) == 0
                    else:
                        worker.kill()
                        worker.wait(timeout=5)
                    checked("absent")
                    recovered("absent", 0)
                    assert json.loads(journal.read_text())["plan"] == launch_plan
                    assert calls.read_text().splitlines() == ["fill"]
                    # The surviving display can move while the first is
                    # absent. An unread or placeholder layout cannot settle.
                    for invalid in ([], [dict(peer, name="FALLBACK")], [dict(peer, width=0)]):
                        state.write_text(json.dumps(invalid))
                        recovered("pending", 75)
                        assert journal.exists()
                    moved = dict(peer, x=1800)
                    state.write_text(json.dumps([moved]))
                    recovered("absent", 0)
                    if scenario == "replacement":
                        leased["serial"] = "replacement"
                    state.write_text(json.dumps([leased, moved]))
                    recovered("idle", 0)
                    assert not journal.exists()
                    if scenario == "replacement":
                        assert json.loads(state.read_text()) == [leased, moved]
                        assert calls.read_text().splitlines() == ["fill"]
                    else:
                        assert json.loads(state.read_text()) == [original, moved]
                        assert calls.read_text().splitlines() == ["fill", "restore"]
                    return
                if scenario == "release":
                    release()
                    assert worker.wait(timeout=5) == 0
                elif scenario == "owner":
                    shell.stdin.close()
                    shell.wait(timeout=5)
                    assert worker.wait(timeout=5) == 0
                else:
                    worker.kill()
                    worker.wait(timeout=5)
                    if scenario == "unread":
                        (root / "unread").touch()
                        checked("pending")
                        recovered("pending", 75)
                        assert read_status() == "pending" and journal.exists()
                        (root / "unread").unlink()
                    if scenario == "replaced":
                        state.write_text(json.dumps([dict(original, serial="new", width=1600, height=900)]))
                    checked("released")
                    recovered("idle", 0)
            assert not journal.exists()
            assert read_status() == "released"
            if scenario == "replaced":
                assert json.loads(state.read_text())[0]["serial"] == "new"
                assert json.loads(state.read_text())[0]["width"] == 1600
                assert calls.read_text().splitlines() == ["fill"]
            else:
                assert json.loads(state.read_text()) == [original]
                assert calls.read_text().splitlines() == ["fill", "restore"]
        finally:
            if worker.poll() is None:
                (root / "continue").touch()
                release()
                try:
                    worker.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    worker.kill()
                    worker.wait(timeout=5)
            if not shell.stdin.closed:
                shell.stdin.close()


for label, scenario in (
    ("lease-stop", "release"),
    ("lease-early-stop", "early"),
    ("lease-late-launch", "late"),
    ("lease-stale-layout", "stale"),
    ("lease-shell-exit", "owner"),
    ("lease-guard-exit", "guard"),
    ("lease-active-ipc", "child"),
    ("lease-unread-recovery", "unread"),
    ("lease-replaced-output", "replaced"),
    ("lease-unplug", "unplug"),
    ("lease-replug-after-guard-exit", "replug"),
    ("lease-replacement-after-unplug", "replacement"),
):
    case(label, scenario)
    print(f"  ok    {label}")
PY

if (( failures > 0 )); then
  printf 'test-display-guard: %s failing\n' "$failures"
  exit 1
fi
printf 'test-display-guard: ok\n'
