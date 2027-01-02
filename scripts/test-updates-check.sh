#!/usr/bin/env bash
# Controls for vgs.updates/bin/check: required argv, streamed completion,
# targeted retry, one AUR read, lock ownership and probe-group cleanup.
# loads: shell/plugins/vgs.updates/* -- the world links the plugin files it lists
# loads: bin/lib/owned-group.py bin/lib/judge-files.js bin/lib/engine.js -- the temporary install links the check and VGS judge's helpers
# loads: bin/lib/self.js shell/Core/PackageManagers.js shell/Core/PackageReview.js -- the temporary install runs the real package and VGS decision code
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
check="$repo/shell/plugins/vgs.updates/bin/check"
root="$(mktemp -d)" || exit 1
mkdir -p -- "$root/bin" "$root/state" "$root/runtime" "$root/home"
mkdir -p -- "$root/bin/lib"
ln -s -- "$repo/bin/lib/qml-library.js" "$root/bin/lib/qml-library.js"
for lib in owned-group.py judge-files.js engine.js; do
  ln -s -- "$repo/bin/lib/$lib" "$root/bin/lib/$lib"
done
mkdir -p -- "$root/shell/Commons"
cp -- "$repo/shell/Commons/PageReference.js" "$root/shell/Commons/"
trap 'chmod -R u+rwx -- "${root:?}" 2>/dev/null; rm -rf -- "${root:?}"' EXIT
failures=0
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }
now_ms() { printf '%s\n' $(( $(date +%s%N) / 1000000 )); }
live_pids_from() {
  local list="$1" left=0 child
  while read -r child; do
    [[ -n $child && -d /proc/$child ]] && left=$((left + 1))
  done <"$list"
  printf '%s\n' "$left"
}
wait_no_live_pids() {
  local list="$1" deadline left
  deadline=$(( $(now_ms) + 5000 ))
  while true; do
    left="$(live_pids_from "$list")"
    [[ $left -eq 0 ]] && { printf '0\n'; return 0; }
    (( $(now_ms) < deadline )) || { printf '%s\n' "$left"; return 1; }
    sleep 0.05
  done
}
line_count() { [[ -f $1 ]] && wc -l <"$1" || printf '0\n'; }
wait_log_lines() {
  local log="$1" want="$2" deadline
  deadline=$(( $(now_ms) + 5000 ))
  while true; do
    [[ $(line_count "$log") -eq $want ]] && return 0
    (( $(now_ms) < deadline )) || return 1
    sleep 0.1
  done
}
node_dir="$(dirname -- "$(node -e 'process.stdout.write(process.execPath)')")"
run_env=(env -i HOME="$root/home" PATH="$root/bin:$node_dir:/usr/bin:/bin" XDG_CONFIG_HOME="$root/config" XDG_DATA_HOME="$root/data"
  XDG_CACHE_HOME="$root/cache" XDG_STATE_HOME="$root/state" XDG_RUNTIME_DIR="$root/runtime" LC_ALL=C)
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
record="$XDG_STATE_HOME/vgshell/updates-test"
mkdir -p -- "$record"
printf '%s %s at=%s\n' "$1" "$2" "$(date +%s%N)" >>"$record/calls"
# The start record lets the check launch self status before pkg finishes.
if [[ $1 == pkg ]]; then printf '%s\n' '{"kind":"start","sources":[]}'; fi
# Every probe must enter before any returns. The loop's bound stops a
# fixture whose peer never starts.
: >"$record/ready-$1"
for ((attempt = 0; attempt < 100; attempt++)); do
  if [[ -e $record/ready-pkg && -e $record/ready-self && -e $record/ready-plugin && -e $record/ready-theme ]]; then
    : >"$record/overlap-$1"
    break
  fi
  sleep 0.1
