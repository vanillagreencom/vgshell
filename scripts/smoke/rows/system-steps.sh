# System steps, D081, over the sandbox's device fakes
# (docs/architecture/validation.md § Host safety). bin/vgshell-system pins its
# PATH to the system directories and derives every path from its
# `prefix=` line, so before the fixture is enabled devices_system_tree
# rewrites the sandbox copy's line to the fakes' tree. That tree's sys and
# dev are links to the fakes' sysfs and device trees, whose HID fake plants
# a Pro Display XDR as hidraw0 beside two Studio Displays; the row closes
# hidraw0 to the user and gives its mode back at the end. Its udevadm,
# systemctl and gum are links to
# the fakes' stand-ins, answering from device_reply; for the trigger
# the row stands over the udevadm stand-in with a script that opens the
# node while the VGS rule exists and then runs the stand-in, which
# records the call. The rest of the tree is not a device: the records,
# the rules directory, a boot id, coreutils, the bash the stand-ins start
# under, since the step resolves every command in this tree alone, a stat
# that reports the user's own files as root's as they read under the
# stand-in sudo's unshare -r, and as sudo a copy of the harness's sudo
# sentinel, which logs to the one authentication log and runs nothing. No probe or command
# reaches the host's /dev, /sys, systemctl, tailscale or sudo. greetd.service
# reads not-found, so the greeter step reads absent before it looks further.
#
# The fixture acme.system declares the apple-displays step and publishes
# its state as status. Rows: the core probes once the fixture holds
# `system` and lends the declared step alone; the step reads needed and
# offers Allow; Allow, through the manager's act, hands the stand-in
# terminal `vgshell system apply apple-displays` as the core TUI core/system;
# while that run is held, the row runs the same command on a terminal
# over a sudo stand-in it stands over the tree's sentinel with
# sentinel_stand_over, puts the sentinel back with sentinel_restore, and
# reads the state still needed, since the core probes on its own only when
# a run ends; the run's end then flips the state to ready, the action is no
# longer offered and the manager refuses it. With the node closed again,
# the step reads ready until a plugin scan ends, then needed. The refusals
# are the row's controls: a disabled fixture's act and a ready step's act
# are refused and start no terminal, and the readings before the run's end
# and before the scan show each flip is that re-probe's. The fixture's own
# Allow then goes through `status.act`, scoped to the calling plugin: the
# same step opens core/system, and an act on the status fixture's `token`
# reads undeclared and starts no terminal, its control.
# rows/auth-sentinel.sh, the last row, reads the log empty. Every reading
# is expect_poll's: 25 reads 0.2 s apart.
# acme.capture exercises the bandwhich-capture state, scoped Allow, the
# core/system launch and re-probe after run completion and plugin scans.
# Its getcap and setcap stand-ins read and write fixture text only.
# disk-sleep reads fake whole-disk rotational attributes and rule bytes;
# its hdparm dependency is false(1), which no probe runs. This row never
# applies disk-sleep and sends no disk command, even through a stand-in.
# loads: scripts/smoke/rows/device-fakes.sh -- state another row leaves
# loads: shell/plugins/vgs.settings/Window.qml shell/plugins/vgs.settings/ListPage.qml shell/plugins/vgs.settings/PluginPage.qml shell/plugins/vgs.settings/PageHeader.qml shell/plugins/vgs.settings/EditSet.qml shell/plugins/vgs.settings/Steps.js shell/plugins/vgs.settings/StatusRow.qml shell/plugins/vgs.settings/StatusLine.qml -- a run-time load by a computed name
# loads: config/system/* -- a load past a process the row runs, or a copy
# loads: shell/plugins/vgs.settings/manifest.json -- a catalog read of every plugin's manifest
# loads: scripts/smoke/fixtures/system/capture/* scripts/smoke/fixtures/devices/* scripts/smoke/fixtures/plugins/acme.status/* -- a fixture a harness function the row calls starts or reads
set -euo pipefail
devices_ready system-steps || return 0
if ! command -v unshare >/dev/null 2>&1 || ! unshare -r true 2>/dev/null; then
  not_measured system-steps missing=user-namespaces
  return 0
