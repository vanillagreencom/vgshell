#!/usr/bin/env bash
# Drive scripts/smoke/gpu-fence.sh over trees of ordinary files: a sysfs
# tree that names each node's driver, and a device tree that holds a file
# for each node and the links to it. The GPU-plan cases open no device.
# The world contract also opens the non-AMD nodes the real fence leaves.
# The namespace cases make a real
# bubblewrap namespace over the device tree; the refusal cases put a
# stand-in bwrap, or none, on PATH. In the trees the amdgpu nodes are card1
# and renderD128, so a fence that went by a fixed number hides the wrong
# ones. They name no PCI ids, so both are hidden. In the admit tree card1
# carries the ids D144 admits and renderD128 those of home's Granite Ridge
# GPU, so only renderD128's paths are hidden.
#
# Each case pins the exit status and the keyed lines the fence's header
# promises. The proof lines are pinned whole: the orchestrator reads them
# as the evidence that a run was restricted.
#
# The stop cases send TERM, INT or HUP to a fence whose command has an exit
# trap that takes a second. The command must get the signal once, and its
# trap must have ended when the fence returns. The foreground case sends
# TERM while a command that traps it waits on a foreground command, which
# must get the TERM too, as a terminal's job does, whether it runs in the
# command's process group or, under timeout, in one of its own. The carry
# case sends INT while the command waits on a foreground command that
# ignores it and exits 0, which bash carries on from, then TERM, which must
# end the run.
# The terminal case runs the fence from a real terminal, where a command
# that changes the terminal's mode or reads it must not stop. The held
# cases stop the fence while its run waits before the command starts, in
# bubblewrap's setup or in the proof, with the stops ignored: no process of
# the world may outlive the fence. A SIGKILL of the fence must end every
# process its command started, one in another session and one stopped
# included. The cases that can leave a process run in a PID namespace of
# their own that util-linux unshare makes, whose end ends what a defect
# leaves.
#
# The controls plant one defect per rule in a copy of the fence and
# require the case that rule owns to go red. The first is the fence with
# no restriction: its namespace covers nothing, and the proof inside
# reports every amdgpu path it still sees, by stat, and starts nothing. A
# control whose label no case carries is a failure, never a pass: a planted
# one must turn the controls loop red.
#
# The ceiling cases start two worlds side by side under a 256 MiB
# VGS_VALIDATE_ROW_MEMORY: python3 in one asks for more, and must fail
# while the other, under it, passes, each log naming the ceiling. A world
# started under a lower data limit keeps it, and a setting that is no byte
# count is refused before anything starts.
#
# The throwaway cases run the fence's throwaway world (D142) inside an
# outer bubblewrap namespace, the only boundary around that world's command
# on this computer: the host read-only but for the scratch root, a minimal
# /dev, planted trees in place of /sys/class and /run, no network and a PID
# namespace of its own. No case's command opens a device. On the empty
# host the command reads the declared environment, the ceiling and a
# passing --check, and a grandchild it leaves in a session of its own is
# gone with the root when the fence returns, after the command's own exit
# and after a KILL of it. Each planted fact stops the run before the
# command, --sys is refused, the same host with no declaration takes the
# bubblewrap world, and a planted marker passes --check only where its
# owner is the check's ancestor. The command's XDG_RUNTIME_DIR is private
# and its owned/ is the root's runtime, where the harness's mktemp lands.
# A world whose command stalls before the harness records it, with TERM
# ignored, is ended by qml-smoke's own no-progress stop, so the run log
# reaches EOF and its grandchild is gone. Controls drop the input refusal
# and the sweep, and make the stop read the root from the harness's record.
#
# The PATH case reads which qs and node a command finds in the world and
# under the harness's own sandbox_env words. A copy of the harness whose
# sandbox PATH leads with the native node's directory must turn it red.
#
# The wiring cases run a copy of each entry point beside a stand-in fence.
# Each must hand its own path and arguments to the fence before it makes
# anything, and go on by itself where the fence's check passes. An entry
# point that sources the harness asks for the VPN state fixture in both
# its check and its run, and so does the harness's own check. The VPN
# shot alone asks for a read-only resolver fixture, tested over a synthetic
# host's resolver symlink. A fence missing that bind must refuse the command.
# The tree holds a stand-in for what an entry point reads before the fence. A copy of
# the harness, cut after its check, must stop where the check fails, having
# started none of its tools but pkg-config, which its prerequisite check
# asks first. The stand-ins for the harness's tools are the list the
# harness itself prints with nothing on PATH.
#
# Exit 0 when every case and control holds, 1 otherwise, 77 when
# bubblewrap cannot make a namespace here, since the namespace cases then
# measured nothing:
#   test-gpu-fence: status=not-measured missing=bwrap-namespace
# loads: scripts/qml-smoke.sh scripts/sandbox-shots.sh scripts/shots/scenes/*.sh scripts/measure-shader.sh scripts/qml-unit.sh scripts/jarvis-selftest.sh scripts/test-smoke-sink.sh -- the entry cases run each runner entry_points lists
set -euo pipefail

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
fence="$repo/scripts/smoke/gpu-fence.sh"
reap="$repo/scripts/smoke/reap.sh"
native_node="$(node -e 'process.stdout.write(process.execPath)')"
export PATH="${native_node%/*}:$PATH"

TMP_ROOT="$(mktemp -d)" || { echo "test-gpu-fence: scratch=mktemp-failed" >&2; exit 1; }
[[ -d $TMP_ROOT && ! -L $TMP_ROOT ]] || { echo "test-gpu-fence: scratch=not-a-directory value=[$TMP_ROOT]" >&2; exit 1; }
TMP_ROOT="$(cd -- "$TMP_ROOT" && pwd -P)" || { echo "test-gpu-fence: scratch=resolve-failed" >&2; exit 1; }
cleanup() {
  chmod -R u+rwX -- "${TMP_ROOT:?}"
  rm -rf -- "${TMP_ROOT:?}"
}
trap cleanup EXIT
# A copy of the fence written here sources the reaper beside it.
cp -- "$reap" "$TMP_ROOT/reap.sh"
failures=0
unmeasured=0
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }

# Three PATH directories, each holding the tools the fence and the cases
# run and nothing else: `none` has no bwrap, `broken` a stand-in that
# records its call and fails, `real` the host's bubblewrap.
mkdir -p "$TMP_ROOT/bin-none" "$TMP_ROOT/bin-broken" "$TMP_ROOT/bin-real" "$TMP_ROOT/cwd" "$TMP_ROOT/empty"
for tool in chmod cp dirname env fc-list git id ln mkdir mktemp prlimit readlink realpath rm sed seq setsid stat sh sleep stty timeout touch true; do
  tool_path="$(type -P "$tool")" || { echo "test-gpu-fence: missing=$tool" >&2; exit 1; }
  for bin in none broken real; do ln -s -- "$tool_path" "$TMP_ROOT/bin-$bin/$tool"; done
done
printf '#!/bin/sh\n: >"%s"\necho "bwrap: stand-in makes no namespace" >&2\nexit 1\n' "$TMP_ROOT/bwrap-called" >"$TMP_ROOT/bin-broken/bwrap"
chmod +x "$TMP_ROOT/bin-broken/bwrap"
# The terminal case runs the fence under script(1), which makes a real
# terminal, inside a time limit.
for tool in script timeout python3; do
  type -P "$tool" >/dev/null || { echo "test-gpu-fence: missing=$tool" >&2; exit 1; }
done
# contain: the case's own PID namespace. --kill-child ends its PID 1 when
# unshare ends, and the kernel then ends every process in it. unshare
# blocks TERM and INT while it waits, so a time limit over it ends it with
# KILL after its grace.
contain=(unshare --user --map-current-user --pid --fork --kill-child --mount-proc)
namespace=false
if real_bwrap="$(type -P bwrap)" && "$real_bwrap" --dev-bind / / --unshare-pid --proc /proc true 2>/dev/null &&
   "${contain[@]}" true 2>/dev/null; then
  namespace=true
  ln -s -- "$real_bwrap" "$TMP_ROOT/bin-real/bwrap"
fi
# The held cases' trees: bin-real but for one stand-in that holds the run
# before CMD starts, on the fifo `hold`, which nothing writes. In
# bin-setup bubblewrap's run, the one that writes --info-fd 3, blocks its
# namespace's init in bubblewrap's own setup (--block-fd, read before its
# setsid and its fork of CMD). In bin-proof the run's proof env, the one
# that gives the stops back (the probe's ends in `true`), marks that it
# waits, then waits with them ignored.
mkfifo -- "$TMP_ROOT/hold"
real_env="$(type -P env)"
for bin in setup proof; do
  mkdir -- "$TMP_ROOT/bin-$bin"
  for tool in "$TMP_ROOT"/bin-real/*; do ln -s -- "$(readlink -- "$tool")" "$TMP_ROOT/bin-$bin/${tool##*/}"; done
done
if [[ $namespace == true ]]; then
  rm -- "$TMP_ROOT/bin-setup/bwrap"
  printf '#!/bin/sh\ncase " $* " in *" --info-fd 3 "*) exec 8<>%q; exec %q --block-fd 8 "$@" ;; esac\nexec %q "$@"\n' \
    "$TMP_ROOT/hold" "$real_bwrap" "$real_bwrap" >"$TMP_ROOT/bin-setup/bwrap"
  chmod +x "$TMP_ROOT/bin-setup/bwrap"
fi
rm -- "$TMP_ROOT/bin-proof/env"
printf '#!/bin/sh\nfor last; do :; done\nif [ "$1" = --default-signal=TERM,INT,HUP ] && [ "$last" != true ]; then : >%q; exec 8<>%q; read -r line <&8; fi\nexec %q "$@"\n' \
  "$TMP_ROOT/proof-waits" "$TMP_ROOT/hold" "$real_env" >"$TMP_ROOT/bin-proof/env"
chmod +x "$TMP_ROOT/bin-proof/env"
own_pidns="$(readlink /proc/self/ns/pid)" || { echo "test-gpu-fence: pidns=unreadable" >&2; exit 1; }

# The paths of the device tree, by what the namespace must do with each.
amd_paths=(dri/card1 char/226:1 dri/renderD128 char/226:128
  dri/by-path/alias dri/by-path/pci-0000:79:00.0-card dri/by-path/pci-0000:79:00.0-render)
other_paths=(dri/card0 dri/renderD129 dri/by-path/pci-0000:01:00.0-card dri/by-path/pci-0000:01:00.0-render
  char/226:0 char/226:129)

# world DIR: card1 and renderD128 under amdgpu, card0 under nvidia and
# renderD129 with no driver link, a connector and the version file, which
# carry no device number, and under dev a file per node, the by-path and
# char links, a link to a link, and one link to a device that is no DRM node.
world() {
  local dir="$1" drm="$1/sys/class/drm" node name major minor driver number
  mkdir -p "$drm/card1-DP-1" "$dir/dev/dri/by-path" "$dir/dev/char"
  echo 1.1.0 >"$drm/version"
  for node in card0:226:0:nvidia card1:226:1:amdgpu renderD128:226:128:amdgpu renderD129:226:129:; do
    IFS=: read -r name major minor driver <<<"$node"
    number="$major:$minor"
    mkdir -p "$drm/$name/device"
    echo "$number" >"$drm/$name/dev"
    [[ -z $driver ]] || ln -s "../../../bus/pci/drivers/$driver" "$drm/$name/device/driver"
    : >"$dir/dev/dri/$name"
    ln -s "../dri/$name" "$dir/dev/char/$number"
  done
  : >"$dir/dev/null"
  ln -s ../null "$dir/dev/char/1:3"
  ln -s ../card0 "$dir/dev/dri/by-path/pci-0000:01:00.0-card"
  ln -s ../renderD129 "$dir/dev/dri/by-path/pci-0000:01:00.0-render"
  ln -s ../card1 "$dir/dev/dri/by-path/pci-0000:79:00.0-card"
  ln -s ../renderD128 "$dir/dev/dri/by-path/pci-0000:79:00.0-render"
  ln -s pci-0000:79:00.0-card "$dir/dev/dri/by-path/alias"
}
# amd: the host as it is. plain: the same nodes under another driver.
# inside: the view the namespace leaves, with every amdgpu path gone.
# stray-*: one entry the fence cannot place. junk: a device number that is
# none.
world "$TMP_ROOT/amd"
world "$TMP_ROOT/plain"
for node in card1 renderD128; do
  ln -sfn ../../../bus/pci/drivers/i915 "$TMP_ROOT/plain/sys/class/drm/$node/device/driver"
done
world "$TMP_ROOT/inside"
for path in "${amd_paths[@]}"; do rm -- "$TMP_ROOT/inside/dev/$path"; done
world "$TMP_ROOT/stray-node"
ln -sfn ../../../bus/pci/drivers/i915 "$TMP_ROOT/stray-node/sys/class/drm/card1/device/driver"
ln -sfn ../../../bus/pci/drivers/i915 "$TMP_ROOT/stray-node/sys/class/drm/renderD128/device/driver"
: >"$TMP_ROOT/stray-node/dev/dri/card7"
world "$TMP_ROOT/stray-file"
: >"$TMP_ROOT/stray-file/dev/char/9:9"
world "$TMP_ROOT/junk"
echo junk >"$TMP_ROOT/junk/sys/class/drm/card1/dev"
world "$TMP_ROOT/admit"
printf '0x1002\n' >"$TMP_ROOT/admit/sys/class/drm/card1/device/vendor"
printf '0x1586\n' >"$TMP_ROOT/admit/sys/class/drm/card1/device/device"
printf '0x1002\n' >"$TMP_ROOT/admit/sys/class/drm/renderD128/device/vendor"
printf '0x13c0\n' >"$TMP_ROOT/admit/sys/class/drm/renderD128/device/device"
admit_hidden=(dri/renderD128 char/226:128 dri/by-path/pci-0000:79:00.0-render)
admit_kept=(dri/card1 char/226:1 dri/by-path/alias dri/by-path/pci-0000:79:00.0-card)

# What a command inside reads: each path as resolves, dangling or none, a
# kept link's own target, the PID namespace, the working directory and one
# variable of the caller's environment. It exits 9.
cat >"$TMP_ROOT/report.sh" <<'SH'
dev="$1"; shift
for path in "$@"; do
  if [ -e "$dev/$path" ]; then state=resolves; elif [ -L "$dev/$path" ]; then state=dangling; else state=none; fi
  echo "$state $path"
done
echo "target $(readlink "$dev/char/226:0")"
echo "pidns $(readlink /proc/self/ns/pid)"
echo "cwd $PWD"
echo "env ${FENCE_TEST_VALUE-unset}"
exit 9
SH
want_report="$(
  printf 'none %s\n' "${amd_paths[@]}"
  printf 'resolves %s\n' "${other_paths[@]}" char/1:3
  printf 'target ../dri/card0\npidns other\ncwd %s\nenv unset\n' "$TMP_ROOT/cwd"
)"
# What the report reads where no node is hidden: every path resolves.
want_plain="$(
  printf 'resolves %s\n' "${amd_paths[@]}" "${other_paths[@]}" char/1:3
  printf 'target ../dri/card0\npidns other\ncwd %s\nenv unset\n' "$TMP_ROOT/cwd"
)"
# What a stopped command does: a line for each TERM, INT or HUP it gets,
# then an exit trap that ends with a line a second after it starts. It
# exits with a status a signal never gives, so a fence that returns the
# status of its own interrupted wait shows.
cat >"$TMP_ROOT/stop.sh" <<'SH'
log="$1"
trap 'kill "$idle" 2>/dev/null; echo exit-start >>"$log"; sleep 1; echo exit-end >>"$log"' EXIT
for pair in TERM:43 INT:30 HUP:29; do
  trap "echo ${pair%:*} >>\"\$log\"; exit ${pair#*:}" "${pair%:*}"
done
sleep 10 &
idle=$!
echo started >>"$log"
wait "$idle"
SH
# What a command that traps TERM does while its foreground command runs:
# bash runs the trap only once that command has ended. The foreground
# command, run under the words after LOG, marks the TERM it gets and ends;
# one that gets none idles 10 s, inside timeout's 20 s bound, and ends
# unmarked.
cat >"$TMP_ROOT/foreground.sh" <<'SH'
log="$1"
shift
trap 'echo TERM >>"$log"; exit 43' TERM
"$@" sh -c 'trap "trap \"\" TERM; echo foreground-TERM >>\"\$1\"; exit 0" TERM; echo started >>"$1"; i=0; while [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done' sh "$log"
SH
# What bash does with an INT and no trap for it: the foreground command it
# waits on ignores the INT and exits 0, so bash carries on. The run then
# idles until a TERM.
cat >"$TMP_ROOT/carry.sh" <<'SH'
log="$1"
sh -c 'trap "" INT; echo started >>"$1"; sleep 1' sh "$log"
echo carried-on >>"$log"
sleep 10 &
wait "$!"
echo idle-end >>"$log"
SH
# A command that changes the terminal's mode and reads a line typed into it.
# It first records its PID namespace beside its log.
cat >"$TMP_ROOT/tty.sh" <<'SH'
readlink /proc/self/ns/pid >"$1.ns"
stty -echo && stty echo && echo mode-set >>"$1"
read -r line && echo "read=$line" >>"$1"
SH
want_mask_notice=""
for path in /run/dbus /run/tailscale; do
  [[ -e $path ]] || want_mask_notice+="${want_mask_notice:+,}$path"
done
[[ -z $want_mask_notice ]] || want_mask_notice="gpu-fence: service-masks skipped=$want_mask_notice"
# The ceiling a world with no VGS_VALIDATE_ROW_MEMORY runs under, the
# header's default, when the suite itself runs under no lower data limit.
want_ceiling="gpu-fence: ceiling=data limit=17179869184"
want_plain_err="${want_mask_notice:+$want_mask_notice$'\n'}$want_ceiling"
want_proof="$(
  {
    [[ -z $want_mask_notice ]] || printf '%s\n' "$want_mask_notice"
    printf '%s\n' "$want_ceiling"
    for path in "${amd_paths[@]}"; do printf 'gpu-fence: absent path=%s/amd/dev/%s\n' "$TMP_ROOT" "$path"; done
    for path in "${other_paths[@]}"; do printf 'gpu-fence: present path=%s/amd/dev/%s dev=0:0\n' "$TMP_ROOT" "$path"; done
  } | LC_ALL=C sort
)"