done
if [[ ! -e $record/overlap-$1 ]]; then echo "probe barrier: peers did not enter for $1" >&2; exit 3; fi
case "$1 $2" in
  'pkg check') ;;
  'self status') printf '{"version":"0.1.0","method":"checkout","package":null,"current":"0.1.0","latest":"0.1.0","behind":false,"step":"none","reason":null,"error":null}\n' ;;
  'plugin outdated'|'theme outdated') printf '[]\n' ;;
  *) exit 2 ;;
esac
VGSHELL
chmod 755 "$root/bin/vgshell"
if "${run_env[@]}" "$check" >/dev/null 2>"$root/missing.err"; then
  fail "check refuses without --vgshell"
elif grep -q 'updates-check: refused: vgshell=missing' "$root/missing.err"; then
  ok "check refuses without --vgshell"
else
  fail "missing --vgshell refusal text"
fi
check_record="$root/state/vgshell/updates-test"
if "${run_env[@]}" "$check" --vgshell "$root/bin/vgshell" >/dev/null &&
   [[ -e $check_record/overlap-pkg && -e $check_record/overlap-self && -e $check_record/overlap-plugin && -e $check_record/overlap-theme ]]; then
  ok "all four independent probes enter the barrier before returning"
else
  fail "an independent probe did not pass the start barrier"
fi
if [[ $(line_count "$check_record/calls") -eq 4 ]]; then ok "check runs four probes once"; else fail "check runs four probes once"; fi
# Hold the system result until the check has delivered every other result.
# The AUR producer runs the package table's real check against one paru
# stand-in, and the VGS producer uses self.js's real report decision.
# The stand-ins record their last action before exit on the same monotonic
# clock as the stdout reader, which checks order.
mkdir -p -- "$root/shell/Core"
for module in PackageManagers.js PackageReview.js ConfigLogic.js; do
  ln -s -- "$repo/shell/Core/$module" "$root/shell/Core/$module"
done
cp -- "$repo/bin/lib/self.js" "$root/bin/lib/self.js"
cp -- "$repo/bin/lib/pkg-review.js" "$repo/bin/lib/pkg-config.js" "$root/bin/lib/"
mkdir -p "$root/packaging/arch"
for recipe in "$repo"/packaging/arch/*/.SRCINFO; do
  dir="$root/packaging/arch/$(basename "$(dirname "$recipe")")"
  mkdir -p "$dir"
  cp -- "$recipe" "$dir/"
done
cat >"$root/bin/pacman" <<'PACMAN'
#!/usr/bin/env bash
set -euo pipefail
if [[ $# == 1 && $1 == -Qmq ]]; then
  printf '%s\n' vgshell-git vsys-git unrelated
elif [[ $1 == -Qq && $2 == -- ]]; then
  shift 2
  mapfile -t dependencies < <(awk '$1 == "depends" { sub(/[<>=].*/, "", $3); if (!seen[$3]++) print $3 }' "$TEST_ROOT/packaging/arch/vgshell-git/.SRCINFO")
  [[ "$*" == "${dependencies[*]}" ]] || exit 99
  for name; do
    case "$name" in vsys) echo vsys-git ;; *) echo "$name" ;; esac
  done
else
  exit 99
fi
PACMAN
chmod 755 "$root/bin/pacman"
ln -s -- "$repo/bin/vgshell-pkg" "$root/bin/vgshell-pkg"
cat >"$root/bin/mark-ended" <<'PY'
#!/usr/bin/env python3
import os
from pathlib import Path
import sys
import time

