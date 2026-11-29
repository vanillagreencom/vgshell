# DNS status fixture for Network's smoke row and screenshot scene. The
# core still reads its absolute bin/vgshell-system path. System actions
# reach the harness terminal, which records their argv.
# loads: bin/vgshell-system -- the generated fixture runs a copy of the prefixed status command
set -euo pipefail
network_dns_setup() {
  local target="$repo/bin/vgshell-system" world="${VGSHELL_WORLD_ROOT:-}" resolved tree state_dir original next installed
  if [[ -n ${network_dns_saved:-} || -z $world || ${VGS_TEST_RUN:-} != 1 ||
    ${sandbox%/*} != "$world/tmp" || $sandbox != "$world/tmp"/vgshell-smoke.* ||
    $repo != "$sandbox/repo" || $devices_system_root != "$sandbox/system-root" ||
    ! -f $target || ! -x $target || ! -O $target || ! -d $devices_system_root || -L $devices_system_root ]]; then
    fail "network DNS: expected an inactive fixture and the sandbox system executable"
    return 1
  fi
  if ! resolved="$(realpath -e -- "$target")" || [[ $resolved != "$target" ]]; then
    fail "network DNS: the system executable is outside its owned path"
    return 1
  fi
  if ! tree="$(devices_system_tree)" || [[ $tree != prefixed ]]; then
    fail "network DNS: the private system command is not prefixed: $tree"
    return 1
  fi
  state_dir="$(mktemp -d -- "$sandbox/network-dns.XXXXXX")" || return 1
  original="$(mktemp -- "$repo/bin/.vgshell-system-dns-original.XXXXXX")" || return 1
  next="$(mktemp -- "$repo/bin/.vgshell-system-dns-next.XXXXXX")" || { rm -f -- "$original"; return 1; }
  network_dns_pending_copy=""
  network_dns_steps="$state_dir/steps.json"
  # The saved command stays beside its libs, config and package detector.
  if cp -p -- "$target" "$original" && network_dns_set default && {
    printf '#!/usr/bin/env bash\nset -euo pipefail\noriginal=%q steps=%q\n' "$original" "$network_dns_steps" && cat <<'SHDNSPROBE'
if [[ ${VGS_TEST_RUN:-} != 1 || $# != 2 || $1 != status || $2 != --json ]]; then
  printf 'network DNS: fixture accepts only status --json in the sandbox\n' >&2
  exit 2
fi
exec python3 - "$original" "$steps" <<'PY'
import json
import subprocess
import sys

original, steps_file = sys.argv[1:]
try:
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
    sys.exit(f"network DNS: status report unavailable: {error}")
PY
SHDNSPROBE
  } >"$next" && chmod --reference="$original" "$next" && installed="$(stat -c '%d:%i' -- "$next")" \
    && cmp -s -- "$original" "$target" && mv -T -- "$next" "$target"; then
    network_dns_saved="$original"
    network_dns_target="$target"
    network_dns_installed="$installed"
    return 0
  fi
  rm -f -- "$next" "$original" "$network_dns_steps"
  rmdir -- "$state_dir"
  network_dns_steps=""
  fail "network DNS: the status fixture could not be installed"
  return 1
}

network_dns_set() { # [nixos-]default|cloudflare|google|custom|foreign|partial|unknown|denied|absent
  local provider state reason reading="${1#nixos-}" next report='{' sep=''
  case "$reading" in
    default|cloudflare|google|custom|foreign|partial|unknown|denied|absent) ;;
    *) fail "network DNS: unknown fixture state $1"; return 1 ;;
  esac
  if [[ -z ${network_dns_steps:-} ]]; then
    fail "network DNS: the status fixture has no data path"
    return 1
  fi
  for provider in cloudflare google custom; do
    state=needed reason=not-set
    case "$reading" in
      cloudflare|google|custom) [[ $provider != "$reading" ]] || { state=ready; reason=in-effect; } ;;
      foreign) reason=foreign ;;
      partial) [[ $provider != cloudflare ]] || reason=partial ;;
      unknown) state=unknown reason=resolved-inactive ;;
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
  next="$(mktemp -- "$network_dns_steps.XXXXXX")" || return 1
  if printf '%s}\n' "$report" >"$next" && mv -T -- "$next" "$network_dns_steps"; then return 0; fi
  rm -f -- "$next"
  fail "network DNS: the $1 status fixture could not be written"
  return 1
}

network_dns_restore() {
  local target="$repo/bin/vgshell-system" next resolved installed status=0
  network_dns_pending_end || status=$?
  [[ -n ${network_dns_saved:-} ]] || return "$status"
  if [[ $target != "$network_dns_target" || -L $target ]] ||
    ! resolved="$(realpath -e -- "$target")" || [[ $resolved != "$target" ]] ||
    ! installed="$(stat -c '%d:%i' -- "$target")" || [[ $installed != "$network_dns_installed" ]]; then
    fail "network DNS: the installed fixture no longer owns the executable path"
    return 1
  fi
  next="$(mktemp -- "$repo/bin/.vgshell-system-dns-restore.XXXXXX")" || return 1
  # A probe already launched can still read its data and run the saved
  # command after the rename. The sandbox owns both backing paths.
  if cp -p -- "$network_dns_saved" "$next" && mv -T -- "$next" "$target"; then
    network_dns_saved=""
    network_dns_steps=""
    return "$status"
  fi
  rm -f -- "$next"
  fail "network DNS: the system command could not be restored"
  return 1
}

# A completed system report always holds every step. Before the first
# report, the capability exposes {}. Stand in only that absent input in a
# private plugin copy; dnsReading and the Settings field remain unchanged.
network_dns_pending_begin() {
  network_dns_pending_copy="$home/.config/vgshell/plugins/vgs.network"
  if [[ -e $network_dns_pending_copy ]]; then
    fail "DNS pending: a private Network copy already exists"
    network_dns_pending_copy=""
    return 1
  fi
  mkdir -p -- "$network_dns_pending_copy"
  cp -R -- "$repo/shell/plugins/vgs.network/." "$network_dns_pending_copy/"
  python3 - "$network_dns_pending_copy/Service.qml" <<'PYDNSPENDING'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); text=p.read_text()
needle='readonly property var dnsSteps: shell === null ? ({}) : shell.system.state'
assert text.count(needle)==1
p.write_text(text.replace(needle,'readonly property var dnsSteps: ({})'))
PYDNSPENDING
  rescan "the pre-report DNS input is discovered"
  expect "the pre-report DNS pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
}

network_dns_pending_end() {
  local status
  [[ -n ${network_dns_pending_copy:-} ]] || return 0
  rm -rf -- "${network_dns_pending_copy:?}" || {
    status=$?
    fail "network DNS: pending-copy removal failed path=$network_dns_pending_copy status=$status"
    return "$status"
  }
  network_dns_pending_copy=""
  rescan "the reported DNS input is restored" || return
  expect "the reported DNS pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
}

network_dns_reading() {
  local fields
  fields="$(ipc smoke itemValues window vgs.network Select objectName,currentIndex,lock.locked)" || return
  ipc smoke statusValues vgs.network | py_reply 'import json,sys; dns=json.load(sys.stdin)["network"]["dns"]; field=next(r for r in json.loads(sys.argv[1]) if r["objectName"]=="network-dns-provider"); print(json.dumps([dns["kind"],dns["provider"],field["currentIndex"],field["lock.locked"],bool(dns["hint"] or dns["disabledReason"])]))' "$fields"
}

network_dns_refresh() {
  network_dns_pending_end || return
  if [[ $1 == pending ]]; then network_dns_pending_begin; return; fi
  network_dns_set "$1" || return
  expect "DNS $1: the network asks for a fresh probe" ok ipc vgs.network invoke refresh ""
}