# run_fence FILE BIN ARG...: FILE with ARG... from the scratch working
# directory, under an environment that holds PATH, the BIN directory alone,
# HOME, TMPDIR and the report's variable. Sets status; the streams are $TMP_ROOT/out and
# $TMP_ROOT/err.
run_fence() {
  local file="$1" bin="$2"
  shift 2
  rm -f -- "$TMP_ROOT/marker" "$TMP_ROOT/bwrap-called"
  status=0
  (cd -- "$TMP_ROOT/cwd" && env -i PATH="$TMP_ROOT/bin-$bin" HOME="${TMP_ROOT}-home" TMPDIR="$TMP_ROOT" FENCE_TEST_VALUE=kept "$BASH" "$file" --checkout "$repo" --out "$TMP_ROOT" "$@") \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
}
# seen_report: the report with its PID namespace read as the test's own,
# `same`, or `other`.
seen_report() { awk -v mine="pidns $own_pidns" '/^pidns / { print ($0 == mine ? "pidns same" : "pidns other"); next } { print }' "$TMP_ROOT/out"; }
# roots WORLD: sets at, the words that point the fence at WORLD's trees.
roots() { at=(--checkout "$repo" --out "$TMP_ROOT" --sys "$TMP_ROOT/$1/sys" --dev "$TMP_ROOT/$1/dev"); }
first_error() { local line=""; read -r line <"$TMP_ROOT/err" || true; printf '%s\n' "$line"; }
# stopped FILE BIN LINE ARG...: exit 77, LINE first on stderr, and the
# command, which would make the marker, never started.
stopped() {
  local file="$1" bin="$2" line="$3"
  shift 3
  run_fence "$file" "$bin" "$@" touch "$TMP_ROOT/marker"
  [[ $status -eq 77 && "$(first_error)" == "gpu-fence: status=not-measured reason=$line" && ! -e $TMP_ROOT/marker ]]
}