Path(os.environ["TEST_ROOT"], "ended-" + sys.argv[1]).write_text(str(time.monotonic_ns()))
PY
cat >"$root/bin/paru" <<'PARU'
#!/usr/bin/env bash
set -euo pipefail
[[ $# -eq 1 && $1 == -Qua ]]
printf 'query\n' >>"$TEST_ROOT/paru.log"
if [[ ${PARU_DEVEL_TIMEOUT:-no} == yes ]]; then
  printf 'error: timed out looking for devel update: https://example.org/tool.git\n' >&2
fi
printf 'vgshell-git 0.1.0.r2.gaaaaaaa -> latest-commit\n'
if [[ ${PART_UPDATE:-no} == yes ]]; then printf 'vsys-git 1-1 -> 2-1\n'; fi
exec mark-ended aur
PARU
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"$TEST_ROOT/stream.log"
case "$1 $2" in
  'pkg check')
    case "$*" in
      'pkg check --stream')
        printf '%s\n' '{"kind":"start","sources":["pacman","aur"]}'
        vgshell-pkg check --stream --source aur | sed -u '1d'
        IFS= read -r release <"$TEST_ROOT/release"
        [[ $release == release ]]
        printf '%s\n' '{"kind":"source","source":"pacman","row":{"source":"pacman","count":null,"packages":[],"checkedAt":1234,"error":"timeout=120"}}'
        ;;
      'pkg check --stream --source pacman')
        printf '%s\n' '{"kind":"start","sources":["pacman"]}'
        if [[ ${BAD_PKG_STREAM:-no} != yes ]]; then
          printf '%s\n' '{"kind":"source","source":"pacman","row":{"source":"pacman","count":1,"packages":[{"name":"linux","old":"1","new":"2"}],"checkedAt":2345,"error":null}}'
        fi
        ;;
      'pkg check --stream --source aur')
        exec vgshell-pkg check --stream --source aur
        ;;
      *) exit 2 ;;
    esac
    ;;
  'self status')
    [[ $* == 'self status --json --aur-result' ]]
    exec node "$TEST_ROOT/bin/lib/self.js" report json 0.1.0 package vgshell-git 0.1.0.r2.gaaaaaaa pacman bbbbbbb "${VGS_INSTALLED_FILES_CHANGED:-true}" paru - --aur-result
    ;;
  'plugin settings') printf '%s\n' '{"aurCommand":""}' ;;
  'plugin outdated'|'theme outdated')
    printf '[]\n'
    exec mark-ended "${1}s"
    ;;
  *) exit 2 ;;
esac
VGSHELL
chmod 755 "$root/bin/vgshell" "$root/bin/paru" "$root/bin/mark-ended"
mkfifo "$root/release"
if "${run_env[@]}" TEST_ROOT="$root" python3 - "$check" "$root/bin/vgshell" "$root" <<'PY'
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import time

check, command, root = sys.argv[1:]
root = Path(root)
argv = [check, "--vgshell", command]
status_path = root / "state/vgshell/updates/status.json"
prior = status_path.read_bytes()
gate = os.open(root / "release", os.O_RDWR)
with subprocess.Popen(argv, stdout=subprocess.PIPE, env=os.environ | {"PARU_DEVEL_TIMEOUT": "yes"}) as check_run:
    pending = b""
    events = []
    seen = {}
    received = {}
    fd = check_run.stdout.fileno()
    deadline = time.monotonic() + 10
    try:
        while set(seen) != {"aur", "vgs", "plugins", "themes"}:
            assert select.select([fd], [], [], max(0, deadline - time.monotonic()))[0], seen
            chunk = os.read(fd, 65536)
            received_at = time.monotonic_ns()
            assert chunk, seen
            pending += chunk
            while b"\n" in pending:
                line, pending = pending.split(b"\n", 1)
                event = json.loads(line)
                events.append(event)
                if event["kind"] == "source":
                    assert event["source"] not in seen
                    seen[event["source"]] = event["row"]
                    received[event["source"]] = received_at
                else:
                    assert event["kind"] == "start" and len(events) == 1
        assert seen["aur"]["packages"][0]["name"] == "vgshell-git", seen
        assert seen["aur"]["unchecked"] == 1 and seen["aur"]["count"] == 1, seen
        assert seen["vgs"]["note"] == {"kind": "aurUpgrade"}, seen
        assert (root / "paru.log").read_text().splitlines() == ["query"]
        for source in ("aur", "plugins", "themes"):
            ended_at = int((root / ("ended-" + source)).read_text())
            assert received[source] >= ended_at, f"{source}: delivered before its producer's end marker"
        assert status_path.read_bytes() == prior
        os.write(gate, b"release\n")
        tail, _ = check_run.communicate(timeout=10)
        assert check_run.returncode == 0
    finally:
        os.close(gate)
        if check_run.poll() is None:
            check_run.terminate()
            try:
                check_run.wait(timeout=7)
            except subprocess.TimeoutExpired:
                check_run.kill()
                check_run.wait()