fi
command -v script >/dev/null 2>&1 || { fail "system steps: script(1) is missing"; return 0; }
system_root="$devices_system_root"
system_bin="$system_root/usr/bin"
system_hidraw="$devices_dev_root/hidraw0"
system_rule="$system_root/etc/udev/rules.d/60-vgs-apple-displays.rules"
system_calls="$sandbox/system-sudo.calls"
system_question="Run these commands as administrator?"
# vgs_tui_confirm's prompt (bin/lib/tui.sh): the question, a blank line and
# the key help line in the terminal's own text colour, with no theme.
system_prompt="$system_question"$'\n\n\e[22m\e[39m←→ choose • Enter confirm • y Yes • n No\e[0m'
devices_require_system_tree
system_dir="$home/.config/vgshell/plugins/acme.system"
system_capture_dir="$home/.config/vgshell/plugins/acme.capture"
system_owned_plugins=()
system_fixture_paths=(
  "$shim/hdparm" "$system_bin/hdparm" "$system_bin/stat" "$system_bin/sudo" "$system_bin/loginctl"
  "$system_bin/bandwhich" "$system_bin/getcap" "$system_bin/setcap" "$system_bin/bandwhich.caps" "$system_bin/capture.calls"
  "$devices_sysfs_root/block/sda" "$devices_sysfs_root/bus/usb/devices/usb99"
  "$devices_sysfs_root/class/input/input-vgs-lid" "$system_rule"
  "$system_root/var/lib/vgshell/system/apple-displays"
  "$devices_dir/replies/systemctl.json" "$devices_dir/replies/systemctl.json.next"
  "$devices_dir/replies/gum.json" "$devices_dir/replies/gum.json.next"
  "$devices_dir/replies/udevadm.json" "$devices_dir/replies/udevadm.json.next"
)
system_release_sentinel() { # FILE
  local saved reading=0
  saved="$(sentinel_saved "$1")" || return
  if [[ -f $saved ]]; then sentinel_restore "$1" || return; fi
  [[ ! -e $saved && ! -L $saved && -f $1 ]] || return 1
  grep -Fxq -- "$1" "$sentinels_stood" || reading=$?
  [[ $reading == 1 ]]
}
system_steps_cleanup() {
  local status=0 fixture before="$failures"
  # Undo stand-overs before the saved incoming system sudo is restored.
  if [[ -f $system_bin/sudo || -e $(sentinel_saved "$system_bin/sudo") ]]; then
    system_release_sentinel "$system_bin/sudo" || status=1
  fi
  system_release_sentinel "$shim/udevadm" || status=1
  rm -f -- "$system_bin/sudo.next" "$shim/udevadm.next" || status=1
  release_runs || status=1
  chmod -- "$system_hidraw_mode" "$system_hidraw" || status=1
  device_fixture_restore "$system_saved" "${system_fixture_paths[@]}" || status=1
  for fixture in "${system_owned_plugins[@]}"; do
    if ! device_fixture_path "$fixture" || ! rm -rf -- "$fixture"; then status=1; fi
  done
  if (( ${#system_owned_plugins[@]} )); then
    rescan "a rescan removes system-steps's disabled row-only fixtures" || status=1
    expect_poll "acme.system is absent after system-steps cleanup" False plugin_known acme.system || status=1
    expect_poll "acme.capture is absent after system-steps cleanup" False plugin_known acme.capture || status=1
  fi
  (( failures == before )) || status=1
  return "$status"
}
for system_path in "$system_dir" "$system_capture_dir" "$sandbox/run-hold" "$system_bin/sudo.next" "$shim/udevadm.next"; do
  if [[ -e $system_path || -L $system_path ]]; then
    fail "system steps: fixture path occupied path=$system_path"
    return 1
  fi
done
for system_path in "$system_bin/sudo" "$shim/udevadm"; do
  system_sentinel_backup="$(sentinel_saved "$system_path")"
  if [[ -e $system_sentinel_backup || -L $system_sentinel_backup ]]; then
    fail "system steps: stand-over already owned path=$system_path"
    return 1
  fi
done
[[ -f $system_hidraw && ! -L $system_hidraw && -O $system_hidraw ]] || {
  fail "system steps: the HID fake planted no owned hidraw0"; return 1;
}
system_hidraw_mode="$(stat -c %a -- "$system_hidraw")"
system_saved="$(mktemp -d -- "$sandbox/system-steps-incoming.XXXXXX")"
device_fixture_keep "$system_saved" "${system_fixture_paths[@]}"
smoke_row_abandon=(system_steps_cleanup)
rm -rf -- "$devices_sysfs_root/block/sda" "$devices_sysfs_root/bus/usb/devices/usb99" \
  "$devices_sysfs_root/class/input/input-vgs-lid"
rm -f -- "$system_bin/loginctl" "$system_rule" "$system_root/var/lib/vgshell/system/apple-displays" \
  "$system_bin/bandwhich.caps" "$system_bin/capture.calls"
devices_system_stat
# Shared with the Power row and its screenshot scene. No disk node exists.
system_disk_fixture() {
  local unused_binary
  unused_binary="$(type -P false)" || return 1
  mkdir -p "$devices_sysfs_root/block/sda/queue" &&
    printf '1\n' >"$devices_sysfs_root/block/sda/queue/rotational" &&
    ln -sfn -- "$unused_binary" "$devices_system_root/usr/bin/hdparm" &&
    ln -sfn -- "$unused_binary" "$shim/hdparm"
}
system_disk_state() {
  "${sandbox_env[@]}" "$repo/bin/vgshell" system status --json | py_reply 'import json,sys; s=json.load(sys.stdin)["steps"]["disk-sleep"]; print(s["state"] + " " + s["reason"])'
}
mkdir -p "$devices_sysfs_root/block"
expect "disk sleep reads no fake rotational disk absent" "absent no-disk" system_disk_state
system_disk_fixture
expect "disk sleep reads the fake rotational disk needed" "needed not-set-up" system_disk_state
printf '0\n' >"$devices_sysfs_root/block/sda/queue/rotational"
expect "disk sleep hides when the fake whole disk is nonrotational" "absent no-disk" system_disk_state
rm -rf -- "${devices_sysfs_root:?}/block/sda"
rm -f -- "${devices_system_root:?}/usr/bin/hdparm"
rm -f -- "${shim:?}/hdparm"
devices_usb_wake disabled
system_wake_status() {
  "${sandbox_env[@]}" "$repo/bin/vgshell" system status --json | py_reply 'import json,sys; s=json.load(sys.stdin)["steps"]["wake-sources"]; print(s["state"] + " " + s["reason"])'
}
expect "a disabled fake USB hub needs the wake step" "needed wake-mismatch" system_wake_status
devices_usb_wake enabled
expect "live fake USB wake permissions make the step ready without a rule" "ready granted" system_wake_status
devices_usb_wake remove
# Reuse the device owner's existing stand-in and reply registry for
# loginctl too. Neither name can reach a real login service.
system_logind_fixture() {
  mkdir -p "$devices_sysfs_root/class/input/input-vgs-lid/capabilities"
  printf '1\n' >"$devices_sysfs_root/class/input/input-vgs-lid/capabilities/sw"
  ln -sfn -- "$shim/systemctl" "$devices_system_root/usr/bin/loginctl"
  device_reply systemctl 0 "" is-active --quiet systemd-logind.service
  device_reply systemctl 0 poweroff show-session --property=HandlePowerKey --value --no-pager
  device_reply systemctl 0 suspend show-session --property=HandleLidSwitch --value --no-pager
}
system_logind_status() {
  "${sandbox_env[@]}" "$repo/bin/vgshell" system status --json | py_reply 'import json,sys
s=json.load(sys.stdin)["steps"]
print(json.dumps({key: s[key] for key in ("power-key", "lid-switch")}, sort_keys=True))'
}
expect "button policy without a private loginctl is unknown, never a host reading" \
  '{"lid-switch": {"present": false, "reason": "logind-unavailable", "state": "unknown", "value": null, "values": ["suspend", "hibernate", "ignore"]}, "power-key": {"present": true, "reason": "logind-unavailable", "state": "unknown", "value": null, "values": ["poweroff", "suspend", "hibernate", "ignore"]}}' system_logind_status
system_logind_fixture
expect "both button steps expose their root-owned sets and fake live properties" \
  '{"lid-switch": {"present": true, "reason": "live", "state": "ready", "value": "suspend", "values": ["suspend", "hibernate", "ignore"]}, "power-key": {"present": true, "reason": "live", "state": "ready", "value": "poweroff", "values": ["poweroff", "suspend", "hibernate", "ignore"]}}' system_logind_status
# The Fedora repository step resolves only inside this isolated system
# tree. Without its package manager it cannot touch a host repository.
system_engine_repository() {
  "${sandbox_env[@]}" "$repo/bin/vgshell" system status --json | py_reply 'import json,sys; s=json.load(sys.stdin)["steps"]["vgs-quickshell-repository"]; print(s["state"] + " " + s["reason"])'
}
expect "the engine repository step cannot reach a host package manager" "absent command-missing" system_engine_repository
chmod 0000 "$system_hidraw"
cp -pT --remove-destination -- "$shim/sudo" "$system_bin/sudo"
for unit in bluetooth.service tailscaled.service greetd.service; do
  device_reply systemctl 3 "" is-active --quiet "$unit"
  device_reply systemctl 0 not-found show --property=LoadState --value "$unit"
done
device_reply gum 0 "" confirm --prompt.margin "0 0 0 3" --selected.margin "0 0 0 3" --unselected.margin "0 0 0 3" -- "$system_prompt"
device_reply udevadm 0 "" control --reload
device_reply udevadm 0 "" trigger --subsystem-match=hidraw --action=change --settle
expect "the tree's sudo is the harness's sentinel" sentinel sentinel_state "$system_bin/sudo"

mkdir -- "$system_dir"
system_owned_plugins+=("$system_dir")
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.system/." "$system_dir/"
system_core() { ipc shell lent | py_reply 'import json,sys; s=json.load(sys.stdin)["system"]["steps"]; print("unreported" if s is None else s["apple-displays"]["state"] + " " + s["apple-displays"]["reason"])'; }
system_holders() { ipc shell lent | py_reply 'import json,sys; print(json.dumps([p for p in json.load(sys.stdin)["holders"].get("system", []) if p == "acme.system"]))'; }
system_lent() { ipc smoke readInstance service acme.system systemState | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin), sort_keys=True))'; }
system_status() { ipc smoke readInstance service acme.system statusValues 2>/dev/null | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }

rescan "rescan after adding the system fixture answers ok"
expect_poll "the system fixture is discovered" True plugin_known acme.system
expect "enabling the system fixture is allowed" ok ipc shell setPluginEnabled acme.system true
expect_poll "the system fixture's service is built" True record_exists acme.system
expect_poll "the fixture holds the system capability" '["acme.system"]' system_holders
expect_poll "the core probes the tree once a plugin holds system" "needed hidraw-denied" system_core
expect_poll "the capability lends the declared step alone" '{"apple-displays": {"reason": "hidraw-denied", "state": "needed"}}' system_lent
system_refreshes() { ipc smoke readInstance service acme.system refreshes; }
expect "the fixture requests a fresh unchanged probe" ok ipc smoke invokeInstance service acme.system refresh ""
expect_poll "the unchanged probe acknowledges its requesting scope" 1 system_refreshes
expect "the fixture requests another unchanged probe" ok ipc smoke invokeInstance service acme.system refresh ""
expect_poll "a second unchanged value still acknowledges freshness" 2 system_refreshes

terminal_stand_in
terminal_ready "system steps"
settings_page_open acme.system
expect_poll "a needed step offers Allow" '[["apple", "Allow", true]]' offered_actions acme.system
hold_runs
forget_record
expect "Allow, through the manager's act, answers ok" ok settings_act acme.system apple
expect_poll "Allow hands the terminal vgshell system apply with its step" \
  "$(core_words core/system "System setup" org.vgs.tui system apply apple-displays)" recorded

# The command the TUI runs, on a terminal, over the row's sudo stand-in.
# The stand-ins' records are the run's, so the row reads its own calls
# from the counts before its apply.
system_calls_since() { device_calls "$1" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[int(sys.argv[1]):]))' "$2"; }
system_call_count() { device_calls "$1" | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
system_gum_before="$(system_call_count gum)"
system_udevadm_before="$(system_call_count udevadm)"
: >"$system_calls"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>%q\ncase "$1" in -k|-n) exit 0 ;; esac\n[ "$1" = -- ] && shift\nexec %q -r "$@"\n' \
  "$system_calls" "$(command -v unshare)" | sentinel_stand_over "$system_bin/sudo"
