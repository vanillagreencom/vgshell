#!/usr/bin/env bash
# loads: bin/lib/qml-library.js shell/Core/MonitorLogic.js -- the Extend fixture asks Node for the lease plan from Python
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
if sys.argv[3:] in (["-j", "workspaces"], ["-j", "clients"]):
    print((root / (sys.argv[4] + ".json")).read_text())
    sys.exit(0)
if sys.argv[3:5] == ["output", "create"]:
    assert sys.argv[5:] == ["headless", "VGS-EXTEND-10-20-1"]
    (root / "created").touch()
    values = json.loads(state.read_text())
    fixture = json.loads((root / "create.json").read_text())
    values[0].update(fixture["original"])
    values.append(dict(values[0], name=sys.argv[6], id=len(values), make="", model="", serial="",
                       focused=False, **fixture["output"]))
    # The unnamed rule applies only when the connector has no named rule.
    if (root / "named").exists():
        # Hyprland 0.57.2 chose 2 on the nested headless output without
        # an explicit scale. A fixture can still override the readback.
        if "scale" not in fixture["output"]:
            values[-1]["scale"] = 1 if "scale = 1," in (root / "named").read_text() else 2
    else:
        values[-1].update(fixture["unnamed"])
    state.write_text(json.dumps(values))
    if (root / "hold").exists():
        (root / "applying").touch()
        while not (root / "continue").exists():
            time.sleep(0.01)
    print("ok")
    sys.exit(0)
if sys.argv[3:5] == ["output", "remove"]:
    assert sys.argv[5:] == ["VGS-EXTEND-10-20-1"]
    values = json.loads(state.read_text())
    assert [row["name"] for row in values].count(sys.argv[5]) == 1
    if not any(row["name"] == sys.argv[5] and not row["disabled"] and row["mirrorOf"] == "none"
               for row in values):
        print("output not found")
        sys.exit(0)
    if not (root / "leak").exists():
        values = [row for row in values if row["name"] != sys.argv[5]]
        if (root / "blackout").exists():
            values = [dict(values[0], name="FALLBACK", id=9)]
        for row in values:
            if row["name"] == "DP-3":
                # The compositor closes the gap to the left of the new peer.
                row["x"] = 1280
        state.write_text(json.dumps(values))
        if not (root / "strand").exists():
            lit = next(row for row in values if not row["disabled"])
            for file, placement in (("clients", {"monitor": lit["id"]}),
                                    ("workspaces", {"monitor": lit["name"], "monitorID": lit["id"]})):
                path = root / (file + ".json")
                path.write_text(json.dumps([dict(row, **placement) for row in json.loads(path.read_text())]))
    print("ok")
    sys.exit(0)
assert len(sys.argv) == 5 and sys.argv[3] == "eval"
operation = sys.argv[4]
if operation.startswith('hl.monitor({ output = "VGS-EXTEND-10-20-1", '):
    assert operation.endswith('disabled = false, mirror = "" })')
    if (root / "rule-refused").exists():
        print("refused")
        sys.exit(0)
    (root / "named").write_text(operation)
    if (root / "rule-unread").exists():
        (root / "unread").touch()
    print("ok")
    sys.exit(0)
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
if operation == "restore":
    if (root / "peer-unplugged").exists():
        values.pop(1)
    if (root / "peer-moved").exists():
        values[1]["x"] = 1800
    if (root / "stranded").exists():
        values.pop(1)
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


PEER_CHANGES = {"peer-unplugged": [original], "peer-moved": [original, dict(peer, x=1800)]}


def place(root, display):
    (root / "workspaces.json").write_text(json.dumps([{"address": "2", "monitor": display["name"],
                                                       "monitorID": display["id"]}]))
    (root / "clients.json").write_text(json.dumps([{"address": "0x42", "mapped": True,
                                                    "workspace": {"address": "2"}, "monitor": display["id"]}]))


def case(label, scenario):
    root = scratch / label
    root.mkdir()
    state = root / "outputs.json"
    missing = scenario in ("unplug", "replug", "replacement")
    outputs = [original, peer] if missing or scenario in PEER_CHANGES or scenario == "stranded" else [original]
    state.write_text(json.dumps(outputs))
    (root / "workspaces.json").write_text("[]")
    (root / "clients.json").write_text("[]")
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
                if scenario == "stranded":
                    place(root, peer)
                    (root / scenario).touch()
                    release()
                    assert worker.wait(timeout=6) == 75
                    assert read_status() == "pending" and journal.exists()
                    assert json.loads(state.read_text()) == [original]
                    place(root, original)
                    checked("released")
                    recovered("idle", 0)
                elif scenario in PEER_CHANGES:
                    place(root, original)
                    (root / scenario).touch()
                    release()
                    assert worker.wait(timeout=6) == 0, status.read_text()
                    checked("released")
                    recovered("idle", 0)
                elif scenario == "release":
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
                assert json.loads(state.read_text()) == PEER_CHANGES.get(scenario, [original])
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


