# A user-directory copy of vgs.updates exercises the service, bar widget,
# window and stock bin/check. Its service reads a private package log.
# A fixture TUI, scripts/smoke/fixtures/tui/vgs.updates/tui/finish.sh,
# runs through `openTui` and waits until the row opens its gate.
# A launcher passes the stock checker a private vgshell wrapper:
#
# - `pkg` runs the shipped `vgshell pkg` in an unprivileged mount namespace
#   whose /etc/os-release names the identity this row picks, `arch` or
#   `none`, with a PATH that holds the stand-ins under
#   scripts/smoke/fixtures/updates-bin and the few tools vgshell needs, so
#   bin/vgshell-pkg's own detection and parsers read stub output and no host
#   package manager runs. The timeout case runs a copy of that package
#   check with a shorter System timer outside the watched shell tree;
# - every other verb runs the shipped vgshell with only the stand-in git ahead
#   of the shell's PATH: it answers for this checkout and the plugin copy
#   alone, so `self status` and `plugin outdated` reach no remote.
#
# The stand-in terminal runs the fixture alone: the declared `update`,
# `update-source` and `log` scripts, which would run package managers, it
# replaces with `true` (terminal_stand_in in harness.sh). The pipeline's
# own controls are scripts/test-updates-pipeline.sh.
#
# Read back from the accepted status record: every source's count, one
# probe run per check however often it is read, a failing source named and
# kept, a list past the status ceiling cut with its count kept, a request
# during a check queued once, a TUI run's end starting one check, the
# update scripts kept off the direct TUI list, and only
# the VGS rows where no manager is detected. The control is a bar widget
# that runs the check itself: on two bars it probes twice for one check.
#
# The widget and the window are read back from what they draw: the icon,
# its colour, the spinner and the badge for pending, checking, failed,
# stale and current values, `hideWhenCurrent` hiding the widget only while
# current, the tooltip's lines, the window's rows and a row's packages, the
# argv each button hands the terminal, and Refresh starting one check of
# the service. A held System check leaves its previous count and packages
# visible while the newly finished AUR result draws and only System spins.
# A timed-out System check draws Retry, whose press reruns System alone.
# The window is read as every application window is
# (app_window_rows, scripts/smoke/app-window.sh).
# The mapped growth assertion is also run against a disposable AppWindow
# that measures the expanded row but does not send the placement.
# The pending, checking and failed values come from real
# checks; the stale and current ones are written through the service's own
# status provider, since the service marks a snapshot stale only after
# twice the interval, and a rebuild of the plugin publishes the real ones
# again, with no check of its own. Its control is a copy of the widget's
# judge that hides on a failed check, which the visibility readback reads
# hidden. The reader of a button's argv answers absent with no record and
# partial for a record planted empty or cut before its script; its control
# is a reader of the old shape, which raises on an absent record, and
# expect_poll fails once on its traceback. The controls of smoke_row's
# traceback rule run here too, over rows planted in the sandbox that read
# the status record outside every expect.
#
# The reboot notice: the sandbox's system-step tree holds no CachyOS reboot
# hook, so the reboot-notice step reads absent, the service publishes the
# row hidden and the Reboot notice setting no choice, and the Settings page
# reads the support and access rows alongside the check results. The copy
# holds no autoUpdate capability, so the manager is unknown and its system
# update access reads nothing to set up, offers no action and
# is drawn neither in Needs attention nor under the switch. With the
# hook planted in that tree the step reads needed and the first page visit
# offers VGS only or keeping CachyOS notices. Closing alone offers again on the next visit; either
# choice is remembered across service rebuilds. Ready and denied probes
# offer no panel, independently of that saved answer. The setting keeps
# the notice in place first. A
# choice of the notice in place hands the terminal nothing, its control,
# and VGS only hands it the core's `system apply reboot-notice`, which the
# stand-in terminal replaces with `true`; the service clears the setting
# after each choice. Update all while unanswered opens the offer
# without a run. Keep and dismissal start the update; VGS only starts it
# after the held setup terminal ends. A saved answer starts it directly.
# loads: bin/lib/connectivity.js bin/vgshell bin/vgshell-pkg bin/vgshell-system bin/lib/self.js bin/lib/pkg-file.js bin/lib/judge-files.js shell/Core/PackageManagers.js -- a load past a process the row runs, or a copy
# loads: shell/Hosts/AppWindow.qml shell/Hosts/SummonHost.qml -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py -- the Updates mutation process reads these source locators
set -euo pipefail
updates_dir="$home/.config/vgshell/plugins/vgs.updates"
updates_state="$home/.local/state/vgshell/updates-smoke"
updates_fixtures="$repo/scripts/smoke/fixtures/updates-bin"
if ! command -v unshare >/dev/null 2>&1 || ! unshare -rm true 2>/dev/null; then
  printf 'qml-smoke: status=not-measured missing=unprivileged-mount-namespace\n'
  exit 77
fi
devices_ready updates || return 0
devices_require_system_tree

# Use the world's NetworkManager mock, never the host's connectivity.
updates_nm_state() { "${shell_env[@]}" busctl --system --json=short get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Connectivity | py_reply 'import json,sys; print(json.load(sys.stdin)["data"])'; }
updates_nm_set() { "${shell_env[@]}" busctl --system call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.DBus.Mock UpdateProperties 'sa{sv}' org.freedesktop.NetworkManager 1 Connectivity u "$1" && echo ok; }
updates_nm_original="$(updates_nm_state)"
updates_gate_fd=""
updates_gate_start() {
  mkfifo -- "$updates_state/checkupdates-release"
  exec {updates_gate_fd}<>"$updates_state/checkupdates-release"
}
updates_gate_held() { if [[ -f $updates_state/checkupdates-held ]]; then echo held; else echo waiting; fi; }
updates_gate_release() {
  local status=0
  [[ -n $updates_gate_fd ]] || return 0
  rm -f -- "$updates_state/checkupdates-release" "$updates_state/checkupdates-held" || status=1
  printf 'release\n' >&"$updates_gate_fd" || status=1
  exec {updates_gate_fd}>&- || return
  updates_gate_fd=""
  return "$status"
}
updates_timeout_root="$updates_state/pkg-short-timeout"
updates_timeout_flag="$updates_state/short-timeout"
updates_hiding="$home/.config/vgshell/plugins/vgs.updates-hide-smoke"
updates_shipped_copy="$updates_state/normal-plugin"
updates_control="$home/.config/vgshell/plugins/acme.updates-control"
updates_control_output=SMOKE-UPDATES-CONTROL
updates_output_active=false
updates_state_acquired=false
updates_system_was=""
updates_notice_hook="$devices_system_root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
updates_notice_link="$devices_system_root/etc/pacman.d/hooks/cachyos-reboot-required.hook"
updates_notice_record="$devices_system_root/var/lib/vgshell/system/reboot-notice"
updates_fixture_paths=(
  "$updates_dir" "$updates_hiding" "$updates_control"
  "$updates_notice_hook" "$updates_notice_link" "$updates_notice_record" "$devices_system_root/usr/bin/stat"
  "$devices_system_root/etc/pacman.conf" "$devices_system_root/usr/bin/pacman-conf"
  "$repo/bin/vgshell-tui" "$home/.local/state/vgshell/updates/status.json"
  "$tui_terminal" "$tui_terminal_written" "$tui_terminal.next"
)
updates_restore_widget() {
  [[ ! -d $updates_shipped_copy ]] || {
    rm -rf -- "$updates_hiding"
    mv -T -- "$updates_shipped_copy" "$updates_dir"
  }
}
updates_release_output() {
  [[ $updates_output_active == true ]] || return 0
  create_output_remove "$updates_control_output" || return
  updates_output_active=false
}
updates_abandon() {
  local status=0 enabled reply before="$failures"
  updates_gate_release || status=1
  release_runs || status=1
  if enabled="$(plugin_enabled vgs.updates)"; then
    case "$enabled" in
      True) reply="$(ipc shell setPluginEnabled vgs.updates false)" && [[ $reply == ok ]] || status=1 ;;
      False) ;;
      *) status=1 ;;
    esac
  else
    status=1
  fi
  if [[ ${updates_system_was:-} == False && $(plugin_enabled vgs.system) == True ]]; then
    reply="$(ipc shell setPluginEnabled vgs.system false)" && [[ $reply == ok ]] || status=1
  fi
  updates_release_output || status=1
  device_fixture_restore "$updates_saved" "${updates_fixture_paths[@]}" || status=1
  updates_nm_set "$updates_nm_original" >/dev/null || status=1
  if [[ $updates_state_acquired == true ]]; then
    if rm -rf -- "${updates_state:?}"; then updates_state_acquired=false; else status=1; fi
  fi
  rescan "rescan after removing the updates copies answers ok" || status=1
  expect_poll "the updates control is gone" False plugin_known acme.updates-control || status=1
  (( failures == before )) || status=1
  return "$status"
}
for updates_path in "$updates_state" "$updates_hiding" "$updates_control" "$sandbox/run-hold"; do
  [[ ! -e $updates_path && ! -L $updates_path ]] || {
    fail "updates: fixture path occupied path=$updates_path"; return 1;
  }
done
updates_saved="$(mktemp -d -- "$sandbox/updates-incoming.XXXXXX")"
device_fixture_keep "$updates_saved" "${updates_fixture_paths[@]}"
smoke_row_abandon=(updates_abandon)
mkdir -p -- "${updates_state%/*}"
mkdir -- "$updates_state"
updates_state_acquired=true
rm -rf -- "${updates_dir:?}"
mkdir -- "$updates_dir"
rm -f -- "$updates_notice_hook" "$updates_notice_link" "$updates_notice_record"
expect "the Updates world has full connectivity" ok updates_nm_set 4
cp -R "$repo/shell/plugins/vgs.updates/." "$updates_dir/"
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.updates')

# The stand-in git, alone in its own directory.
mkdir -p "$updates_state/git-bin"
cp -- "$updates_fixtures/git" "$updates_state/git-bin/git"

# One directory per identity: its os-release and the PATH `vgshell pkg` gets.
# `arch` holds the stand-in managers; `none` holds no manager at all.
updates_identity() { # NAME OS_ID STAND_INS...
  local dir="$updates_state/identity-$1" tool
  mkdir -p "$dir/bin"
  printf 'ID=%s\n' "$2" >"$dir/os-release"
  for tool in bash env readlink dirname flock setsid setpriv timeout mkdir cat sleep seq python3; do ln -sf -- "$(command -v "$tool")" "$dir/bin/$tool"; done
  ln -sf -- "$node_bin" "$dir/bin/node"
  shift 2
  # loads: scripts/smoke/fixtures/updates-bin/* -- each tool its caller names
  for tool; do cp -- "$updates_fixtures/$tool" "$dir/bin/$tool"; done
}
updates_identity arch arch pacman checkupdates paru flatpak mise
updates_identity none opensuse-tumbleweed
use_identity() { printf '%s\n' "$1" >"$updates_state/identity"; }
use_identity arch

# The vgshell wrapper the private check launcher names. NormalizeCheck.js finds
# the loader, file judge and group owner beside the vgshell it is given.
updates_vgshell="$updates_state/vgshell-bin/vgshell"
mkdir -p "$updates_state/vgshell-bin/lib" "$updates_state/shell/Commons"
cp -- "$repo/shell/Commons/PageReference.js" "$updates_state/shell/Commons/"
ln -sf -- "$repo/bin/lib/qml-library.js" "$updates_state/vgshell-bin/lib/qml-library.js"
ln -sf -- "$repo/bin/lib/judge-files.js" "$updates_state/vgshell-bin/lib/judge-files.js"
ln -sf -- "$repo/bin/lib/owned-group.py" "$updates_state/vgshell-bin/lib/owned-group.py"
cat >"$updates_vgshell" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ \${1:-} == pkg ]]; then
  identity="$updates_state/identity-\$(<"$updates_state/identity")"
  if [[ \${2:-} == check && -f "$updates_timeout_flag" ]]; then
    shift # The package CLI still needs its check verb.
    set -- node "$updates_timeout_root/bin/vgshell-pkg" "\$@"
  else
    set -- "$repo/bin/vgshell" "\$@"
  fi
  exec unshare -rm "\$identity/bin/bash" -c 'mount --bind "\$1/os-release" /etc/os-release && export PATH="\$1/bin" && shift && exec "\$@"' \\
    bash "\$identity" "\$@"
fi
exec env PATH="$updates_state/git-bin:\$PATH" UPDATES_SMOKE_CHECKOUTS="$repo:$updates_dir" "$repo/bin/vgshell" "\$@"
EOF
chmod 755 "$updates_vgshell"

# The service resolves bin/check beside its own copied module. Keep the
# stock checker in the same directory so its library resolution stays real.
updates_check="$updates_dir/bin/check"
[[ -f $updates_check && ! -L $updates_check && -x $updates_check ]] || {
  fail "updates: the copied check command is not an executable file"; return 1;
}
mv -T -- "$updates_check" "$updates_check.stock" || return
{
  printf '#!/usr/bin/env bash\nset -euo pipefail\n'
  # The per-widget control already passes the fixture path.
  printf '[[ ${1:-} == --vgshell && ( ${2:-} == %q || ${2:-} == %q || ${2:-} == %q ) ]] || { echo "updates-check: refused: unexpected vgshell argument" >&2; exit 2; }\n' \
    "$repo/shell/../bin/vgshell" "$updates_vgshell" "$sandbox/tree-updates-no-post-map-fit/shell/../bin/vgshell"
  printf '%s\n' 'stock="$(readlink -f -- "${BASH_SOURCE[0]}")".stock' 'shift 2'
  printf 'exec "$stock" --vgshell %q "$@"\n' "$updates_vgshell"
} >"$updates_check" || return
chmod 755 "$updates_check" || return