expect "the tree's sudo is the row's stand-in" replaced sentinel_state "$system_bin/sudo"
printf '#!/bin/sh\nif [ "$1" = trigger ] && [ -e %q ]; then chmod 0600 %q; fi\nexec %q "$@"\n' \
  "$system_rule" "$system_hidraw" "$(sentinel_saved "$shim/udevadm")" | sentinel_stand_over "$shim/udevadm"
system_apply() {
  local status=0
  "${sandbox_env[@]}" "${shell_start_words[@]}" SHELL="$BASH" script -qec "$(printf '%q ' "$repo/bin/vgshell" system apply apple-displays)" /dev/null \
    </dev/null >"$sandbox/system-apply.out" 2>&1 || status=$?
  tr -d '\r' <"$sandbox/system-apply.out" | tail -n 1
  return "$status"
}
expect "the step's command applies it" "ok system=apple-displays state=ready" system_apply
expect "the stand-in ran the rule's install as root" 1 grep -c -F -- "-- $system_bin/install -m 0644 -o root -g root -T -- $repo/config/system/udev/60-vgs-apple-displays.rules $system_rule" "$system_calls"
sentinel_restore "$system_bin/sudo"
sentinel_restore "$shim/udevadm"
expect "the tree's sudo is the sentinel again" sentinel sentinel_state "$system_bin/sudo"
system_gum_argv="$(python3 -c 'import json,sys; print(json.dumps([sys.argv[1:]]))' confirm --prompt.margin "0 0 0 3" --selected.margin "0 0 0 3" --unselected.margin "0 0 0 3" -- "$system_prompt")"
expect "the step asked its one question through the gum stand-in" "$system_gum_argv" system_calls_since gum "$system_gum_before"
expect "the udevadm stand-in reloaded the rules, then triggered hidraw" \
  '[["control", "--reload"], ["trigger", "--subsystem-match=hidraw", "--action=change", "--settle"]]' system_calls_since udevadm "$system_udevadm_before"