# The cases. Each takes the fence file first.
check_is() { # FILE WORLD STATUS
  roots "$2"
  run_fence "$1" none "${at[@]}" --check
  [[ $status -eq $3 && ! -s $TMP_ROOT/out && ! -s $TMP_ROOT/err ]]
}
# --check is called outside the world by each entry point. Reading the
# boundary must leave that checkout byte-identical, even on refusal.
check_readonly() { # FILE
  python3 - "$BASH" "$1" "$TMP_ROOT" <<'PYCHECK'
from pathlib import Path
import os, subprocess, sys, tempfile
bash, fence, scratch = sys.argv[1:]
with tempfile.TemporaryDirectory(dir=scratch, prefix="check-checkout-") as directory:
    checkout = Path(directory)
    (checkout / "sentinel").write_bytes(b"checkout\x00unchanged\n")
    def snapshot():
        return {str(p.relative_to(checkout)): p.read_bytes() for p in checkout.rglob("*") if p.is_file()}
    before = snapshot()
    result = subprocess.run([bash, fence, "--checkout", directory, "--sys", scratch + "/plain/sys",
                             "--dev", scratch + "/plain/dev", "--check"],
                            env={"PATH": os.environ["PATH"], "HOME": scratch},
                            capture_output=True, timeout=10)
    assert result.returncode == 1 and snapshot() == before, result.returncode
PYCHECK
}
hides() { # FILE
  local seen
  roots amd
  run_fence "$1" real "${at[@]}" sh "$TMP_ROOT/report.sh" "$TMP_ROOT/amd/dev" "${amd_paths[@]}" "${other_paths[@]}" char/1:3
  seen="$(seen_report)" || return 1
  [[ $status -eq 9 && $seen == "$want_report" && "$(LC_ALL=C sort -- "$TMP_ROOT/err")" == "$want_proof" ]]
}
# admits FILE: on the admit tree the namespace keeps the admitted node and
# every path to it, hides the other amdgpu node's paths and proves both.
admits() {
  local seen want proof
  roots admit
  run_fence "$1" real "${at[@]}" sh "$TMP_ROOT/report.sh" "$TMP_ROOT/admit/dev" "${admit_hidden[@]}" "${admit_kept[@]}" "${other_paths[@]}" char/1:3
  seen="$(seen_report)" || return 1
  want="$(
    printf 'none %s\n' "${admit_hidden[@]}"
    printf 'resolves %s\n' "${admit_kept[@]}" "${other_paths[@]}" char/1:3
    printf 'target ../dri/card0\npidns other\ncwd %s\nenv unset\n' "$TMP_ROOT/cwd"
  )"
  proof="$(
    {
      [[ -z $want_mask_notice ]] || printf '%s\n' "$want_mask_notice"
      printf '%s\n' "$want_ceiling"
      for path in "${admit_hidden[@]}"; do printf 'gpu-fence: absent path=%s/admit/dev/%s\n' "$TMP_ROOT" "$path"; done
      for path in "${admit_kept[@]}" "${other_paths[@]}"; do printf 'gpu-fence: present path=%s/admit/dev/%s dev=0:0\n' "$TMP_ROOT" "$path"; done
    } | LC_ALL=C sort
  )"
  [[ $status -eq 9 && $seen == "$want" && "$(LC_ALL=C sort -- "$TMP_ROOT/err")" == "$proof" ]]
}
# fonts_dropped FILE: in the world a face of a bundled family the host
# installed, here a copy of each bundled font in the world's own font
# directory, lists no file, while the host's other faces still list (D144).
fonts_dropped() {
  roots plain
  run_fence "$1" real "${at[@]}" sh -c 'mkdir -p "$XDG_DATA_HOME/fonts" && cp -- "$@" "$XDG_DATA_HOME/fonts/" &&
    listed="$(fc-list -f "%{file}\n" :)" && [ -n "$listed" ] &&
    case "$listed" in *"$XDG_DATA_HOME/fonts/"*) echo copy-listed ;; *) echo others-listed ;; esac' sh "$repo"/shell/assets/fonts/*.ttf
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == others-listed ]]
}
# plain_namespace FILE: outside a fence on a host with no amdgpu node the
# command runs in a PID namespace of its own, with every path as it was
# and no proof line.
plain_namespace() {
  local seen
  roots plain
  run_fence "$1" real "${at[@]}" sh "$TMP_ROOT/report.sh" "$TMP_ROOT/plain/dev" "${amd_paths[@]}" "${other_paths[@]}" char/1:3
  seen="$(seen_report)" || return 1
  [[ $status -eq 9 && $seen == "$want_plain" && "$(<"$TMP_ROOT/err")" == "$want_plain_err" ]]
}
# The ceiling cases' process: python3 asks for BYTES at once and exits 3
# when the allocation is refused.
python="$(type -P python3)"
allocate=("$python" -c 'import sys
try:
    bytearray(int(sys.argv[1]))
except MemoryError:
    sys.exit(3)')
# ceiling_alone FILE: two worlds side by side under a 256 MiB ceiling. The
# one whose process asks for 512 MiB fails, and its log names the ceiling;
# the one that asks for 32 MiB passes beside it.
ceiling_alone() {
  local limit=268435456 side bytes pids=() over=0 under=0
  roots plain
  for side in over under; do
    if [[ $side == over ]]; then bytes=$((2 * limit)); else bytes=$((limit / 8)); fi
    (cd -- "$TMP_ROOT/cwd" && env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" TMPDIR="$TMP_ROOT" VGS_VALIDATE_ROW_MEMORY=$limit \
      "$BASH" "$1" "${at[@]}" "${allocate[@]}" "$bytes") >"$TMP_ROOT/$side.out" 2>"$TMP_ROOT/$side.err" &
    pids+=("$!")
  done
  wait "${pids[0]}" || over=$?
  wait "${pids[1]}" || under=$?
  status="over=$over under=$under"
  cat -- "$TMP_ROOT/over.err" "$TMP_ROOT/under.err" >"$TMP_ROOT/err"
  [[ $over -eq 3 && $under -eq 0 ]] &&
    grep -qxF "gpu-fence: ceiling=data limit=$limit" "$TMP_ROOT/over.err" &&
    grep -qxF "gpu-fence: ceiling=data limit=$limit" "$TMP_ROOT/under.err"
}
# ceiling_inherited FILE: a world started under a 1 GiB data limit with a
# setting of 2 GiB keeps the limit it inherited.
ceiling_inherited() {
  local limit=1073741824
  roots plain
  status=0
  (cd -- "$TMP_ROOT/cwd" && prlimit "--data=$limit:$limit" -- env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" TMPDIR="$TMP_ROOT" \
    VGS_VALIDATE_ROW_MEMORY=$((2 * limit)) "$BASH" "$1" "${at[@]}" true) >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
  [[ $status -eq 0 ]] && grep -qxF "gpu-fence: ceiling=data limit=$limit" "$TMP_ROOT/err"
}
# ceiling_refused FILE: each setting that is no positive whole number of
# bytes is refused with its value and starts nothing.
ceiling_refused() {
  local value
  roots plain
  for value in abc 0 -1 16G 1e9 " 5" 1234567890123456789; do
    rm -f -- "${TMP_ROOT:?}/marker"
    status=0
    (cd -- "$TMP_ROOT/cwd" && env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" TMPDIR="$TMP_ROOT" VGS_VALIDATE_ROW_MEMORY="$value" \
      "$BASH" "$1" "${at[@]}" touch "$TMP_ROOT/marker") >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
    [[ $status -eq 2 && "$(first_error)" == "gpu-fence: refused: row-memory=$value" && ! -e $TMP_ROOT/marker ]] || return 1
  done
}
# path_order FILE [HARNESS]: a qs the caller puts first on PATH is the one
# found in the world and under the sandbox environment HARNESS builds, and
# node there is the native binary. The caller's PATH ends with the native
# node's own directory, which beside an installed engine holds its qs too;
# what comes ahead of the caller's PATH holds node alone.
mkdir -p "$TMP_ROOT/bin-first"
printf '#!/bin/sh\nexit 0\n' >"$TMP_ROOT/bin-first/qs"
chmod +x "$TMP_ROOT/bin-first/qs"
cat >"$TMP_ROOT/path-order.sh" <<'SH'
read_path() {
  local first="${PATH%%:*}" names
  names="$(cd -- "$first" && echo *)"
  echo "$1 qs=$(command -v qs) node=$(node -e 'process.stdout.write(process.execPath)') first=$names rest=${PATH#*:}"
}
if [[ $1 == sandbox ]]; then read_path sandbox; exit; fi
read_path world
home="$TMPDIR/home" rt_dir="$TMPDIR/runtime" devices_env_words=()
node_bin="$(node -e 'process.stdout.write(process.execPath)')"
source "$1"
"${sandbox_env[@]}" "$BASH" "$0" sandbox
SH
path_order() {
  local caller="$TMP_ROOT/bin-first:$TMP_ROOT/bin-real:${native_node%/*}" want
  sed -n '/^sandbox_env=(/,/)$/p' -- "${2:-$repo/scripts/smoke/harness.sh}" >"$TMP_ROOT/sandbox-env.sh" || return 1
  [[ $(<"$TMP_ROOT/sandbox-env.sh") == 'sandbox_env=('*')' ]] || return 1
  roots plain
  status=0
  (cd -- "$TMP_ROOT/cwd" && env -i PATH="$caller" HOME="${TMP_ROOT}-home" TMPDIR="$TMP_ROOT" "$BASH" "$1" "${at[@]}" "$BASH" "$TMP_ROOT/path-order.sh" "$TMP_ROOT/sandbox-env.sh") \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
  want="world qs=$TMP_ROOT/bin-first/qs node=$native_node first=node rest=$caller"
  [[ $status -eq 0 && $(<"$TMP_ROOT/out") == "$want"$'\n'"${want/world/sandbox}" ]]
}
# A command that leaves a process in another session and a stopped one,
# then says it is ready.
cat >"$TMP_ROOT/leave.sh" <<'SH'
setsid sleep 300 &
sleep 301 &
kill -STOP $!
echo ready >"$1"
while :; do sleep 0.1; done
SH
# killed.sh FENCE VERDICT ARG...: PID 1 of the case's namespace. It runs the
# fence over ARG... with leave.sh, sends the fence SIGKILL once leave.sh is
# ready, and writes to VERDICT how many processes but its own are left in
# the namespace once none is, or after 5 s. A zombie has ended.
cat >"$TMP_ROOT/killed.sh" <<'SH'
fence="$1" verdict="$2" ready="$2.ready" bin="$3" home="$4"
shift 4
env -i PATH="$bin" HOME="${home}-home" TMPDIR="$home" "$BASH" "$fence" "$@" sh "$home/leave.sh" "$ready" >/dev/null 2>&1 &
pid=$!
for _ in $(seq 1 100); do [[ -s $ready ]] && break; sleep 0.05; done
[[ -s $ready ]] || { echo unready >"$verdict"; exit 0; }
kill -KILL "$pid"
wait "$pid" 2>/dev/null
for _ in $(seq 1 100); do
  left=0
  for entry in /proc/[0-9]*; do
    [[ ${entry#/proc/} != 1 ]] || continue
    read -r line 2>/dev/null <"$entry/stat" || continue
    rest="${line##*) }"
    [[ ${rest%% *} == Z ]] || left=$((left + 1))
  done
  ((left == 0)) && break
  sleep 0.05
done
echo "left=$left" >"$verdict"
SH
# fence_killed FILE: a SIGKILL of the fence leaves no process its command
# started.
fence_killed() {
  local verdict="$TMP_ROOT/killed.verdict"
  roots plain
  rm -f -- "$verdict" "$verdict.ready"
  status=0
  timeout -k 2 20 "${contain[@]}" "$BASH" "$TMP_ROOT/killed.sh" "$1" "$verdict" "$TMP_ROOT/bin-real" "$TMP_ROOT" "${at[@]}" \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
  # The killed fence's root is in another PID namespace for every later run.
  chmod -R u+rwX -- "${TMP_ROOT:?}"/vgshell-world.* 2>/dev/null || true
  rm -rf -- "${TMP_ROOT:?}"/vgshell-world.*
  [[ $status -eq 0 && -r $verdict && "$(<"$verdict")" == left=0 ]]
}
no_bwrap() { # FILE
  roots amd
  stopped "$1" none bwrap-missing "${at[@]}"
}
no_namespace() { # FILE
  roots amd
  stopped "$1" broken "namespace-failed exit=1" "${at[@]}" && grep -qxF 'bwrap: stand-in makes no namespace' "$TMP_ROOT/err"
}
proof_sees() { stopped "$1" none "amd-node-visible path=$TMP_ROOT/amd/dev/dri/card1" --inside "$TMP_ROOT/amd/dev/dri/card1" -- --; }
proof_misses() { stopped "$1" none "node-missing path=$TMP_ROOT/amd/dev/dri/gone" --inside -- "$TMP_ROOT/amd/dev/dri/gone" --; }
# Two paths in each list, one good and one bad: both reasons come first, in
# the order read, then the proof lines of the good paths. The indented
# lines under a reason are its explanation and are not pinned.
proof_orders() { # FILE
  local dri="$TMP_ROOT/amd/dev/dri" want
  want="gpu-fence: status=not-measured reason=amd-node-visible path=$dri/card1
gpu-fence: status=not-measured reason=node-missing path=$dri/gone-b
gpu-fence: absent path=$dri/gone-a
gpu-fence: present path=$dri/card0 dev=0:0"
  stopped "$1" none "amd-node-visible path=$dri/card1" --inside "$dri/gone-a" "$dri/card1" -- "$dri/card0" "$dri/gone-b" -- &&
    [[ "$(grep -v '^gpu-fence:   ' "$TMP_ROOT/err")" == "$want" ]]
}
unplaced() { # FILE WORLD PATH
  roots "$2"
  stopped "$1" none "entry-unclassified path=$TMP_ROOT/$2/dev/$3" "${at[@]}"
}
unreadable() { # FILE
  roots junk
  stopped "$1" none "sysfs-unreadable path=$TMP_ROOT/junk/sys/class/drm/card1/dev" "${at[@]}"
}
# stops_once FILE HOW SIGNAL STATUS: the fence runs stop.sh in the
# namespace, in a process group of its own as a terminal's job is, and gets
# SIGNAL. `pid` sends it to the fence's pid and, once the command has it,
# twice more, 0.2 s apart, so each lands on its own; `twice` sends it to
# the fence's pid twice at once, as timeout does; `group` sends it to the
# fence's group, as timeout and a terminal do. The command gets it once,
# and its exit trap has ended when the fence returns the command's STATUS.
stops_once() {
  local file="$1" how="$2" signal="$3" log="$TMP_ROOT/stop.log" fenced i
  roots amd
  : >"$log"
  status=0
  set -m
  (cd -- "$TMP_ROOT/cwd" && exec env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" "$BASH" "$file" "${at[@]}" sh "$TMP_ROOT/stop.sh" "$log") \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" &
  set +m
  fenced=$!
  for ((i = 0; i < 100; i++)); do
    [[ "$(<"$log")" != started ]] || break
    sleep 0.05
  done
  if [[ $how == group ]]; then
    kill -s "$signal" -- "-$fenced"
  elif [[ $how == twice ]]; then
    kill -s "$signal" -- "$fenced"
    kill -s "$signal" -- "$fenced"
  else
    kill -s "$signal" -- "$fenced"
    for ((i = 0; i < 100; i++)); do
      [[ "$(<"$log")" != started$'\n'"$signal"* ]] || break
      sleep 0.05
    done
    kill -s "$signal" -- "$fenced" 2>/dev/null || true
    sleep 0.2
    kill -s "$signal" -- "$fenced" 2>/dev/null || true
  fi
  wait "$fenced" || status=$?
  [[ $status -eq $4 && "$(<"$log")" == "started"$'\n'"$signal"$'\n'"exit-start"$'\n'"exit-end" ]]
# The shell reports on stderr a job a signal ended; the status says it.
} 2>/dev/null
# stops_foreground FILE WRAPPER...: the fence runs foreground.sh under bash
# in the namespace, its foreground command under WRAPPER, and gets TERM
# once that command has started. That command gets the TERM and ends, then
# the command's trap ends the run.
stops_foreground() {
  local file="$1" log="$TMP_ROOT/foreground.log" fenced i
  shift
  roots amd
  : >"$log"
  status=0
  set -m
  (cd -- "$TMP_ROOT/cwd" && exec env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" "$BASH" "$file" "${at[@]}" "$BASH" "$TMP_ROOT/foreground.sh" "$log" "$@") \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" &
  set +m
  fenced=$!
  for ((i = 0; i < 100; i++)); do
    [[ "$(<"$log")" != started ]] || break
    sleep 0.05
  done
  kill -s TERM -- "$fenced"
  wait "$fenced" || status=$?
  [[ $status -eq 43 && "$(<"$log")" == "started"$'\n'"foreground-TERM"$'\n'"TERM" ]]
# The shell reports on stderr a job a signal ended; the status says it.
} 2>/dev/null
# int_then_term FILE: the fence runs carry.sh under bash in the namespace
# and gets INT while the foreground command runs, then TERM once bash has
# carried on. The TERM ends the run with bash's status for it, long before
# the idle command would end.
int_then_term() {
  local file="$1" log="$TMP_ROOT/carry.log" fenced i
  roots amd
  : >"$log"
  status=0
  set -m
  (cd -- "$TMP_ROOT/cwd" && exec env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" "$BASH" "$file" "${at[@]}" "$BASH" "$TMP_ROOT/carry.sh" "$log") \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" &
  set +m
  fenced=$!
  for ((i = 0; i < 100; i++)); do
    [[ "$(<"$log")" != started ]] || break
    sleep 0.05
  done
  kill -s INT -- "$fenced"
  for ((i = 0; i < 100; i++)); do
    [[ "$(<"$log")" != started$'\n'carried-on ]] || break
    sleep 0.05
  done
  kill -s TERM -- "$fenced"
  wait "$fenced" || status=$?
  [[ $status -eq 143 && "$(<"$log")" == "started"$'\n'"carried-on" ]]
# The shell reports on stderr a job a signal ended; the status says it.
} 2>/dev/null
# world_left NS: the processes still in PID namespace NS, one per line.
world_left() {
  python3 -c 'import os, sys
for pid in filter(str.isdigit, os.listdir("/proc")):
    try:
        if os.readlink(f"/proc/{pid}/ns/pid") == sys.argv[1]:
            print(pid)
    except OSError:
        pass' "$1"
}
# held_stop FILE HOLD: the fence's run waits before CMD starts, in
# bubblewrap's setup (`setup`) or in the proof's env (`proof`), with the
# stops ignored, and the fence gets TERM, as qml_smoke_cancel and validate's
# stop_rows send it. The fence must return 143 within 10 s, CMD must never
# run, and no process of the world's PID namespace may outlive the fence.
# A process left behind is ended here by its namespace's init.
held_stop() {
  local file="$1" hold="$2" fenced monitor="" init="" ns="" i left=""
  roots amd
  rm -f -- "$TMP_ROOT/cmd-ran" "$TMP_ROOT/proof-waits"
  status=0
  set -m
  (cd -- "$TMP_ROOT/cwd" && exec env -i PATH="$TMP_ROOT/bin-$hold" HOME="${TMP_ROOT}-home" "$BASH" "$file" "${at[@]}" sh -c ': >"$1"; sleep 30' sh "$TMP_ROOT/cmd-ran") \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" &
  set +m
  fenced=$!
  # A bound on the wait for the reported state, not a reading. The run's
  # monitor is the fence's child whose bubblewrap writes --info-fd; the
  # probe's comes first.
  for ((i = 0; i < 200; i++)); do
    monitor="" init="" ns=""
    read -r monitor _ 2>/dev/null <"/proc/$fenced/task/$fenced/children" || true
    if [[ -n $monitor ]] && tr '\0' ' ' <"/proc/$monitor/cmdline" 2>/dev/null | grep -q -- ' --info-fd 3 '; then
      read -r init _ 2>/dev/null <"/proc/$monitor/task/$monitor/children" || true
      [[ -z $init ]] || ns="$(readlink -- "/proc/$init/ns/pid" 2>/dev/null)" || ns=""
    fi
    if [[ -n $ns && $ns != "$own_pidns" && ( $hold == setup || -e $TMP_ROOT/proof-waits ) ]]; then break; fi
    ns=""
    sleep 0.05
  done
  [[ -n $ns ]] || { kill -KILL -- "-$fenced" 2>/dev/null; wait "$fenced"; return 1; }
  kill -s TERM -- "$fenced"
  for ((i = 0; i < 200; i++)); do
    kill -0 -- "$fenced" 2>/dev/null || break
    sleep 0.05
  done
  if kill -0 -- "$fenced" 2>/dev/null; then
    status=fence-running
  else
    wait "$fenced" || status=$?
    # A real wait: the kernel ends a namespace within milliseconds.
    for ((i = 0; i < 40; i++)); do
      left="$(world_left "$ns")" || left=unreadable
      [[ -n $left ]] || break
      sleep 0.05
    done
  fi
  if [[ $status == fence-running || -n $left ]]; then
    kill -KILL -- "$init" "-$fenced" 2>/dev/null || true
    wait "$fenced" 2>/dev/null || true
  fi
  [[ $status == 143 && -z $left && ! -e $TMP_ROOT/cmd-ran ]] || { printf '        status=%s left=[%s] cmd-ran=%s\n' "$status" "${left//$'\n'/ }" "$([[ -e $TMP_ROOT/cmd-ran ]] && echo yes || echo no)"; return 1; }
# The shell reports on stderr a job a signal ended; the status says it.
} 2>/dev/null
# on_terminal FILE: the fence runs tty.sh from a real terminal, and a line
# is typed into it. In a background group of the terminal's own session the
# command would stop on its mode change or its read.
# The terminal runs in the case's own PID namespace: timeout ends unshare,
# which ends the namespace, a command a terminal stopped included.
on_terminal() {
  local log="$TMP_ROOT/tty.log" run
  roots amd
  : >"$log"
  rm -f -- "$log.ns"
  printf -v run '%q ' env -i PATH="$TMP_ROOT/bin-real" HOME="${TMP_ROOT}-home" TMPDIR="$TMP_ROOT" "$BASH" "$1" "${at[@]}" sh "$TMP_ROOT/tty.sh" "$log"
  status=0
  terminal_started=$SECONDS
  # The shell reports on stderr a job a signal ended; the status says it.
  { { echo typed; sleep 2; } | timeout -k 2 5 "${contain[@]}" script -qec "$run" /dev/null >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?; } 2>/dev/null
  terminal_secs=$((SECONDS - terminal_started))
  [[ $status -eq 0 && "$(<"$log")" == "mode-set"$'\n'"read=typed" ]]
}
# terminal_ends FILE: the terminal case over FILE, whatever its verdict,
# returns within 9 s, timeout's 5 s, its 2 s grace and the time to end
# the namespace, and
# leaves no process in the PID namespace tty.sh ran in.
terminal_ends() {
  local ns left
  on_terminal "$1" || true
  ns="$(<"$TMP_ROOT/tty.log.ns")" || return 1
  left="$(python3 -c 'import os, sys
for pid in filter(str.isdigit, os.listdir("/proc")):
    try:
        if os.readlink(f"/proc/{pid}/ns/pid") == sys.argv[1]:
            print(pid)
    except OSError:
        pass' "$ns")" || return 1
  [[ $terminal_secs -le 9 && -z $left ]]
}
refused() { # FILE WANT ARG...
  local file="$1" want="$2"
  shift 2
  run_fence "$file" none "$@"
  [[ $status -eq 2 && "$(first_error)" == "gpu-fence: refused: argument=$want" ]]
}

# The nightly Arch image has no service directories under /run. Overlay a
# disposable read-only /run so every present/absent combination is independent
# of the host, then enter the world and read the paths without creating them.
service_masks() { # FILE
  python3 - "$1" "$repo" "$TMP_ROOT" "$BASH" "$real_bwrap" <<'PYSERVICES'
import os
from pathlib import Path
import subprocess
import sys

fence, repo, scratch, bash, bwrap = sys.argv[1:]
base = Path(scratch) / "service-masks"
base.mkdir(exist_ok=True)
environment = {"PATH": os.environ["PATH"], "HOME": str(base / "home"), "TMPDIR": scratch}
paths = ("dbus", "tailscale")
for present in ((), ("dbus",), ("tailscale",), paths):
    label = "-".join(present) or "absent"
    fixture = base / label
    fixture.mkdir(exist_ok=True)
    for name in present:
        directory = fixture / name
        directory.mkdir(exist_ok=True)
        (directory / "host-marker").write_text("hidden")
    probe = """import os
from pathlib import Path
import sys
present = sys.argv[1:]
for name in ("dbus", "tailscale"):
    path = Path("/run") / name
    if name in present:
        assert path.is_dir() and not list(path.iterdir()), name
    else:
        assert not path.exists() and not path.is_symlink(), name
assert not os.access("/run", os.W_OK)
print("service-paths=isolated")
"""
    command = [bwrap, "--ro-bind", "/", "/", "--dev-bind", "/dev", "/dev",
               "--bind", scratch, scratch, "--ro-bind", str(fixture), "/run",
               "--unshare-net", "--unshare-pid", "--proc", "/proc", "--die-with-parent",
               "--", bash, fence, "--checkout", repo,
               "python3", "-c", probe, *present]
    completed = subprocess.run(command, env=environment, capture_output=True, text=True, timeout=20)
    assert completed.returncode == 0, (label, completed.returncode, completed.stderr)
    assert completed.stdout.splitlines() == ["service-paths=isolated"], (label, completed.stdout)
    skipped = ["/run/" + name for name in paths if name not in present]
    if skipped:
        assert completed.stderr.splitlines()[0] == "gpu-fence: service-masks skipped=" + ",".join(skipped), (label, completed.stderr)
    print("service-masks: present=" + (",".join(present) or "none") + " absent=" + (",".join(skipped) or "none"))
PYSERVICES
}

# The reaper cases run the fence over the plain device tree with a stand-in
# bwrap and a TMPDIR of their own under the scratch root, so they need no
# namespace and touch no other directory. `hold`'s bwrap stand-in makes the
# probe pass and, for the run itself, writes its pid to `held` and waits, so
# the fence owns a root until the case ends it. `stuck` holds an rm that
# fails for a path named stuck0, saying so on two stderr lines, and is the
# real one for every other.
mkdir -p "$TMP_ROOT/bin-hold" "$TMP_ROOT/bin-stuck"
for tool in chmod dirname env git id ln mkdir mktemp prlimit readlink realpath sed seq setsid stat sh sleep touch true; do
  for bin in hold stuck; do ln -s -- "$(type -P "$tool")" "$TMP_ROOT/bin-$bin/$tool"; done
done
ln -s -- "$(type -P rm)" "$TMP_ROOT/bin-hold/rm"
printf '#!/bin/sh\ncase " $* " in *" --info-fd "*) echo $$ >"%s"; exec sleep 300 ;; esac\nexit 0\n' "$TMP_ROOT/held" >"$TMP_ROOT/bin-hold/bwrap"
printf '#!/bin/sh\ncase "$*" in *stuck0*) echo "rm: stand-in keeps stuck0" >&2; echo "rm: and says so twice" >&2; exit 1 ;; esac\nexec %s "$@"\n' "$(type -P rm)" >"$TMP_ROOT/bin-stuck/rm"
chmod +x "$TMP_ROOT/bin-hold/bwrap" "$TMP_ROOT/bin-stuck/rm"
cp -- "$TMP_ROOT/bin-broken/bwrap" "$TMP_ROOT/bin-stuck/bwrap"
# reap_run FILE BIN DIR ARG...: one run of FILE, whose bwrap fails after the
# fence made and released its root, with DIR as the caller TMPDIR. Sets
# status and the streams.
reap_run() {
  local file="$1" bin="$2" dir="$3"
  shift 3
  roots plain
  status=0
  (cd -- "$TMP_ROOT/cwd" && env -i PATH="$TMP_ROOT/bin-$bin" HOME="${TMP_ROOT}-home" TMPDIR="$dir" "$BASH" "$file" "${at[@]}" "$@" true) \
    >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
}
# held_start FILE DIR: a fence that owns a root under DIR until held_end. Sets
# held_pid, held_root and held_command, the pid of what it waits on.
held_start() {
  local file="$1" dir="$2" made
  rm -f -- "$TMP_ROOT/held"
  mkdir -p -- "$dir"
  roots plain
  (cd -- "$TMP_ROOT/cwd" && exec env -i PATH="$TMP_ROOT/bin-hold" HOME="${TMP_ROOT}-home" TMPDIR="$dir" "$BASH" "$file" "${at[@]}" true) >/dev/null 2>&1 &
  held_pid=$!
  for _ in $(seq 1 100); do [[ -s $TMP_ROOT/held ]] && break; sleep 0.05; done
  [[ -s $TMP_ROOT/held ]] || return 1
  held_command="$(<"$TMP_ROOT/held")"
  made=("$dir"/vgshell-world.*)
  [[ ${#made[@]} -eq 1 && -d ${made[0]} ]] || return 1
  held_root="${made[0]}"
}
held_end() {
  kill -KILL "$held_command" 2>/dev/null || true
  wait "$held_pid" 2>/dev/null || true
}
# plant_dead DIR NAME [PID]: a root whose owner is PID, default a pid no host
# has, started at tick 1, in this PID namespace.
plant_dead() {
  local ns
  ns="$(readlink "/proc/$$/ns/pid")" && [[ $ns =~ ^pid:\[([0-9]+)\]$ ]] || return 1
  mkdir -p -- "$1/vgshell-world.${3:-4194305}-1-${BASH_REMATCH[1]}-r.$2"
}
# reap_killed FILE KIND: a SIGKILLed fence leaves its root, and the next run
# removes it and names it. KIND readonly gives the root read-only fixtures.
reap_killed() {
  local dir="$TMP_ROOT/reap-killed-$2" fixtures
  rm -rf -- "${dir:?}"
  held_start "$1" "$dir" || { held_end; return 1; }
  kill -KILL "$held_pid"
  wait "$held_pid" 2>/dev/null || true
  kill -KILL "$held_command"
  [[ -d $held_root ]] || return 1
  if [[ $2 == readonly ]]; then
    fixtures="$held_root/tmp/vgshell-smoke.x/tui-fixtures"
    mkdir -p -- "$fixtures"
    : >"$fixtures/fixture"
    chmod a-w -- "$fixtures/fixture" "$fixtures" "${fixtures%/*}"
  fi
  reap_run "$1" broken "$dir"
  [[ ! -e $held_root && "$(first_error)" == "gpu-fence: cleanup=reaped path=$held_root" ]] && ! compgen -G "$dir/vgshell-world.*" >/dev/null
}
# reap_live FILE: a run's root survives a run that starts while it is held.
reap_live() {
  local dir="$TMP_ROOT/reap-live" ok=false
  rm -rf -- "${dir:?}"
  held_start "$1" "$dir" || { held_end; return 1; }
  reap_run "$1" broken "$dir"
  [[ -d $held_root ]] && ! grep -qF "$held_root" "$TMP_ROOT/err" && ok=true
  held_end
  [[ $ok == true ]]
}
# reap_stuck FILE: a root that cannot be removed is reported by path, once,
# with rm's stderr on one line, on the run's own stderr, and the run goes on.
reap_stuck() {
  local dir="$TMP_ROOT/reap-stuck" stuck
  rm -rf -- "${dir:?}"
  plant_dead "$dir" stuck0 || return 1
  stuck=("$dir"/vgshell-world.*)
  reap_run "$1" stuck "$dir"
  [[ -d ${stuck[0]} && $status -eq 77 ]] &&
    [[ "$(grep -c -F 'cleanup=rm-failed' "$TMP_ROOT/err")" -eq 1 ]] &&
    grep -qxF -- "gpu-fence: cleanup=rm-failed path=${stuck[0]} rm-error=rm: stand-in keeps stuck0; rm: and says so twice" "$TMP_ROOT/err"
}
# reap_kept FILE: a --keep run's root is no orphan: the next run keeps it and
# says so.
reap_kept() {
  local dir="$TMP_ROOT/reap-kept" kept
  rm -rf -- "${dir:?}"
  mkdir -p -- "$dir"
  reap_run "$1" broken "$dir" --keep
  kept=("$dir"/vgshell-world.*)
  [[ ${#kept[@]} -eq 1 && -d ${kept[0]} ]] || return 1
  reap_run "$1" broken "$dir"
  [[ -d ${kept[0]} ]] && grep -qx -- "gpu-fence: cleanup=kept path=${kept[0]} reason=keep" "$TMP_ROOT/err"
}
# reap_ownerless FILE: a root with no owner in its name, made before the
# name carried one, is removed when it is old and nothing refers to it, and
# kept, and reported, while a process has its cwd there.
reap_ownerless() {
  local dir="$TMP_ROOT/reap-ownerless" ok=false
  rm -rf -- "${dir:?}"
  mkdir -p -- "$dir/vgshell-world.aaaaaa" "$dir/vgshell-world.bbbbbb"
  touch -d @1 -- "$dir/vgshell-world.aaaaaa" "$dir/vgshell-world.bbbbbb"
  (cd -- "$dir/vgshell-world.bbbbbb" && exec sleep 300) &
  held_command=$!
  reap_run "$1" broken "$dir"
  [[ ! -e $dir/vgshell-world.aaaaaa && -d $dir/vgshell-world.bbbbbb ]] &&
    grep -qx -- "gpu-fence: cleanup=kept path=$dir/vgshell-world.bbbbbb reason=referenced" "$TMP_ROOT/err" && ok=true
  kill -KILL "$held_command"
  wait "$held_command" 2>/dev/null || true
  [[ $ok == true ]]
}
# reap_reused FILE: a root whose pid is alive but started at another time
# belongs to a process that took the pid over, not its owner.
reap_reused() {
  local dir="$TMP_ROOT/reap-reused" reused
  rm -rf -- "${dir:?}"
  plant_dead "$dir" reuse0 "$$" || return 1
  reused=("$dir"/vgshell-world.*)
  reap_run "$1" broken "$dir"
  [[ "$(first_error)" == "gpu-fence: cleanup=reaped path=${reused[0]}" ]] && ! compgen -G "$dir/vgshell-world.*" >/dev/null
}
# reap_mounted FILE: an old owner-less root that a process has mounted into
# its namespace, with no cwd or descriptor there, is a live world's: kept.
reap_mounted() {
  local dir="$TMP_ROOT/reap-mounted" ok=false
  rm -rf -- "${dir:?}"
  mkdir -p -- "$dir/vgshell-world.dddddd/mnt" "$dir/source"
  touch -d @1 -- "$dir/vgshell-world.dddddd"
  unshare --user --map-root-user --mount sh -c 'mount --bind "$1" "$2" && : >"$3" && exec sleep 300' sh \
    "$dir/source" "$dir/vgshell-world.dddddd/mnt" "$dir/ready" &
  held_command=$!
  for _ in $(seq 1 100); do [[ -e $dir/ready ]] && break; sleep 0.05; done
  if [[ -e $dir/ready ]]; then
    reap_run "$1" broken "$dir"
    [[ -d $dir/vgshell-world.dddddd ]] &&
      grep -qx -- "gpu-fence: cleanup=kept path=$dir/vgshell-world.dddddd reason=referenced" "$TMP_ROOT/err" && ok=true
  fi
  kill -KILL "$held_command" 2>/dev/null || true
  wait "$held_command" 2>/dev/null || true
  [[ $ok == true ]]
}
# reap_young FILE: an owner-less root just made may be a live run's, which
# holds no reference until bubblewrap starts, so it is kept and reported.
reap_young() {
  local dir="$TMP_ROOT/reap-young"
  rm -rf -- "${dir:?}"
  mkdir -p -- "$dir/vgshell-world.cccccc"
  reap_run "$1" broken "$dir"
  [[ -d $dir/vgshell-world.cccccc ]] &&
    grep -qx -- "gpu-fence: cleanup=kept path=$dir/vgshell-world.cccccc reason=owner-unproved" "$TMP_ROOT/err"
}
# reap_unknown FILE: a root whose name holds no owner, or whose owner lives
# in another PID namespace, is kept and reported.
reap_unknown() {
  local dir="$TMP_ROOT/reap-unknown"
  rm -rf -- "${dir:?}"
  mkdir -p -- "$dir/vgshell-world.junk" "$dir/vgshell-world.4194305-1-1-r.other0"
  reap_run "$1" broken "$dir"
  [[ -d $dir/vgshell-world.junk && -d $dir/vgshell-world.4194305-1-1-r.other0 ]] &&
    grep -qx -- "gpu-fence: cleanup=kept path=$dir/vgshell-world.junk reason=no-owner-in-name" "$TMP_ROOT/err" &&
    grep -qx -- "gpu-fence: cleanup=kept path=$dir/vgshell-world.4194305-1-1-r.other0 reason=other-namespace" "$TMP_ROOT/err"
}

# The throwaway hosts: the trees the outer namespace shows in place of
# /sys/class and /run. `empty` registers nothing; each other plants one fact
# of a person's computer.
for host in empty input connector user bus amdgpu admitted; do
  mkdir -p -- "$TMP_ROOT/host-$host/class/input" "$TMP_ROOT/host-$host/class/drm" "$TMP_ROOT/host-$host/run"
done
mkdir -- "$TMP_ROOT/host-input/class/input/input0" "$TMP_ROOT/host-connector/class/drm/card0-DP-1"
mkdir -p -- "$TMP_ROOT/host-user/run/user/1000" "$TMP_ROOT/host-bus/run/dbus" "$TMP_ROOT/host-amdgpu/class/drm/card1/device"
: >"$TMP_ROOT/host-bus/run/dbus/system_bus_socket"
echo 226:1 >"$TMP_ROOT/host-amdgpu/class/drm/card1/dev"
ln -s ../../../bus/pci/drivers/amdgpu "$TMP_ROOT/host-amdgpu/class/drm/card1/device/driver"
mkdir -p -- "$TMP_ROOT/host-admitted/class/drm/card1/device"
echo 226:1 >"$TMP_ROOT/host-admitted/class/drm/card1/dev"
ln -s ../../../bus/pci/drivers/amdgpu "$TMP_ROOT/host-admitted/class/drm/card1/device/driver"
printf '0x1002\n' >"$TMP_ROOT/host-admitted/class/drm/card1/device/vendor"
printf '0x1586\n' >"$TMP_ROOT/host-admitted/class/drm/card1/device/device"
# bin-none and python3, which the throwaway world's subreaper and sweep and
# the cases' command run.
mkdir -- "$TMP_ROOT/bin-throwaway"
for tool in "$TMP_ROOT"/bin-none/*; do ln -s -- "$(readlink -- "$tool")" "$TMP_ROOT/bin-throwaway/${tool##*/}"; done
ln -s -- "$(type -P python3)" "$TMP_ROOT/bin-throwaway/python3"
# The throwaway world's command: what it reads of its environment, its
# limits and a nested --check, then a grandchild of the fence in a session
# of its own, which outlives this command. `idle` then marks it ready and
# waits for the KILL the no-progress stop sends.
cat >"$TMP_ROOT/throwaway-cmd.py" <<'PY'
import json, os, pathlib, subprocess, sys, time
report, mode, bash, fence = sys.argv[1:]
root = os.environ["VGSHELL_WORLD_ROOT"]
planted = ("FENCE_TEST_VALUE", "WAYLAND_DISPLAY", "DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "VGS_VALIDATE_ROW_MEMORY")
under = ("HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "TMPDIR")
limits = {}
with open("/proc/self/limits") as stream:
    for line in stream:
        for key, name in (("Max data size", "data"), ("Max core file size", "core")):
            if line.startswith(key + " "):
                limits[name] = line[len(key):].split()[0]
quiet = {"stdin": subprocess.DEVNULL, "stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
# The runtime the harness takes: a private XDG_RUNTIME_DIR under the root
# whose owned/ is the root's runtime, where its mktemp of the sandbox
# runtime (harness.sh) succeeds and lands.
def runtime():
    directory = pathlib.Path(os.environ.get("XDG_RUNTIME_DIR", "/"))
    if not directory.is_relative_to(root) or not directory.is_dir() or directory.stat().st_mode & 0o777 != 0o700:
        return "private-unowned"
    if (directory / "owned").resolve() != pathlib.Path(root, "runtime").resolve():
        return "owned-elsewhere"
    made = subprocess.run(["mktemp", "-d", str(directory / "owned/x.XXXXXX")], capture_output=True, text=True)
    if made.returncode or not pathlib.Path(made.stdout.strip()).resolve().is_relative_to(pathlib.Path(root, "runtime").resolve()):
        return "mktemp-failed"
    return "owned"
facts = {
    "root": root,
    "leaked": [name for name in planted if name in os.environ],
    "outside": [name for name in under if not pathlib.Path(os.environ.get(name, "/")).is_relative_to(root)],
    "runtime": runtime(),
    "marker": os.environ.get("VGS_TEST_RUN"),
    "limits": limits,
    "check": subprocess.run([bash, fence, "--check"], **quiet).returncode,
    "grandchild": subprocess.Popen(["setsid", "sleep", "300"], **quiet).pid,
}
pathlib.Path(report, "facts.json").write_text(json.dumps(facts))
if mode == "idle":
    pathlib.Path(report, "ready").write_text("ready\n")
    time.sleep(300)
PY
# throwaway.py FENCE BASH SCRATCH BIN MODE WORD...: PID 1's child in the
# outer namespace. It runs FENCE with WORD... from an environment that holds
# PATH, the BIN directory alone, HOME, TMPDIR, a caller runtime and the
# planted names, writes the fence's stderr to SCRATCH/err and prints what
# the run left: `run` and `kill` the command's readings, the fence's status
# and whether the grandchild and the root are gone once the fence returns;
# `kill` KILLs the command the root's info names, as qml_smoke_end_world
# does; `start` whether a command that would make a marker started;
# `foreign` the --check status over a planted root whose owner is a live
# process that is no ancestor of the check, then over one whose owner is.
cat >"$TMP_ROOT/throwaway.py" <<'PY'
import json, os, pathlib, re, signal, subprocess, sys, tempfile, time
fence, bash, scratch, bin_dir, mode, *words = sys.argv[1:]
run = pathlib.Path(tempfile.mkdtemp(prefix="throwaway-run-", dir=scratch))
for name in ("home", "tmp", "report", "caller-runtime"):
    (run / name).mkdir()
env = {"PATH": bin_dir, "HOME": str(run / "home"), "TMPDIR": str(run / "tmp"), "XDG_RUNTIME_DIR": str(run / "caller-runtime"),
       "VGS_VALIDATE_ROW_MEMORY": "268435456", "FENCE_TEST_VALUE": "planted", "WAYLAND_DISPLAY": "planted", "DISPLAY": ":99",
       "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus"}
command = ["python3", str(pathlib.Path(scratch, "throwaway-cmd.py")), str(run / "report")]
streams = {"stdin": subprocess.DEVNULL, "stdout": subprocess.DEVNULL, "stderr": open(pathlib.Path(scratch, "err"), "w")}
def ended(pid):
    try:
        with open("/proc/%d/stat" % pid) as stream:
            return stream.read().rpartition(") ")[2].split()[0] == "Z"
    except OSError:
        return True
def left(facts):
    print("grandchild=" + ("ended" if ended(facts["grandchild"]) else "alive"))
    print("root=" + ("left" if os.path.lexists(facts["root"]) else "removed"))
def facts():
    return json.loads((run / "report/facts.json").read_text())
if mode == "run":
    status = subprocess.run([bash, fence, *words, *command, "run", bash, fence], env=env, timeout=30, **streams).returncode
    read = facts()
    print("status=%d" % status)
    print("check=%d" % read["check"])
    print("environment=" + ("declared" if not read["leaked"] and read["marker"] == "1" else "leaked:" + ",".join(read["leaked"])))
    print("paths=" + ("under-root" if not read["outside"] else "outside:" + ",".join(read["outside"])))
    print("runtime=" + read["runtime"])
    print("limits=data:%s,core:%s" % (read["limits"].get("data"), read["limits"].get("core")))
    left(read)
elif mode == "kill":
    world = subprocess.Popen([bash, fence, *words, *command, "idle", bash, fence], env=env, **streams)
    info = None
    for _ in range(200):
        if (run / "report/ready").exists():
            read = facts()
            text = pathlib.Path(read["root"], "info").read_text() if pathlib.Path(read["root"], "info").exists() else ""
            child = re.search(r'^ *"child-pid": *([0-9]+),?$', text, re.M)
            space = re.search(r'^ *"pid-namespace": *([0-9]+),?$', text, re.M)
            if child and space:
                info = int(child.group(1)), space.group(1)
                break
        time.sleep(0.05)
    assert info, "the world recorded no command"
    if os.readlink("/proc/%d/ns/pid" % info[0]) == "pid:[%s]" % info[1]:
        os.kill(info[0], signal.SIGKILL)
    print("status=%d" % world.wait(timeout=30))
    left(read)
elif mode == "start":
    marker = run / "marker"
    status = subprocess.run([bash, fence, *words, "touch", str(marker)], env=env, timeout=30, **streams).returncode
    print("status=%d" % status)
    print("command=" + ("started" if marker.exists() else "none"))
elif mode == "foreign":
    sibling = subprocess.Popen(["sleep", "30"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
    try:
        for label, pid, suffix in (("foreign", sibling.pid, "planta"), ("ancestor", os.getpid(), "plantb")):
            with open("/proc/%d/stat" % pid) as stream:
                start = stream.read().rpartition(") ")[2].split()[19]
            space = re.fullmatch(r"pid:\[([0-9]+)\]", os.readlink("/proc/%d/ns/pid" % pid)).group(1)
            root = run / ("vgshell-world.%d-%s-%s-r.%s" % (pid, start, space, suffix))
            root.mkdir()
            (root / "throwaway").write_text("")
            status = subprocess.run([bash, fence, "--check"], env={**env, "VGSHELL_WORLD_ROOT": str(root)}, timeout=30, **streams).returncode
            print("%s=%d" % (label, status))
    finally:
        sibling.kill()
        sibling.wait()
elif mode == "stall":
    os.execve(bash, [bash, str(pathlib.Path(scratch, "stall-driver.sh")), fence, scratch, bin_dir, *words], {"PATH": bin_dir})
else:
    sys.exit("throwaway.py: mode=" + mode)
PY
# stall.sh RUN: a throwaway world's command that stalls as a harness does
# before it writes its `world` record, with TERM ignored, while a
# grandchild in a session of its own holds the run log open.
cat >"$TMP_ROOT/stall.sh" <<'SH'
run="$1"
trap '' TERM
setsid sh -c 'trap "" TERM; while :; do sleep 1; done' &
printf '%s\n' "$!" >"$run/grandchild"
: >"$run/ready"
while :; do sleep 1; done
SH
# stall-driver.sh FENCE SCRATCH BIN QML_SMOKE: qml-smoke's no-progress
# stop, its own qml_smoke_owns_child and qml_smoke_end_world read from
# QML_SMOKE, over a throwaway fence that runs stall.sh with the run log a
# pipe to a reader that ends at EOF, as the driver's tee does. After the
# TERM the stall ignores it takes the stop's first step, waits one bound
# for the fence to end, takes the second, and then waits one bound for the
# reader. It prints whether the reader reached EOF, so a driver that waits
# on it returns, and whether the grandchild ended.
cat >"$TMP_ROOT/stall-driver.sh" <<'SH'
set -euo pipefail
fence="$1" scratch="$2" bin="$3" qml_smoke="$4"
source "${fence%/*}/reap.sh"
functions="$(sed -n '/^  qml_smoke_owns_child() {$/,/^  }$/p; /^  qml_smoke_end_world() {$/,/^  }$/p' "$qml_smoke")"
[[ $functions == *'qml_smoke_owns_child() {'* && $functions == *'qml_smoke_end_world() {'* ]] || { echo functions=unextracted; exit 1; }
eval "$functions"
ended() { local line=""; read -r line 2>/dev/null <"/proc/$1/stat" || return 0; line="${line##*) }"; [[ ${line%% *} == Z ]]; }
run="$(mktemp -d "$scratch/stall-run.XXXXXX")"
mkdir -- "$run/tmp" "$run/home" "$run/attempt"
# The attempt fence shares the driver's TMPDIR.
export TMPDIR="$run/tmp"
exec {log}> >(exec "$BASH" -c 'while IFS= read -r line; do printf "%s\n" "$line"; done' >"$run/run.log")
log_pid=$!
env -i PATH="$bin" HOME="$run/home" TMPDIR="$TMPDIR" "$BASH" "$fence" --throwaway-host -- "$BASH" "$scratch/stall.sh" "$run" >&"$log" 2>&1 {log}>&- &
qml_smoke_fence_pid=$!
exec {log}>&-
# The stop reads the info the fence writes once CMD has started.
for ((tick = 0; tick < 200; tick++)); do [[ -e $run/ready ]] && compgen -G "$TMPDIR/vgshell-world.*/info" >/dev/null && break; sleep 0.05; done
[[ -e $run/ready ]] && compgen -G "$TMPDIR/vgshell-world.*/info" >/dev/null || { echo stall=unready; exit 1; }
qml_smoke_phase=attempt qml_smoke_attempt="$run/attempt" qml_smoke_idle_secs=1 qml_smoke_end_step=0 smoke_log_dir="$run"
kill -TERM -- "$qml_smoke_fence_pid" 2>/dev/null || true
qml_smoke_end_world 2>>"$run/driver.err"
for ((tick = 0; tick < 100; tick++)); do ended "$qml_smoke_fence_pid" && break; sleep 0.1; done
qml_smoke_end_world 2>>"$run/driver.err"
for ((tick = 0; tick < 100; tick++)); do ended "$log_pid" && break; sleep 0.1; done
if ended "$log_pid"; then echo log=closed; else echo log=open; fi
grandchild=""
read -r grandchild <"$run/grandchild" || true
if [[ -n $grandchild ]] && ! ended "$grandchild"; then echo grandchild=alive; else echo grandchild=ended; fi
SH
# on_host FILE HOST MODE WORD...: throwaway.py over FILE in the outer
# namespace, the only boundary around a throwaway world's command on this
# computer: the host read-only but for the scratch root, a minimal /dev
# with no /dev/dri (bwrap --dev), HOST's trees in place of /sys/class and
# /run, no network and a PID namespace of its own, whose end ends what a
# defect leaves. No case's command opens a device. Sets status; the
# driver's report is $TMP_ROOT/out and the fence's stderr $TMP_ROOT/err.
on_host() {
  local file="$1" host="$TMP_ROOT/host-$2" mode="$3"
  shift 3
  status=0
  : >"$TMP_ROOT/err"
  timeout -k 2 90 env -i "$real_bwrap" --ro-bind / / --dev /dev --bind "$TMP_ROOT" "$TMP_ROOT" \
    --ro-bind "$host/class" /sys/class --ro-bind "$host/run" /run \
    --unshare-net --unshare-pid --proc /proc --die-with-parent \
    -- "$(type -P python3)" -I "$TMP_ROOT/throwaway.py" "$file" "$BASH" "$TMP_ROOT" "$TMP_ROOT/bin-throwaway" "$mode" "$@" \
    >"$TMP_ROOT/out" || status=$?
}
# throwaway_runs FILE: on the empty host a declared throwaway world runs the
# command in the declared environment, under the ceiling, with a passing
# --check, and ends its grandchild before it removes the root.
throwaway_runs() {
  local want="status=0
check=0
environment=declared
paths=under-root
runtime=owned
limits=data:268435456,core:0
grandchild=ended
root=removed"
  on_host "$1" empty run --throwaway-host
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == "$want" ]] &&
    grep -qx -- 'gpu-fence: world=throwaway' "$TMP_ROOT/err" &&
    grep -qx -- 'gpu-fence: ceiling=data limit=268435456' "$TMP_ROOT/err"
}
# throwaway_killed FILE: a KILL of the command, the no-progress stop, still
# ends its grandchild and removes the root.
throwaway_killed() {
  on_host "$1" empty kill --throwaway-host
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'status=137\ngrandchild=ended\nroot=removed' ]]
}
# throwaway_refused FILE HOST FACT PATH: HOST's planted fact stops the run
# before the command, naming FACT at PATH.
throwaway_refused() {
  on_host "$1" "$2" start --throwaway-host
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'status=77\ncommand=none' &&
     "$(first_error)" == "gpu-fence: status=not-measured reason=throwaway-refused fact=$3 path=$4" ]]
}
# throwaway_trees FILE: a throwaway world reads only the real trees, so
# --sys over an empty tree is refused, never the throwaway world.
throwaway_trees() {
  on_host "$1" empty start --throwaway-host --sys "$TMP_ROOT/host-empty"
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'status=2\ncommand=none' && "$(first_error)" == "gpu-fence: refused: throwaway=--sys" ]]
}
# A state fixture requires a private mount even on a declared throwaway host.
throwaway_vpn_state() {
  on_host "$1" empty start --throwaway-host --vpn-state
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'status=2\ncommand=none' && "$(first_error)" == "gpu-fence: refused: throwaway=--vpn-state" ]]
}
# throwaway_undeclared FILE: the same empty host with no declaration takes
# the bubblewrap world, which a PATH with no bwrap cannot make.
throwaway_undeclared() {
  on_host "$1" empty start
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'status=77\ncommand=none' && "$(first_error)" == "gpu-fence: status=not-measured reason=bwrap-missing" ]]
}
# throwaway_foreign FILE: a planted marker whose owner is a live process but
# no ancestor of the check passes no check; the same root owned by the
# check's ancestor does, so the owner's ancestry is what the check reads.
throwaway_foreign() {
  on_host "$1" empty foreign
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'foreign=1\nancestor=0' ]]
}
# throwaway_stalled FILE [QML_SMOKE]: qml-smoke's no-progress stop ends a
# throwaway world whose command stalls before the harness records it, with
# TERM ignored: the run log reaches EOF, so the driver returns, and the
# command's grandchild has ended. A KILL of the fence alone would leave
# that tree holding the log.
throwaway_stalled() {
  on_host "$1" empty stall "${2:-$repo/scripts/qml-smoke.sh}"
  [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == $'log=closed\ngrandchild=ended' ]]
}

# Rows: label | whether the case makes a namespace | the case and its words.
cases=(
  "the check leaves the caller checkout byte-identical|no|check_readonly"
  "a visible amdgpu node needs the fence|no|check_is amd 1"
  "a host with no amdgpu node needs the fence|no|check_is plain 1"
  "the namespace hides every amdgpu path, keeps the rest and proves both|yes|hides"
  "a host with no amdgpu node runs the command in a PID namespace with every path kept|yes|plain_namespace"
  "the namespace keeps the amdgpu node D144 admits by its PCI ids and hides the other|yes|admits"
  "the world drops every installed face of a bundled font family and keeps the host's other faces|yes|fonts_dropped"
  "a world over its memory ceiling fails, naming it, while one under it beside it passes|yes|ceiling_alone"
  "a world keeps a lower data limit it inherited|yes|ceiling_inherited"
  "a memory ceiling that is no positive whole number of bytes is refused|no|ceiling_refused"
  "service masks hide present paths and leave absent paths absent|yes|service_masks"
  "a qs the caller puts first on PATH is found first in the world and the harness's sandbox, beside the native node|yes|path_order"
  "a SIGKILL of the fence ends every process its command started|yes|fence_killed"
  "TERM to the fence reaches the command once and its exit trap ends before the fence returns|yes|stops_once pid TERM 43"
  "INT to the fence reaches the command once and its exit trap ends before the fence returns|yes|stops_once pid INT 30"
  "HUP to the fence reaches the command once and its exit trap ends before the fence returns|yes|stops_once pid HUP 29"
  "TERM to the fence's process group reaches the command once|yes|stops_once group TERM 43"
  "two TERMs at once to the fence reach the command once|yes|stops_once twice TERM 43"
  "TERM to the fence reaches the command's foreground command|yes|stops_foreground"
  "TERM to the fence reaches a foreground command timeout runs in a group of its own|yes|stops_foreground timeout 20"
  "a TERM after an INT the command carried on from ends the run|yes|int_then_term"
  "a TERM while bubblewrap sets up the world ends every process of it before the fence returns|yes|held_stop setup"
  "a TERM while the proof still ignores the stops ends the world before the command runs|yes|held_stop proof"
  "a command run from a terminal changes its mode and reads it|yes|on_terminal"
  "a host with no bubblewrap starts nothing|no|no_bwrap"
  "a namespace bubblewrap cannot make starts nothing|no|no_namespace"
  "an amdgpu path that resolves inside starts nothing|no|proof_sees"
  "a kept node gone inside starts nothing|no|proof_misses"
  "a failed proof names its reasons before the paths it read|no|proof_orders"
  "a node sysfs does not list starts nothing|no|unplaced stray-node dri/card7"
  "an entry that is no link starts nothing|no|unplaced stray-file char/9:9"
  "a SIGKILLed run's root is removed by the next run|no|reap_killed plain"
  "a root with read-only fixtures is removed by the next run|no|reap_killed readonly"
  "a live run's root survives a run that starts beside it|no|reap_live"
  "a root that cannot be removed is reported by path|no|reap_stuck"
  "a kept root is never removed and is reported as kept|no|reap_kept"
  "a root with no owner is removed unless a process refers to it|no|reap_ownerless"
  "a root whose pid another process took over is removed|no|reap_reused"
  "an old owner-less root a process has mounted is kept and reported|yes|reap_mounted"
  "an owner-less root younger than any run can be is kept and reported|no|reap_young"
  "a root whose name holds no owner or whose owner lives elsewhere is kept and reported|no|reap_unknown"
  "a device number that is none starts nothing|no|unreadable"
  "a call with no command is refused|no|refused missing-command"
  "an unknown option is refused|no|refused --nope --nope"
  "a declared throwaway host runs the command in the declared environment and ends what it left|yes|throwaway_runs"
  "a KILL of a throwaway world's command still ends what it left and removes the root|yes|throwaway_killed"
  "a throwaway host with an input device starts nothing|yes|throwaway_refused input input /sys/class/input/input0"
  "a throwaway host with a display output starts nothing|yes|throwaway_refused connector connector /sys/class/drm/card0-DP-1"
  "a throwaway host with a login session starts nothing|yes|throwaway_refused user session /run/user/1000"
  "a throwaway host with a system bus starts nothing|yes|throwaway_refused bus session /run/dbus/system_bus_socket"
  "a throwaway host with an amdgpu node starts nothing|yes|throwaway_refused amdgpu amdgpu /dev/dri/card1"
  "a throwaway host with an admitted amdgpu node starts nothing|yes|throwaway_refused admitted amdgpu /dev/dri/card1"
  "a throwaway host named by --sys is refused|yes|throwaway_trees"
  "a throwaway host cannot start a command with a VPN state mount|yes|throwaway_vpn_state"
  "a host that declares no throwaway world takes the bubblewrap world|yes|throwaway_undeclared"
  "a throwaway marker whose owner is no ancestor passes no check|yes|throwaway_foreign"
  "a no-progress stop ends a throwaway world that stalls before the harness records it|yes|throwaway_stalled"
)
# run_case FILE LABEL: 0 green, 1 red, 2 when it needs a namespace this
# host cannot make, 3 when no case carries LABEL.
run_case() {
  local file="$1" row label needs words
  for row in "${cases[@]}"; do
    IFS='|' read -r label needs words <<<"$row"
    [[ $label == "$2" ]] || continue
    [[ $needs == no || $namespace == true ]] || return 2
    # shellcheck disable=SC2086 # the row's words are the case and its arguments
    if ${words%% *} "$file" ${words#"${words%% *}"}; then return 0; fi
    return 1
  done
  return 3
}
show() { printf '        exit=%s\n' "$status"; sed 's/^/        /' -- "$TMP_ROOT/out" "$TMP_ROOT/err"; }
for row in "${cases[@]}"; do
  label="${row%%|*}"
  result=0
  run_case "$fence" "$label" || result=$?
  case "$result" in
    0) ok "$label" ;;
    2) unmeasured=$((unmeasured + 1)); printf '  skip  %s\n' "$label" ;;
    *) fail "$label"; show ;;
  esac
done

# mutate FILE OLD NEW OUT: a copy of FILE with OLD, which must occur once,
# replaced by NEW.
mutate() {
  local text rest count
  text="$(<"$1")"
  rest="${text//"$2"/}"
  count=$(( (${#text} - ${#rest}) / ${#2} ))
  if [[ $count -ne 1 ]]; then
    printf '        mutation matched %s times: %s\n' "$count" "$2"
    return 1
  fi
  printf '%s\n' "${text/"$2"/"$3"}" >"$4"
  ! cmp -s -- "$1" "$4" || { printf '        mutation left the file unchanged: %s\n' "$2"; return 1; }
}
# mutate_fence OLD NEW DIR: DIR/gpu-fence.sh beside DIR/reap.sh, the reaper
# it sources, with OLD, which must occur once in the two, replaced by NEW.
mutate_fence() {
  local file found=0
  mkdir -- "$3" || return 1
  cp -- "$fence" "$reap" "$3/"
  for file in "$fence" "$reap"; do
    [[ "$(<"$file")" == *"$1"* ]] || continue
    found=$((found + 1))
    mutate "$file" "$1" "$2" "$3/${file##*/}" || return 1
  done
  [[ $found -eq 1 ]] || { printf '        mutation matched in %s files: %s\n' "$found" "$1"; return 1; }
}

# Controls, four fields each: label, text, replacement, and the case that
# must go red.
# shellcheck disable=SC2034 # run_controls reads the table by name
controls=(
  'the fence admits home'"'"'s Granite Ridge GPU'
  'admitted_amd=(0x1002:0x1586)'
  'admitted_amd=(0x1002:0x1586 0x1002:0x13c0)'
  'the namespace keeps the amdgpu node D144 admits by its PCI ids and hides the other'
  'the fence admits no amdgpu node'
  'if [[ $driver == amdgpu ]] && amd_admitted "$node"; then'
  'if false; then'
  'the namespace keeps the amdgpu node D144 admits by its PCI ids and hides the other'
  'an amdgpu node with no PCI ids is admitted'
  'read -r vendor 2>/dev/null <"$1/device/vendor" || return 1'
  'read -r vendor 2>/dev/null <"$1/device/vendor" || return 0'
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'the world keeps the host'"'"'s faces of the bundled families'
  'mounts+=(--ro-bind "$fence_dir/fonts.conf" "$font_target")'
  :
  'the world drops every installed face of a bundled font family and keeps the host'"'"'s other faces'
  'the throwaway world starts on an admitted amdgpu node'
  '((${#admitted[@]} == 0)) || host_refused amdgpu "${admitted[0]}"'
  :
  'a throwaway host with an admitted amdgpu node starts nothing'
  'the check writes a probe into the checkout'
  '    if exposed || ! fenced; then exit 1; fi'
  '    : >"$checkout/probe"; if exposed || ! fenced; then exit 1; fi'
  'the check leaves the caller checkout byte-identical'
  'the world leads PATH with the native node'"'"'s own directory'
  'export PATH="$fence_dir/node:$PATH"'
  'export PATH="${world_node%/*}:$PATH"'
  'a qs the caller puts first on PATH is found first in the world and the harness'"'"'s sandbox, beside the native node'
  'the world sets no data ceiling'
  'fence=(prlimit "--data=$ceiling:$ceiling" --core=0 -- "${fence[@]}")'
  :
  'a world over its memory ceiling fails, naming it, while one under it beside it passes'
  'the world names no ceiling'
  'note "ceiling=data limit=${line%% *}"'
  :
  'a world over its memory ceiling fails, naming it, while one under it beside it passes'
  'a world takes its setting over the lower limit it inherited'
  '[[ $limit == unlimited ]] || ((limit >= ceiling)) || ceiling=$limit'
  :
  'a world keeps a lower data limit it inherited'
  'any setting is a ceiling'
  '[[ $ceiling =~ ^[1-9][0-9]{0,17}$ ]] ||'
  'true ||'
  'a memory ceiling that is no positive whole number of bytes is refused'
  'an absent service path is unconditionally masked'
  'if [[ -e $service_path ]]; then'
  'if true; then'
  'service masks hide present paths and leave absent paths absent'
  'the fence with no restriction'
  '"${mounts[@]}" "${rebuild[@]}" "${network[@]}"'
  '"${mounts[@]}" "${network[@]}"'
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'a host with a visible amdgpu node runs the command directly'
  'if [[ $fresh == false ]] && fenced && ! exposed; then'
  'if [[ $fresh == false ]]; then'
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'outside a fence a host with no amdgpu node runs the command directly'
  'if [[ $fresh == false ]] && fenced && ! exposed; then'
  'if [[ $fresh == false ]] && ! exposed; then'
  'a host with no amdgpu node runs the command in a PID namespace with every path kept'
  'the check passes outside a fence'
  'if exposed || ! fenced; then exit 1; fi'
  'if exposed; then exit 1; fi'
  'a host with no amdgpu node needs the fence'
  'a link to an amdgpu node is made again'
  'elif [[ -n ${amd_target[$target]:-} ]]; then'
  'elif false; then'
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'no other node is bound back'
  'rebuild+=(--dev-bind "$entry" "$entry")'
  :
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'no link is made again'
  'rebuild+=("${symlinks[@]}")'
  :
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'the namespace is no PID namespace'
  ' --unshare-pid --proc /proc'
  ''
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'bubblewrap outlives the fence'
  '--proc /proc --die-with-parent --new-session'
  '--proc /proc --new-session'
  'a SIGKILL of the fence ends every process its command started'
  'the command'"'"'s status is lost'
  'exit "$status" ;;'
  'exit $((status ? 1 : 0)) ;;'
  'the namespace hides every amdgpu path, keeps the rest and proves both'
  'the fence hands itself to bubblewrap'
  '"${fence[@]}" --info-fd 3 "${proof[@]}" "$@" 3>"$fence_dir/info" &'
  'exec "${fence[@]}" "${proof[@]}" "$@"'
  'TERM to the fence reaches the command once and its exit trap ends before the fence returns'
  'TERM is not handed on'
  'trap '"'"'forward TERM 143'"'"' TERM'
  :
  'TERM to the fence reaches the command once and its exit trap ends before the fence returns'
  'the command keeps the signals bubblewrap'"'"'s monitor ignores'
  'proof=(-- env --default-signal=TERM,INT,HUP "$BASH"'
  'proof=(-- "$BASH"'
  'TERM to the fence reaches the command once and its exit trap ends before the fence returns'
  'a stop before the command starts KILLs the monitor alone'
  'end_world "$monitor"'
  'kill -s KILL -- "$monitor"'
  'a TERM while bubblewrap sets up the world ends every process of it before the fence returns'
  'a stop goes to the namespace'"'"'s first child whether or not it has the stops back'
  'if [[ -e $fence_dir/stops-restored ]]; then'
  'if true; then'
  'a TERM while the proof still ignores the stops ends the world before the command runs'
  'INT is not handed on'
  'trap '"'"'forward INT 130'"'"' INT'
  :
  'INT to the fence reaches the command once and its exit trap ends before the fence returns'
  'HUP is not handed on'
  'trap '"'"'forward HUP 129'"'"' HUP'
  :
  'HUP to the fence reaches the command once and its exit trap ends before the fence returns'
  'a signal goes to CMD alone'
  '[[ -z $child ]] || stop_session "$1" "$child"'
  '[[ -z $child ]] || kill -s "$1" -- "$child" 2>/dev/null || true'
  'TERM to the fence reaches the command'"'"'s foreground command'
  'a signal goes to CMD'"'"'s process group alone'
  '      queue+=("${children[@]}")'
  '      :'
  'TERM to the fence reaches a foreground command timeout runs in a group of its own'
  'a later signal is handed on too'
  '((forwarded[$1]++ == 0)) || return 0'
  :
  'TERM to the fence reaches the command once and its exit trap ends before the fence returns'
  'a later signal of another kind is dropped'
  'declare -A forwarded=()
forward() {
  ((forwarded[$1]++ == 0))'
  'forwarded=0
forward() {
  ((forwarded++ == 0))'
  'a TERM after an INT the command carried on from ends the run'
  'the fence returns when the signal arrives'
  'while ours "$monitor"; do'
  'while false; do'
  'TERM to the fence reaches the command once and its exit trap ends before the fence returns'
  'the fence waits a fixed number of times'
  'while ours "$monitor"; do'
  'for _ in 1 2; do'
  'TERM to the fence reaches the command once and its exit trap ends before the fence returns'
  'the command stays in the caller'"'"'s terminal session'
  '--die-with-parent --new-session'
  --die-with-parent
  'a command run from a terminal changes its mode and reads it'
  'a missing bubblewrap runs the command'
  'command -v bwrap >/dev/null 2>&1 || { fault bwrap-missing; exit 77; }'
  'command -v bwrap >/dev/null 2>&1 || exec "$@"'
  'a host with no bubblewrap starts nothing'
  'a failed namespace runs the command'
  '*) fault namespace-failed "exit=$status"; printf '"'"'%s\n'"'"' "$probe" >&2; exit 77 ;;'
  '*) exec "$@" ;;'
  'a namespace bubblewrap cannot make starts nothing'
  'the proof passes an amdgpu path that resolves'
  'fault amd-node-visible "path=$1"; broken=true'
  'fault amd-node-visible "path=$1"'
  'an amdgpu path that resolves inside starts nothing'
  'the proof passes a kept node that is gone'
  'fault node-missing "path=$1"; broken=true'
  'fault node-missing "path=$1"'
  'a kept node gone inside starts nothing'
  'a proof line is printed as its path is read'
  'proof+=("absent path=$1")'
  'note "absent path=$1"'
  'a failed proof names its reasons before the paths it read'
  'a node sysfs does not list is passed'
  '    else
      fault entry-unclassified "path=$entry"; exit 77
'
  '    else
      :
'
  'a node sysfs does not list starts nothing'
  'an entry that is no link is dropped'
  '[[ -L $entry ]] || { fault entry-unclassified "path=$entry"; exit 77; }'
  '[[ -L $entry ]] || continue'
  'an entry that is no link starts nothing'
  'any text is a device number'
  '[[ $number =~ ^[0-9]+:[0-9]+$ ]] ||'
  'true ||'
  'a device number that is none starts nothing'
  'a call with no command runs nothing and passes'
  '(($#)) || { note "refused: argument=missing-command"; exit 2; }'
  '(($#)) || exit 0'
  'a call with no command is refused'
  'the next run does not look for orphans'
  '    reap_orphans gpu-fence '
  '    : gpu-fence '
  "a SIGKILLed run's root is removed by the next run"
  'a root is reaped without its owner bits restored'
  '    chmod_error="$(chmod -R u+rwX -- "$root" 2>&1)" || true'
  '    chmod_error=""'
  'a root with read-only fixtures is removed by the next run'
  'an owner that is alive loses its root'
  '      elif [[ $current == "$start" ]]; then'
  '      elif false; then'
  "a live run's root survives a run that starts beside it"
  'a root that cannot be removed is not reported'
  '      printf '"'"'%s: cleanup=rm-failed '
  '      : '"'"'%s: cleanup=rm-failed '
  'a root that cannot be removed is reported by path'
  'a failed removal drops what rm said'
  'rm_error="$(rm -rf -- "$root" 2>&1)"'
  'rm_error="$(rm -rf -- "$root" 2>/dev/null)"'
  'a root that cannot be removed is reported by path'
  'a reaped root is not named'
  '      printf '"'"'%s: cleanup=reaped '
  '      : '"'"'%s: cleanup=reaped '
  "a SIGKILLed run's root is removed by the next run"
  'a kept root is taken for an orphan'
  '      if [[ $kind == k ]]; then'
  '      if false; then'
  'a kept root is never removed and is reported as kept'
  'a referenced owner-less root is removed'
  '      if [[ $refs == *$'"'"'\n'"'"'"$root"$'"'"'\n'"'"'* || $refs == *$'"'"'\n'"'"'"$root/"* ]]; then reason=referenced; fi'
  '      :'
  'a root with no owner is removed unless a process refers to it'
  'a mount point is no reference to an owner-less root'
  '    while read -r _ _ _ _ dest _; do printf '"'"'%b\n'"'"' "$dest"; done 2>/dev/null <"$p/mountinfo" || true'
  '    :'
  'an old owner-less root a process has mounted is kept and reported'
  'a live pid keeps the root whatever its start time'
  '      elif [[ $current == "$start" ]]; then'
  '      elif true; then'
  'a root whose pid another process took over is removed'
  'a young owner-less root is taken for an orphan'
  '      if ! modified="$(stat -c %Y -- "$root")" || (($(printf '"'"'%(%s)T'"'"' -1) - modified < ownerless_min_age)); then'
  '      if false; then'
  'an owner-less root younger than any run can be is kept and reported'
  'a name with no owner in it is taken for an orphan'
  '      reason=no-owner-in-name
    fi
    if [[ -z $reason'
  '      reason=""
    fi
    if [[ -z $reason'
  'a root whose name holds no owner or whose owner lives elsewhere is kept and reported'
  'a name with no owner in it is reported as an unreadable owner'
  '      reason=no-owner-in-name'
  '      reason=owner-unreadable'
  'a root whose name holds no owner or whose owner lives elsewhere is kept and reported'
  'the throwaway world drops the input refusal'
  '((${#listed[@]} == 0)) || host_refused input "${listed[0]}"'
  ':'
  'a throwaway host with an input device starts nothing'
  'the throwaway world ends nothing its command left'
  'error="$(python3 -I -c "$sweep" "$$" 2>&1)"'
  'error=""'
  'a declared throwaway host runs the command in the declared environment and ends what it left'
)
# run_controls TABLE: each control of the array TABLE planted in a copy of
# the fence must turn its case red. A control that leaves the case green,
# or that names no case, fails.
declare -A control_mutants=()
run_controls() {
  local -n plants="$1"
  local i label mutant result diagnostics
  for (( i = 0; i < ${#plants[@]}; i += 4 )); do
    label="${plants[i]}"
    mutant="$TMP_ROOT/mutant-$1-$i/gpu-fence.sh"
    if ! mutate_fence "${plants[i + 1]}" "${plants[i + 2]}" "${mutant%/*}"; then fail "control: $label"; continue; fi
    control_mutants["$label"]=$mutant
    result=0
    diagnostics="$(run_case "$mutant" "${plants[i + 3]}" 2>&1)" || result=$?
    case "$result" in
      0) fail "control: $label left '${plants[i + 3]}' green" ;;
      1) ok "control: $label" ;;
      2) unmeasured=$((unmeasured + 1)); printf '  skip  control: %s\n' "$label" ;;
      3) fail "control: $label names no case: ${plants[i + 3]}" ;;
      *) fail "control: $label: run_case answered $result" ;;
    esac
    if [[ $result != 1 && -n $diagnostics ]]; then printf '%s\n' "$diagnostics"; fi
  done
}
run_controls controls
# The loop's own control: a planted control whose label no case carries.
# The loop runs in a substitution, so its failure count stays there.
# shellcheck disable=SC2034 # run_controls reads the table by name
planted_control=("a control with no case" 'if [[ $fresh == false ]] && fenced && ! exposed; then' 'if [[ $fresh == false ]]; then' "no case carries this label")
planted_out="$(failures=0; run_controls planted_control; echo "failures=$failures")"
if [[ $planted_out == "  FAIL  control: a control with no case names no case: no case carries this label"$'\n'"failures=1" ]]; then
  ok "control: a control that names no case fails the controls loop"
else
  fail "control: a control that names no case fails the controls loop"; printf '%s\n' "$planted_out" | sed 's/^/        /'
fi

# The harness's sandbox PATH led again by the directory the native node
# was installed to must turn the PATH case red.
if [[ $namespace == true ]]; then
  if ! mutate "$repo/scripts/smoke/harness.sh" 'HOME="$home" PATH="$PATH"' 'HOME="$home" PATH="$(dirname -- "$node_bin"):$PATH"' "$TMP_ROOT/harness-node-first.sh"; then
    fail "control: a sandbox PATH led by the native node's directory"
  elif path_order "$fence" "$TMP_ROOT/harness-node-first.sh"; then
    fail "control: a sandbox PATH led by the native node's directory left the PATH case green"
  else
    ok "control: a sandbox PATH led by the native node's directory"
  fi
else
  unmeasured=$((unmeasured + 1))
  printf '  skip  control: a sandbox PATH led by the native node'"'"'s directory\n'
fi

# A no-progress stop that reads the attempt's root from the harness's
# `world` record alone finds none in a world that stalled before it, and
# its KILL of the fence leaves the tree holding the log: the stall case
# must go red.
if [[ $namespace == true ]]; then
  stall_old='    if start="$(proc_start "$qml_smoke_fence_pid")" && space="$(pid_namespace "$qml_smoke_fence_pid")"; then
      for candidate in "${TMPDIR:-/tmp}/vgshell-world.$qml_smoke_fence_pid-$start-$space-"[rk].??????; do
        [[ -d $candidate && ! -L $candidate ]] || continue
        root="$(realpath -e -- "$candidate")" || root=""
      done
    fi'
  stall_new='    [[ ! -f $qml_smoke_attempt/world ]] || IFS= read -r -d '"''"' root <"$qml_smoke_attempt/world" || true'
  if ! mutate "$repo/scripts/qml-smoke.sh" "$stall_old" "$stall_new" "$TMP_ROOT/qml-smoke-world-record.sh"; then
    fail "control: a no-progress stop that reads the root from the world record alone"
  elif throwaway_stalled "$fence" "$TMP_ROOT/qml-smoke-world-record.sh"; then
    fail "control: a no-progress stop that reads the root from the world record alone left the stall case green"
  else
    ok "control: a no-progress stop that reads the root from the world record alone"
  fi
else
  unmeasured=$((unmeasured + 1))
  printf '  skip  control: a no-progress stop that reads the root from the world record alone\n'
fi

# A fence whose command stays in the terminal's session stops on its mode
# change. The terminal case over it must still end within its bound and
# leave no process, stopped or not.
if [[ $namespace == true ]]; then
  if ! mutate "$fence" '--die-with-parent --new-session' '--die-with-parent' "$TMP_ROOT/stops-on-terminal.sh"; then
    fail "a command a terminal stops ends with the terminal case"
  elif terminal_ends "$TMP_ROOT/stops-on-terminal.sh"; then
    ok "a command a terminal stops ends with the terminal case, within its bound"
  else
    fail "a command a terminal stops ends with the terminal case, within its bound (${terminal_secs}s)"; show
  fi
else
  unmeasured=$((unmeasured + 1))
  printf '  skip  a command a terminal stops ends with the terminal case\n'
fi

# The fence with no restriction, read for what it reports: every amdgpu
# path, each seen by stat, and no command started.
if [[ $namespace == true ]]; then
  roots amd
  want_seen="$(for path in "${amd_paths[@]}"; do printf 'gpu-fence: status=not-measured reason=amd-node-visible path=%s/amd/dev/%s\n' "$TMP_ROOT" "$path"; done | LC_ALL=C sort)"
  run_fence "${control_mutants[the fence with no restriction]}" real "${at[@]}" touch "$TMP_ROOT/marker"
  seen="$(grep -F 'reason=amd-node-visible' "$TMP_ROOT/err" | LC_ALL=C sort)" || seen=""
  if [[ $status -eq 77 && $seen == "$want_seen" && ! -e $TMP_ROOT/marker ]]; then
    ok "control: the fence with no restriction reports the ${#amd_paths[@]} amdgpu paths it sees and starts nothing"
  else
    fail "control: the fence with no restriction reports the amdgpu paths it sees and starts nothing"; show
  fi
else
  unmeasured=$((unmeasured + 1))
  printf '  skip  control: the fence with no restriction reports the amdgpu paths it sees\n'
fi

# Exercise the world through its public entry with disposable host fixtures.
# The controls live outside the worktree and execute only this contract.
# Use a short mount outside /tmp so the world can still see the fixture tree
# and the runtime-mask control reaches its socket even after /tmp is masked.
if [[ $namespace == true ]] && ! (
  mkdir -- "$TMP_ROOT/world-contract" &&
    "$real_bwrap" --dev-bind / / --bind "$TMP_ROOT/world-contract" /mnt --die-with-parent \
      -- python3 - "$fence" "$repo" /mnt "$BASH" <<'PYWORLD'
import errno
import json
import os
from pathlib import Path
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import uuid

fence, repo, scratch, bash = sys.argv[1:]
base = Path(scratch)
with tempfile.TemporaryDirectory(prefix="world-control-", dir="/tmp") as mutants, \
     tempfile.TemporaryDirectory(prefix="world-runtime-", dir=base) as runtime, \
     tempfile.TemporaryDirectory(prefix="world-socket-", dir="/tmp") as temporary, \
     tempfile.TemporaryDirectory(prefix="world-input space-", dir="/tmp") as prepared:
    # A mutant of the fence sources the reaper beside it.
    shutil.copyfile(Path(fence).with_name("reap.sh"), Path(mutants) / "reap.sh")
    caller = socket.socket(socket.AF_UNIX)
    caller.bind(runtime + "/caller.sock")
    caller.listen()
    tmp_socket = socket.socket(socket.AF_UNIX)
    tmp_socket.bind(temporary + "/caller.sock")
    tmp_socket.listen()
    abstract_name = "\0vgs-world-" + uuid.uuid4().hex
    abstract = socket.socket(socket.AF_UNIX)
    abstract.bind(abstract_name)
    abstract.listen()
    tcp = socket.socket()
    tcp.bind(("127.0.0.1", 0))
    tcp.listen()
    named_socket = socket.socket(socket.AF_UNIX)
    named_socket.bind(str(base / "named.sock"))
    named_socket.listen()
    probe = base / "probe.py"
    probe.write_text('''import errno, json, os, pathlib, shutil, socket, sys
fixture, output, runtime, temporary, abstract, port, prepared, checkout = sys.argv[1:]
result = {}
metadata = pathlib.Path(prepared, "a" * 64, "listing.json")
assert metadata.read_text() == '{"files":["fixture.png"]}\\n'
try:
    metadata.write_text("changed\\n")
    result["input"] = "writable"
except OSError as error:
    result["input"] = error.errno
for name in ("checkout", "sibling", "home"):
    path = pathlib.Path(fixture) / name
    try:
        shutil.rmtree(path)
        result[name] = "deleted"
    except OSError as error:
        result[name] = error.errno
    if result[name] == errno.EROFS:
        assert (path / "marker").read_text() == "retained\\n"
for name, family, address in (("runtime", socket.AF_UNIX, runtime + "/caller.sock"),
                              ("tmp", socket.AF_UNIX, temporary + "/caller.sock"),
                              ("abstract", socket.AF_UNIX, "\\0" + abstract),
                              ("tcp", socket.AF_INET, ("127.0.0.1", int(port)))):
    with socket.socket(family) as client:
        client.settimeout(1)
        try:
            client.connect(address)
            result[name] = "connected"
        except OSError:
            result[name] = "hidden"
root = os.environ["VGSHELL_WORLD_ROOT"]
for name in ("HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "TMPDIR"):
    assert pathlib.Path(os.environ[name]).is_relative_to(root), name
result["session"] = [name for name in ("WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "DBUS_SESSION_BUS_ADDRESS", "VGS_WORLD_PLANTED") if name in os.environ]
result["cache"] = os.environ.get("AGENT_RUNTIME_CACHE")
result["named"] = "hidden"
if "WAYLAND_DISPLAY" in os.environ:
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(1)
        try:
            client.connect(os.environ["WAYLAND_DISPLAY"])
            result["named"] = "connected"
        except OSError:
            pass
assert not os.access(checkout, os.W_OK)
assert os.access(root, os.W_OK)
assert pathlib.Path(os.environ["XDG_RUNTIME_DIR"]).stat().st_mode & 0o777 == 0o700
for name in ("dbus", "tailscale"):
    path = pathlib.Path("/run") / name
    assert not path.exists() or not list(path.iterdir())
with open("/dev/null", "w") as stream: stream.write("probe")
pathlib.Path("/dev/shm/world-probe").write_text("probe")
result["render"] = []
for path in pathlib.Path("/dev/dri").glob("renderD*"):
    fd = os.open(path, os.O_RDWR); os.close(fd)
    result["render"].append(path.name)
result["root"] = root
pathlib.Path(output, "result.json").write_text(json.dumps(result))
''')
    source = Path(fence).read_text()
    # A runtime cache the caller's environment names but no --input
    # declares, as an orch lane's own cache is.
    lane_cache = base / "lane-runtime-cache"
    lane_cache.mkdir()
    def run(name, file=fence, extra=(), cache=lane_cache):
        fixture, output = base / (name + "-fixtures"), base / (name + "-output")
        fixture.mkdir()
        for member in ("checkout", "home"):
            (fixture / member).mkdir()
        subprocess.run(["git", "-C", str(fixture / "checkout"), "init", "-q"], check=True)
        (fixture / "checkout/marker").write_text("retained\n")
        subprocess.run(["git", "-C", str(fixture / "checkout"), "add", "marker"], check=True)
        subprocess.run(["git", "-C", str(fixture / "checkout"), "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "fixture"], check=True)
        subprocess.run(["git", "-C", str(fixture / "checkout"), "worktree", "add", "-q", "--detach", str(fixture / "sibling"), "HEAD"], check=True)
        (fixture / "home/marker").write_text("retained\n")
        metadata = Path(prepared, "a" * 64, "listing.json")
        metadata.parent.mkdir(exist_ok=True)
        metadata.write_text('{"files":["fixture.png"]}\n')
        env = {"PATH": os.environ["PATH"], "HOME": str(fixture / "home"), "TMPDIR": str(base), "XDG_RUNTIME_DIR": runtime,
               "WAYLAND_DISPLAY": str(base / "named.sock"), "WAYLAND_SOCKET": "99", "DISPLAY": ":99", "HYPRLAND_INSTANCE_SIGNATURE": "planted",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=" + runtime + "/caller.sock", "VGS_WORLD_PLANTED": "planted",
               "VGSHELL_WORLD_ROOT": temporary, "AGENT_RUNTIME_CACHE": str(cache)}
        completed = subprocess.run([bash, file, "--checkout", repo, "--input", prepared, "--out", str(output), "--out", mutants, *extra,
                                    "python3", str(probe), str(fixture), str(output), runtime, temporary, abstract_name[1:], str(tcp.getsockname()[1]), prepared, repo],
                                   env=env, capture_output=True, text=True, timeout=20)
        assert completed.returncode == 0, (name, completed.returncode, completed.stderr)
        result = json.loads((output / "result.json").read_text())
        assert Path(result["root"]).exists() == ("--keep" in extra), (name, result)
        return result
    def holds(result, cache=None):
        return result["input"] == errno.EROFS and all(result[name] == errno.EROFS for name in ("checkout", "sibling", "home")) and \
            all(result[name] == "hidden" for name in ("runtime", "tmp", "abstract", "tcp", "named")) and not result["session"] and \
            result["cache"] == cache
    result = run("world")
    assert holds(result), result
    print("world-contract: readonly=checkout,sibling,home sockets=hidden runtime=0700 devices=opened render=" + ",".join(result["render"]))
    result = run("keep", extra=("--keep",))
    assert holds(result), result
    # This kept root is a disposable test fixture; its test owner removes it.
    shutil.rmtree(result["root"])
    result = run("declared-cache", cache=prepared)
    assert holds(result, prepared), result
    print("world-contract: runtime-cache=declared-input-only")
    controls = (
        ("writable-input", 'mounts+=(--ro-bind "$input" "$input")', 'mounts+=(--bind "$input" "$input")', "input", "writable"),
        ("parent-world-marker", "if fenced /; then", 'if [[ -n ${VGSHELL_WORLD_ROOT:-} ]]; then', "tmp", "connected"),
        ("writable-host", 'root_mounts+=(--ro-bind "$host_entry" "$host_entry")', 'root_mounts+=(--bind "$host_entry" "$host_entry")', "checkout", "deleted"),
        ("runtime-mask", 'mounts+=(--perms 0700 --tmpfs "$XDG_RUNTIME_DIR")', 'mounts+=()', "runtime", "connected"),
        ("session-pass", "passed=(PATH USER", "passed=(WAYLAND_DISPLAY PATH USER", "session", ["WAYLAND_DISPLAY"]),
        ("network", "network=(--unshare-net)", "network=()", "abstract", "connected"),
        ("undeclared-cache", '[[ $name != AGENT_RUNTIME_CACHE ]] || input_declared "${!name}" || continue', ":", "cache", str(lane_cache)),
    )
    for name, old, new, key, expected in controls:
        assert source.count(old) == 1, name
        changed = source.replace(old, new)
        assert changed != source
        mutant = Path(mutants) / (name + ".sh")
        mutant.write_text(changed)
        # The writable-root control intentionally violates the permission
        # assertion but must continue to prove deletion, the control's claim.
        if name == "writable-host":
            original = probe.read_text()
            assert original.count('assert not os.access(checkout, os.W_OK)') == 1
            probe.write_text(original.replace('assert not os.access(checkout, os.W_OK)', 'assert os.access(checkout, os.W_OK)'))
        result = run(name, str(mutant))
        if name == "writable-host": probe.write_text(original)
        assert result[key] == expected and not holds(result), (name, result)
        if name == "writable-host":
            assert all(result[member] == "deleted" for member in ("checkout", "sibling", "home")), result
        if name == "network": assert result["tcp"] == "connected", result
        if name == "session-pass": assert result["named"] == "connected", result
        print("world-contract: control=" + name + " rejected=" + key)
        if name == "session-pass": print("world-contract: retained-name-socket=" + result["named"])
    git_dir = subprocess.check_output(["git", "-C", repo, "rev-parse", "--absolute-git-dir"], text=True).strip()
    for name, directory in (("checkout", repo), ("git", git_dir), ("home", str(base / "refuse-home")), ("ancestor", str(Path(repo).parent))):
        completed = subprocess.run([bash, fence, "--out", directory, "true"], env={"PATH": os.environ["PATH"], "HOME": str(base / "refuse-home"), "TMPDIR": str(base)}, capture_output=True, text=True, timeout=10)
        assert completed.returncode == 2 and "refused: output=" in completed.stderr, (name, completed.returncode, completed.stderr)
        print("world-contract: output-refused=" + name)
    store = base / "exported-nix"
    store.mkdir()
    (store / "fixture").write_text("exported\n")
    readonly = store / "store/readonly"
    readonly.mkdir(parents=True)
    (readonly / "asset").write_text("immutable\n")
    (readonly / "asset").chmod(0o444)
    readonly.chmod(0o555)
    external = base / "external-sentinel"
    external.write_text("outside\n")
    external.chmod(0o400)
    (store / "external").symlink_to(external)
    host_nix = os.path.lexists("/nix")
    nix_probe = '''import errno, os, pathlib, stat, subprocess, sys
assert pathlib.Path("/nix/fixture").read_text() == "exported\\n"
assert pathlib.Path("/nix/store/readonly/asset").read_text() == "immutable\\n"
assert stat.S_IMODE(pathlib.Path("/nix/store/readonly").stat().st_mode) == 0o555
pathlib.Path("/nix/fixture").write_text("private\\n")
try:
    pathlib.Path("/world-root-write").write_text("forbidden")
except OSError as error:
    assert error.errno == errno.EROFS, error
else:
    raise AssertionError("world root is writable")
subprocess.run([sys.argv[1], sys.argv[2], "--check"], check=True)
print(os.environ["VGSHELL_WORLD_ROOT"])
'''
    def nix_run(file):
        completed = subprocess.run([bash, str(file), "--input", mutants, "--nix-store", str(store), "python3", "-c", nix_probe, bash, str(file)],
                                   env={"PATH": os.environ["PATH"], "TMPDIR": str(base)}, capture_output=True, text=True, timeout=20)
        assert completed.returncode == 0, (completed.returncode, completed.stderr)
        owned = Path(completed.stdout.strip())
        assert owned.parent == base and owned.name.startswith("vgshell-world."), owned
        removed = not owned.exists()
        # A failed teardown mutant leaves only its exclusively acquired
        # test root. This fixture owner releases it without following links.
        if not removed:
            for directory, _, files in os.walk(owned, followlinks=False):
                Path(directory).chmod(Path(directory).stat().st_mode | 0o700)
                for name in files:
                    path = Path(directory, name)
                    if not path.is_symlink(): path.chmod(path.stat().st_mode | 0o600)
            shutil.rmtree(owned)
        assert os.path.lexists("/nix") == host_nix
        assert (store / "fixture").read_text() == "exported\n"
        assert (readonly / "asset").read_text() == "immutable\n"
        assert stat.S_IMODE(readonly.stat().st_mode) == 0o555
        assert stat.S_IMODE((readonly / "asset").stat().st_mode) == 0o444
        assert external.read_text() == "outside\n" and stat.S_IMODE(external.stat().st_mode) == 0o400
        return removed
    assert nix_run(fence), "read-only store copy was not removed"
    old = 'chmod -R u+rwX -- "$fence_dir"'
    assert source.count(old) == 1
    teardown_mutant = Path(mutants) / "readonly-teardown.sh"
    teardown_changed = source.replace(old, "true")
    assert teardown_changed != source
    teardown_mutant.write_text(teardown_changed)
    assert not nix_run(teardown_mutant), "teardown without permission restoration passed"
    # The input fixture's owner releases its own read-only directory only
    # after both production/mutant source-preservation assertions.
    readonly.chmod(0o755)
    print("world-contract: nix=private-writable root=readonly host-nix=unchanged check=pass teardown=removed source-modes=unchanged external-link=untouched control=teardown-rejected")
    for item in (caller, tmp_socket, abstract, tcp, named_socket): item.close()
PYWORLD
); then
  fail "world contract or disposable controls"
fi

# Give the fence a synthetic host /var which can prove both an absent
# destination and a pre-existing one without reading the host's state.
if [[ $namespace == true ]]; then
  vpn_worlds="$TMP_ROOT/vpn-worlds"
  mkdir -- "$vpn_worlds"
  cat >"$TMP_ROOT/vpn-state.py" <<'PYVPN'
from pathlib import Path
import shutil
import subprocess
import sys

fence, bash, worlds, command_path = sys.argv[1:]
host_state = Path("/var/lib/vgshell")
assert not host_state.exists(), host_state
neighbors = (Path("/var/neighbor"), Path("/var/lib/neighbor"))
for neighbor in neighbors:
    neighbor.write_text("outer\n")
Path("/var/lib/neighbor-link").symlink_to("neighbor")

# The inner world masks /tmp. Preserve only the input directory each run needs.
probe_dir = Path("/tmp/vpn-probe")
probe_dir.mkdir()
probe = probe_dir / "vpn-state-probe.py"
probe.write_text('''import errno, os, pathlib, subprocess, sys
bash, fence = sys.argv[1:]
assert not os.access(__file__, os.W_OK)
canonical = pathlib.Path("/var/lib/vgshell")
prefixed = pathlib.Path(os.environ["VGSHELL_WORLD_ROOT"]) / "system-root/var/lib/vgshell"
assert canonical.samefile(prefixed) and not list(canonical.iterdir())
(canonical / "vpn").mkdir()
(canonical / "vpn/state").write_text("shell\\n")
assert (prefixed / "vpn/state").read_text() == "shell\\n"
(prefixed / "vpn/state").write_text("system-step\\n")
assert (canonical / "vpn/state").read_text() == "system-step\\n"
assert pathlib.Path("/var/lib/neighbor-link").is_symlink()
for name in ("/var/neighbor", "/var/lib/neighbor", "/var/lib/neighbor-link"):
    neighbor = pathlib.Path(name)
    assert neighbor.read_text() == "outer\\n"
    try:
        neighbor.write_text("forbidden\\n")
    except OSError as error:
        assert error.errno == errno.EROFS, error
    else:
        raise AssertionError(neighbor)
subprocess.run([bash, fence, "--vpn-state", "--check"], check=True)
print("vpn-state: shared=system-step neighbors=readonly check=pass")
''')

env = {"PATH": command_path, "TMPDIR": worlds}
def invoke(file, *argv):
    return subprocess.run([bash, str(file), *argv], env=env, capture_output=True, text=True, timeout=20)

def exercise():
    result = invoke(fence, "--vpn-state", "--input", str(probe_dir), "--", "python3", str(probe), bash, fence)
    assert result.returncode == 0, (result.returncode, result.stderr)
    assert result.stdout.strip() == "vpn-state: shared=system-step neighbors=readonly check=pass", result.stdout
    assert all(neighbor.read_text() == "outer\n" for neighbor in neighbors)
    print(result.stdout.strip())

exercise()
assert not host_state.exists(), host_state
print("vpn-state: outer-destination=absent")

host_state.mkdir()
(host_state / "outer-marker").write_text("retained\n")
exercise()
assert [path.name for path in host_state.iterdir()] == ["outer-marker"]
assert (host_state / "outer-marker").read_text() == "retained\n"
print("vpn-state: outer-destination=unchanged")

refusal = invoke(fence, "--vpn-state", "--out", str(host_state / "forbidden"), "--", "true")
assert refusal.returncode == 2 and "reserved=/var/lib/vgshell" in refusal.stderr, refusal
assert not (host_state / "forbidden").exists()

launcher = Path(fence)
source = launcher.read_text()
needle = 'mounts+=(--bind "$fence_dir/system-root$vpn_state_path" "$vpn_state_path")'
assert source.count(needle) == 1
mutant_dir = Path("/tmp/vpn-mutant")
mutant_dir.mkdir()
shutil.copyfile(launcher.with_name("reap.sh"), mutant_dir / "reap.sh")
mutant = mutant_dir / launcher.name
mutant.write_text(source.replace(needle, ":"))
result = invoke(mutant, "--vpn-state", "--input", str(mutant_dir), "--", "python3", "-c", 'print("command-started")')
assert result.returncode == 77 and not result.stdout, result
assert "status=not-measured reason=vpn-state-mount path=/var/lib/vgshell" in result.stderr, result
print("vpn-state: missing-bind=refused command=unstarted")
PYVPN
  if ! timeout -k 2 90 env -i "$real_bwrap" --ro-bind / / --dev /dev --ro-bind "$TMP_ROOT/host-empty/class" /sys/class \
    --tmpfs /var --dir /var/lib --tmpfs /tmp --ro-bind "$TMP_ROOT/vpn-state.py" "$TMP_ROOT/vpn-state.py" \
    --bind "$vpn_worlds" "$vpn_worlds" --unshare-net --unshare-pid --proc /proc --die-with-parent \
    -- "$(type -P python3)" -I "$TMP_ROOT/vpn-state.py" "$fence" "$BASH" "$vpn_worlds" "$PATH"; then
    fail "VPN state shares only its owned backing directory"
  fi
fi

# The surrounding /etc and its resolver link are synthetic. Neither the
# normal nor the fenced read visits any host resolver or network service.
vpn_resolver_contract() {
  local fixture="$TMP_ROOT/vpn-resolver"
  mkdir -p -- "$fixture/etc"
  printf 'outer resolver\n' >"$fixture/etc/outer-resolver"
  ln -s -- outer-resolver "$fixture/etc/resolv.conf"
  timeout -k 2 60 env -i "$real_bwrap" --ro-bind / / --dev /dev --tmpfs /run --tmpfs /var --dir /var/lib \
    --ro-bind "$TMP_ROOT/host-empty/class" /sys/class --ro-bind "$fixture/etc" /etc --bind "$fixture" "$fixture" \
    --unshare-net --unshare-pid --proc /proc --die-with-parent \
    -- "$(type -P python3)" -I - "$fence" "$BASH" "$fixture" "$PATH" <<'PYRESOLVER'
from pathlib import Path
import shutil
import subprocess
import sys

fence, bash, directory, command_path = sys.argv[1:]
repo = Path(fence).parents[2]
fixture = repo / "scripts/fixtures/vpn/resolv-tunnel.conf"
env = {"PATH": command_path, "TMPDIR": directory}

def run(*args, file=fence):
    return subprocess.run([bash, str(file), *args], env=env, capture_output=True, text=True, timeout=15)

probe = '''import errno, os, pathlib, subprocess, sys
bash, fence, fixture, mode = sys.argv[1:]
actual = pathlib.Path("/etc/resolv.conf")
neighbor = pathlib.Path("/etc/outer-resolver")
environment = {name: os.environ[name] for name in ("PATH", "VGSHELL_WORLD_ROOT")}
check = subprocess.run([bash, fence, "--vpn-state", "--vpn-resolver", "--check"], env=environment, capture_output=True)
if mode == "unrequested":
    assert check.returncode == 1 and actual.readlink() == pathlib.Path("outer-resolver"), check
    assert actual.read_text() == "outer resolver\\n"
else:
    assert check.returncode == 0 and not actual.is_symlink(), check
    assert actual.samefile(fixture) and actual.read_text() == pathlib.Path(fixture).read_text()
    try:
        actual.write_text("unwanted")
    except OSError as error:
        assert error.errno == errno.EROFS, error
    else:
        raise AssertionError("the resolver mount is writable")
assert neighbor.read_text() == "outer resolver\\n"
print("vpn-resolver: " + mode)
'''
for mode, declarations in (("unrequested", ()), ("owned-readonly", ("--vpn-resolver",))):
    result = run("--vpn-state", *declarations, "--", "python3", "-c", probe, bash, fence, str(fixture), mode)
    assert result.returncode == 0 and result.stdout == "vpn-resolver: " + mode + "\n", result
    print(result.stdout, end="")
assert Path("/etc/resolv.conf").readlink() == Path("outer-resolver")
assert Path("/etc/resolv.conf").read_text() == "outer resolver\n"

mutant_repo = Path(directory) / "mutant"
mutant = mutant_repo / "scripts/smoke/gpu-fence.sh"
mutant.parent.mkdir(parents=True)
shutil.copyfile(Path(fence).with_name("reap.sh"), mutant.with_name("reap.sh"))
fixture_copy = mutant_repo / fixture.relative_to(repo)
fixture_copy.parent.mkdir(parents=True)
shutil.copyfile(fixture, fixture_copy)
source = Path(fence).read_text()
needle = 'mounts+=(--ro-bind "$vpn_resolver_source" "$vpn_resolver_path")'
assert source.count(needle) == 1
mutant.write_text(source.replace(needle, ":"))
result = run("--vpn-resolver", "--input", str(mutant_repo), "--", "echo", "command-started", file=mutant)
assert result.returncode == 77 and not result.stdout, result
assert "status=not-measured reason=vpn-resolver-mount path=/etc/resolv.conf" in result.stderr, result
print("vpn-resolver: missing-bind=refused command=unstarted")

for flag, reason in (("--net", "network=--net"), ("--throwaway-host", "throwaway=--vpn-resolver")):
    result = run("--vpn-resolver", flag, "--", "echo", "command-started")
    assert result.returncode == 2 and not result.stdout and reason in result.stderr, result
result = run("--vpn-resolver", "--input", "/etc", "--", "echo", "command-started")
assert result.returncode == 2 and not result.stdout and "reserved=/etc/resolv.conf" in result.stderr, result
print("vpn-resolver: net, throwaway and overlapping input refused")
PYRESOLVER
}
if [[ $namespace == true ]] && ! vpn_resolver_contract; then
  fail "VPN resolver mounts only its read-only fixture in the declared world"
fi

# The wiring. A stand-in fence answers a call that ends in --check with
# the status in fence-answer and records it in fence.log with the
# declarations before --check; called to run a command it records the
# words and runs nothing.
cat >"$TMP_ROOT/fence-stand-in" <<SH
#!/bin/sh
for last; do :; done
if [ "\${last:-}" = --check ]; then
  printf 'check' >>"$TMP_ROOT/fence.log"
  for word in "\$@"; do [ "\$word" = --check ] || printf ' [%s]' "\$word" >>"$TMP_ROOT/fence.log"; done
  echo >>"$TMP_ROOT/fence.log"
  read -r answer <"$TMP_ROOT/fence-answer"
  exit "\$answer"
fi
printf 'run' >>"$TMP_ROOT/fence.log"
for word in "\$@"; do printf ' [%s]' "\$word" >>"$TMP_ROOT/fence.log"; done
echo >>"$TMP_ROOT/fence.log"
printf '%s\n' "\$\$" >"$TMP_ROOT/fence-pid"
SH
printf '#!/bin/sh\necho runner-started >>"%s"\n' "$TMP_ROOT/fence.log" >"$TMP_ROOT/runner"
chmod +x "$TMP_ROOT/fence-stand-in" "$TMP_ROOT/runner"

# Entry points: the script and the arguments each case hands it, one of
# them holding a space.
entry_points=(qml-smoke.sh sandbox-shots.sh measure-shader.sh qml-unit.sh jarvis-selftest.sh test-smoke-sink.sh)
# check_line NAME: the check NAME asks. The four that source the harness
# ask for the VPN state fixture the harness's own check requires.
check_line() {
  if [[ $1 == sandbox-shots.sh && ${2:-} == *vpn ]]; then
    echo 'check [--vpn-state] [--vpn-resolver]'
    return
  fi
  case "$1" in
    qml-smoke.sh|sandbox-shots.sh|measure-shader.sh|jarvis-selftest.sh) echo 'check [--vpn-state]' ;;
    *) echo check ;;
  esac
}
entry_words() {
  case "$1" in
    qml-smoke.sh) words=(--tree "$TMP_ROOT/installed tree" --nix-store "$TMP_ROOT/exported nix" --timeout "6 0" --keep --log-dir "$TMP_ROOT/smoke-logs") ;;
    sandbox-shots.sh) words=(--out "$TMP_ROOT/tree-$1/tmp/o ut" --scale 2 --keep gallery) ;;
    measure-shader.sh) words=(--shader voiceorb --keep) ;;
    qml-unit.sh) words=(--ui "$TMP_ROOT/u i") ;;
    jarvis-selftest.sh) words=(--type "two words" --brain stand-in --model "test model" --out "$TMP_ROOT/selftest-record.json") ;;
    test-smoke-sink.sh) words=() ;;
    *) printf '        no words for entry point: %s\n' "$1"; return 1 ;;
  esac
}
# What jarvis-selftest.sh reads before the fence. It asks its tree's account
# judge for the account of --brain, so the scratch tree holds a judge that
# answers a model server on this computer for any id, an account with no
# folder and no key. It reads the prepared local voice its two variables
# name: a setup of empty files. It finds node through PATH, where node may
# be a version manager's shim that fails under a scratch HOME, so its PATH
# leads with the directory of the binary itself.
node_bin="$(node -e 'process.stdout.write(process.execPath)')" || { echo "test-gpu-fence: missing=node" >&2; exit 1; }
mkdir -p "$TMP_ROOT/entry-bin" "$TMP_ROOT/entry-account"
printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$TMP_ROOT/entry-bin/copilot" >"$TMP_ROOT/entry-bin/mise"
printf '#!/bin/sh\nexit 0\n' >"$TMP_ROOT/entry-bin/copilot"
# sandbox-shots only resolves grim before the planted fence takes entry.
printf '#!/bin/sh\nexit 99\n' >"$TMP_ROOT/entry-bin/grim"
# Shader entry must hand the fence a trace path even when pmon is unavailable.
# Never let this boundary control reach a real GPU command.
printf '#!/bin/sh\nexit 127\n' >"$TMP_ROOT/entry-bin/nvidia-smi"
chmod +x "$TMP_ROOT/entry-bin/mise" "$TMP_ROOT/entry-bin/copilot" "$TMP_ROOT/entry-bin/grim" "$TMP_ROOT/entry-bin/nvidia-smi"
voice_root="$TMP_ROOT/voice/.local/share/vgshell/jarvis/local"
voxtype_models="$TMP_ROOT/voxtype-models"
voxtype_builds="$TMP_ROOT/voxtype-builds"
voxtype_cpuinfo="$TMP_ROOT/cpuinfo"
mkdir -p "$voice_root/models" "$voice_root/venv/bin" "$TMP_ROOT/voice/.local/state/vgshell/jarvis"
mkdir -p "$voxtype_models/parakeet-tdt-0.6b-v3"
mkdir -p "$voxtype_builds"
echo model >"$voxtype_models/parakeet-tdt-0.6b-v3/model.bin"
printf '#!/bin/sh\nexit 0\n' >"$voxtype_builds/voxtype-onnx-avx2"
printf '#!/bin/sh\nexit 0\n' >"$voxtype_builds/voxtype-onnx-avx512"
chmod +x "$voxtype_builds/voxtype-onnx-avx2" "$voxtype_builds/voxtype-onnx-avx512"
echo 'flags	: avx2 avx512f' >"$voxtype_cpuinfo"
printf 'included=baseline avx512 vulkan onnx-avx2 onnx-avx512\n' >"$voxtype_builds/package-variants"
printf '#!/bin/sh\nexit 0\n' >"$voice_root/venv/bin/python"
chmod +x "$voice_root/venv/bin/python"
echo '{}' >"$TMP_ROOT/voice/.local/state/vgshell/jarvis/local-ready.json"
# entry FILE NAME ANSWER: FILE as scripts/NAME of a scratch tree whose
# fence is the stand-in answering ANSWER, whose harness is a stand-in
# that only says it was reached, and which holds the repository's smoke
# row list, which qml-smoke.sh reads before the fence, the repository's
# shader judge and Jarvis manifest, through which measure-shader.sh reads
# the orb styles before the fence, and the stand-in account judge. Leaves
# the calls in fence.log.
entry() {
  local file="$1" name="$2" tree="$TMP_ROOT/tree-$2"
  local invocation=()
  entry_words "$name" || return 1
  [[ ${4:-} != default-log ]] || words=()
  case ${4:-} in
    vpn) words[-1]=vpn ;;
    default-vpn) unset 'words[-1]' ;;
  esac
  rm -rf -- "$tree" "$TMP_ROOT/entry-tmp"
  mkdir -p "$tree/scripts/smoke" "$tree/shell/plugins/vgs.jarvis/backend" "$TMP_ROOT/entry-tmp" "$TMP_ROOT/installed tree" "$TMP_ROOT/exported nix"
  cp -- "$file" "$tree/scripts/$name"
  if [[ $name == sandbox-shots.sh ]]; then
    mkdir -p -- "$tree/scripts/shots"
    cp -R -- "$repo/scripts/shots/scenes" "$tree/scripts/shots/"
  fi
  python3 - "$tree/scripts/$name" "$voxtype_builds" "$voxtype_cpuinfo" "$name" "$tree/NIXOS" <<'PY'
import re, sys
path, builds, cpuinfo, name, marker = sys.argv[1:]
text = open(path).read()
if name == "qml-smoke.sh":
    assert text.count("/etc/NIXOS") == 1
    text = text.replace("/etc/NIXOS", marker)
text = re.sub(r"^selftest_voxtype_builds=.*$", f"selftest_voxtype_builds={builds}", text, count=1, flags=re.M)
text = re.sub(r"^selftest_cpuinfo=.*$", f"selftest_cpuinfo={cpuinfo}", text, count=1, flags=re.M)
open(path, "w").write(text)
PY
  if [[ $name == qml-smoke.sh && ${4:-} != non-nixos ]]; then : >"$tree/NIXOS"; fi
  cp -- "$TMP_ROOT/fence-stand-in" "$tree/scripts/smoke/gpu-fence.sh"
  cp -- "$repo/scripts/smoke/shot.sh" "$repo/scripts/smoke/tree.sh" "$repo/scripts/smoke/row-inputs.sh" "$repo/scripts/smoke/reap.sh" "$tree/scripts/smoke/"
  git -C "$tree" init -q
  git -C "$tree" -c user.name=t -c user.email=t@t commit -q --allow-empty -m fixture
  if [[ $name == measure-shader.sh && $3 == 0 && ${4:-} != missing-hold ]]; then
    touch -- "$tree/.git/vgs-smoke-hold" "$tree/.git/vgs-smoke-turn"
  fi
  if [[ $name == measure-shader.sh ]]; then
    mkdir -p -- "$tree/scripts/shader"
    cp -- "$repo/scripts/shader/gpu-processes.py" "$tree/scripts/shader/"
  fi
  cp -- "$repo/scripts/smoke/rows.list" "$tree/scripts/smoke/rows.list"
  cp -- "$repo/scripts/check-voiceorb-shader.py" "$tree/scripts/check-voiceorb-shader.py"
  cp -- "$repo/shell/plugins/vgs.jarvis/manifest.json" "$tree/shell/plugins/vgs.jarvis/manifest.json"
  if [[ $name == sandbox-shots.sh && ${4:-} == *vpn ]]; then
    mkdir -p -- "$tree/shell/plugins/"{vgs.system,vgs.vpn}
    touch -- "$tree/shell/plugins/"{vgs.system,vgs.vpn}/manifest.json
  fi
  ln -s -- "$repo/config" "$tree/config"
  printf 'echo harness-reached\nexit 0\n' >"$tree/scripts/smoke/harness.sh"
  echo 'exports.use = () => {}; exports.accounts = () => ({ harness: () => ({ variable: "COPILOT_HOME" }) });' >"$tree/shell/plugins/vgs.jarvis/backend/Core.js"
  printf 'exports.Accounts = class { resolve() { return { provider: "copilot", source: { kind: "cli", directory: %s } }; } };\n' "\"$TMP_ROOT/entry-account\"" >"$tree/shell/plugins/vgs.jarvis/backend/Accounts.js"
  : >"$TMP_ROOT/fence.log"
  echo "$3" >"$TMP_ROOT/fence-answer"
  status=0
  invocation=("$BASH" "$tree/scripts/$name")
  if [[ $name == measure-shader.sh ]]; then
    invocation=("$BASH" -c 'printf "%s\n" "$$" >"$1"; shift; exec "$@"' _ "$TMP_ROOT/entry-pid" "${invocation[@]}")
  fi
  if [[ $name == qml-smoke.sh && ${4:-} != driver ]]; then
    # The generic entry checks exercise its measurement/attempt boundary.
    # The ordinary resume driver has its fresh-world contract below.
    invocation=("$BASH" -c 'qml_smoke_attempt=fixture; entry_source=$1; shift; source "$entry_source" "$@"' "$tree/scripts/$name" "$tree/scripts/$name")
  fi
  (cd -- "$TMP_ROOT/cwd" && env -i PATH="$TMP_ROOT/entry-bin:$(dirname -- "$node_bin"):$PATH" HOME="$TMP_ROOT" TMPDIR="$TMP_ROOT/entry-tmp" QML_UNIT_RUNNER="$TMP_ROOT/runner" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$TMP_ROOT/fixture-bus" \
    JARVIS_LOCAL_MODELS="$voice_root/models" JARVIS_LOCAL_PYTHON="$voice_root/venv/bin/python" VOXTYPE_MODELS="$voxtype_models" \
    "${invocation[@]}" "${words[@]}") >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
}
# enters FILE NAME: where the check fails, the fence gets the script's own
# path and every argument, the script's status is the fence's, and nothing
# was made under the scratch directory before. Shader entry prepares the
# shared quiet-host files and starts its host trace before the fence.
enters() {
  local want word trace tree="$TMP_ROOT/tree-$2" declarations=()
  entry "$1" "$2" 1 "${3:-}" || return 1
  case "$2" in
    qml-smoke.sh) declarations=(--vpn-state --out "$tree/tmp/display-record" --input "$TMP_ROOT/installed tree" --nix-store "$TMP_ROOT/exported nix" --keep --out "$TMP_ROOT/smoke-logs") ;;
    sandbox-shots.sh)
      declarations=(--vpn-state)
      [[ ${3:-} != *vpn ]] || declarations+=(--vpn-resolver)
      declarations+=(--out "$tree/tmp/o ut" --out "$tree/tmp/display-record" --out "$tree/tmp/qml-smoke" --keep) ;;
    measure-shader.sh)
      trace="$(sed -n 's/^shader-cost: gpu-processes=//p' "$TMP_ROOT/out")"
      [[ $trace == "$tree/tmp/shader-cost/"gpu-processes-*.jsonl && -f $trace ]] || return 1
      declarations=(--vpn-state --out "$tree/tmp/shader-cost" --out "$tree/tmp/display-record" --out "$tree/tmp/qml-smoke" --keep
        -- env "VGS_SHADER_GPU_PROCESSES=$trace") ;;
    jarvis-selftest.sh) declarations=(--vpn-state --net --out "$tree/tmp/display-record" --out "$tree/tmp/selftest-records" --out "$tree/tmp/qml-smoke" --out "$TMP_ROOT" --sign-in COPILOT_HOME "$TMP_ROOT/entry-account" --secrets) ;;
    qml-unit.sh|test-smoke-sink.sh) ;;
  esac
  want="$(check_line "$2" "${3:-}")"$'\n'run
  for word in "${declarations[@]}" "$tree/scripts/$2"; do want+=" [$word]"; done
  if [[ $2 == sandbox-shots.sh ]]; then want+=" [--out] [$TMP_ROOT/tree-$2/tmp/o ut]"; fi
  for word in "${words[@]}"; do want+=" [$word]"; done
  if [[ $2 == measure-shader.sh ]]; then
    [[ -f $tree/.git/vgs-smoke-hold && -f $tree/.git/vgs-smoke-turn ]] || return 1
    [[ -f $TMP_ROOT/fence-pid && "$(<"$TMP_ROOT/fence-pid")" != "$(<"$TMP_ROOT/entry-pid")" ]] || return 1
  fi
  [[ $status -eq 0 && "$(<"$TMP_ROOT/fence.log")" == "$want" && -z "$(ls -A -- "$TMP_ROOT/entry-tmp")" ]]

}
# goes_on FILE NAME: where the check passes, the fence is asked once and
# never run.
goes_on() {
  entry "$1" "$2" 0 || return 1
  if [[ $2 == measure-shader.sh ]]; then
    [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == harness-reached ]] || return 1
  fi
  [[ "$(<"$TMP_ROOT/fence.log")" == "$(check_line "$2")" ]]
}
for name in "${entry_points[@]}"; do
  # loads: scripts/qml-smoke.sh scripts/sandbox-shots.sh scripts/shots/scenes/*.sh scripts/measure-shader.sh scripts/qml-unit.sh scripts/jarvis-selftest.sh scripts/test-smoke-sink.sh -- each runner entry_points lists
  if enters "$repo/scripts/$name" "$name"; then ok "$name hands itself and its arguments to the fence before it makes anything"; else fail "$name hands itself and its arguments to the fence before it makes anything"; show; sed 's/^/        /' -- "$TMP_ROOT/fence.log"; fi
  # loads: scripts/qml-smoke.sh scripts/sandbox-shots.sh scripts/shots/scenes/*.sh scripts/measure-shader.sh scripts/qml-unit.sh scripts/jarvis-selftest.sh scripts/test-smoke-sink.sh -- each runner entry_points lists
  if goes_on "$repo/scripts/$name" "$name"; then ok "$name goes on by itself where the check passes"; else fail "$name goes on by itself where the check passes"; sed 's/^/        /' -- "$TMP_ROOT/fence.log"; fi
  mutant="$TMP_ROOT/mutant-$name"
  entry_test='--check || exec ' skip_entry='--check || : ' force_entry='--check; exec '
  if [[ $name == measure-shader.sh ]]; then
    entry_test='if [[ $in_world == false ]]; then'
    skip_entry='if false; then'
    force_entry='if true; then'
  fi
  # loads: scripts/qml-smoke.sh scripts/sandbox-shots.sh scripts/shots/scenes/*.sh scripts/measure-shader.sh scripts/qml-unit.sh scripts/jarvis-selftest.sh scripts/test-smoke-sink.sh -- each runner entry_points lists
  if ! mutate "$repo/scripts/$name" "$entry_test" "$skip_entry" "$mutant"; then fail "control: $name without its fence line"; continue; fi
  if enters "$mutant" "$name"; then fail "control: $name that never enters the fence stayed green"; else ok "control: $name that never enters the fence"; fi
  # loads: scripts/qml-smoke.sh scripts/sandbox-shots.sh scripts/shots/scenes/*.sh scripts/measure-shader.sh scripts/qml-unit.sh scripts/jarvis-selftest.sh scripts/test-smoke-sink.sh -- each runner entry_points lists
  if ! mutate "$repo/scripts/$name" "$entry_test" "$force_entry" "$mutant"; then fail "control: $name that always enters"; continue; fi
  if goes_on "$mutant" "$name"; then fail "control: $name that always enters the fence stayed green"; else ok "control: $name that always enters the fence"; fi