# This row tests refresh with no completed package-log transactions. Use a
# fixture log so the restart judge never reads the host's update history.
updates_package_log="$updates_state/pacman.log"
: >"$updates_package_log" || return
python3 -B "$source_repo/scripts/smoke/mutate.py" --updates-control package-log "$sandbox" || return
python3 - "$updates_dir" <<'PY'
import json, pathlib, sys
plugin = pathlib.Path(sys.argv[1])
manifest = plugin / "manifest.json"
doc = json.loads(manifest.read_text())
# This installed copy drives the attended path. Only bundled services
# may hold the capability that starts the saved daily operation.
doc["capabilities"].remove("autoUpdate")
del doc["capabilityKinds"]["autoUpdate"]
assert "finish" not in doc["tui"], doc["tui"]
doc["tui"]["finish"] = {"script": "tui/finish.sh", "title": "Updates smoke", "size": "default", "presentation": "plain", "entry": {"label": "Updates smoke", "icon": "terminal", "group": "Smoke"}}
manifest.write_text(json.dumps(doc))
assert sorted(doc["tui"]) == ["finish", "log", "prepared", "update", "update-source"], sorted(doc["tui"])
PY
mkdir -p "$updates_dir/tui"
cp -- "$repo/scripts/smoke/fixtures/tui/vgs.updates/tui/finish.sh" "$updates_dir/tui/finish.sh"
chmod 755 "$updates_dir/tui/finish.sh"

# The stand-in terminal with no window; the widget's rows below write it
# again with its window.
rm -f -- "$tui_terminal.next" "$tui_terminal_written"
terminal_stand_in windowless