expect "the core reads the step needed until the run ends" "needed hidraw-denied" system_core
release_runs
expect_run_end "the core/system run ends" core/system
expect_poll "the run's end probes again and the step reads ready" "ready granted" system_core
expect_poll "the fixture publishes the ready step" '{"apple": {"tone": "ok", "text": "ready granted", "action": false}}' system_status
expect_poll "a ready step offers no Allow" '[["apple", "Allow", false]]' offered_actions acme.system
expected_errors+=('settings: acme\.system/apple refused: action=apple reason=(not-offered|disabled)')
forget_record
expect "the manager refuses Allow once the step is ready" "refused: action=apple reason=not-offered" settings_act acme.system apple
expect "the refused ready act started no terminal" absent recorded
chmod 0000 "$system_hidraw"
expect "the core reads the step ready until a scan ends" "ready granted" system_core
rescan "a rescan with the node closed again answers ok"
expect_poll "a plugin scan's end probes again and the step reads needed" "needed hidraw-denied" system_core
# The plugin's own Allow, as a section's pane presses it: `status.act`
# judges the key against the calling plugin's manifest alone, so the
# status fixture's `token`, an action of another plugin, is undeclared.
system_act() { ipc smoke invokeInstance service acme.system statusAct "$1"; }
forget_record
expect "the fixture's act on another plugin's key is refused" "refused: action=token reason=undeclared" system_act token
expect "the refused act on another plugin's key started no terminal" absent recorded
expect_poll "the needed step offers the fixture's own Allow again" '{"apple": {"tone": "warning", "text": "needed hidraw-denied", "action": true}}' system_status
hold_runs
expect "the fixture's own Allow, through status.act, answers ok" ok system_act apple
expect_poll "status.act hands the terminal vgshell system apply with its step" \
  "$(core_words core/system "System setup" org.vgs.tui system apply apple-displays)" recorded