events.extend(json.loads(line) for line in (pending + tail).splitlines())
assert events[0] == {"kind": "start", "sources": ["pacman", "aur", "vgs", "plugins", "themes"]}
pacman, done = events[-2:]
assert pacman["source"] == "pacman" and pacman["row"]["error"] == "timeout=120", pacman
before = json.loads(status_path.read_bytes())
assert done == {"kind": "snapshot", "snapshot": before}, done

retry = argv + ["--source", "pacman"]
log = root / "stream.log"
log.write_text("")
failed = subprocess.run(retry, env=os.environ | {"BAD_PKG_STREAM": "yes"}, capture_output=True, timeout=10)
assert failed.returncode != 0 and not any(json.loads(line)["kind"] == "snapshot" for line in failed.stdout.splitlines())
assert json.loads(status_path.read_bytes()) == before
assert log.read_text().splitlines() == ["pkg check --stream --source pacman"]
log.write_text("")
retried = subprocess.run(retry, capture_output=True, timeout=10, check=True)
assert log.read_text().splitlines() == ["pkg check --stream --source pacman"]
start, result, done = map(json.loads, retried.stdout.splitlines())
assert start == {"kind": "start", "sources": ["pacman"]}, start
assert result["row"]["packages"][0]["name"] == "linux", result
after = json.loads(status_path.read_bytes())
assert done == {"kind": "snapshot", "snapshot": after}, done
assert after["checkedAt"] == before["checkedAt"]
assert after["sources"] == [result["row"] if row["source"] == "pacman" else row for row in before["sources"]]

# The retry replaces just the partial AUR result and clears the failed lookup.
retried = subprocess.run(argv + ["--source", "aur"], capture_output=True, timeout=10, check=True)
start, result, done = map(json.loads, retried.stdout.splitlines())
assert result["source"] == "aur" and result["row"]["count"] == 1 and "unchecked" not in result["row"], result
expected = {**after, "sources": [result["row"] if row["source"] == "aur" else row for row in after["sources"]]}
assert json.loads(status_path.read_bytes()) == expected == done["snapshot"]

# The cached VGS reading answered for an earlier candidate. A retry must
# classify the current package candidate without refreshing that VGS row.
cached = {**expected, "sources": [
    {**row, "count": None, "packages": [], "error": "timeout=120"} if row["source"] == "aur" else row
    for row in expected["sources"]
]}
status_path.write_text(json.dumps(cached))
log.write_text("")
paru_log = root / "paru.log"
paru_log.write_text("")
retried = subprocess.run(argv + ["--source", "aur"], env=os.environ | {"VGS_INSTALLED_FILES_CHANGED": "false"},
                        capture_output=True, timeout=10, check=True)
assert log.read_text().splitlines() == ["pkg check --stream --source aur", "self status --json --aur-result"]
assert paru_log.read_text().splitlines() == ["query"]
start, result, done = map(json.loads, retried.stdout.splitlines())
assert start == {"kind": "start", "sources": ["aur"]}, start
assert result["kind"] == "source" and result["source"] == "aur"
assert result["row"]["count"] == 0 and result["row"]["packages"] == [] and result["row"]["error"] is None, result
expected = {**cached, "sources": [result["row"] if row["source"] == "aur" else row for row in cached["sources"]]}
assert json.loads(status_path.read_bytes()) == expected
assert done == {"kind": "snapshot", "snapshot": expected}, done
status_path.write_text(json.dumps(cached))
retried = subprocess.run(argv + ["--source", "aur"], env=os.environ | {"PART_UPDATE": "yes"},
                        capture_output=True, timeout=10, check=True)
