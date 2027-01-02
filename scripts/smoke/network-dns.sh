# System status fixture for the rows and screenshot scenes that read the
# core's system-step report: Network's DNS field and Displays Modes'
# greeter readiness. The core still reads its absolute bin/vgshell-system
# path; the fixture puts a wrapper there that merges chosen step readings
# into the real report. System actions reach the harness terminal, which
# records their argv.
# loads: bin/vgshell-system -- the generated fixture runs a copy of the prefixed status command
set -euo pipefail
system_status_fixture_setup() { # INITIAL_OVERRIDES_JSON
  local target="$repo/bin/vgshell-system" world="${VGSHELL_WORLD_ROOT:-}" resolved tree state_dir original next installed
  if [[ -n ${system_status_fixture_saved:-} || -z $world || ${VGS_TEST_RUN:-} != 1 ||
    ${sandbox%/*} != "$world/tmp" || $sandbox != "$world/tmp"/vgshell-smoke.* ||
    $repo != "$sandbox/repo" || $devices_system_root != "$world/system-root" ||
    ! -f $target || ! -x $target || ! -O $target || ! -d $devices_system_root || -L $devices_system_root ]]; then
    fail "system status fixture: expected an inactive fixture and the sandbox system executable"
    return 1
  fi
  if ! resolved="$(realpath -e -- "$target")" || [[ $resolved != "$target" ]]; then
    fail "system status fixture: the system executable is outside its owned path"
    return 1
  fi
  if ! tree="$(devices_system_tree)" || [[ $tree != prefixed ]]; then
    fail "system status fixture: the private system command is not prefixed: $tree"
    return 1
  fi
  state_dir="$(mktemp -d -- "$sandbox/system-status.XXXXXX")" || return 1
  original="$(mktemp -- "$repo/bin/.vgshell-system-status-original.XXXXXX")" || return 1
  next="$(mktemp -- "$repo/bin/.vgshell-system-status-next.XXXXXX")" || { rm -f -- "$original"; return 1; }
  system_status_fixture_steps="$state_dir/steps.json"
  system_status_fixture_arm="$state_dir/first-arm"
  # The saved command stays beside its libs, config and package detector.
  # A call that finds an armed generation (network_dns_first_arm) claims
  # it once, acknowledges, and answers only after the row releases it, so
  # the core's first report waits while the row reads what precedes it.
  if cp -p -- "$target" "$original" && system_status_fixture_set "$1" && {
    printf '#!/usr/bin/env bash\nset -euo pipefail\noriginal=%q steps=%q arm=%q\n' "$original" "$system_status_fixture_steps" "$system_status_fixture_arm" && cat <<'SHSTATUSPROBE'
if [[ ${VGS_TEST_RUN:-} != 1 || $# != 2 || $1 != status || $2 != --json ]]; then
  printf 'system status fixture: accepts only status --json in the sandbox\n' >&2
  exit 2
fi
exec python3 - "$original" "$steps" "$arm" <<'PY'
import json
from pathlib import Path
import subprocess
import sys
import time

def wait_for_first_probe(arm):
    try:
        name = arm.readlink()
    except FileNotFoundError:
        return
    generation = arm.parent / name
    if name.parent != Path(".") or not name.name.startswith("first-probe.") or generation.is_symlink() or not generation.is_dir():
        raise ValueError("invalid first probe generation")
    # Each generation is claimed once: a later call, even one that read
    # the same arm, takes the ordinary route.
    deadline = time.monotonic() + 8
    try:
        (generation / "claim").mkdir()
    except FileExistsError:
        return
    (generation / "ack").mkdir()
    while time.monotonic() < deadline:
        if (generation / "release").is_dir():
            return
        time.sleep(0.025)
    raise TimeoutError(f"first probe release timeout generation={name}")

original, steps_file, arm = sys.argv[1:]
try:
    wait_for_first_probe(Path(arm))
    with open(steps_file, encoding="utf-8") as stream:
        overrides = json.load(stream)
    reply = subprocess.run([original, "status", "--json"], check=True, stdout=subprocess.PIPE)
    report = json.loads(reply.stdout)
    steps = report["steps"]
    # Keep the step inventory of the revision the scene runs.
    for step in steps.keys() & overrides.keys():
        steps[step] = overrides[step]
    print(json.dumps(report))
except (OSError, subprocess.CalledProcessError, ValueError, KeyError, AttributeError) as error:
    sys.exit(f"system status fixture: report unavailable: {error}")
PY
SHSTATUSPROBE
  } >"$next" && chmod --reference="$original" "$next" && installed="$(stat -c '%d:%i' -- "$next")" \
    && cmp -s -- "$original" "$target" && mv -T -- "$next" "$target"; then
    system_status_fixture_saved="$original"
    system_status_fixture_target="$target"
    system_status_fixture_installed="$installed"
    return 0
  fi
  rm -f -- "$next" "$original" "$system_status_fixture_steps"
  rmdir -- "$state_dir"
  system_status_fixture_steps=""
  system_status_fixture_arm=""
  fail "system status fixture: the status executable could not be installed"
  return 1
}

system_status_fixture_set() { # OVERRIDES_JSON
  local next
  if [[ -z ${system_status_fixture_steps:-} ]]; then
    fail "system status fixture: no data path"
    return 1
  fi
  next="$(mktemp -- "$system_status_fixture_steps.XXXXXX")" || return 1
  if printf '%s\n' "$1" >"$next" && mv -T -- "$next" "$system_status_fixture_steps"; then return 0; fi
  rm -f -- "$next"
  fail "system status fixture: the override report could not be written"
  return 1
}

system_status_fixture_restore() {
  local target="$repo/bin/vgshell-system" next resolved installed
  [[ -n ${system_status_fixture_saved:-} ]] || return 0
  if [[ -e $system_status_fixture_arm || -L $system_status_fixture_arm ]]; then
    fail "system status fixture: first probe arm still published"
    return 1
  fi
  if [[ $target != "$system_status_fixture_target" || -L $target ]] ||
    ! resolved="$(realpath -e -- "$target")" || [[ $resolved != "$target" ]] ||
    ! installed="$(stat -c '%d:%i' -- "$target")" || [[ $installed != "$system_status_fixture_installed" ]]; then
    fail "system status fixture: the installed fixture no longer owns the executable path"
    return 1
  fi
  next="$(mktemp -- "$repo/bin/.vgshell-system-status-restore.XXXXXX")" || return 1
  # A probe already launched can still read its data and run the saved
  # command after the rename. The sandbox owns both backing paths.
  if cp -p -- "$system_status_fixture_saved" "$next" && mv -T -- "$next" "$target" &&
     cmp -s -- "$system_status_fixture_saved" "$target"; then
    system_status_fixture_saved=""
    system_status_fixture_steps=""
    system_status_fixture_arm=""
    return 0
  fi
  rm -f -- "$next"
  fail "system status fixture: the system command could not be restored"
  return 1
}

network_dns_report() { # [nixos-]READING
  local provider state reason reading="${1#nixos-}" report='{' sep=''
  local resolver_state=ready resolver_reason=active
  case "$reading" in
    default|cloudflare|google|custom|foreign|partial|denied|absent|bypass) ;;
    unknown) resolver_state=needed resolver_reason=inactive ;;
    missing) resolver_state=absent resolver_reason=unit-missing ;;
    masked) resolver_state=denied resolver_reason=unit-masked ;;
    stopped-bypass) resolver_state=denied resolver_reason=resolv-conf-not-stub ;;
    *) fail "network DNS: unknown fixture state $1"; return 1 ;;
  esac
  if [[ $1 == nixos-* && $resolver_state == needed ]]; then resolver_state=nixos; fi
  for provider in cloudflare google custom; do
    state=needed reason=not-set
    case "$reading" in
      cloudflare|google|custom) [[ $provider != "$reading" ]] || { state=ready; reason=in-effect; } ;;
      foreign) reason=foreign ;;
      partial) [[ $provider != cloudflare ]] || reason=partial ;;
      unknown|missing|masked|stopped-bypass) state=unknown reason=resolved-inactive ;;
      bypass) state=unknown reason=resolv-conf-not-stub ;;
      denied) state=denied reason=foreign-dropin ;;
      absent) state=absent reason=no-profile ;;
      default) ;;
    esac
    if [[ $1 == nixos-* && ( $state == needed || $reason == resolved-inactive ) ]]; then
      state=nixos
    fi
    report+="$sep\"dns-$provider\":{\"state\":\"$state\",\"reason\":\"$reason\"}"
    sep=,
  done
  printf '%s,"service-resolved":{"state":"%s","reason":"%s"}}\n' "$report" "$resolver_state" "$resolver_reason"
}

network_dns_setup() {
  local report
  report="$(network_dns_report default)" || return
  system_status_fixture_setup "$report"
}

network_dns_set() { # READING
  local report
  report="$(network_dns_report "$1")" || return
  system_status_fixture_set "$report"
}

network_dns_restore() {
  network_dns_first_end || return 1
  system_status_fixture_restore
}

# Before the first report the `system` capability exposes {}, and the
# Network field reads pending. Only a shell whose core has not yet probed
# has that input: SystemSteps keeps no reading only until its first report
# (shell/Core/SystemSteps.qml). So the pending reading is read in a fresh
# shell where Network is the first holder of `system` and the fixture
# holds that first probe. The caller's row owns the saved profile; the
# helpers below stage, arm, read, release and restore.

# Stage the new profile only once its old sandbox runner has stopped:
# the old profile with every `system` holder and Network disabled.
network_dns_first_profile() { # SAVED_PROFILE OLD_LENDING_JSON
  if [[ ${VGS_TEST_RUN:-} != 1 || $repo != "$sandbox/repo" || $home != "$sandbox/home" ||
    ${shell_tree:-} != "$repo" || -n ${shell_pid:-} || -z ${system_status_fixture_saved:-} ]]; then
    fail "DNS first probe: staging needs the stopped sandbox shell and its installed status fixture"
    return 1
  fi
  user_config_write python3 - "$1" "$2" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    profile = json.load(stream)
holders = json.loads(sys.argv[2])["holders"].get("system", [])
disabled = profile.get("disabledPlugins", [])
if (not isinstance(holders, list) or not isinstance(disabled, list) or
        not all(isinstance(item, str) and item for item in holders + disabled) or
        "vgs.system" in holders + disabled):
    sys.exit("DNS first probe: invalid incoming holder or disabled-plugin reading")
profile["disabledPlugins"] = list(dict.fromkeys(disabled + holders + ["vgs.network"]))
print(json.dumps(profile))
PY
}

network_dns_first_clock_ms() {
  python3 -c 'import time; print(time.monotonic_ns() // 1000000)'
}

network_dns_first_remaining() {
  local now remaining
  [[ -n ${network_dns_first_generation:-} ]] || return 1
  now="$(network_dns_first_clock_ms)" || return
  remaining=$((network_dns_first_deadline_ms - now))
  ((remaining > 0)) || return 1
  printf '%s\n' "$remaining"
}

# The held readings and actions have small single replies. Refuse a paged
# reply, so a page loop cannot spend past the generation's budget.
network_dns_first_ipc() {
  local remaining ipc_last_reply ipc_call_bound_s ipc_advisory=true
  remaining="$(network_dns_first_remaining)" || return
  printf -v ipc_call_bound_s '%d.%03d' "$((remaining / 1000))" "$((remaining % 1000))"
  ipc_call_last "$repo/bin/vgshell" "$@" || return
  if ipc_failed "$1" "$2" "$ipc_last_reply" || vgs_ipc_paged_id "$1" "$ipc_last_reply"; then return 1; fi
  network_dns_first_remaining >/dev/null || return
  printf '%s\n' "$ipc_last_reply"
}

network_dns_first_phase() { # idle|held
  local transport=ipc matching
  case "$1" in
    idle) ;;
    held)
      [[ -n ${network_dns_first_generation:-} && -d $network_dns_first_generation/ack &&
        ! -e $network_dns_first_generation/release ]] || return 1
      transport=network_dns_first_ipc
      ;;
    *) return 2 ;;
  esac
  matching="$("$transport" shell lent | py_reply '
import json, sys
record = json.load(sys.stdin)
system = record["system"]
held = sys.argv[1] == "held"
want = ["vgs.network"] if held else []
matches = (record["holders"].get("system", []) == want
           and system["probing"] is held and system["probes"] == 0
           and system["revision"] == 0 and system["steps"] is None)
print(matches)' "$1")" || return
  [[ $matching == True ]] || return 1
  [[ $1 == idle || ! -e $network_dns_first_generation/release ]]
}

network_dns_first_arm() {
  local generation now
  if [[ -z ${system_status_fixture_saved:-} || ${shell_tree:-} != "$repo" || -z ${shell_pid:-} ||
    -n ${network_dns_first_generation:-} || $(plugin_enabled vgs.system) != True ]] ||
    ! network_dns_first_phase idle; then
    fail "DNS first probe: the fresh Network-disabled System host did not read idle"
    return 1
  fi
  generation="$(mktemp -d -- "${system_status_fixture_arm%/*}/first-probe.XXXXXX")" || return
  now="$(network_dns_first_clock_ms)" || return
  ln -sT -- "${generation##*/}" "$system_status_fixture_arm" || return
  network_dns_first_generation="$generation"
  # The budget starts before setPluginEnabled can start the core's
  # 10-second probe deadline, and leaves 2.5 s of it for the real status
  # command after release. A fixture bound, not a measured product time.
  network_dns_first_deadline_ms=$((now + 7500))
}

network_dns_first_await() {
  while network_dns_first_remaining >/dev/null; do
    if network_dns_first_phase held; then return 0; fi
    sleep 0.05
  done
  fail "DNS first probe: no live acknowledgement for the armed generation"
  return 1
}

network_dns_first_reading() {
  local reading
  network_dns_first_phase held || return
  reading="$(network_dns_reading network_dns_first_ipc)" || return
  network_dns_first_phase held || return
  printf '%s\n' "$reading"
}

# network_dns_first_wait WANT: the held reading polled within the
# generation's budget until it is WANT. Prints the last reading.
network_dns_first_wait() { # WANT
  local reading=unread
  while network_dns_first_remaining >/dev/null; do
    if reading="$(network_dns_first_reading)" && [[ $reading == "$1" ]]; then
      printf '%s\n' "$reading"
      return 0
    fi
    sleep 0.05
  done
  printf '%s\n' "$reading"
  return 1
}

# A caller may abandon before the claim or after an unreadable field.
# Publish release first, including for a process that already read arm.
network_dns_first_disarm() {
  local generation="${network_dns_first_generation:-}" arm="${system_status_fixture_arm:-}" target status
  [[ -n $generation ]] || return 0
  if [[ ! -d $generation || -L $generation ]] || ! mkdir -p -- "$generation/release"; then
    fail "DNS first probe: the owned generation could not be released"
    return 1
  fi
  if ! target="$(readlink -- "$arm")"; then
    fail "DNS first probe: unable to read arm target path=$arm"
    return 1
  fi
  if [[ $target != "${generation##*/}" ]]; then
    fail "DNS first probe: arm target changed path=$arm want=[${generation##*/}] got=[$target]"
    return 1
  fi
  unlink -- "$arm" || {
    status=$?
    fail "DNS first probe: unlink failed path=$arm status=$status"
    return 1
  }
  network_dns_first_generation=""
}

network_dns_first_release() { # COMPLETE_READING
  local deadline="${network_dns_first_deadline_ms:-0}" now
  [[ -n ${network_dns_first_generation:-} ]] || { fail "DNS first probe: no generation to release"; return 1; }
  network_dns_set "$1" || return
  if ! network_dns_first_phase held || ! network_dns_first_disarm ||
     ! now="$(network_dns_first_clock_ms)" || ((now >= deadline)); then
    fail "DNS first probe: release did not follow a live held phase within its budget"
    return 1
  fi
}

network_dns_first_completed() { # STEP STATE REASON
  ipc shell lent | py_reply '
import json, sys
system = json.load(sys.stdin)["system"]
step = (system["steps"] or {}).get(sys.argv[1])
want = {"state": sys.argv[2], "reason": sys.argv[3]}
print(system["probes"] >= 1 and system["revision"] >= 1 and step == want)' "$@"
}

# network_dns_first_begin LOG [PREPARE UNDO]: the running shell replaced by
# a fresh one on the staged profile, started from the same tree with the
# harness's environment and its log at LOG; the first probe armed and held
# with Network as its only holder, and Network's pane open in System.
# PREPARE runs with the shell stopped, after staging; UNDO, which
# network_dns_first_end runs with the shell stopped, takes back what it
# made. Each step's failure returns 1: a failed expect still returns 0.
network_dns_first_begin() { # LOG [PREPARE UNDO]
  local lent saved reply
  if [[ -n ${network_dns_first_saved:-} || -z ${system_status_fixture_saved:-} ||
    ${shell_tree:-} != "$repo" || -z ${shell_pid:-} ]]; then
    fail "DNS first probe: begin needs the running sandbox shell, its installed status fixture and no staged profile"
    return 1
  fi
  lent="$(ipc shell lent)" || { fail "DNS first probe: the lending record is unreadable"; return 1; }
  saved="$(mktemp -- "$sandbox/network-dns-first-profile.XXXXXX")" || return 1
  cp -p -- "$home/.config/vgshell/shell.json" "$saved" || { fail "DNS first probe: the profile could not be saved"; return 1; }
  network_dns_first_saved="$saved"
  network_dns_first_undo="${3:-}"
  stop_shell || return 1
  network_dns_first_profile "$saved" "$lent" || return 1
  if [[ -n ${2:-} ]] && ! "$2"; then
    fail "DNS first probe: the caller's preparation failed: $2"
    return 1
  fi
  start_shell "$repo" "$1" || return 1
  network_dns_first_arm || return 1
  reply="$(network_dns_first_ipc shell setPluginEnabled vgs.network true)" || reply=unread
  [[ $reply == ok ]] || { fail "DNS first probe: Network did not enable as the first system holder: $reply"; return 1; }
  network_dns_first_await || return 1
  reply="$(network_dns_first_ipc shell summon window vgs.system '{"pane":"vgs.network"}')" || reply=unread
  [[ $reply == ok ]] || { fail "DNS first probe: Network's pane did not open while the probe was held: $reply"; return 1; }
}

# network_dns_first_complete: the held probe released on the default
# report, read through the same shell and pane: the core's first report
# and the field's default reading.
network_dns_first_complete() {
  local failures_before="$failures"
  network_dns_first_release default || return 1
  expect_poll "DNS first probe: the released probe is the core's first report" True network_dns_first_completed dns-cloudflare needed not-set
  expect_poll "DNS first probe: the same pane reads the reported default" '["default", "default", 2, false, false]' network_dns_reading
  [[ $failures -eq $failures_before ]]
}

# network_dns_first_end: any generation released, then, where begin staged
# a profile, the shell stopped, the saved profile put back byte for byte,
# the caller's UNDO run, and the shell started again from the same tree.
# Keep the saved profile until restart succeeds. A retry needs to stop
# any runner left by a failed start, but only repeats an unfinished undo.
network_dns_first_end() {
  local saved="${network_dns_first_saved:-}" undo="${network_dns_first_undo:-}"
  network_dns_first_disarm || return 1
  [[ -n $saved ]] || return 0
  stop_shell || return 1
  if ! user_config_restore "$saved" || ! cmp -s -- "$saved" "$home/.config/vgshell/shell.json"; then
    fail "DNS first probe: the saved profile was not restored"
    return 1
  fi
  if [[ -n $undo ]] && ! "$undo"; then
    fail "DNS first probe: the caller's undo failed: $undo"
    return 1
  fi
  network_dns_first_undo=""
  start_shell "$repo" "$sandbox/network-dns-first-restored.log" || return 1
  network_dns_first_saved=""
}

network_dns_reading() { # [TRANSPORT]
  local fields transport="${1:-ipc}"
  fields="$("$transport" smoke itemValues window vgs.network Select objectName,currentIndex,lock.locked)" || return
  "$transport" smoke statusValues vgs.network | py_reply 'import json,sys; dns=json.load(sys.stdin)["network"]["dns"]; field=next(r for r in json.loads(sys.argv[1]) if r["objectName"]=="network-dns-provider"); print(json.dumps([dns["kind"],dns["provider"],field["currentIndex"],field["lock.locked"],bool(dns["hint"] or dns["disabledReason"])]))' "$fields"
}

network_dns_refresh() {
  network_dns_set "$1" || return
  expect "DNS $1: the network asks for a fresh probe" ok ipc vgs.network invoke refresh ""
}