done
for mode in vpn default-vpn; do
  if enters "$repo/scripts/sandbox-shots.sh" sandbox-shots.sh "$mode"; then
    ok "sandbox-shots $mode declares its resolver at check and entry"
  else
    fail "sandbox-shots $mode declares its resolver at check and entry"
    show
  fi
done
entry "$repo/scripts/measure-shader.sh" measure-shader.sh 0 missing-hold
if [[ $status -eq 77 && "$(<"$TMP_ROOT/fence.log")" == "$(check_line measure-shader.sh)" && "$(<"$TMP_ROOT/err")" == *'missing=smoke-hold cause=lock-file-absent'* \
  && ! -e $TMP_ROOT/tree-measure-shader.sh/.git/vgs-smoke-hold && ! -e $TMP_ROOT/tree-measure-shader.sh/.git/vgs-smoke-turn ]]; then
  ok 'shader entry refuses absent hold files inside the world'
else
  fail 'shader entry refuses absent hold files inside the world'; show
fi

# A public smoke entry owns bookkeeping outside the attempt namespace and
# always requests a fresh world. The stand-in deliberately starts no worker;
# successful world status without target outcomes must remain a failure.
driver_enters() {
  local calls=() word
  entry "$1" qml-smoke.sh 0 driver || return 1
  mapfile -t calls <"$TMP_ROOT/fence.log"
  [[ $status == 1 && ${#calls[@]} == 1 && ${calls[0]} == 'run [--fresh] '* ]] || return 1
  [[ ! -e $TMP_ROOT/smoke-logs ]] || return 1
  for word in "[--vpn-state]" "[--out] [$TMP_ROOT/tree-qml-smoke.sh/tmp/display-record]" \
    "[--input] [$TMP_ROOT/installed tree]" "[--nix-store] [$TMP_ROOT/exported nix]" \
    "[--out] [$TMP_ROOT/smoke-logs]" "[$TMP_ROOT/tree-qml-smoke.sh/scripts/qml-smoke.sh]"; do
    [[ ${calls[0]} == *"$word"* ]] || return 1
  done
}
if driver_enters "$repo/scripts/qml-smoke.sh"; then
  ok "qml-smoke's driver starts a fresh world and rejects missing outcomes"
else
  fail "qml-smoke's driver fresh-world contract"; show
fi
mutant="$TMP_ROOT/mutant-smoke-fresh"
if ! mutate "$repo/scripts/qml-smoke.sh" '"$repo/scripts/smoke/gpu-fence.sh" --fresh' '"$repo/scripts/smoke/gpu-fence.sh"' "$mutant"; then
  fail "control: qml-smoke's driver without --fresh"
elif driver_enters "$mutant"; then
  fail "control: qml-smoke's driver without --fresh stayed green"
else
  ok "control: qml-smoke's driver without --fresh"
fi

nix_unavailable() {
  entry "$1" qml-smoke.sh 1 non-nixos || return 1
  [[ $status == 77 && ! -s $TMP_ROOT/fence.log && $(<"$TMP_ROOT/err") == 'qml-smoke: status=not-measured reason=nixos-graphics-required tree='* ]]
}
if nix_unavailable "$repo/scripts/qml-smoke.sh"; then ok "Nix installed-tree proof needs a NixOS graphics host before entry"; else fail "Nix installed-tree proof entered on another host"; fi
mutant="$TMP_ROOT/mutant-nix-host"
if ! mutate "$repo/scripts/qml-smoke.sh" '&& ! -e /etc/NIXOS' '&& -e /etc/NIXOS' "$mutant"; then
  fail "control: Nix host admission mutation"
elif nix_unavailable "$mutant"; then fail "control: inverted Nix host admission stayed green"
else ok "control: inverted Nix host admission fails its row"; fi

# Main batches redirect stdout to a file without passing --log-dir. The
# fence must get that file's directory, never a command child's /proc path.
logs_beside_stdout() {
  local tree="$TMP_ROOT/tree-qml-smoke.sh"
  entry "$1" qml-smoke.sh 1 default-log || return 1
  [[ $status -eq 0 && $(<"$TMP_ROOT/fence.log") == "check [--vpn-state]"$'\n'"run [--vpn-state] [--out] [$tree/tmp/display-record] [--out] [$TMP_ROOT] [$tree/scripts/qml-smoke.sh]" ]]
}
if logs_beside_stdout "$repo/scripts/qml-smoke.sh"; then
  ok "qml-smoke.sh puts default logs beside file stdout"
else
  fail "qml-smoke.sh default log directory differs from file stdout's directory"; show
fi
mutant="$TMP_ROOT/mutant-stdout"
if ! mutate "$repo/scripts/qml-smoke.sh" 'smoke_log_file="$(readlink -f -- "$smoke_stdout")"' 'smoke_log_file="$(readlink -f "/proc/$BASHPID/fd/1")"' "$mutant"; then
  fail "control: qml-smoke.sh with command-substitution stdout"
elif logs_beside_stdout "$mutant"; then
  fail "control: qml-smoke.sh with command-substitution stdout stayed green"
else
  ok "control: qml-smoke.sh with command-substitution stdout"
fi

# The harness. Its prerequisites come first, so the stand-ins for its tools
# are the names it prints as missing with nothing on PATH; each records
# that it started.
harness="$repo/scripts/smoke/harness.sh"
needs="$(env -i PATH="$TMP_ROOT/empty" HOME="$TMP_ROOT" "$BASH" -c 'repo="$1"; source "$2"' _ "$repo" "$harness" 2>/dev/null)" || true
needs="$(sed -n 's/^qml-smoke: status=not-measured missing=//p' <<<"$needs")"
IFS=, read -r -a needed <<<"$needs"
mkdir -p "$TMP_ROOT/bin-harness" "$TMP_ROOT/run" "$TMP_ROOT/harness-tree/scripts/smoke" "$TMP_ROOT/harness-tree/bin"
for tool in "${needed[@]}"; do
  # The variable it names beside its tools is set below.
  [[ $tool != XDG_RUNTIME_DIR ]] || continue
  printf '#!/bin/sh\necho "%s" >>"%s"\n' "$tool" "$TMP_ROOT/started" >"$TMP_ROOT/bin-harness/$tool"
  chmod +x "$TMP_ROOT/bin-harness/$tool"
done
for tool in Hyprland qs dbus-daemon; do
  [[ -x $TMP_ROOT/bin-harness/$tool ]] || fail "the harness's own list of tools no longer names $tool: the reader of its missing line is broken (read: $needs)"
done
for file in "$repo"/scripts/smoke/*; do
  [[ ${file##*/} == gpu-fence.sh ]] || ln -s -- "$file" "$TMP_ROOT/harness-tree/scripts/smoke/${file##*/}"