# The accepted status record, as every instance reads it.
updates_values() { ipc vgs.updates invoke status ''; }
updates_field() { updates_values | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get(sys.argv[1])))' "$1"; }
updates_sources() { updates_values | py_reply 'import json,sys; print(json.dumps([[s["source"], s["count"], s["error"]] for s in json.load(sys.stdin).get("sources", [])]))'; }
updates_source_names() { updates_values | py_reply 'import json,sys; print(json.dumps([s["source"] for s in json.load(sys.stdin).get("sources", [])]))'; }
updates_failure_status() { updates_values | py_reply 'import json,sys
v=json.load(sys.stdin)
failed=[s["source"] for s in v.get("sources", []) if s.get("error")]
print(json.dumps([v.get("checkState", {}).get("tone"), failed]))'; }
# Whether the failing system row stays listed, with no count, beside AUR's.
updates_keeps_failed_row() { updates_sources | py_reply 'import json,sys; r=json.load(sys.stdin); print(any(s[0] == "pacman" and s[1] is None and s[2] for s in r) and ["aur", 1, None] in r)'; }
# SOURCE's [count, listed packages, more] in the accepted record.
updates_listed() { updates_values | py_reply 'import json,sys; r=[s for s in json.load(sys.stdin).get("sources", []) if s["source"]==sys.argv[1]]; print(json.dumps([r[0]["count"], len(r[0]["packages"]), r[0]["more"]] if r else None))' "$1"; }
# SOURCE's [count, packages] in status.json on disk.
updates_cached() { python3 -c 'import json,sys
try:
    with open(sys.argv[1]) as f:
        rows=json.load(f)["sources"]
    row=next((s for s in rows if s["source"] == sys.argv[2]), None)
    print(json.dumps([row["count"], len(row["packages"])] if row is not None else None))
except FileNotFoundError:
    print("missing")
except (OSError, ValueError, KeyError, TypeError):
    print("unreadable")' "$home/.local/state/vgshell/updates/status.json" "$1"; }
updates_idle() { updates_values | py_reply 'import json,sys; print("checking" if json.load(sys.stdin).get("checking") else "idle")'; }
updates_status_rows() { settings_rows | py_reply 'import json,sys; rows=[p for p in json.load(sys.stdin) if p["id"]=="vgs.updates"][0]["status"]; print(json.dumps([[r["key"], r["report"]] for r in rows]))'; }
updates_access_rows() { ipc smoke setupRows window vgs.settings | py_reply 'import json,sys; print(json.dumps([[r["key"], r.get("kind", "")] for r in json.load(sys.stdin) if r["key"] in ("autoAccess", "accessState")]))'; }
updates_widget_section() { ipc shell listShellConfig | py_reply 'import json,sys; l=json.load(sys.stdin)["bar"]["layout"]; print(([s for s in ("left","center","right") if any(e["id"]=="vgs.updates" for e in l.get(s,[]))] + ["none"])[0])'; }
updates_tui_running() { lent tui.runs | py_reply 'import json,sys; r=(json.load(sys.stdin) or {}).get("vgs.updates/finish"); print(json.dumps(r is not None and r.get("running") is not None))'; }
# Runs of one stand-in, from the log every stand-in appends to.
runs_of() { python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); print(0 if not p.exists() else sum(1 for l in p.read_text().splitlines() if l.split(" ")[0] == sys.argv[2]))' "$updates_state/calls.log" "$1"; }
package_queries() { echo "$(runs_of checkupdates) $(runs_of paru) $(runs_of flatpak) $(runs_of mise)"; }
checks() { runs_of checkupdates; }
# STEADY once the service is idle with WANT checks, else the current state.
checks_settle_at() { # WANT
  local got state
  state="$(updates_idle)" || return
  got="$(checks)"
  if [[ $state != idle ]]; then echo "$got ($state)"; return; fi
  if [[ $got != "$1" ]]; then echo "$got"; return; fi
  echo STEADY
}

# First check: no snapshot exists, so the service checks at start.
rm -rf -- "$home/.local/state/vgshell/updates"
rescan "rescan after adding the updates copy answers ok"
expect_poll "the updates copy is discovered" True plugin_known vgs.updates
# The first check runs `vgshell theme outdated`, which holds the theme lock
# shared, so it starts once the scan's theme follow has ended.
expect_poll "the scan's theme follow ends before the first check" idle theme_idle
expect "enabling the updates service is allowed" ok ipc shell setPluginEnabled vgs.updates true
expect_poll "the updates service is built" True record_exists vgs.updates
updates_tui_rows() { ipc shell listTuis | py_reply 'import json,sys; print(json.dumps(sorted([r["key"], r["group"]] for r in json.load(sys.stdin) if r["plugin"] == "vgs.updates")))'; }
expect "update scripts stay private to the service gate" '[["vgs.updates/finish", "Smoke"]]' updates_tui_rows
expect_poll "the first check publishes every source vgshell reports" \
  '[["pacman", 2, null], ["aur", 1, null], ["flatpak", 1, null], ["mise", 1, null], ["vgs", 1, null], ["plugins", 1, null], ["themes", 0, null]]' updates_sources
expect "pending sums every source" 7 updates_field pending
expect "the first check ran each package query once" "1 1 1 1" package_queries
expect_poll "the first check finishes publishing its snapshot" idle updates_idle
expect "status.json holds the same system rows" '[2, 2]' updates_cached pacman

# Reads are not checks.
for _ in 1 2 3; do updates_values >/dev/null; done
expect_poll "three reads start no check" STEADY checks_settle_at 1
updates_system_was="$(plugin_enabled vgs.system)" || { fail "System Settings enablement is unreadable"; return 1; }
if [[ $updates_system_was == False ]]; then
  expect "System Settings enables for Packages" ok ipc shell setPluginEnabled vgs.system true
  expect_poll "System Settings is enabled for Packages" True plugin_enabled vgs.system
fi
expect "the Settings window opens for the updates rows" ok ipc shell summon window vgs.settings '{}'
expect_poll "the Settings window is open for the updates rows" open settings_open
expect "the Settings window opens the updates page" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.updates
expect_poll "the reboot notice is hidden while its step reads absent" '{"hidden": true}' updates_field rebootNotice
expect_poll "the Settings page reads support, access and check results" '[["autoSupport", "reported"], ["autoAccess", "reported"], ["pending", "reported"], ["lastCheck", "reported"], ["checkState", "reported"]]' updates_status_rows
expect "the system update access has nothing to set up" '{"tone": "ok", "text": "Nothing to set up"}' updates_field autoAccess
expect "the switch has no access reading" '{"hidden": true}' updates_field accessState
expect_poll "the Settings page started no check" STEADY checks_settle_at 1
expect "the reboot notice offers no choice while its step reads absent" '[]' updates_field rebootNotices

# Keep Updates open for the offer on page visits. The editor lives in Packages.
expect_poll "Updates draws the bar switch" '{"type":"boolean","value":false,"checked":false,"enabled":true}' ipc smoke invokeInstance window vgs.settings fieldBoolean '{"id":"vgs.updates","key":"hideWhenCurrent"}'
expect "Updates leaves Auto update to Packages" absent ipc smoke invokeInstance window vgs.settings fieldBoolean '{"id":"vgs.updates","key":"autoUpdate"}'
expect "System Settings opens Packages" ok ipc shell summon window vgs.system '{"pane":"vgs.packages"}'
expect_poll "Packages mounts" '["vgs.packages"]' window_panes
expect_poll "Packages draws Auto update" '{"type":"boolean","value":false,"checked":false,"enabled":true}' ipc smoke invokeInstance window vgs.system fieldBoolean '{"id":"vgs.updates","key":"autoUpdate"}'
expect "Packages leaves the bar switch to Updates" absent ipc smoke invokeInstance window vgs.system fieldBoolean '{"id":"vgs.updates","key":"hideWhenCurrent"}'

# The Reboot notice setting as the Settings page writes it, and as the
# plugin's row of the user file holds it: null while the row holds none.
updates_reboot_choose() { ipc smoke invokeInstance window vgs.settings applySetting "{\"id\":\"vgs.updates\",\"key\":\"rebootNotice\",\"value\":\"$1\"}"; }
updates_reboot_field() { ipc smoke invokeInstance window vgs.system fieldChoice '{"id":"vgs.updates","key":"rebootNotice"}' | py_reply 'import json,sys
t=sys.stdin.read(); f=json.loads(t) if t.startswith("{") else None
print(json.dumps([f["shown"], [row["label"] for row in f["model"]]]) if f else t.strip())'; }
updates_reboot_held() { python3 -c 'import json,sys; print(json.dumps(next((r.get("rebootNotice") for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"] == "vgs.updates"), None)))' "$home/.config/vgshell/shell.json"; }
updates_reboot_action() { updates_field rebootNotice | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v.get("action") if isinstance(v,dict) else None))'; }
updates_offer() { ipc smoke readInstance panel vgs.updates problem; }
updates_answered() { python3 -c 'import json,sys; print(json.dumps(next((r.get("rebootNoticeAnswered") for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"] == "vgs.updates"), None)))' "$home/.config/vgshell/shell.json"; }
# The script's file name and arguments after the presenter's last --.
# Absent and partial records remain pollable states.
launched() { recorded | py_reply 'import json,os,sys
w=json.load(sys.stdin)
a=w[len(w) - w[::-1].index("--"):] if "--" in w else []
if not a: print("partial"); sys.exit()
print(json.dumps([os.path.basename(a[0])] + a[1:]))'; }
updates_all_running() { lent tui.runs | py_reply 'import json,sys; r=(json.load(sys.stdin) or {}).get("vgs.updates/update"); print(json.dumps(r is not None and r.get("running") is not None))'; }
updates_visit() {
  expect "leaving Updates answers ok" ok ipc smoke invokeInstance window vgs.settings back ''
  expect "opening Updates answers ok" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.updates
}
updates_reboot_selection() { ipc smoke invokeInstance window vgs.system fieldChoice '{"id":"vgs.updates","key":"rebootNotice"}' | py_reply 'import json,sys
t=sys.stdin.read(); f=json.loads(t) if t.startswith("{") else None
i=f.get("index",-1) if f else -1; rows=f.get("model",[]) if f else []
print(json.dumps([i, rows[i]["value"]]) if 0 <= i < len(rows) else "absent")'; }
updates_reboot_config() { # REQUEST: a configuration write, never a page press
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json,sys
doc=json.load(open(sys.argv[1]))
row=next(r for r in doc["plugins"] if r["id"] == "vgs.updates")
row["rebootNotice"]=sys.argv[2]
print(json.dumps(doc))
PY
  expect "the reboot request config is read" ok ipc shell reloadConfig
}
updates_reboot_cleanup_cases() {
  # PluginLogic.settingChoices represents the first probed choice by "" while unset.
  forget_record
  expect "the Updates service disables for the saved-choice test" ok ipc shell setPluginEnabled vgs.updates false
  updates_reboot_config vgsOnly
  expect "the stopped service has a preexisting request" '"vgsOnly"' updates_reboot_held
  expect "the Updates service enables with the saved choice" ok ipc shell setPluginEnabled vgs.updates true
  expect_poll "the rebuilt service publishes the hook state" '"vgsOnly"' updates_reboot_action
  expect_poll "a preexisting request is cleared without running it" null updates_reboot_held
  expect_poll "a preexisting request leaves the field on the probed choice" '[0, ""]' updates_reboot_selection
  expect "a preexisting request starts no system step" absent recorded
  # Keep the direct-edit case independent when the preexisting case is red.
  expect "the page can reset the request to the notice in place" ok updates_reboot_choose both
  expect_poll "the independent direct-edit case starts with no request" null updates_reboot_held
  updates_reboot_config vgsOnly
  expect_poll "a direct config request is cleared without running it" null updates_reboot_held
  expect_poll "a direct config request leaves the field on the probed choice" '[0, ""]' updates_reboot_selection
  expect "a direct config request starts no system step" absent recorded
}
expect "Packages draws no Reboot notice field while its step reads absent" absent updates_reboot_field
expect "an absent hook offers no panel" absent updates_offer
mkdir -p -- "${updates_notice_hook%/*}"
devices_system_stat
printf '%s\n' '[options]' >"$devices_system_root/etc/pacman.conf"
cat >"$devices_system_root/usr/bin/pacman-conf" <<'PACMAN'
#!/bin/sh
case "$3" in
  RootDir) echo / ;;
  HookDir) echo /etc/pacman.d/hooks/ ;;
  *) exit 1 ;;
esac
PACMAN
chmod +x "$devices_system_root/usr/bin/pacman-conf"
printf '[Trigger]\nOperation = Upgrade\nType = Package\nTarget = linux\n\n[Action]\nWhen = PostTransaction\nExec = /usr/bin/true\n' >"$updates_notice_hook"
rescan "the planted CachyOS hook is probed"
expect_poll "the reboot notice offers the notice in place first" \
  '[{"label": "CachyOS and VGS", "value": "both"}, {"label": "VGS only (recommended)", "value": "vgsOnly"}]' updates_field rebootNotices
expect_poll "the needed hook offers the choice on the Updates page" '""' updates_offer
expect "closing without a choice hides the panel" ok ipc shell hide panel vgs.updates
expect_poll "the dismissed panel is gone" absent updates_offer
updates_visit
expect_poll "the unanswered offer returns on the next page visit" '""' updates_offer
forget_record
click_in vgs:panel panel vgs.updates Button 'Keep CachyOS notices' || fail "the Keep choice was not pressed"
expect_poll "Keep CachyOS notices is stored" true updates_answered
expect_poll "Keep closes the offer" absent updates_offer
expect "Keep starts no system step" absent recorded
updates_visit
expect "Keep suppresses the next visit's offer" absent updates_offer
updates_reboot_cleanup_cases
updates_visit
expect "the saved Keep survives the service rebuild" absent updates_offer
expect "resetting the fixture's answer is allowed" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
expect_poll "the unanswered hook offers the choice again" '""' updates_offer
click_in vgs:panel panel vgs.updates Button 'Use VGS only (recommended)' || fail "the VGS only offer was not pressed"
expect_poll "the offer starts the unchanged reboot-notice system step" \
  "$(core_words core/system "System setup" org.vgs.tui system apply reboot-notice)" recorded
expect_poll "accepting closes the offer" absent updates_offer
forget_record
expect_poll "the Packages Reboot notice field reads the notice in place over both choices" \
  '["CachyOS and VGS", ["CachyOS and VGS", "VGS only (recommended)"]]' updates_reboot_field
forget_record
# The page has drawn its fields here, so a missing row is not a late one.
expect "the Settings page draws no access row" '[]' updates_access_rows
expect "the Settings page writes the notice in place" ok updates_reboot_choose both
expect_poll "the service clears a choice of the notice in place" null updates_reboot_held
expect "a choice of the notice in place hands the terminal nothing" absent recorded
expect "the Reboot notice field takes VGS only" chosen ipc smoke invokeInstance window vgs.system chooseField '{"id":"vgs.updates","key":"rebootNotice","index":1}'
expect_poll "VGS only hands the terminal vgshell system apply with its step" \
  "$(core_words core/system "System setup" org.vgs.tui system apply reboot-notice)" recorded
expect_poll "the service clears the VGS only choice" null updates_reboot_held
forget_record

# The Settings visit is not a prerequisite for the run-time choice.
expect_run_end "the Settings setup ends before the run-time offer" core/system
expect "System Settings closes after the Reboot notice choices" ok ipc shell hide window vgs.system
expect_poll "Packages unmounts" '[]' window_panes
if [[ $updates_system_was == False ]]; then
  expect "System Settings returns to off" ok ipc shell setPluginEnabled vgs.system false
  expect_poll "System Settings is off after Packages" False plugin_enabled vgs.system
fi
expect "Updates leaves Settings before the run-time offer" ok ipc smoke invokeInstance window vgs.settings back ''
for answer in both vgsOnly dismiss; do
  expect "the run-time offer starts unanswered for $answer" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
  expect "the Updates window opens for $answer" ok ipc shell summon window vgs.updates '{}'
  expect_poll "the open-time check ends before the $answer offer" idle updates_idle
  forget_record
  expect "Update all asks the $answer choice" ok ipc smoke invokeInstance window vgs.updates run all
  expect_poll "the unanswered run opens the $answer panel" '""' updates_offer
  expect "the unanswered $answer offer starts no terminal" absent recorded
  hold_runs
  if [[ $answer == dismiss ]]; then
    expect "closing the run-time offer is allowed" ok ipc shell hide panel vgs.updates
    expect "dismissal saves no answer" false updates_answered
  else
    label="Keep CachyOS notices"
    [[ $answer != vgsOnly ]] || label="Use VGS only (recommended)"
    click_in vgs:panel panel vgs.updates Button "$label" || fail "the $answer choice was not pressed"
    expect_poll "the $answer choice is saved" true updates_answered
  fi
  if [[ $answer == vgsOnly ]]; then
    expect_poll "VGS only opens the setup terminal first" \
      "$(core_words core/system "System setup" org.vgs.tui system apply reboot-notice)" recorded
    expect "the held setup starts no update terminal" false updates_all_running
    release_runs
    expect_poll "the setup's end starts Update all" '["update.sh"]' launched
  else
    expect_poll "$answer starts Update all" '["update.sh"]' launched
    release_runs
  fi
  expect_run_end "the $answer update ends" vgs.updates/update
  expect_poll "the service is idle after $answer" idle updates_idle
done
expect "the direct run fixture has a saved answer" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":true}'
expect "the answered Updates window opens" ok ipc shell summon window vgs.updates '{}'
expect_poll "the answered window's check ends" idle updates_idle
forget_record
expect "answered Update all starts directly" ok ipc smoke invokeInstance window vgs.updates run all
expect_poll "answered Update all launches the update" '["update.sh"]' launched
expect "the answered run opens no offer" absent updates_offer
expect_run_end "the answered update ends" vgs.updates/update
expect_poll "the service is idle after the answered run" idle updates_idle
updates_reboot_checks="$(checks)"
forget_record

# The shared stat fixture reads the sandbox's own records as root-owned.
devices_system_stat
expect "Updates leaves the page before testing other probe states" ok ipc smoke invokeInstance window vgs.settings back ''
expect "the other probe states use an unanswered fixture" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
mkdir -p -- "${updates_notice_link%/*}" "${updates_notice_record%/*}"
ln -s -- /dev/null "$updates_notice_link"
printf 'uid=%s\nlink=1\n' "$(id -u)" >"$updates_notice_record"
rescan "the recorded disabled hook is probed"
expect_poll "the recorded hook reads VGS only" '"both"' updates_reboot_action
expect "Updates opens with a ready probe" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.updates
expect "a ready hook offers no panel" absent updates_offer
expect "Updates leaves the ready probe" ok ipc smoke invokeInstance window vgs.settings back ''
rm -f -- "$updates_notice_link" "$updates_notice_record"
printf 'foreign hook\n' >"$updates_notice_link"
rescan "the foreign hook is probed"
expect_poll "the foreign hook hides the choice" '[]' updates_field rebootNotices
expect "Updates opens with a denied probe" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.updates
expect "a denied hook offers no panel" absent updates_offer
rm -f -- "$updates_notice_link"
rm -f -- "${updates_notice_hook:?}"
rescan "the planted CachyOS hook is gone"
expect_poll "the reboot notice offers no choice once the hook is gone" '[]' updates_field rebootNotices
expect_poll "the remaining reboot notice rows started no check" STEADY checks_settle_at "$updates_reboot_checks"
expect "the Settings window closes" ok ipc shell hide window vgs.settings

# Open and manual requests join the active check without redundant work.
updates_gate_start
before="$(checks)"
expect "an on-demand check starts" started ipc vgs.updates invoke check ''
expect_poll "System reaches the release gate" held updates_gate_held
expect "a request during the check joins it" queued ipc vgs.updates invoke check ''
expect "a third request during the check also joins it" queued ipc vgs.updates invoke check ''
updates_gate_release
expect_poll "the joined requests run only one check" "$((before + 1))" checks
expect_poll "no redundant check follows" STEADY checks_settle_at "$((before + 1))"
expect_poll "the service is idle after the joined check" idle updates_idle

# A failing source is named and kept beside the others.
touch "$updates_state/fail-checkupdates"
expect "a check with a failing system source starts" started ipc vgs.updates invoke check ''
expect_poll "the check state marks the failing source by typed source key" '["warning", ["pacman"]]' updates_failure_status
expect "the failing source stays listed with no count" True updates_keeps_failed_row
expect_poll "the check with a failing source ends" idle updates_idle
rm -f -- "$updates_state/fail-checkupdates"

# A list past the status ceiling: the record lists the first packages and
# counts the rest; status.json keeps every one.
touch "$updates_state/many-checkupdates"
expect "a check with 1400 system updates starts" started ipc vgs.updates invoke check ''
expect_poll "the record lists the first packages and counts the rest" '[1400, 12, 1388]' updates_listed pacman
expect "pending keeps the full count" 1405 updates_field pending
expect_poll "the uncapped snapshot is committed" idle updates_idle
expect "status.json keeps every package" '[1400, 1400]' updates_cached pacman
rm -f -- "$updates_state/many-checkupdates"

# A TUI run's end starts one check; a running TUI starts none.
expect_poll "the TUI startup probe has answered" false lent tui.probing
if [[ "$(lent tui.launcher)" == '"missing"' ]]; then
  expect "a request on a host without a terminal refreshes the launcher" "refused: tui=vgs.updates/finish reason=launcher-missing" ipc shell openTui vgs.updates/finish
fi
expect_poll "the launcher state is present" '"present"' lent tui.launcher
expect_poll "the launcher refresh is idle" false lent tui.probing
rm -f -- "$updates_state/tui-gate"
before="$(checks)"
expect "opening the updates TUI answers ok" ok ipc shell openTui vgs.updates/finish
expect_poll "the updates TUI is running" true updates_tui_running
expect_poll "a running TUI starts no check" STEADY checks_settle_at "$before"
touch "$updates_state/tui-gate"
expect_run_end "the updates TUI's run ends" vgs.updates/finish
expect_poll "the TUI's end starts a check" "$((before + 1))" checks
expect_poll "the TUI's end starts exactly one check" STEADY checks_settle_at "$((before + 1))"
expect_poll "the service is idle after the TUI check" idle updates_idle

# ---- The bar widget and the window ------------------------------------------
# Enabling the plugin placed its widget in its default section. The
# stand-in terminal runs each TUI a button opens as `true`, which exits at
# once; its end starts one check of
# the service, so every button waits for its run to end and the service to
# go idle before the next.
terminal_stand_in
terminal_ready "updates widget"
widget_key="$(bar_key)"
expect "the updates widget is placed in its default section" right updates_widget_section
expect_poll "the updates widget is built on the bar" '"vgs.updates"' ipc smoke readInstance "$widget_key" vgs.updates moduleName
# The widget as it judges itself: [state, icon, tone, badge, badge tone].
widget_view() { ipc smoke readInstance "$widget_key" vgs.updates view | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v["state"], v["icon"], v["tone"], v["badge"], v["badgeTone"]]))'; }
# The widget as drawn: [the icon it shows, or `spinner`, the tone its
# colour is, the count its corner badge shows, or ""]. A colour is read as the theme
# writes it and matched against the three the widget draws with.
widget_drawn() {
  local colours accent warning calm icon spinning badge
  colours="$(ipc smoke itemColours "$widget_key" vgs.updates BarItem Icon)" && accent="$(ipc smoke themeValue color.accent)" \
    && warning="$(ipc smoke themeValue color.warning)" && calm="$(ipc smoke themeValue bar.foreground)" \
    && icon="$(ipc smoke readDescendant "$widget_key" vgs.updates Icon name)" && spinning="$(ipc smoke readDescendant "$widget_key" vgs.updates Spinner visible)" \
    && badge="$(ipc smoke readDescendant "$widget_key" vgs.updates BarItem count)" || return
  python3 -c '
import json, sys
colours, accent, warning, calm, icon, spinning, badge = (json.loads(a) for a in sys.argv[1:])
portable = lambda c: "#" + c[3:] + c[1:3]
tones = {portable(accent): "accent", portable(warning): "warning", portable(calm): "calm"}
drawn = [c for button in colours for c in button]
if spinning:
    print(json.dumps(["spinner", None if not drawn else drawn, badge]))
else:
    print(json.dumps([icon, tones.get(drawn[0], drawn[0]) if len(drawn) == 1 else drawn, badge]))' \
    "$colours" "$accent" "$warning" "$calm" "$icon" "$spinning" "$badge"
}
widget_visible() { ipc smoke readInstance "$widget_key" vgs.updates visible; }
# The count rows and the trailing check time in the tooltip.
widget_tip_values() { ipc smoke readDescendant "$widget_key" vgs.updates Tooltip details | py_reply 'import json,sys
d=json.load(sys.stdin)
print(json.dumps([row.get("value") for row in d[:-1] if isinstance(row, dict)]))'; }
widget_tip_failed_indexes() { ipc smoke readDescendant "$widget_key" vgs.updates Tooltip details | py_reply 'import json,sys
d=json.load(sys.stdin)
print(json.dumps([i for i, row in enumerate(d[:-1]) if isinstance(row, dict) and not isinstance(row.get("value"), (int, float))]))'; }
widget_tip_last() { ipc smoke readDescendant "$widget_key" vgs.updates Tooltip details | py_reply 'import json,sys
details=json.load(sys.stdin)
last=details[-1] if details else None
checked=last.get("secondary") if isinstance(last, dict) else None
print(isinstance(checked, str) and checked.startswith("Checked ") and bool(checked.removeprefix("Checked ")))'; }
updates_focused() { ipc smoke focused window vgs.updates | py_reply 'import json,sys; t=sys.stdin.read().strip(); print(t if not t.startswith("[") else json.dumps([json.loads(t)[2], json.loads(t)[3], json.loads(t)[4]]))'; }
# hideWhenCurrent in the plugin's row of the user file, written whole and
# moved into place.
widget_hide_when_current() { # true|false
  python3 -c '
import json, os, sys
path, want = sys.argv[1], sys.argv[2] == "true"
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.updates"), None)
if row is None:
    row = {"id": "vgs.updates"}
    rows.append(row)
row["hideWhenCurrent"] = want
open(path + ".next", "w").write(json.dumps(doc))
os.replace(path + ".next", path)' "$home/.config/vgshell/shell.json" "$1"
}
widget_setting() { ipc smoke readInstance "$widget_key" vgs.updates settings | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("hideWhenCurrent")))'; }
updates_rows() { ipc smoke readInstance window vgs.updates rows | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(json.dumps([[r["source"], r["updatable"], len(r["lines"]), bool(r["more"])] for r in rows]))'; }
updates_package_lines() { # SOURCE_LABEL [all-control]
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
rows=json.load(sys.stdin)
sources=[i for i,r in enumerate(rows) if r["type"] == "Disclosure" and r.get("text") == sys.argv[1]]
if len(sources) != 1:
    print("unread: source=%s matches=%d" % (sys.argv[1], len(sources))); sys.exit()
def inside(j):
    while j != -1:
        if j == sources[0]: return True
        j=rows[j]["parent"]
    return False
# More than one source can be expanded.
# Count displayed code lines inside the selected source, not the window.
print(sum(1 for i,r in enumerate(rows) if r["displayedOwner"] and r.get("role") == "itemCode" and r["visible"] and r["box"][2] > 0 and r["box"][3] > 0 and (sys.argv[2] == "all-control" or inside(i))))' "$1" "${2:-}"
}
updates_open() { [[ $(ipc smoke readInstance window vgs.updates rows) != absent ]] && echo open || echo closed; }
# Open the window with a click on the widget, unless it is open: the
# click toggles it.
open_updates() {
  [[ $(updates_open) == open ]] && return 0
  click_centre "$widget_key" vgs.updates || fail "the click on the updates widget failed"
  expect_poll "the widget's click opens the Updates window" open updates_open
  expect_poll "the open-time update check ends" idle updates_idle
}
# A fresh Updates window, summoned over IPC, with the keyboard: an open
# one keeps the focus item its last key left, so it is hidden first.
fresh_updates() { # LABEL
  expect "the Updates window is closed before $1" ok ipc shell hide window vgs.updates
  expect_poll "no Updates window is left before $1" 0 window_count Updates
  expect "the Updates window opens for $1" ok ipc shell summon window vgs.updates '{}'
  updates_keyboard "$1"
}
updates_keyboard() { # LABEL
  expect_poll "the Updates window is focused for $1" "[\"$shell_class\", \"Updates\"]" active_window
  expect_poll "the shell reads the Updates window holding the keyboard for $1" true window_keyboard vgs.updates
  expect_poll "the open-time check ends before the next keyboard action" idle updates_idle
}
# Click the window's control of TYPE, Button unless given, reading TEXT,
# read the argv it launched, WANT, and wait for its run of KEY, and the
# check its end starts, to end.
press_and_launch() { # TEXT KEY WANT [TYPE]
  local before
  open_updates
  forget_record
  before="$(checks)"
  click_in window:Updates window vgs.updates "${4:-Button}" "$1" || fail "the click on the window's $1 failed"
  expect_poll "the window's $1 opens its TUI with its argv" "$3" launched
  if [[ $2 == vgs.updates/log ]]; then
    expect "Open last log keeps the Updates window open" open updates_open
  else
    expect_poll "the window's $1 closes the originating Updates window" closed updates_open
  fi
  expect_run_end "the window's $1 run ends" "$2"
  expect_poll "the $1 run's end starts one check" "$((before + 1))" checks
  expect_poll "the service is idle after the $1 run" idle updates_idle
}

# Controls for launched and for the pollers' traceback rule. Until the
# terminal stand-in writes its record the reader answers absent, and a
# record cut before the script, or an empty one, answers partial, so a
# poll that starts before the record is written retries on a state word.
# A reader of the old shape parses `absent` as JSON and raises; the poll
# over it runs in a subshell whose failure count is its answer, its lines
# kept aside, so the traceback lands there and not in the smoke's log.
forget_record
expect "with no record the launch reader answers absent" absent launched
printf '%s\n' "--app-id=vgs-tui" "--title=VGS · Updates" >"$tui_record"
expect "a record cut before its script reads partial" partial launched
printf '%s\n' "--app-id=vgs-tui" "--title=VGS · Updates" -- >"$tui_record"
expect "a record that ends at its separator reads partial" partial launched
: >"$tui_record"
expect "an empty record reads partial" partial launched
forget_record
old_launched() { python3 -c 'import json,os,sys; w=json.loads(sys.argv[1]); a=w[len(w) - 1 - w[::-1].index("--") + 1:]; print(json.dumps([os.path.basename(a[0])] + a[1:]))' "$(recorded)"; }
old_reader_poll() { (failures=0 behaviour_failures=0; expect_poll "the old launch reader" '["update.sh"]' old_launched >"$sandbox/reader-traceback-control.log"; echo "$failures"); }
expect "control: a poll whose reader raises on an absent record fails once" 1 old_reader_poll
expect "control: the failed poll names the reader's traceback" 1 grep -c -F -- "the old launch reader: the reader raised a Python traceback" "$sandbox/reader-traceback-control.log"
expect "control: the failed poll prints the traceback under its row" 1 grep -c -x -F -- "        Traceback (most recent call last):" "$sandbox/reader-traceback-control.log"

# Controls for smoke_row's traceback rule (harness.sh), over rows planted
# in the sandbox: a reader of a planted reply run outside every expect that raises
# fails its row once, naming it; the same reader answering a state word
# fails nothing; a row that sends its own output elsewhere hides the end
# marker, and the bound fails it. Each runs in a subshell whose failure
# count is its answer and whose lines go to their own file, so the
# planted traceback never reaches this row's output.
# These private detector cases leave the product unchanged. The real
# transaction and its successor run in the living world in leak-check;
# this fixture isolates traceback/ERR/abandon attribution from that owner.
updates_detector_release() {
  display_record_call row-release "${leak_starts[-1]}" >/dev/null
  unset 'leak_starts[-1]'
}
row_plants="$sandbox/row-plants"
mkdir -p -- "$row_plants"
cat >"$row_plants/updates-traceback-plant.sh" <<'SH'
printf '{}\n' | py_reply 'import json,sys; print(json.load(sys.stdin)["no-such-field"])' || true
SH
cat >"$row_plants/updates-traceback-clean.sh" <<'SH'
printf '{}\n' | py_reply 'import json,sys; print(json.load(sys.stdin).get("no-such-field", "absent"))' || true
SH
cat >"$row_plants/updates-undrained.sh" <<'SH'
exec >/dev/null 2>&1
SH
planted_row() { # NAME
  (failures=0 behaviour_failures=0 smoke_row_drain_s=1
   leak_row_restore() { updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1.log" 2>&1; echo "$failures")
}
expect "control: a planted row whose reader raises outside every expect fails once" 1 planted_row updates-traceback-plant
expect "control: the planted row's failure names it and its traceback count" 1 grep -c -F -- "FAIL  updates-traceback-plant: its output holds 1 Python traceback(s)" "$sandbox/row-plant-updates-traceback-plant.log"
expect "control: the same reader answering a state word fails nothing" 0 planted_row updates-traceback-clean
expect "control: a planted row that hides its end marker fails once at the bound" 1 planted_row updates-undrained
expect "control: the undrained row's failure names it" 1 grep -c -F -- "FAIL  updates-undrained: its output did not drain within 1s" "$sandbox/row-plant-updates-undrained.log"

# Controls for smoke_row's failed-command rule: a planted row whose bare
# call returns 77, as a pointer step refused under a held-mode reset
# does, and one whose failure sits in a function body two calls down,
# inside a subshell, each fail their row once, run nothing after the
# failure and still end with the row's time line, while the failures the
# row handles itself, in an `||` list, a condition, a command
# substitution or under set +e, fail nothing. Each runs in a background
# subshell, never under expect: errexit and the ERR trap hold only where
# no condition or `||` list encloses the row, and expect runs its
# command inside one. A run that ends the subshell writes no count, and
# its expect fails.
cat >"$row_plants/updates-bare-refused.sh" <<'SH'
updates_bare_refused() { return 77; }
updates_bare_refused || echo "updates-bare-refused: handled after ||"
if updates_bare_refused; then :; fi
echo "updates-bare-refused: handled $(false; echo in a substitution)"
set +e
updates_bare_refused
set -e
echo "updates-bare-refused: handled under set +e"
updates_bare_refused
echo "updates-bare-refused: went on after the failed call"
SH
cat >"$row_plants/updates-bare-nested.sh" <<'SH'
updates_bare_inner() { false; echo "updates-bare-nested: went on in the inner body"; }
updates_bare_outer() { (updates_bare_inner; echo "updates-bare-nested: went on in the subshell"); echo "updates-bare-nested: went on in the outer body"; }
updates_bare_outer
echo "updates-bare-nested: went on after the failed call"
SH
cat >"$row_plants/updates-bare-multiline.sh" <<'SH'
python3 - <<'PY'
raise SystemExit(78)
PY
echo "updates-bare-multiline: went on after the failed heredoc"
SH
planted_bare_row() { # NAME
  (failures=0 behaviour_failures=0 smoke_row_drain_s=1
   leak_row_restore() { updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1.log" 2>&1; echo "$failures" >"$sandbox/row-plant-$1.failures") &
  wait "$!" || :
}
for planted in updates-bare-refused:77 updates-bare-nested:1 updates-bare-multiline:78; do
  planted_bare_row "${planted%:*}"
  expect "control: ${planted%:*} fails its row once and the run goes on" 1 cat "$sandbox/row-plant-${planted%:*}.failures"
  expect "control: ${planted%:*}'s failure names the row and status=${planted#*:}" 1 grep -c -E -- "^  FAIL  ${planted%:*}: .*status=${planted#*:}," "$sandbox/row-plant-${planted%:*}.log"
  expect "control: ${planted%:*}'s failure preserves its source and line" 1 grep -c -E -- "^  FAIL  ${planted%:*}: .* at=.*/${planted%:*}.sh:[0-9]+," "$sandbox/row-plant-${planted%:*}.log"
  expect "control: ${planted%:*} runs nothing after its failed call" 0 awk 'index($0, "went on") { n++ } END { print n + 0 }' "$sandbox/row-plant-${planted%:*}.log"
  expect "control: ${planted%:*} still prints its row time" 1 grep -c -E -- "^qml-smoke: row-secs row=${planted%:*} secs=[0-9]+ cpu_some_pct=([0-9]+[.][0-9]|unmeasured) host_cpu_some_pct=([0-9]+[.][0-9]|unmeasured) load1=([0-9]+[.][0-9]{2}|unmeasured)$" "$sandbox/row-plant-${planted%:*}.log"
done
expect "control: the failures the row handles fail nothing" 3 grep -c -E -- "^updates-bare-refused: handled (after \|\||in a substitution|under set \+e)$" "$sandbox/row-plant-updates-bare-refused.log"

# Controls for smoke_row's expected-error list and log window (harness.sh):
# a row starts with no declared errors and reads the shell log from where it
# starts, so a line one row declares or provokes counts for nothing in the
# next. A row that provokes a line the row before it declared, and does not
# declare it, fails once; the same row declaring its own line fails
# nothing; a row that logs an undeclared line to the shell log and checks
# nothing itself fails once on the harness's own reading, which holds that
# line and not one the row before it logged; a row run inside another keeps
# the outer row's list and log window; the shell's start and the lines its
# restoration logs are read too, so no logged line falls between two rows.
# Both rows of a pair run in one subshell, as the run's rows share one
# shell, with no row held, as qml-smoke.sh runs one, and a log of their own.
cat >"$row_plants/updates-declares-line.sh" <<'SH'
expected_errors+=('updates-planted: provoked line')
SH
cat >"$row_plants/updates-provokes-line.sh" <<'SH'
printf 'WARN qml: updates-planted: provoked line\n' >"$sandbox/updates-planted.log"
check_unexpected_log "updates-provokes-line: planted log" "$sandbox/updates-planted.log"
SH
cat >"$row_plants/updates-declares-own.sh" <<'SH'
expected_errors+=('updates-planted: provoked line')
printf 'WARN qml: updates-planted: provoked line\n' >"$sandbox/updates-planted.log"
check_unexpected_log "updates-declares-own: planted log" "$sandbox/updates-planted.log"
SH
cat >"$row_plants/updates-logs-line.sh" <<'SH'
printf 'WARN qml: updates-planted: earlier row line\n' >>"$instance_log"
SH
cat >"$row_plants/updates-reads-log.sh" <<'SH'
printf 'WARN qml: updates-planted: own line\n' >>"$instance_log"
SH
cat >"$row_plants/updates-window-outer.sh" <<'SH'
printf 'WARN qml: updates-planted: outer window line\n' >>"$instance_log"
smoke_row updates-window-inner "$row_plants"
SH
cat >"$row_plants/updates-window-inner.sh" <<'SH'
check_unexpected_log "updates-window-inner: shell log" "$instance_log"
SH
cat >"$row_plants/updates-nested-outer.sh" <<'SH'
expected_errors+=('updates-planted: outer line')
smoke_row updates-nested-inner "$row_plants"
SH
cat >"$row_plants/updates-nested-inner.sh" <<'SH'
printf 'WARN qml: updates-planted: outer line\n' >"$sandbox/updates-nested-inner.planted.log"
check_unexpected_log "updates-nested-inner: planted log" "$sandbox/updates-nested-inner.planted.log"
SH
planted_after() { # FIRST SECOND: the failure count of SECOND, run after FIRST
  (leak_starts=() failures=0 behaviour_failures=0 smoke_row_drain_s=1 row_log_end_path=
   instance_log="$sandbox/updates-planted.instance.log"
   : >"$instance_log"
   leak_row_restore() { updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1.log" 2>&1
   failures=0
   smoke_row "$2" "$row_plants" >"$sandbox/row-plant-$2.log" 2>&1; echo "$failures")
}
expect "control: a row that provokes the line the row before it declared fails once" 1 planted_after updates-declares-line updates-provokes-line
expect "control: the failure names the undeclared line" 1 grep -c -F -- "WARN qml: updates-planted: provoked line" "$sandbox/row-plant-updates-provokes-line.log"
expect "control: a row that declares the line it provokes fails nothing" 0 planted_after updates-declares-line updates-declares-own
expect "control: a row fails on its own undeclared logged line" 1 planted_after updates-logs-line updates-reads-log
expect "control: the failure names its own line and not the earlier row's" $'1\n0' bash -c 'grep -c -F -- "own line" "$1"; grep -c -F -- "earlier row line" "$1" || :' _ "$sandbox/row-plant-updates-reads-log.log"
planted_alone() { # NAME
  (leak_starts=() failures=0 behaviour_failures=0 smoke_row_drain_s=1 row_log_end_path= instance_log=
   leak_row_restore() { updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1.log" 2>&1; echo "$failures")
}
planted_after_log() { # NAME: the failure count of NAME against an empty shell log
  (leak_starts=() failures=0 behaviour_failures=0 smoke_row_drain_s=1 row_log_end_path=
   instance_log="$sandbox/updates-planted.window.log"
   : >"$instance_log"
   leak_row_restore() { updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1.log" 2>&1; echo "$failures")
}
planted_restored() { # NAME: the failure count of NAME when its restoration logs a line
  (leak_starts=() failures=0 behaviour_failures=0 smoke_row_drain_s=1 row_log_end_path=
   instance_log="$sandbox/updates-planted.restored.log"
   : >"$instance_log"
   leak_row_restore() { printf 'WARN qml: updates-planted: restoration line\n' >>"$instance_log"; updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1-restored.log" 2>&1; echo "$failures")
}
planted_booted() { # NAME: the failure count of NAME, the first row, over a shell whose start logged a line
  (leak_starts=() failures=0 behaviour_failures=0 smoke_row_drain_s=1 row_log_end_path=
   instance_log="$sandbox/updates-planted.booted.log"
   printf 'WARN qml: updates-planted: start line\n' >"$instance_log"
   leak_row_restore() { updates_detector_release; }
   smoke_row "$1" "$row_plants" >"$sandbox/row-plant-$1-booted.log" 2>&1; echo "$failures")
}
expect "control: a line the restoration logs fails the row" 1 planted_restored updates-declares-line
expect "control: the failure names the restoration's line" 1 grep -c -F -- "WARN qml: updates-planted: restoration line" "$sandbox/row-plant-updates-declares-line-restored.log"
expect "control: a line the shell's start logged fails the first row" 1 planted_booted updates-declares-line
expect "control: the failure names the start line" 1 grep -c -F -- "WARN qml: updates-planted: start line" "$sandbox/row-plant-updates-declares-line-booted.log"
expect "control: a row run inside another keeps the outer row's declaration" 0 planted_alone updates-nested-outer
expect "control: the nested row's check passes" 1 grep -c -F -- "ok    updates-nested-inner: planted log holds no unexpected error" "$sandbox/row-plant-updates-nested-outer.log"
expect "control: a row run inside another reads the log from where the outer row started" 2 planted_after_log updates-window-outer
expect "control: the nested row's reading holds the outer row's line" 1 grep -c -F -- "updates-window-inner: shell log holds errors" "$sandbox/row-plant-updates-window-outer.log"

# A real native held press and a listening stand-in belong to the row,
# including their coprocess wrappers. The next row reads their channels,
# never an already-reaped pid which the host could have reused.
cat >"$row_plants/updates-abandoned.sh" <<'SH'
python3 - "$rt_dir/row-stand-in.socket" "$sandbox/row-stand-in.ready" <<'PY' &
import pathlib, socket, sys
server = socket.socket(socket.AF_UNIX)
server.bind(sys.argv[1])
server.listen()
pathlib.Path(sys.argv[2]).touch()
server.accept()
PY
expect_poll "control: the row's stand-in listens before its failure" present bash -c '[[ -e $1 ]] && echo present || echo absent' _ "$sandbox/row-stand-in.ready"
nested_input_check "$sandbox/click"
coproc updates_abandoned_press { "${shell_env[@]}" "$sandbox/click" 1 1 "$mon_w" "$mon_h" drag 1 1 hold; }
exec {updates_abandoned_out}<&"${updates_abandoned_press[0]}"
read -r -t 10 updates_abandoned_line <&"$updates_abandoned_out"
[[ $updates_abandoned_line == 'holding 1 1' ]]
updates_abandoned_cleanup() { cp -- "$sandbox/no-abandon-source" "$sandbox/no-abandon-target"; echo went-on >"$sandbox/abandon-went-on"; }
smoke_row_abandon=(updates_abandoned_cleanup)
false
SH
cat >"$row_plants/updates-after-abandoned.sh" <<'SH'
python3 - "$rt_dir/row-stand-in.socket" <<'PY'
import socket, sys
client = socket.socket(socket.AF_UNIX)
try:
    client.connect(sys.argv[1])
except ConnectionRefusedError:
    pass
else:
    sys.exit("row-stand-in=still-listening")
PY
updates_abandoned_read=0
read -r -t 1 updates_abandoned_line <&"$updates_abandoned_out" || updates_abandoned_read=$?
exec {updates_abandoned_out}<&-
[[ $updates_abandoned_read == 1 ]]
SH
(
  failures=0 behaviour_failures=0
  leak_row_restore() { updates_detector_release; }
  trap 'printf "%s\n" "$?" "$failures" >"$sandbox/row-abandoned.failures"; source "$row_plants/updates-after-abandoned.sh"; touch "$sandbox/row-abandoned.drained"' EXIT
  smoke_row updates-abandoned "$row_plants" >"$sandbox/row-plant-updates-abandoned.log" 2>&1
  smoke_row updates-after-abandoned "$row_plants" >"$sandbox/row-plant-updates-after-abandoned.log" 2>&1
  touch "$sandbox/row-after-abandoned.ran"
) &
wait "$!" || :
expect "control: failed restoration ends the run with the original status and both failures" $'1\n2' cat "$sandbox/row-abandoned.failures"
expect "control: failed restoration reaches no later row" absent bash -c '[[ -e $1 || -e $2 ]] && echo present || echo absent' _ "$sandbox/row-after-abandoned.ran" "$sandbox/row-plant-updates-after-abandoned.log"
expect "control: the failed row drained its stand-in and held press before exiting" present bash -c '[[ -e $1 ]] && echo present || echo absent' _ "$sandbox/row-abandoned.drained"
expect "control: the first failure names its command and source location" 1 grep -c -E -- '^  FAIL  updates-abandoned: .*command=\[false\] at=.*/updates-abandoned.sh:[0-9]+,' "$sandbox/row-plant-updates-abandoned.log"
expect "control: a bare copy failure in abandon names its command and source location" 1 grep -c -E -- '^  FAIL  updates-abandoned: abandon failed .*command=\[cp.*\] at=.*/updates-abandoned.sh:[0-9]+$' "$sandbox/row-plant-updates-abandoned.log"
expect "control: abandon runs nothing after its failed copy" absent bash -c '[[ -e $1 ]] && echo present || echo absent' _ "$sandbox/abandon-went-on"

# Pending, from the last real check.
expect_poll "a pending check draws the accent count" '["pending", "refresh-cw", "accent", "7", "accent"]' widget_view
expect "the widget draws the icon in the accent colour with the count" '["refresh-cw", "accent", "7"]' widget_drawn
expect "the tooltip lists every source's count" '[2, 1, 1, 1, 1, 1, 0]' widget_tip_values
expect "the tooltip ends with the check's time" True widget_tip_last

# A mapped window behind a failed task's close prompt is summoned and
# raised by one bar click. Only an already active window toggles closed.
updates_click_task() {
  local updates_click_kitty updates_click_address updates_click_before
  updates_click_kitty="$(command -v kitty)" || { printf 'qml-smoke: status=not-measured missing=kitty\n'; return 77; }
  fresh_updates "the task-terminal click"
  cat >"$updates_state/close-prompt.sh" <<'CLOSEPROMPT'
#!/usr/bin/env bash
printf 'The task failed. Press any key to close.\n'
printf ready >"$1"
read -rsn1
CLOSEPROMPT
  spawn_display "$updates_state/close-prompt.log" "${shell_env[@]}" -- "$updates_click_kitty" --config NONE -o confirm_os_window_close=0 -o shell_integration=disabled --class org.vgs.tui --title 'Updates task' /usr/bin/bash "$updates_state/close-prompt.sh" "$updates_state/close-prompt.ready" || return 1
  updates_click_prompt() { [[ -f $updates_state/close-prompt.ready ]] && active_window || echo waiting; }
  expect_poll "the failed task holds its close prompt in front of Updates" '["org.vgs.tui", "Updates task"]' updates_click_prompt
  [[ $(updates_click_prompt) == '["org.vgs.tui", "Updates task"]' ]] || return 1
  click_centre "$widget_key" vgs.updates || return 1
  expect_poll "one bar click keeps the obscured Updates window mapped" open updates_open
  updates_keyboard "the bar click over the task terminal"
  click_centre "$widget_key" vgs.updates || return 1
  expect_poll "a bar click closes Updates when it is already in front" closed updates_open
  updates_click_address="$(hypr -j clients | py_reply 'import json,sys; v=[c for c in json.load(sys.stdin) if c.get("class")=="org.vgs.tui" and c.get("title")=="Updates task"]; print(v[0]["address"] if len(v)==1 else "none")')" || return 1
  [[ $updates_click_address == 0x* ]] || return 1
  expect "the owned close-prompt terminal closes" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$updates_click_address\" })"
  updates_click_terminal_count() { hypr -j clients | py_reply 'import json,sys; print(sum(c.get("class")=="org.vgs.tui" and c.get("title")=="Updates task" for c in json.load(sys.stdin)))'; }
  expect_poll "the close-prompt terminal is gone" 0 updates_click_terminal_count

  # A tiled window beside the open Updates window, in two states. Maximized
  # (fullscreen 1), it hides Updates: Hyprland lists Updates not visible
  # (0.57.2 CWindow::isBlockedByFullscreen, for any fullscreen mode), so a
  # bar click shows and focuses Updates rather than hiding a window no one
  # can see. Not maximized and holding the keyboard, as follow_mouse leaves
  # it when the pointer crosses it on its way to the bar, it covers no
  # floating window: one click closes Updates. kitty asks to be maximized
  # from the window state it remembers (fullscreenClient 1, as the
  # TUI rules in shell/Core/HyprlandLayer.js note), so the row sets each
  # state itself on the focused window rather than taking what kitty asks.
  open_updates
  cat >"$updates_state/tiled-task.sh" <<'TILEDTASK'
#!/usr/bin/env bash
printf ready >"$1"
read -rsn1
TILEDTASK
  spawn_display "$updates_state/tiled-task.log" "${shell_env[@]}" -- "$updates_click_kitty" --config NONE -o confirm_os_window_close=0 -o shell_integration=disabled --class org.vgs.smoke.tiled --title 'Tiled task' /usr/bin/bash "$updates_state/tiled-task.sh" "$updates_state/tiled-task.ready" || return 1
  updates_click_tiled() { [[ -f $updates_state/tiled-task.ready ]] && active_window || echo waiting; }
  expect_poll "the tiled window holds the keyboard beside the open Updates window" '["org.vgs.smoke.tiled", "Tiled task"]' updates_click_tiled
  # FIELD of the one client of CLASS (and TITLE when given), as JSON.
  updates_client_field() { # CLASS TITLE FIELD
    hypr -j clients | py_reply 'import json,sys; v=[c for c in json.load(sys.stdin) if c.get("class")==sys.argv[1] and (sys.argv[2]=="" or c.get("title")==sys.argv[2])]; print(json.dumps(v[0][sys.argv[3]]) if len(v)==1 else "count=%d" % len(v))' "$1" "$2" "$3"
  }
  expect "the crossed window is tiled" false updates_client_field org.vgs.smoke.tiled '' floating
  updates_click_address="$(updates_client_field org.vgs.smoke.tiled '' address | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  [[ $updates_click_address == 0x* ]] || return 1

  expect "the tiled window is maximized" ok hypr dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "set" })'
  expect_poll "the maximized tiled window reads fullscreen 1" 1 updates_client_field org.vgs.smoke.tiled '' fullscreen
  expect_poll "Hyprland lists Updates hidden under the maximized window" false updates_client_field "$shell_class" Updates visible
  # The window host logs the branch each toggle takes (SummonHost
  # toggleDecision), so a click that leaves the wrong state names it.
  updates_toggle_raises="$(log_lines 'summon host: toggle vgs\.updates raise reason=not-in-front')" || return 1
  click_centre "$widget_key" vgs.updates || return 1
  expect_poll "the bar click's toggle raises the hidden Updates window" "$((updates_toggle_raises + 1))" log_lines 'summon host: toggle vgs\.updates raise reason=not-in-front'
  expect_poll "one bar click shows Updates from under the maximized window" '["'"$shell_class"'", "Updates"]' active_window
  expect "Updates stays open when it is shown" open updates_open
  expect_poll "Hyprland lists the shown Updates window visible" true updates_client_field "$shell_class" Updates visible

  expect "the tiled window takes the keyboard back" ok hypr dispatch "hl.dsp.focus({ window = \"address:$updates_click_address\" })"
  expect_poll "the tiled window holds the keyboard again" '["org.vgs.smoke.tiled", "Tiled task"]' active_window
  expect "the tiled window is no longer maximized" ok hypr dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "unset" })'
  expect_poll "the tiled window reads fullscreen 0" 0 updates_client_field org.vgs.smoke.tiled '' fullscreen
  expect_poll "Hyprland lists Updates visible beside the tiled window" true updates_client_field "$shell_class" Updates visible
  expect "Updates stays open under a tiled window's focus" open updates_open
  expect_poll "the shell reads the Updates window without the keyboard" false window_keyboard vgs.updates
  # The shell's judge (Dispatch.windowInFront) over the clients and
  # monitors Hyprland lists just before the click, both kept in the row's
  # log folder; with the toggle's own line after the click, a click that
  # leaves Updates open names whether the judge's input or the click's
  # branch kept it.
  # loads: shell/Core/Dispatch.js bin/lib/qml-library.js -- the judge runs under node over the row's reading
  updates_tiled_judge() {
    hypr -j clients >"$smoke_log_dir/updates-tiled-clients.json" && hypr -j monitors >"$smoke_log_dir/updates-tiled-monitors.json" || { echo unreadable; return; }
    node - "$repo" "$smoke_log_dir/updates-tiled-clients.json" "$smoke_log_dir/updates-tiled-monitors.json" <<'TILEDJUDGE'
const fs = require("node:fs");
const path = require("node:path");
const [repo, clientsFile, monitorsFile] = process.argv.slice(2);
const Dispatch = require(path.join(repo, "bin/lib/qml-library.js")).load(path.join(repo, "shell/Core/Dispatch.js"));
const clients = JSON.parse(fs.readFileSync(clientsFile, "utf8"));
const updates = clients.filter(c => c.class === "org.vgs.shell" && c.title === "Updates");
if (updates.length !== 1) console.log("updates-windows=" + updates.length);
else console.log(JSON.stringify(Dispatch.windowInFront(clients, JSON.parse(fs.readFileSync(monitorsFile, "utf8")), updates[0].address)));
TILEDJUDGE
  }
  expect "the shell's judge reads Updates in front beside the tiled window" '{"ok":true,"front":true}' updates_tiled_judge
  updates_toggle_hides="$(log_lines 'summon host: toggle vgs\.updates hide reason=in-front')" || return 1
  updates_toggle_reads="$(log_lines 'summon host: toggle vgs\.updates read reason=stacking')" || return 1
  # Use a different pixel inside the widget for the second case. The focus
  # warp leaves Hyprland's last motion pixel at the widget centre. An
  # absolute move straight back to that pixel skips pointer refocus.
  # https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/pointer/PointerController.cpp#L16-L29
  # https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/managers/input/InputManager.cpp#L249-L260
  local updates_click_point updates_click_x updates_click_y
  updates_click_point="$(ipc smoke instanceGeometry "$widget_key" vgs.updates | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/4), int(y+h/2))')" || return 1
  read -r updates_click_x updates_click_y <<<"$updates_click_point" || return 1
  click "$updates_click_x" "$updates_click_y" || return 1
  expect_poll "the bar click's toggle hides Updates as in front" "$((updates_toggle_hides + 1))" log_lines 'summon host: toggle vgs\.updates hide reason=in-front'
  expect_poll "one bar click closes Updates while a tiled window holds the keyboard" closed updates_open
  expect "the bar click reached the window host's toggle exactly once" "$((updates_toggle_reads + 1))" log_lines 'summon host: toggle vgs\.updates read reason=stacking'
  expect "the owned tiled terminal closes" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$updates_click_address\" })"
  updates_click_tiled_count() { hypr -j clients | py_reply 'import json,sys; print(sum(c.get("class")=="org.vgs.smoke.tiled" for c in json.load(sys.stdin)))'; }
  expect_poll "the tiled terminal is gone" 0 updates_click_tiled_count

  # A real core refusal reaches the widget: the disposable plugin declares
  # no window kind. Its one click must produce exactly one reason line.
  cp -- "$updates_dir/manifest.json" "$updates_state/click-manifest.json"
  python3 - "$updates_dir/manifest.json" <<'REFUSAL'
import json,sys
from pathlib import Path
p=Path(sys.argv[1]); value=json.loads(p.read_text())
value['kinds'].remove('window'); del value['entryPoints']['window']
value['capabilities'].remove('run'); del value['capabilityKinds']
p.write_text(json.dumps(value))
REFUSAL
  rescan "the refused window declaration is scanned"
  expect_poll "the widget remains built without its window kind" '"vgs.updates"' ipc smoke readInstance "$widget_key" vgs.updates moduleName
  updates_click_before="$(log_lines 'updates widget: window refused: kind=window id=vgs.updates')" || return 1
  expected_errors+=('updates widget: window refused: kind=window id=vgs\.updates')
  click_centre "$widget_key" vgs.updates || return 1
  expect_poll "a click that cannot open Updates logs one reason" "$((updates_click_before + 1))" log_lines 'updates widget: window refused: kind=window id=vgs.updates'
  cp -- "$updates_state/click-manifest.json" "$updates_dir/manifest.json"
  rescan "the normal window declaration is restored"
  expect_poll "the restored Updates service is idle" idle updates_idle
}
updates_click_task

# Full fullscreen covers the bar on the Updates monitor. Click the bar
# on another output, where the same widget can still raise the window.
updates_fullscreen_click() {
  local helper address before output=SMOKE-UPDATES
  fresh_updates "the fullscreen click"
  open_toplevel "$sandbox/updates-fullscreen.log" smoke.updates-fullscreen "Cover Updates" || return 1
  helper="$toplevel_pid"
  address="$(toplevel_address "$helper")" || return 1
  expect "the second output is created for the fullscreen click" ok create_output "$output"
  expect_poll "the second output builds the Updates widget" '"vgs.updates"' ipc smoke readInstance "bar:$output" vgs.updates moduleName
  expect "the helper takes full fullscreen over Updates" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"set\", window = \"address:$address\" })"
  expect_poll "Hyprland reports the covered Updates window not visible" '[false]' window_of Updates visible
  before="$(log_lines 'summon host: toggle vgs\.updates raise reason=not-in-front')" || return 1
  click_centre "bar:$output" vgs.updates || return 1
  expect_poll "the second bar's click raises the covered window" "$((before + 1))" log_lines 'summon host: toggle vgs\.updates raise reason=not-in-front'
  updates_keyboard "the fullscreen click from the second output"
  expect_poll "the existing Updates window comes into view" '[true]' window_of Updates visible
  expect "the raised Updates window can be hidden" ok ipc shell hide window vgs.updates
  expect_poll "the Updates window is closed before removing the output" 0 window_count Updates
  close_toplevel "$helper" "the fullscreen helper exits 0 on SIGTERM"
  rest_pointer
  expect "the fullscreen click's second output is removed" ok hypr output remove "$output"
}
updates_fullscreen_click

# The window: one row per source with its count and its own Update when it
# has updates; a click on a row lists its packages.
# Keyboard-only path.
expect "the Updates window is closed before the keyboard path" ok ipc shell hide window vgs.updates
expect "the updates shortcut opens the window" ok hypr dispatch 'hl.dsp.global("vgs.updates:toggle")'
updates_keyboard "the shortcut's keys"
expect_poll "the shortcut opens with primary focus and no ring" '[false, false, true]' updates_focused
expect_poll "AUR starts closed" 0 updates_package_lines AUR
forget_record
type_keys -k Left || fail "sending Left to the updates row control failed"
expect_poll "the collapsed System row exposes no package lines" 0 updates_package_lines System
type_keys -k Space || fail "sending Space to expand the first updates row failed"
expect_poll "Space expands the first updates row's package lines" 2 updates_package_lines System
expect "control: Left on the source row runs no TUI" absent launched
forget_record
type_keys -k Tab -k Return || fail "sending Tab and Return to the source Update button failed"
expect_poll "Return on the source Update button opens the source update TUI" '["update-source.sh", "pacman"]' launched
expect_run_end "the keyboard source Update run ends" vgs.updates/update-source
expect_poll "the service is idle after the keyboard source update run" idle updates_idle
fresh_updates "the Update all keyboard path"
expect_poll "the reopened Updates window starts without a ring" '[false, false, true]' updates_focused
forget_record
type_keys -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Return || fail "sending Tab and Return to Update all failed"
expect_poll "Return on Update all opens the update TUI with no argument" '["update.sh"]' launched
expect_run_end "the keyboard Update all run ends" vgs.updates/update
expect_poll "the service is idle after the keyboard update run" idle updates_idle
fresh_updates "Escape"
type_keys -k Escape || fail "sending Escape to the Updates window failed"
expect_poll "Escape closes the Updates window" closed updates_open
# The window is a Hyprland window like any other: its border, a move and
# the keyboard, as app_window_rows reads every application window.
expect "the Updates window opens for the window rows" ok ipc shell summon window vgs.updates '{}'
app_window_rows Updates vgs.updates
open_updates
expect_poll "the window draws one row per source" \
  '[["pacman", true, 2, false], ["aur", true, 1, false], ["flatpak", true, 1, false], ["mise", true, 1, false], ["vgs", true, 1, false], ["plugins", true, 1, false], ["themes", false, 0, false]]' updates_rows
updates_unscrolled() {
  ipc smoke itemValues window vgs.updates ScrollArea visible,contentY,contentHeight,height | py_reply '
import json,sys
shown = [r for r in json.load(sys.stdin) if r["visible"]]
print(len(shown) == 1 and shown[0]["contentY"] == 0 and shown[0]["contentHeight"] <= shown[0]["height"] + 1)'
}
updates_fit_grew() { # BEFORE
  one_window Updates | py_reply 'import json,sys
after, before = json.load(sys.stdin), json.loads(sys.argv[1])
print(after[:3] == before[:3] and after[3] > before[3])' "$1"
}
updates_expect_growth() { # BEFORE
  geometry expect_poll "a row expanding after map grows the window at its original top and width" True updates_fit_grew "$1"
}
geometry expect_poll "the mapped Updates window starts without scrolling" True updates_unscrolled
updates_before_expand="$(one_window Updates)" || fail "the collapsed Updates box is unreadable"
click_in window:Updates window vgs.updates NavigationRow System || fail "the click on the window's System row failed"
expect_poll "a click on a row lists its packages" 2 updates_package_lines System
updates_expect_growth "$updates_before_expand"
geometry expect_poll "the grown window shows every source without scrolling" True updates_unscrolled
# The window's geometry with a row expanded: each source row's last
# trailing item, the Update button or the count badge, ends on
# that row's right content edge. The footer's buttons lie inside the
# window, below its body, while the body scrolls. Each check holds within
# one pixel. The footer's controls are the unit mutations of tst_pane (the
# footer outside the body); the row-edge control moves one trailing item 8
# px left in a copy of the same reading, which the check refuses. `[]` is
# the pass.
updates_geometry() {
  local rows
  rows="$(ipc smoke descendantGeometry window vgs.updates)" || return
  py_dumps "$rows" "${1:-}" <<'PY'
import json, sys
# A failure word from the probe is the answer, never a traceback.
if not sys.argv[1].startswith("["):
    print(json.dumps(["unread=%s" % sys.argv[1]])); sys.exit()
rows, plant = json.loads(sys.argv[1]), sys.argv[2] == "shift"
out = []
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
def shown(r): return r["box"][2] > 0 and r["box"][3] > 0
# A hidden item keeps its last box, so a drawn item is shown and visible.
def drawn(r): return shown(r) and r.get("visible", True)
panel = rows[0]["box"]
sources = [i for i, r in enumerate(rows) if r["type"] == "Disclosure" and shown(r)]
bad = []
for n, i in enumerate(sources):
    items = [j for j, r in enumerate(rows) if r["type"] == "NavigationRow" and inside(j, i) and shown(r)]
    if len(items) != 1: out.append("row%d listItems=%d" % (n, len(items))); continue
    item = rows[items[0]]
    controls = [(j, rows[j]) for j, r in enumerate(rows) if r["type"] in ("Badge", "RowAction", "Icon") and inside(j, items[0]) and drawn(r)]
    icons = [r for _, r in controls if r["type"] == "Icon"]
    if not icons: out.append("row%d icons=0" % n); continue
    lead = min(icons, key=lambda r: r["box"][0])
    pad = lead["box"][0] - item["box"][0]
    want = item["box"][0] + item["box"][2] - pad
    trailing = [r for _, r in controls if r is not lead]
    if not trailing: out.append("row%d trailing=0" % n); continue
    got = max(r["box"][0] + r["box"][2] for r in trailing) - (8 if plant and n == 0 else 0)
    if abs(got - want) > 1: bad.append("row%d.trailing=%.2f want=%.2f" % (n, got, want))
if len(sources) < 2: out.append("rows=%d" % len(sources))
out += bad
buttons = [r for j, r in enumerate(rows) if r["type"] in ("Button", "IconButton") and shown(r) and not any(inside(j, i) for i in sources)]
if len(buttons) < 3: out.append("buttons=%d" % len(buttons))
for n, r in enumerate(buttons):
    b = r["box"]
    if b[1] < panel[1] - 1 or b[1] + b[3] > panel[1] + panel[3] + 1:
        out.append("button%d.y=%.2f-%.2f panel=%.2f-%.2f" % (n, b[1], b[1] + b[3], panel[1], panel[1] + panel[3]))
print(json.dumps(out))
PY
}
geometry expect_poll "the window's trailing items end on their row edge and its footer stays inside it" '[]' updates_geometry
updates_shifted() { updates_geometry shift | py_reply 'import json,sys; print(any(".trailing=" in e for e in json.load(sys.stdin)))'; }
expect "control: a trailing item moved off its row edge is refused" True updates_shifted
click_in window:Updates window vgs.updates NavigationRow AUR || fail "the click on the window's AUR row failed"
expect_poll "the open AUR row exposes its own package" 1 updates_package_lines AUR
updates_unscoped_package_control() {
  (failures=0 behaviour_failures=0; expect "the System package count" 2 updates_package_lines System all-control >"$smoke_log_dir/updates-unscoped-packages-control.log"; echo "$failures")
}
expect "control: counting another source fails the same System package assertion" 1 updates_unscoped_package_control

updates_fit_state() { ipc smoke windowFitState window vgs.updates; }
updates_fit_decision() { # [PREVIOUS_CONTENT_HEIGHT]
  updates_fit_state | py_reply 'import json,sys
s=json.load(sys.stdin)
current=s.get("contentHeight")
if not isinstance(current, int) or (sys.argv[1] and current == int(sys.argv[1])):
    print("pending")
elif s.get("phase") == "stopped":
    print("stopped")
elif s.get("phase") == "ready" and s.get("confirmed") is True and s.get("handledContent") == current:
    print("ready")
else:
    print("pending")' "${1:-}"
}
updates_fit_settled() {
  local decision
  decision="$(updates_fit_decision "$1")" || return
  case "$decision" in ready|stopped) echo settled ;; *) echo "$decision" ;; esac
}
geometry expect_poll "the host has finished fitting the expanded rows" ready updates_fit_decision
updates_manual_address="$(window_address Updates)" || fail "the Updates address is unreadable"
updates_wider="$(one_window Updates | py_reply 'import json,sys; _,_,w,h=json.load(sys.stdin); print(w+16,h)')" \
  || fail "the expanded Updates size is unreadable"
read -r updates_manual_w updates_manual_h <<<"$updates_wider"
updates_manual_size="[[$updates_manual_w, $updates_manual_h]]"
expect "the compositor accepts a manual width change on Updates" ok hypr dispatch \
  "hl.dsp.window.resize({ x = $updates_manual_w, y = $updates_manual_h, relative = false, window = \"address:$updates_manual_address\" })"
geometry expect_poll "Updates takes the manual size" "$updates_manual_size" window_of Updates size
updates_before_collapse="$(updates_fit_state | py_reply 'import json,sys; print(json.load(sys.stdin)["contentHeight"])')" \
  || { fail "the fit probe could not read the expanded content height"; return 1; }
click_in window:Updates window vgs.updates NavigationRow System || fail "the click to collapse the System row failed"
expect_poll "System collapses after the manual resize" 0 updates_package_lines System
geometry expect_poll "the collapsed rows fit within the manual size" True updates_unscrolled
# A terminal stop or a confirmed fit of this new height has no pending
# shrink. In the latter case the native-size comparison catches the shrink.
geometry expect_poll "the host has settled its fit decision for the collapsed content" settled updates_fit_settled "$updates_before_collapse"
geometry expect "a later content change keeps the manual size" "$updates_manual_size" window_of Updates size

# A monitor too short and narrow for the window, 480 by 360: the window
# asks for the work area less `size.window.gutter` a side, lays out at that
# size, its body scrolls and its footer stays inside it. The held mode is released after, so later rows meet the
# monitor they read at the start. The size rule's control widens the
# window's reading by 8 px, which the check refuses. `[]` is the pass.
mode_logical_size() { # MODE SCALE
  python3 -c 'import sys; w,h=map(int, sys.argv[1].split("x")); scale=float(sys.argv[2]); print(round(w / scale), round(h / scale))' "$1" "$2"
}
short_mode=480x360
short_scale=1
read -r short_logical_w short_logical_h < <(mode_logical_size "$short_mode" "$short_scale")
short_monitor="$(first_name)" || fail "the monitor is unreadable"
short_main_mode="$(first_mode)" || fail "the monitor's mode is unreadable"
short_gutter="$(ipc smoke themeValue size.window.gutter)" || { fail "the gutter token is unreadable"; short_gutter=unreadable; }
short_saved_logical_w="$(first_width)" || short_saved_logical_w=unreadable
expect "the window hides before the short monitor" ok ipc shell hide window vgs.updates
expect_poll "the window is closed before the short monitor" closed updates_open
hold_mode "the nested compositor makes its monitor short and narrow" "$short_monitor" "$short_mode" "$short_scale"
expect_poll "the monitor is the held logical width" "$short_logical_w" first_width
# The pointer helpers take the held size while it holds.
short_saved_w="$mon_w" short_saved_h="$mon_h"
mon_w="$short_logical_w" mon_h="$short_logical_h"
open_updates
window_room() { # [PLANT]
  python3 - "$(ipc smoke instanceGeometry window vgs.updates)" "$short_gutter" "$(hypr -j monitors)" "$short_monitor" "${1:-}" <<'PY'
import json, sys
if not sys.argv[1].startswith("[") or not sys.argv[2].isdigit() or not sys.argv[3].startswith("["):
    print(json.dumps(["window=%s gutter=%s monitors=%s" % tuple(sys.argv[1:4])])); sys.exit()
monitors = [m for m in json.loads(sys.argv[3]) if m["name"] == sys.argv[4]]
if len(monitors) != 1:
    print(json.dumps(["monitors=%d" % len(monitors)])); sys.exit()
monitor = monitors[0]
left, top, right, bottom = monitor["reserved"]
box, gutter, plant = sys.argv[1], int(sys.argv[2]), sys.argv[5] == "wide"
monitor_w = monitor["width"] / monitor["scale"] - left - right
monitor_h = monitor["height"] / monitor["scale"] - top - bottom
x, y, w, h = json.loads(box)
if plant: w += 8
out = []
if w > monitor_w - 2 * gutter + 1: out.append("width=%d room=%d" % (w, monitor_w - 2 * gutter))
if h > monitor_h - 2 * gutter + 1: out.append("height=%d room=%d" % (h, monitor_h - 2 * gutter))
print(json.dumps(out))
PY
}
window_widened() { window_room wide | py_reply 'import json,sys; print(any(e.startswith("width=") for e in json.load(sys.stdin)))'; }
geometry expect_poll "the window keeps the room of a short, narrow monitor" '[]' window_room
expect "control: a window wider than the room is refused" True window_widened
geometry expect_poll "the window's footer stays inside it on the short monitor" '[]' updates_geometry
expect "the window hides before the monitor's mode returns" ok ipc shell hide window vgs.updates
expect_poll "the window is closed before the monitor's mode returns" closed updates_open
release_mode "the nested compositor restores its monitor's mode" "$short_monitor" "$short_main_mode"
mon_w="$short_saved_w" mon_h="$short_saved_h"
expect_poll "the monitor has its logical width back" "$short_saved_logical_w" first_width

# Each button's argv, as the terminal stand-in records it. The first
# Update is the System row's.
# Reuse the launcher's missing-terminal response to reach a real refusal.
# Its first asynchronous failure updates the core's cached launcher state;
# the window's next request then refuses synchronously and probes again.
cp -- "$repo/bin/vgshell-tui" "$updates_state/vgshell-tui.shipped"
printf '#!/bin/sh\nprintf '\''vgshell-tui: refused: terminal=missing\\n'\'' >&2\nexit 69\n' >"$repo/bin/vgshell-tui"
expected_errors+=('tui: refused: tui=vgs\.updates/finish reason=launcher-missing' 'updates window: refused: tui=update reason=launcher-missing')
expect "the first missing launcher request starts" ok ipc shell openTui vgs.updates/finish
expect_poll "the failed launch records the missing terminal" '"missing"' lent tui.launcher
expect_poll "the failed launcher is released" '[]' lent tui.launching
cp -- "$updates_state/vgshell-tui.shipped" "$repo/bin/vgshell-tui"
open_updates
forget_record
click_in window:Updates window vgs.updates Button "Update all" || fail "the click on the refused update failed"
updates_problem() { ipc smoke readInstance window vgs.updates problem | py_reply 'import json,sys; print(bool(json.load(sys.stdin)))'; }
expect_poll "a refused update retains its feedback" True updates_problem
expect "a refused update keeps the Updates window actionable" open updates_open
expect "a refused update starts no terminal" absent launched
expect_poll "the refusal's probe finds the restored launcher" '"present"' lent tui.launcher
press_and_launch Update vgs.updates/update-source '["update-source.sh", "pacman"]' RowAction
press_and_launch "Update all" vgs.updates/update '["update.sh"]'
press_and_launch "Open last log" vgs.updates/log '["log.sh"]' IconButton
before="$(checks)"
forget_record
expect "the widget's middle-click function opens the update TUI" ok ipc smoke invokeInstance "$widget_key" vgs.updates updateAll ''
expect_poll "the widget opens the update TUI with no argument" '["update.sh"]' launched
expect_run_end "the widget's update run ends" vgs.updates/update
expect_poll "the widget's run's end starts one check" "$((before + 1))" checks
expect_poll "the service is idle after the widget's run" idle updates_idle
open_updates
before="$(checks)"
click_in window:Updates window vgs.updates IconButton Refresh || fail "the click on the window's Refresh failed"
expect_poll "Refresh starts the service's check" "$((before + 1))" checks
expect_poll "Refresh starts one check" STEADY checks_settle_at "$((before + 1))"
expect_poll "the service is idle after Refresh" idle updates_idle
expect "Refresh keeps the Updates window open" open updates_open
expect "the window closes" ok ipc shell hide window vgs.updates

# AUR exit 1 with stderr must reach the shipped probe, not the tool's
# silent no-updates status. Read the real window's attention state and row.
updates_aur_failure() { updates_values | py_reply 'import json,sys
v=json.load(sys.stdin)
rows=[r for r in v.get("sources", []) if r.get("source")=="aur"]
print(json.dumps([v.get("checkState", {}).get("tone"), len(rows)==1 and rows[0].get("count") is None and str(rows[0].get("error", "")).startswith("exit=1 stderr=")]))'; }
updates_aur_window() {
  ipc smoke readInstance window vgs.updates rows | py_reply 'import json,sys
rows=[r for r in json.load(sys.stdin) if r.get("source")=="aur"]
print(json.dumps([[r.get("badgeTone"), r.get("updatable"), bool(r.get("detail")), len(r.get("lines", []))] for r in rows]))'
}
updates_window_state() { ipc smoke readInstance window vgs.updates view | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("state")))'; }
# Whether the window draws its check notice banner: the shown Callout named
# updates-check, read from the built window.
updates_check_banner() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(json.dumps([r["visible"] and r["box"][2] > 0 and r["box"][3] > 0 for r in rows if r.get("name") == "updates-check"]))'
}
open_updates
touch "$updates_state/fail-paru"
expect "a check with a failed AUR RPC starts" started ipc vgs.updates invoke check ''
expect_poll "the shipped package probe keeps the AUR diagnostic and no count" '["warning", true]' updates_aur_failure
expect_poll "the window cannot judge the failed AUR check current" '"attention"' updates_window_state
expect_poll "the window draws the AUR failure with its reason and no update action" '[["warning", false, true, 0]]' updates_aur_window
expect_poll "the window draws the failed check as its notice banner" '[true]' updates_check_banner
updates_sources_drawn() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
print(json.dumps(sorted(r["text"] for r in json.load(sys.stdin) if r["type"] == "Disclosure" and r["visible"]
                       and r.get("text") in ("Plugins", "Themes") and r["box"][3] > 0)))'
}
geometry expect_poll "the failed check leaves the Updates body unscrolled" True updates_unscrolled
expect "Plugins and Themes are both drawn after the failed check" '["Plugins", "Themes"]' updates_sources_drawn
rm -f -- "$updates_state/fail-paru"
expect "a check after the AUR failure starts" started ipc vgs.updates invoke check ''
expect_poll "the recovered AUR probe restores the pending state" '["pending", "refresh-cw", "accent", "7", "accent"]' widget_view
expect_poll "the service is idle after AUR recovery" idle updates_idle
expect "the AUR failure window closes" ok ipc shell hide window vgs.updates

# Read the actual row accessories and displayed text while System is held.
updates_drawn_progress() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
items=json.load(sys.stdin)
def source(i):
    while i != -1 and items[i]["type"] != "Disclosure":
        i=items[i]["parent"]
    return items[i].get("text") if i != -1 else None
drawn=[(source(i),r) for i,r in enumerate(items) if r["visible"] and r["box"][2] > 0 and r["box"][3] > 0]
def texts(label, kind):
    return [r["text"] for name,r in drawn if name == label and r["type"] == kind]
heading=next((r["words"] for name,r in drawn if name is None and (r.get("words") or "").startswith("Checking ")), None)
print(json.dumps([heading, sorted(name for name,r in drawn if name and r["type"] == "Spinner"), texts("System", "Badge"), texts("AUR", "Badge"), texts("AUR", "RowAction")]))'
}
open_updates
updates_gate_start
touch "$updates_state/more-paru"
expect "a held check starts" started ipc vgs.updates invoke check ''
expect_poll "System reaches the release gate" held updates_gate_held
expect_poll "a running check spins" '["checking", "refresh-cw", "calm", "", "accent"]' widget_view
expect "the widget draws the spinner without the old count" '["spinner", null, ""]' widget_drawn
expect_poll "AUR draws its new count and Update while only System spins with its old count" \
  '["Checking system packages", ["System"], ["2"], ["2"], ["Update"]]' updates_drawn_progress
click_in window:Updates window vgs.updates NavigationRow AUR || fail "the AUR row could not be opened while System was held"
expect_poll "AUR draws both newly read packages before System ends" 2 updates_package_lines AUR
click_in window:Updates window vgs.updates NavigationRow System || fail "the held System row could not be opened"
expect_poll "the held System row still draws its previous packages" 2 updates_package_lines System
updates_gate_release
expect_poll "the service is idle after the held check" idle updates_idle
rm -f -- "$updates_state/more-paru"

# Shorten only pacman's timer in a copy of the real package check outside
# the watched shell tree. A settled core edit leaves the running shell
# owing a restart even if the file is restored (Registry.qml, vgshell-scan).
mkdir -p -- "$updates_timeout_root/bin" "$updates_timeout_root/shell/Core"
cp -- "$repo/bin/vgshell-pkg" "$updates_timeout_root/bin/"
ln -s -- "$repo/bin/lib" "$updates_timeout_root/bin/lib"
cp -- "$repo/shell/Core/PackageManagers.js" "$updates_timeout_root/shell/Core/"
python3 -B "$repo/scripts/smoke/mutate.py" --updates-control package-timeout "$sandbox"
updates_gate_start
touch "$updates_timeout_flag"
expect "a check that reaches the System timer starts" started ipc vgs.updates invoke check ''
updates_source_error() { updates_sources | py_reply 'import json,sys; print(json.dumps(next((row[2] for row in json.load(sys.stdin) if row[0] == sys.argv[1]), None)))' "$1"; }
expect_poll "the System timer reports a timeout" '"timeout=1"' updates_source_error pacman
expect_poll "the timed-out check ends" idle updates_idle
expect "the System stand-in was running when the timer fired" held updates_gate_held
updates_gate_release
rm -f -- "$updates_timeout_flag"
updates_timeout_row() {
  ipc smoke itemTexts window vgs.updates Disclosure | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(next((json.dumps(["System packages did not answer within 1 second." in row, "Retry" in row]) for row in rows if "System" in row), "no-system-row"))'
}
expect_poll "the System row draws the timeout and Retry" '[true, true]' updates_timeout_row
updates_other_results() {
  updates_values | py_reply 'import json,sys
rows=json.load(sys.stdin).get("sources", [])
print(json.dumps([[s[k] for k in ("source", "count", "packages", "error", "checkedAt", "note")] for s in rows if s["source"] != "pacman"]))'
}
updates_retry_prior="$(updates_other_results)"
updates_retry_calls="$(package_queries)"
read -r updates_system_calls updates_aur_calls updates_flatpak_calls updates_mise_calls <<<"$updates_retry_calls"
updates_gate_start
click_in window:Updates window vgs.updates RowAction Retry || fail "the System Retry could not be pressed"
expect_poll "Retry starts the System source" held updates_gate_held
expect "other results remain during Retry" "$updates_retry_prior" updates_other_results
updates_gate_release
expect_poll "Retry ends with System's recovered packages" '[2, 2, 0]' updates_listed pacman
expect_poll "the service is idle after Retry" idle updates_idle
expect "only System ran again" "$((updates_system_calls + 1)) $updates_aur_calls $updates_flatpak_calls $updates_mise_calls" package_queries
expect "other results remain after Retry" "$updates_retry_prior" updates_other_results
expect "the Updates window closes after Retry" ok ipc shell hide window vgs.updates

# Reopening offline reads Connectivity from the shared helper and keeps
# the historical total without starting any package query.
before="$(checks)"
expect "the Updates world becomes offline" ok updates_nm_set 1
open_updates
expect_poll "offline admission finishes without a check" '"offline"' updates_field admission
expect "offline keeps the last known total" 7 updates_field pending
expect_poll "offline opening starts no package check" STEADY checks_settle_at "$before"
expect_poll "the offline window draws its notice banner" '[true]' updates_check_banner
expect "the offline Updates window closes" ok ipc shell hide window vgs.updates
expect "the Updates world reconnects" ok updates_nm_set 4

# Failed: a failing source draws the warning tone, and hideWhenCurrent
# does not hide it.
touch "$updates_state/fail-checkupdates"
expect "a check with a failing system source starts for the widget" started ipc vgs.updates invoke check ''
expect_poll "a failed source draws the warning" '["attention", "triangle-alert", "warning", "5", "warning"]' widget_view
expect "the widget draws the warning icon with the count" '["triangle-alert", "warning", "5"]' widget_drawn
expect "the tooltip marks the failed source at its source order" '[0]' widget_tip_failed_indexes
widget_hide_when_current true
expect_poll "the widget reads hideWhenCurrent" true widget_setting
expect "hideWhenCurrent leaves a failed check shown" true widget_visible

# The mutant keeps the plugin ID and cache but gets a fresh import directory.
# The visibility reading must catch a widget that hides on a failed check.
updates_mutant="$updates_state/hiding-plugin"
cp -R -- "$updates_dir" "$updates_mutant"
python3 -B "$repo/scripts/smoke/mutate.py" --updates-control widget-hidden "$sandbox"
before="$(checks)"
mv -T -- "$updates_dir" "$updates_shipped_copy"
mv -T -- "$updates_mutant" "$updates_hiding"
rescan "rescan after planting the hiding widget answers ok"
expect_poll "the hiding widget reads the failed check" '["attention", "triangle-alert", "warning", "5", "warning"]' widget_view
expect_poll "the control: a widget that hides on a failed check reads hidden" false widget_visible
updates_restore_widget
rescan "rescan after restoring the widget answers ok"
expect_poll "the restored widget shows the failed check" true widget_visible
expect_poll "the restored service publishes the failed check" '["attention", "triangle-alert", "warning", "5", "warning"]' widget_view
# A rebuilt service publishes its cache and starts no check: not for the
# TUI runs an earlier instance saw end, and not while its cache read has not
# answered. The controls of both are scripts/test-updates-logic.js's.
expect_poll "a rebuilt service starts no check" STEADY checks_settle_at "$before"
rm -f -- "$updates_state/fail-checkupdates"

# Stale and current, written through the service's own provider.
expect "the probe keeps the updates service's status provider" held ipc smoke holdStatus service vgs.updates
expect "a stale check is written" ok ipc smoke heldStatusSet checkState '{"tone":"warning","text":"Check stale"}'
expect "nothing waiting is written" ok ipc smoke heldStatusSet pending 0
expect_poll "a stale check draws the warning" '["attention", "triangle-alert", "warning", "", "warning"]' widget_view
expect "the widget draws the warning icon with no count" '["triangle-alert", "warning", ""]' widget_drawn
expect "hideWhenCurrent leaves a stale check shown" true widget_visible
expect "a current check is written" ok ipc smoke heldStatusSet checkState '{"tone":"ok","text":"Up to date"}'
expect_poll "hideWhenCurrent hides a current widget" false widget_visible
expect "a current widget judges itself calm" '["current", "refresh-cw", "calm", "", "neutral"]' widget_view
widget_hide_when_current false
expect_poll "the widget reads hideWhenCurrent off" false widget_setting
expect_poll "a current widget shows with hideWhenCurrent off" true widget_visible
expect "the widget draws the calm icon with no count" '["refresh-cw", "calm", ""]' widget_drawn

# A rebuild publishes the cached snapshot, the failed check's, again, and a
# check brings the rows below back to the stand-ins' answers.
expect "disabling the updates plugin drops the written values" ok ipc shell setPluginEnabled vgs.updates false
expect "enabling the updates plugin again is allowed" ok ipc shell setPluginEnabled vgs.updates true
expect_poll "the rebuilt service publishes the cached failed check" '["attention", "triangle-alert", "warning", "5", "warning"]' widget_view
expect "a check after the rebuild starts" started ipc vgs.updates invoke check ''
expect_poll "the check publishes the pending count again" '["pending", "refresh-cw", "accent", "7", "accent"]' widget_view
expect_poll "the service is idle after the rebuild's check" idle updates_idle

# Control: a copy that checks per widget probes once per bar.
mkdir -- "$updates_control"
cat >"$updates_control/manifest.json" <<'JSON'
{ "schemaVersion": 1, "id": "acme.updates-control", "name": "Updates control", "version": "0.1.0", "author": "acme", "description": "A copy of the updates check that every widget runs itself", "kinds": ["bar-widget"], "entryPoints": { "bar-widget": "Widget.qml" }, "defaultSection": "right" }
JSON
control_command="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$updates_dir/bin/check" --vgshell "$updates_vgshell")"
cat >"$updates_control/Widget.qml" <<EOF
import QtQuick
import qs.Ui
import Quickshell.Io
BarWidget {
    property var shell: null
    Process {
        running: true
        command: $control_command
    }
}
EOF
# A new bar widget lands enabled and placed on discovery, so its widgets
# check as the scan builds them: the monitor and its bar come first and
# the count is read before the scan.
updates_output_reply="$(create_output "$updates_control_output")"
[[ $updates_output_reply == ok ]] || { fail "updates: the control output could not be created"; return 1; }
updates_output_active=true
expect_poll "the control monitor gets a bar" "$((monitors + 1))" bar_count
before="$(checks)"
rescan "rescan after adding the per-widget control answers ok"
expect_poll "the per-widget control lands enabled, as a new bar widget does" True plugin_enabled acme.updates-control
expect_poll "the scan's theme follow ends before the per-widget control checks" idle theme_idle
control_widgets() { ipc shell built | py_reply 'import json,sys; print(sum(1 for rows in json.load(sys.stdin).values() for r in rows if r["id"] == "acme.updates-control"))'; }
expect_poll "the control is built on every bar" "$((monitors + 1))" control_widgets
expect_poll "the control probes once per widget, not once per check" "$((before + monitors + 1))" checks
expect "disabling the per-widget control is allowed" ok ipc shell setPluginEnabled acme.updates-control false
updates_release_output
expect_poll "the control monitor's bar is gone" "$monitors" bar_count

# No manager detected: only the VGS rows remain.
use_identity none
before="$(checks)"
expect "a check with no package manager starts" started ipc vgs.updates invoke check ''
expect_poll "with no manager detected only the VGS rows remain" '["vgs", "plugins", "themes"]' updates_source_names
expect_poll "no package query ran" STEADY checks_settle_at "$before"

# Reuse the positive assertion, not a different predicate for the mutant.
# The packages must appear and the native box must still be readable.
if ! copy_tree updates-no-post-map-fit ||
   ! python3 -B "$source_repo/scripts/smoke/mutate.py" updates-no-post-map-fit "$sandbox"; then
  fail "the Updates growth control could not prepare its copy"
  return 1
fi
use_identity arch
stop_shell
start_shell "$sandbox/tree-updates-no-post-map-fit" "$smoke_log_dir/updates-fit-mutant-shell.log" || return 1
expect "the growth control opens Updates" ok ipc shell summon window vgs.updates '{}'
expect_poll "the growth control maps a real client" 1 window_count Updates
expect_poll "the growth control's package check ends" idle updates_idle
updates_mutant_before="$(one_window Updates)" || { fail "the control's initial box is unreadable"; return 1; }
click_in window:Updates window vgs.updates NavigationRow System || { fail "the growth control could not expand System"; return 1; }
expect_poll "System packages actually appear in the growth control" 2 updates_package_lines System
updates_growth_control() (
  failures=0 behaviour_failures=0
  updates_expect_growth "$updates_mutant_before" >"$smoke_log_dir/updates-fit-mutant-assertion.log"
  grep -Fc -- 'a row expanding after map grows the window at its original top and width: got False want True' \
    "$smoke_log_dir/updates-fit-mutant-assertion.log"
)
expect "control: with post-map placement disabled, the same growth assertion fails" 1 updates_growth_control
control_output "$smoke_log_dir/updates-fit-mutant-assertion.log"
stop_shell
start_shell "$repo" "$smoke_log_dir/updates-fit-restored-shell.log" || return 1

updates_abandon
smoke_row_abandon=()