expect "a repeated scoped status action reports busy without another callback" busy system_act apple
expect "completion stays pending while the terminal is held" 0 ipc smoke readInstance service acme.system completions
release_runs
expect_run_end "the status.act core/system run ends" core/system
expect_poll "the status action completes once for its requester" 1 ipc smoke readInstance service acme.system completions
system_completion_code() { ipc smoke readInstance service acme.system lastCompletion | py_reply 'import json,sys; result=json.load(sys.stdin); print("pending" if result is None else result["code"])'; }
expect "the completed terminal supplies its exit code" 0 system_completion_code
forget_record
expect "disabling the system fixture is allowed" ok ipc shell setPluginEnabled acme.system false
expect_poll "no plugin holds system once the fixture is disabled" '[]' system_holders
expect "the manager refuses Allow while the fixture is disabled" "refused: action=apple reason=disabled" settings_act acme.system apple
expect "the refused disabled act started no terminal" absent recorded
settings_page_close acme.system
chmod "$system_hidraw_mode" "$system_hidraw"

# No host program named bandwhich, getcap or setcap enters this tree.
mkdir -- "$system_capture_dir"
system_owned_plugins+=("$system_capture_dir")
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.capture/." "$system_capture_dir/"
cp --remove-destination -- "$repo/scripts/smoke/fixtures/system/capture/"* "$system_bin/"
chmod 0755 "$system_bin/bandwhich" "$system_bin/getcap" "$system_bin/setcap"
system_capture_core() { ipc shell lent | py_reply 'import json,sys; s=json.load(sys.stdin)["system"]["steps"]; print("unreported" if s is None else s["bandwhich-capture"]["state"] + " " + s["bandwhich-capture"]["reason"])'; }
system_capture_lent() { ipc smoke readInstance service acme.capture systemState | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin), sort_keys=True))'; }
system_capture_status() { ipc smoke readInstance service acme.capture statusValues | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
system_capture_act() { ipc smoke invokeInstance service acme.capture statusAct "$1"; }
rescan "rescan after adding the capture fixture answers ok"
expect "enabling the capture fixture is allowed" ok ipc shell setPluginEnabled acme.capture true
expect_poll "the capture fixture's service is built" True record_exists acme.capture
expect_poll "capture with no grant reads needed" "needed capture-needed" system_capture_core
expect_poll "capture lends its declared step alone" '{"bandwhich-capture": {"reason": "capture-needed", "state": "needed"}}' system_capture_lent
settings_page_open acme.capture
expect_poll "a needed capture step offers Allow" '[["capture", "Allow", true]]' offered_actions acme.capture
hold_runs
forget_record
expect "the capture fixture's Allow answers ok" ok system_capture_act capture
expect_poll "capture Allow hands the core TUI the closed-table step" \
  "$(core_words core/system "System setup" org.vgs.tui system apply bandwhich-capture)" recorded
: >"$system_calls"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>%q\ncase "$1" in -k|-n) exit 0 ;; esac\n[ "$1" = -- ] && shift\nexec %q -r "$@"\n' \
  "$system_calls" "$(command -v unshare)" | sentinel_stand_over "$system_bin/sudo"