start, result, done = map(json.loads, retried.stdout.splitlines())
assert [pkg["name"] for pkg in result["row"]["packages"]] == ["vgshell-git"], result
assert [pkg["name"] for pkg in result["vgs"]["packages"]] == ["vgshell-git", "vsys-git"], result
assert result["vgs"]["count"] == 1
assert json.loads(status_path.read_bytes()) == done["snapshot"]
PY
then
  ok "the check publishes AUR, VGS and other results before the held source and retries only its timeout"
else
  fail "the check publishes AUR, VGS and other results before the held source and retries only its timeout"
fi
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
case "$1 $2" in
  'pkg check') printf '%s\n' '{"kind":"start","sources":[]}' ;;
  'self status') printf '{"version":"0.1.0","method":"checkout","package":null,"current":"0.1.0","latest":"0.1.0","behind":false,"step":"none","reason":null,"error":null}\n' ;;
  'plugin outdated'|'theme outdated') printf '[]\n' ;;
  *) exit 2 ;;
esac
VGSHELL
# <runtime>/vgshell/updates belongs to bin/lib/pkg-review.js alone, which
# repairs it in place for review-run (scripts/fixtures/pkg-review/
# runtime-test.js). The check keeps its lock beside it and makes none. The
# control restores the lock's old place inside it.
# review_root_reading CHECK RUNTIME: CHECK's exit, and whether it left
# RUNTIME/vgshell/updates and RUNTIME/vgshell/updates-check.lock.
review_root_reading() { # CHECK RUNTIME
  local status=0 updates=no lock=no
  rm -rf -- "${root:?}/$2"
  mkdir -p -- "$root/$2"
  # env applies its assignments in order, so this runtime replaces run_env's.
  "${run_env[@]}" XDG_RUNTIME_DIR="$root/$2" "$1" --vgshell "$root/bin/vgshell" >/dev/null 2>"$root/$2.err" || status=$?
  [[ ! -e $root/$2/vgshell/updates ]] || updates=yes
  [[ ! -f $root/$2/vgshell/updates-check.lock ]] || lock=yes
  printf 'exit=%s updates=%s lock=%s\n' "$status" "$updates" "$lock"
}
got="$(review_root_reading "$check" runtime-owner)"
if [[ $got == 'exit=0 updates=no lock=yes' ]]; then ok "the check keeps its lock beside the review root and makes no review root"; else fail "the check keeps its lock beside the review root and makes no review root: $got"; fi
# The mutant sits in a copy of the plugin's layout: bin/check finds
# NormalizeCheck.js and UpdatesLogic.js beside its bin/ folder.
old_lock_plugin="$root/plugin-old-lock"
mkdir -p -- "$old_lock_plugin/bin"
ln -s -- "$repo/shell/plugins/vgs.updates/UpdatesLogic.js" "$old_lock_plugin/UpdatesLogic.js"
cp -- "$check" "$old_lock_plugin/bin/check"
python3 - "$repo/shell/plugins/vgs.updates/NormalizeCheck.js" "$old_lock_plugin/NormalizeCheck.js" <<'PY'
import pathlib, sys
source = pathlib.Path(sys.argv[1]).read_text()
old = '"vgshell/updates-check.lock"'
assert source.count(old) == 1
pathlib.Path(sys.argv[2]).write_text(source.replace(old, '"vgshell/updates/check.lock"'))
PY
chmod 755 "$old_lock_plugin/bin/check"
got="$(review_root_reading "$old_lock_plugin/bin/check" runtime-old-lock)"
if [[ $got == 'exit=0 updates=yes lock=no' ]]; then ok "control: a check that locks inside the review root fails the ownership case"; else fail "control: a check that locks inside the review root fails the ownership case: $got"; fi
missing_tree="$root/missing-page-reference"
mkdir -p -- "$missing_tree/bin/lib"
ln -s -- "$repo/bin/lib/qml-library.js" "$missing_tree/bin/lib/qml-library.js"
ln -s -- "$repo/bin/lib/judge-files.js" "$missing_tree/bin/lib/judge-files.js"
cp -- "$root/bin/vgshell" "$missing_tree/bin/vgshell"
module_status=0
"${run_env[@]}" "$check" --vgshell "$missing_tree/bin/vgshell" >"$root/module.out" 2>"$root/module.err" || module_status=$?
if [[ $module_status == 2 ]] && grep -qxF "qml-library: refused: unreadable path=$missing_tree/shell/Commons/PageReference.js error=ENOENT" "$root/module.err"; then
  ok "normalizer refuses a missing page-reference module"