# Changes to the original display, the new display's geometry, and any
# changes to the original during creation.
CREATED = {"width": 1920, "height": 1080, "x": 1280, "y": 0, "transform": 0}
ACCEPTED = {
    # 2560 / 1.6666666 is just above 1536, the edge the compositor uses.
    "scaled": ({"width": 2560, "height": 1600, "scale": 1.6666666}, {"x": 1536, "scale": 1.5}, {}),
    "left": ({}, {"x": -1920}, {}),
    "other-mode": ({}, {"width": 2560, "height": 1440, "refreshRate": 144}, {}),
    "rotated-original": ({"transform": 1}, {"x": 800}, {}),
}
REFUSED = {
    "overlap": ({}, {"x": 1279}, {}),
    "sideways": ({}, {"transform": 1}, {}),
    "original-moved": ({}, {}, {"x": 1920}),
}
UNNAMED = {"unnamed-mirror": {"mirrorOf": "0"}, "unnamed-disabled": {"disabled": True}}
PRECREATE_REFUSED = ("missing-rule", "rule-refused", "rule-unread")
# The reason a refused Extend reports is its first failure, never the
# cleanup that followed it.
REFUSAL = {"overlap": "extend-readback", "sideways": "extend-readback", "original-moved": "layout-changed",
           "missing-rule": "plan-lua", "rule-refused": "eval-refused", "rule-unread": "compositor-unread"}
# How the user's own displays can change while Extend runs, and how the
# lease then ends.
CHANGED = {
    "unplugged": (lambda first, *rest: [*rest], "release"),
    "disabled": (lambda first, *rest: [dict(first, disabled=True), *rest], "guard"),
    "moved": (lambda first, *rest: [dict(first, x=-40, scale=1.25), *rest], "release"),
}