system_capture_command() {
  local status=0
  "${sandbox_env[@]}" "${shell_start_words[@]}" SHELL="$BASH" script -qec "$(printf '%q ' "$repo/bin/vgshell" system "$1" bandwhich-capture)" /dev/null \
    </dev/null >"$sandbox/capture-$1.out" 2>&1 || status=$?
  tr -d '\r' <"$sandbox/capture-$1.out" | tail -n 1
  return "$status"
}
expect "capture apply grants the fixture binary" "ok system=bandwhich-capture state=ready" system_capture_command apply
expect "capture apply ran only the closed-table grant" 1 grep -cxF -- "-- $system_bin/setcap cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin+ep $system_bin/bandwhich" "$system_calls"
sentinel_restore "$system_bin/sudo"
expect "capture apply restored the sudo sentinel" sentinel sentinel_state "$system_bin/sudo"
expect "capture stays needed until the core run ends" "needed capture-needed" system_capture_core
release_runs
expect_run_end "the capture core/system run ends" core/system
expect_poll "capture re-probes ready after its run ends" "ready granted" system_capture_core
expect_poll "capture readiness withdraws Allow" '[["capture", "Allow", false]]' offered_actions acme.capture
forget_record
expect "a ready capture refuses Allow" "refused: action=capture reason=not-offered" system_capture_act capture
expect "a refused capture action starts no terminal" absent recorded
# A package upgrade removes its capabilities. A partial three-cap grant
# still needs Allow when the next scan ends.
printf 'cap_dac_read_search,cap_net_admin,cap_net_raw=ep\n' >"$system_bin/bandwhich.caps"
expect "capture stays ready until a scan ends" "ready granted" system_capture_core
rescan "rescan after a package upgrade answers ok"
expect_poll "capture re-probes a partial grant as needed" "needed capture-needed" system_capture_core
expect_poll "capture publishes Allow after a package upgrade" '{"capture": {"tone": "warning", "text": "needed capture-needed", "action": true}}' system_capture_status
chmod 0775 "$system_bin/bandwhich"
rescan "rescan after making the fixture binary writable answers ok"
expect_poll "an untrusted capture binary reads denied" "denied install-untrusted" system_capture_core
expect_poll "an untrusted capture binary offers no Allow" '[["capture", "Allow", false]]' offered_actions acme.capture
chmod 0755 "$system_bin/bandwhich"
rm -f -- "$system_bin/bandwhich"
rescan "rescan after removing the capture binary answers ok"
expect_poll "capture without bandwhich reads absent" "absent bandwhich-missing" system_capture_core
expect_poll "an absent capture step offers no Allow" '[["capture", "Allow", false]]' offered_actions acme.capture
expect "disabling the capture fixture is allowed" ok ipc shell setPluginEnabled acme.capture false
settings_page_close acme.capture
system_steps_cleanup
smoke_row_abandon=()