else
  fail "normalizer refuses a missing page-reference module: exit=$module_status"
fi
# D107: the check deletes the failed-rebuild record outcome.json replaced,
# and no reader of it is left: the VGS row carries no note from it.
record_dir="$root/state/vgshell/updates"
printf '{"current":"0.1.0.r2.gaaaaaaa","helper":"paru","exit":1,"conflict":"quickshell"}\n' >"$record_dir/rebuild-failed.json"
"${run_env[@]}" "$check" --vgshell "$root/bin/vgshell" >"$root/migrated.out"
got_note="$(node -p 'JSON.stringify(JSON.parse(require("fs").readFileSync(process.argv[1])).sources.find(s => s.source === "vgs").note)' "$record_dir/status.json")"
if [[ ! -e $record_dir/rebuild-failed.json ]]; then ok "the check deletes the old failed-rebuild record"; else fail "the check deletes the old failed-rebuild record"; fi
if [[ $got_note == null ]]; then ok "the VGS row carries no note from the old record"; else fail "the VGS row carries no note from the old record: $got_note"; fi
# A whole check that reached no server, as in an outage NetworkManager
# reads LIMITED: the package sources and VGS fail to connect, and with no
# plugin or theme installed those rows ask no server. The check refuses
# and keeps the committed status file, so a later shell start reads the
# last results. A plugin checkout that answers its fetch commits.
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
case "$1 $2" in
  'pkg check')
    printf '%s\n' '{"kind":"start","sources":["pacman","aur"]}' \
      '{"kind":"source","source":"pacman","row":{"source":"pacman","count":null,"packages":[],"checkedAt":1234,"error":"exit=1 stderr==> ERROR: Cannot fetch updates"}}' \
      '{"kind":"source","source":"aur","row":{"source":"aur","count":null,"packages":[],"checkedAt":1234,"error":"exit=1 stderr=error: error sending request for url (https://aur.archlinux.org/rpc)"}}' ;;
  'self status') printf '{"version":"0.1.0","method":"checkout","package":null,"current":"0.1.0","latest":null,"behind":null,"step":null,"reason":null,"error":"compare=unreachable url=https://api.github.com/repos/x/y/compare/a...b"}\n' ;;
  'plugin outdated') printf '%s\n' "$TEST_PLUGINS" ;;
  'theme outdated') printf '[]\n' ;;
  *) exit 2 ;;
esac
VGSHELL
chmod 755 "$root/bin/vgshell"
# unreached_run PLUGINS: the check's exit, its first stderr line, whether
# it published a snapshot frame and whether status.json changed, with
# `plugin outdated --json` printing PLUGINS.
unreached_run() { # PLUGINS
  local status=0 before after snapshot=no changed=no
  before="$(cat -- "$record_dir/status.json")"
  "${run_env[@]}" TEST_PLUGINS="$1" "$check" --vgshell "$root/bin/vgshell" >"$root/unreached.out" 2>"$root/unreached.err" || status=$?
  after="$(cat -- "$record_dir/status.json")"
  ! grep -q '"kind":"snapshot"' "$root/unreached.out" || snapshot=yes
  [[ $before == "$after" ]] || changed=yes
  printf 'exit=%s stderr=%s snapshot=%s changed=%s\n' "$status" "$(head -n 1 "$root/unreached.err")" "$snapshot" "$changed"
}
got="$(unreached_run '[]')"
if [[ $got == 'exit=1 stderr=updates-check: refused: check=unreachable snapshot=no changed=no' ]]; then
  ok "a check that reached no server keeps the committed status"