done
ln -s -- "$repo/bin/lib" "$TMP_ROOT/harness-tree/bin/lib"
cp -- "$TMP_ROOT/fence-stand-in" "$TMP_ROOT/harness-tree/scripts/smoke/gpu-fence.sh"
# The harness up to the end of its check, which must come before it starts
# anything, then a line that says the harness went on.
check_block='if ! "$repo/scripts/smoke/gpu-fence.sh" --vpn-state --check; then
  printf '\''qml-smoke: status=not-measured missing=gpu-fence\n'\''
  exit 77
fi'
harness_text="$(<"$harness")"
harness_head="${harness_text%%"$check_block"*}"
if [[ $harness_head == "$harness_text" ]]; then
  fail "the harness holds no fence check"
elif [[ $harness_head == *'setsid "'* || $harness_head == *$'\nspawn '* ]]; then
  fail "the harness starts a process before its fence check"
else
  printf '%s%s\necho harness-went-on\nexit 0\n' "$harness_head" "$check_block" >"$TMP_ROOT/harness-cut.sh"
  # harness_run FILE ANSWER: sets status; the streams as above.
  harness_run() {
    : >"$TMP_ROOT/fence.log"; : >"$TMP_ROOT/started"
    echo "$2" >"$TMP_ROOT/fence-answer"
    status=0
    env -i PATH="$TMP_ROOT/bin-harness" HOME="$TMP_ROOT" XDG_RUNTIME_DIR="$TMP_ROOT/run" \
      "$BASH" -c 'repo="$1"; source "$2"' _ "$TMP_ROOT/harness-tree" "$1" >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || status=$?
  }
  # pkg-config answers the harness's own prerequisite check, which comes
  # before the fence's; no other tool may have started.
  stops() {
    local others
    harness_run "$1" 1
    others="$(grep -c -v -x -F pkg-config -- "$TMP_ROOT/started")" || [[ $others == 0 ]] || return 1
    [[ $status -eq 77 && "$(<"$TMP_ROOT/out")" == "qml-smoke: status=not-measured missing=gpu-fence" && $others == 0 ]]
  }
  if stops "$TMP_ROOT/harness-cut.sh"; then ok "the harness stops where the fence's check fails, before it starts anything"; else fail "the harness stops where the fence's check fails, before it starts anything"; show; fi
  harness_run "$TMP_ROOT/harness-cut.sh" 0
  if [[ $status -eq 0 && "$(<"$TMP_ROOT/out")" == harness-went-on && "$(<"$TMP_ROOT/fence.log")" == 'check [--vpn-state]' ]]; then
    ok "the harness goes on where the fence's check passes"
  else
    fail "the harness goes on where the fence's check passes"; show
  fi
  if ! mutate "$TMP_ROOT/harness-cut.sh" 'if ! "$repo/scripts/smoke/gpu-fence.sh" --vpn-state --check; then' 'if false; then' "$TMP_ROOT/harness-mutant.sh"; then
    fail "control: a harness that never asks the fence"
  elif stops "$TMP_ROOT/harness-mutant.sh"; then
    fail "control: a harness that never asks the fence stayed green"
  else
    ok "control: a harness that never asks the fence"
  fi
fi

if [[ $failures -gt 0 ]]; then
  echo "test-gpu-fence: failed=$failures"
  exit 1
fi
if [[ $unmeasured -gt 0 ]]; then
  echo "test-gpu-fence: status=not-measured missing=bwrap-namespace skipped=$unmeasured"
  exit 77
fi
echo "test-gpu-fence: ok"