def extend_case(scenario):
    root = scratch / ("extend-" + scenario)
    root.mkdir()
    lease = "10-20-1"
    name = "VGS-EXTEND-" + lease
    outputs = root / "outputs.json"
    fields, created, moved = {**ACCEPTED, **REFUSED}.get(scenario, ({}, {}, {}))
    base = dict(original, focused=True, activeWorkspace={"address": "1"})
    base.update(fields)
    before = [base]
    if scenario in CHANGED:
        before.append(dict(peer, x=1280, focused=False))
        created = {"x": 2560}
    outputs.write_text(json.dumps(before))
    (root / "create.json").write_text(json.dumps({"original": moved, "output": dict(CREATED, **created),
                                                 "unnamed": UNNAMED.get(scenario, {})}))
    spaces = root / "workspaces.json"
    clients = root / "clients.json"
    spaces.write_text("[]")
    clients.write_text("[]")
    leases = root / "leases"
    journal = leases / "fixture.journal.json"
    status = leases / "fixture.status.json"
    env = dict(os.environ, PATH=f"{scratch / 'lease-bin'}:{os.environ['PATH']}",
               HYPRLAND_INSTANCE_SIGNATURE="fixture", LEASE_FIXTURE=str(root))
    plan = json.loads(subprocess.check_output(["node", "-e", """
const root = process.argv[1];
const logic = require(root + "/bin/lib/qml-library.js").load(root + "/shell/Core/MonitorLogic.js");
const outputs = JSON.parse(require("fs").readFileSync(0, "utf8"));
console.log(JSON.stringify(logic.extendPlan(outputs, process.argv[2])));
""", str(Path(guard).parents[1]), name], input=json.dumps([dict(row, mirrorOf=None) for row in before]),
        text=True, timeout=5))
    if scenario == "missing-rule":
        del plan["apply"]

    def args(verb, *extra):
        return [guard, verb, str(leases), "fixture", *extra]

    def run(verb, *extra, code=0):
        result = subprocess.run(args(verb, *extra), env=env, capture_output=True, text=True, timeout=6)
        assert result.returncode == code, result
        return json.loads(result.stdout) if result.stdout else None

    def listed():
        return json.loads(outputs.read_text())

    def held():
        assert journal.exists() and json.loads(status.read_text())["state"] == "pending"

    def settled(expected):
        assert run("--lease-recover") == {"state": "idle"}
        assert json.loads(status.read_text())["state"] == "released"
        assert listed() == expected and not journal.exists()

    if scenario == "hold":
        (root / "hold").touch()
    if scenario in PRECREATE_REFUSED:
        (root / scenario).touch()
    with subprocess.Popen([sys.executable, "-c", "import sys; sys.stdin.read()"],
                          stdin=subprocess.PIPE) as shell:
        worker = subprocess.Popen(args("--lease", str(shell.pid), lease, json.dumps(plan)), env=env)
        try:
            if scenario in REFUSED or scenario in PRECREATE_REFUSED:
                assert worker.wait(timeout=6) == 1
                assert json.loads(status.read_text()) == {"id": lease, "state": "refused", "reason": REFUSAL[scenario]}
                assert listed() == [dict(base, **moved)] and not journal.exists()
                assert (root / "created").exists() == (scenario in REFUSED)
                assert run("--lease-recover") == {"state": "idle"}
                return
            if scenario == "hold":
                until((root / "applying").exists)
                worker.kill()
                worker.wait(timeout=5)
                assert run("--lease-recover", code=75) == {"state": "busy"}
                (root / "continue").touch()
                until(lambda: subprocess.run(args("--lease-recover"), env=env, capture_output=True,
                                             timeout=5).returncode == 0)
                settled([base])
                return
            until(lambda: status.exists() and json.loads(status.read_text())["state"] == "active")
            assert run("--lease-check", lease) == {"id": lease, "state": "active", "output": name}
            saved = json.loads(journal.read_text())
            assert saved["origin"] == {"monitor": "DP-1", "workspace": "1"}
            assert saved["plan"] == {key: plan[key] for key in ("kind", "before", "output")}
            leased = listed()[-1]
            if scenario in UNNAMED:
                assert leased["scale"] == 1, leased
            assert not leased["disabled"] and leased["mirrorOf"] == "none"

            if scenario in CHANGED:
                # The compositor claims a removal that never was, with no
                # window to show it. Then the connector goes and leaves
                # its window behind.
                change, end = CHANGED[scenario]
                left = change(*before)
                outputs.write_text(json.dumps([*left, leased]))
                (root / "leak").touch()
                if end == "guard":
                    worker.kill()
                    worker.wait(timeout=5)
                    assert run("--lease-check", lease) == {"id": lease, "state": "pending"}
                else:
                    run("--lease-release", lease)
                    assert worker.wait(timeout=6) == 75
                held()
                assert listed() == [*left, leased]
                (root / "leak").unlink()
                (root / "strand").touch()
                place(root, leased)
                assert run("--lease-recover", code=75) == {"state": "pending"}
                held()
                assert listed() == left
                place(root, next(row for row in left if not row["disabled"]))
                assert run("--lease-check", lease) == {"id": lease, "state": "released", "reason": "removed"}
                settled(left)
                return
            if scenario == "dark":
                # The leased output is the last one lit, so it stays. Then
                # the last display goes just as the output is removed.
                outputs.write_text(json.dumps([leased]))
                run("--lease-release", lease)
                assert worker.wait(timeout=6) == 75
                held()
                assert listed() == [leased]
                outputs.write_text(json.dumps([base, leased]))
                (root / "blackout").touch()
                assert run("--lease-recover", code=75) == {"state": "pending"}
                held()
                assert [row["name"] for row in listed()] == ["FALLBACK"]
                outputs.write_text(json.dumps([base]))
                settled([base])
                return
            place(root, leased)
            expected = [base]
            if scenario == "hotplug":
                added = dict(peer, id=2, name="DP-3", x=3200)
                outputs.write_text(json.dumps([*listed(), added]))
                expected.append(dict(added, x=1280))
            if scenario == "owner":
                shell.stdin.close()
            elif scenario in ("guard", "replacement"):
                worker.kill()
            else:
                run("--lease-release", lease)
            assert worker.wait(timeout=6) == (-9 if scenario in ("guard", "replacement") else 0)
            if scenario == "replacement":
                changed = [base, dict(leased, id=2)]
                outputs.write_text(json.dumps(changed))
                assert run("--lease-recover", code=75) == {"state": "pending"}
                held()
                assert listed() == changed
                return
            settled(expected)
            assert json.loads(clients.read_text())[0]["monitor"] == 0
        finally:
            (root / "continue").touch()
            if worker.poll() is None:
                worker.kill()
                worker.wait(timeout=5)
            if not shell.stdin.closed:
                shell.stdin.close()


for label, scenario in (
    ("lease-stop", "release"),
    ("lease-peer-unplugged", "peer-unplugged"),
    ("lease-peer-moved", "peer-moved"),
    ("lease-stranded", "stranded"),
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
for scenario in (*UNNAMED, *PRECREATE_REFUSED, "release", "owner", "guard", "hold", "hotplug", "replacement",
                 "dark", *CHANGED, *ACCEPTED, *REFUSED):
    extend_case(scenario)
    print(f"  ok    extend-{scenario}")
PY

if (( failures > 0 )); then
  printf 'test-display-guard: %s failing\n' "$failures"
  exit 1
fi
printf 'test-display-guard: ok\n'