else
  fail "a check that reached no server keeps the committed status: $got"
fi
got="$(unreached_run '[{"id":"acme.clock","behind":0,"head":"'"$(printf 'a%.0s' {1..40})"'","upstream":"'"$(printf 'a%.0s' {1..40})"'","error":null}]')"
if [[ $got == 'exit=0 stderr= snapshot=yes changed=yes' ]]; then
  ok "a plugin checkout that answers commits the check"
else
  fail "a plugin checkout that answers commits the check: $got"
fi
# Process groups: each probe's vgshell leaves a grandchild in its group. TERM
# to bin/check must reach it. The private group owner also forwards a
# parent-death signal, held by test-owned-group.py.
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
record="$XDG_STATE_HOME/vgshell/updates-test"
mkdir -p -- "$record"
[[ $1 != pkg ]] || printf '%s\n' '{"kind":"start","sources":[]}'
(sleep 60) &
echo "$!" >>"$record/grandchildren-$RUN"
wait
VGSHELL
chmod 755 "$root/bin/vgshell"
# grandchild_run LABEL CHECK: TERM CHECK once its four probes started a
# grandchild; print CHECK's status and how many grandchildren outlived it.
grandchild_run() {
  local label="$1" helper="$2" pid status left=0 child log="$root/state/vgshell/updates-test/grandchildren-$1"
  set +e
  "${run_env[@]}" RUN="$label" "$helper" --vgshell "$root/bin/vgshell" >/dev/null 2>"$root/$label.err" &
  pid=$!
  if ! wait_log_lines "$log" 4; then
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    echo "0 -1"
    return
  fi
  kill -TERM "$pid"
  wait "$pid"
  status=$?
  set -e
  left="$(wait_no_live_pids "$log" || :)"
  echo "$status $left"
  while read -r child; do kill -KILL "$child" 2>/dev/null || true; done <"$log"
}
read -r status left <<<"$(grandchild_run groups "$check")"
if [[ $status -eq 143 ]]; then ok "TERM exits as 128 plus the signal"; else fail "TERM exits as 128 plus the signal: $status"; fi
if [[ $left -eq 0 ]]; then ok "TERM kills probe grandchildren"; else fail "TERM kills probe grandchildren: left=$left"; fi
# Delayed shutdown: the package probe, the first bin/check waits on, takes
# three seconds to end after TERM; the other probes end at once. bin/check
# hands cancellation to its group owner, which waits for responsive
# cleanup before its final KILL. The control removes that owner's wait.
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
record="$XDG_STATE_HOME/vgshell/updates-test"
mkdir -p -- "$record"
[[ $1 != pkg ]] || printf '%s\n' '{"kind":"start","sources":[]}'
echo "$$" >>"$record/delayed-$RUN"
if [[ $1 == pkg ]]; then trap 'sleep 3; : >"$record/ack-$RUN"; exit 143' TERM; else trap 'exit 143' TERM; fi
sleep 60 &
wait
VGSHELL
chmod 755 "$root/bin/vgshell"
# delayed_run LABEL CHECK: run CHECK until its four probes recorded
# themselves, TERM it, and print survivors and cleanup acknowledgement.
delayed_run() {
  local label="$1" helper="$2" pid left=0 probe log="$root/state/vgshell/updates-test/delayed-$1"
  set +e
  "${run_env[@]}" RUN="$label" "$helper" --vgshell "$root/bin/vgshell" >/dev/null 2>"$root/$label.err" &
  pid=$!
  if ! wait_log_lines "$log" 4; then
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    echo "-1 no"
    return
  fi
  kill -TERM "$pid"
  wait "$pid"
  set -e
  while read -r probe; do [[ -n $probe && -d /proc/$probe ]] && left=$((left + 1)); done <"$log"
  if [[ -f $root/state/vgshell/updates-test/ack-$label ]]; then echo "$left yes"; else echo "$left no"; fi
  while read -r probe; do kill -KILL "$probe" 2>/dev/null || true; done <"$log"
}
read -r shipped_left shipped_ack <<<"$(delayed_run shipped "$check")"
if [[ $shipped_left -eq 0 && $shipped_ack == yes ]]; then ok "TERM waits for a probe's delayed shutdown"; else fail "TERM waits for a probe's delayed shutdown: left=$shipped_left ack=$shipped_ack"; fi
python3 - "$repo/bin/lib/owned-group.py" "$root/owner-no-rewait" <<'PY'
import pathlib, sys
source = pathlib.Path(sys.argv[1]).read_text()
old = '    wait_for_children(grace, wakeup)'
assert source.count(old) == 1
pathlib.Path(sys.argv[2]).write_text(source.replace(old, '    pass'))
PY
chmod 755 "$root/owner-no-rewait"
mv -- "$root/bin/lib/owned-group.py" "$root/owner-original"
mv -- "$root/owner-no-rewait" "$root/bin/lib/owned-group.py"
read -r mutant_left mutant_ack <<<"$(delayed_run mutant "$check")"
mv -- "$root/owner-original" "$root/bin/lib/owned-group.py"
if [[ $mutant_ack == no && $mutant_left -eq 0 ]]; then ok "control: without the owner re-wait responsive cleanup is cut short"; else fail "control: without the owner re-wait responsive cleanup is cut short: left=$mutant_left ack=$mutant_ack"; fi
# A check stopped by INT sends every probe group TERM. The stand-in probe
# notes each TERM it gets; the private owner resets inherited ignored
# signals before it starts the probe.
cat >"$root/bin/vgshell" <<'VGSHELL'
#!/usr/bin/env bash
record="$XDG_STATE_HOME/vgshell/updates-test"
mkdir -p -- "$record"
[[ $1 != pkg ]] || printf '%s\n' '{"kind":"start","sources":[]}'
echo "$$" >>"$record/int-$RUN"
trap ': >"$record/termed-$RUN-$$"; exit 143' TERM
sleep 3 &
wait
VGSHELL
chmod 755 "$root/bin/vgshell"
# int_run LABEL CHECK: run CHECK with SIGINT at its default, as a terminal's
# foreground job has it, until its four probes recorded themselves, INT
# it, and print its status and how many probes got TERM.
int_run() {
  local label="$1" helper="$2" pid status log="$root/state/vgshell/updates-test/int-$1"
  set +e
  "${run_env[@]:0:2}" --default-signal=INT "${run_env[@]:2}" RUN="$label" "$helper" --vgshell "$root/bin/vgshell" >/dev/null 2>"$root/$label.err" &
  pid=$!
  if ! wait_log_lines "$log" 4; then
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    echo "0 -1"
    return
  fi
  kill -INT "$pid"
  wait "$pid"
  status=$?
  set -e
  echo "$status $(find "$root/state/vgshell/updates-test" -name "termed-$label-*" | wc -l)"
}
read -r status termed <<<"$(int_run int "$check")"
if [[ $status -eq 130 ]]; then ok "INT exits as 128 plus the signal"; else fail "INT exits as 128 plus the signal: $status"; fi
if [[ $termed -eq 4 ]]; then ok "INT sends every probe TERM"; else fail "INT sends every probe TERM: termed=$termed"; fi
if [[ $failures -gt 0 ]]; then echo "test-updates-check: failed=$failures"; exit 1; fi
echo "test-updates-check: ok"
