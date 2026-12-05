# A fixture plugin in the sandbox user directory: kind service plus a bar
# widget, naming every capability. Proves user-directory discovery, the
# service host, that each instance receives exactly the capabilities its
# manifest names, that a settings change reaches a running instance without
# a rebuild, and that every capability delivers its object and releases it
# on disable. The service registers through its capabilities once and
# answers IPC calls that drive the rest. The rows read the fixture's own
# properties back through readInstance, never the build records.
# A rescan answers with the scan revision its scan ends at, and the
# requirements reads follow a completion receipt for that revision.
# Its controls hold a scan behind a gate: the revision stays short of the
# one named and the listing keeps the last scan's state until the gate
# opens; a read without the receipt fails on that old state; a
# rescan queued behind a held scan that read the files before a change
# names the revision after it and reads the change; and a copy of the
# tree whose Registry names the revision before its scan, run as the
# guarded shell, is refused for naming the pre-request revision. A failed
# scan that ends before its reply is bound returns its scanner error.
# The stale-revision copy stops the row's shell and the row starts the
# sandbox's tree again after it.
# A disable calls the service's turnedOff() once; a rebuild after a source
# change and a shell stop call it never. Its control is a copy of the tree
# whose core calls it for every destroyed instance: the rebuild then leaves
# the fixture's mark.
# loads: shell/shell.qml shell/Hosts/ServiceHost.qml shell/Hosts/PluginSlot.qml -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan shell/Core/Registry.qml shell/Core/Plugins.qml -- loads past the mutation process the row runs
set -euo pipefail
fixture="$sandbox/src/acme.probe"
mkdir -p "$fixture"
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.probe/." "$fixture/"
# A second user plugin naming no capability, beside the fixture.
bare="$home/.config/vgshell/plugins/acme.bare"
mkdir -p "$bare"
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.bare/." "$bare/"
# The fixture reaches the user directory the way a user's plugin does:
# committed to a repository and installed with `vgshell plugin add`.
fixture_git() { "${sandbox_env[@]}" git -C "$fixture" -c user.name=smoke -c user.email=smoke@invalid "$@" >>"$sandbox/git.log" 2>&1; }
if ! fixture_git init -q || ! fixture_git add -A || ! fixture_git commit -q -m fixture; then fail "fixture repository: $(tail -n 3 "$sandbox/git.log")"; fi
add_out=""
# --yes answers the add question; the plugin has a bar widget, so add says
# it lands shown and writes its placement before the rescan.
if add_out="$("${shell_env[@]}" "$repo/bin/vgshell" plugin add --yes "file://$fixture" 2>>"$sandbox/ipc.log")" \
  && [[ $add_out == $'ok added=acme.probe path='"$home/.config/vgshell/plugins/acme.probe"$' config=written lands=shown\nshell=rescan-started' ]]; then
  ok "vgshell plugin add installs the fixture shown and rescans the shell"
else
  fail "vgshell plugin add: $add_out"
fi
# The added plugin, which has a bar widget, is placed in its default section
# and enabled with no further step (PluginLogic.landsShown); one without a
# widget, the bare fixture, stays disabled until enabled.
probe_listed() { ipc shell listPlugins | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin)["plugins"] if p["id"] == sys.argv[1]]; print(json.dumps([r[0]["enabled"], r[0]["placed"]]) if r else "absent")' "$1"; }
expect_poll "the installed fixture with a widget is enabled and placed with no further step" '[true, true]' probe_listed acme.probe
expect "the user-directory plugin without a widget is discovered disabled" False plugin_enabled acme.bare
expect "enabling the bare fixture is allowed" ok ipc shell setPluginEnabled acme.bare true
# The scan probes each declared command on the shell's PATH: `sh` is on
# every sandbox's, `vgs-smoke-absent` on none. listPlugins carries the
# states and `vgshell plugin list` names the missing one. It is optional, so
# enabling the fixture raises no requirement notice over the later rows.
bare_requirements() { ipc shell listPlugins | py_reply 'import json,sys; print(json.dumps([[r["name"], r["state"]] for p in json.load(sys.stdin)["plugins"] if p["id"] == "acme.bare" for r in p["requirements"]]))'; }
plugins_rescan() { # LABEL [REQUEST]
  local result
  local smoke_check_owner="$BASHPID" smoke_check_kind=scan-receipt smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  if result="$(scan_receipt "$1" "${2:-ipc}")"; then
    ok "$1"
  else
    fail "$1: $result"
    return 1
  fi
}
bare_present='[["sh", "present"], ["vgs-smoke-absent", "present"]]'
bare_absent='[["sh", "present"], ["vgs-smoke-absent", "missing"]]'
expect_poll "listPlugins reports each declared command's state" '[["sh", "present"], ["vgs-smoke-absent", "missing"]]' bare_requirements
bare_missing_line() { "${shell_env[@]}" "$repo/bin/vgshell" plugin list | grep -F 'missing acme.bare ' || true; }
expect "vgshell plugin list names the missing command" "missing acme.bare vgs-smoke-absent optional" bare_missing_line
# A command that appears on the shell's PATH is present after the next
# rescan, and missing again once it goes; the plugin's files did not
# change, so neither rescan builds anything. $shim leads the shell's PATH.
plugins_absent_owned=false
plugins_scanner_owned=false
plant_absent() {
  if [[ -e $shim/vgs-smoke-absent || -L $shim/vgs-smoke-absent ]]; then
    fail "plugins: optional tool already exists in the shim"
    return 1
  fi
  plugins_absent_owned=true
  printf '#!/bin/sh\nexit 0\n' >"$shim/vgs-smoke-absent" && chmod 755 "$shim/vgs-smoke-absent"
}
plugins_remove_absent() {
  [[ $plugins_absent_owned == true ]] || return 0
  rm -f -- "${shim:?}/vgs-smoke-absent" || return
  plugins_absent_owned=false
}
plugins_restore_scanner() {
  [[ $plugins_scanner_owned == true ]] || return 0
  : >"$scan_gate" || return
  cp -p -- "$scan_real" "$scan_bin" || return
  plugins_scanner_owned=false
}
plugins_abandon_tool() {
  local status=0
  plugins_restore_scanner || status=1
  plugins_remove_absent || status=1
  return "$status"
}
smoke_row_abandon=(plugins_abandon_tool)
if before="$(builds)"; then
  plant_absent
  if plugins_rescan "a rescan after the command appears starts"; then
    expect "the command on PATH is reported present after the rescan" "$bare_present" bare_requirements
  fi
  plugins_remove_absent
  if plugins_rescan "a rescan after the command goes starts"; then
    expect "the removed command is reported missing after the rescan" "$bare_absent" bare_requirements
  fi
  expect "a requirement's state change rebuilds nothing" "$before" builds
else
  fail "buildCount unreadable before the requirement rescan rows"
fi

service_built() { ipc shell built | py_reply 'import json,sys; d=json.load(sys.stdin); print(any(r["id"]=="acme.probe" and r["kind"]=="service" for r in d.get("service",[])))'; }
# Registry.listJson publishes PluginLogic.isPlaced even for disabled widgets.
plugin_placed() { ipc shell listPlugins | py_reply 'import json,sys; print(next((p["placed"] for p in json.load(sys.stdin)["plugins"] if p["id"]==sys.argv[1]), "absent"))' "$1"; }
read_widget() { ipc smoke readInstance "$(bar_key)" acme.probe "$1"; }
read_service() { ipc smoke readInstance service acme.probe "$1"; }
read_tick() { ipc smoke readInstance "$(bar_key)" acme.tick "$1"; }
expect_poll "the service host built the fixture service" True service_built
expect_widgets "the fixture widget joined the right section" '["acme.probe","acme.tick","vgs.clock","vgs.workspaces"]'
expect "the fixture widget can call its compositor capability" true read_widget hasCompositor
expect "the fixture widget's settings array stayed an array" true read_widget tagsAreArray
all_caps='"compositor,configure,cover,idle,ipc,lock,manifest,notifications,notify,polkit,run,screens,settings,shortcut,theme,tui"'
expect "the fixture widget's shell holds exactly what it named" "$all_caps" read_widget shellKeys
expect "the fixture service's shell holds exactly what it named" "$all_caps" read_service shellKeys
expect_poll "a plugin naming no capability receives none" '"manifest,settings"' ipc smoke readInstance service acme.bare shellKeys
# A service disabled and enabled again before the event loop turns, while
# Quickshell has not yet deleted the dropped host entry, runs as one
# instance (VGS-1288).
expect "a service disabled and enabled in one turn runs one instance" 1 ipc smoke reenablePlugin acme.bare service
expect_poll "a service disabled and enabled in one turn keeps one instance" 1 ipc smoke pluginInstances service acme.bare
# Its control is the shell started from a copy whose host never lets its
# slot go, so the dropped slot follows its plugin's key and builds the
# second instance.
if copy_tree unlatched-services \
  && python3 -B "$repo/scripts/smoke/mutate.py" unlatched-services "$sandbox"; then
  stop_shell
  start_shell "$sandbox/tree-unlatched-services" "$sandbox/unlatched-services.log" || fail "the unlatched service host shell starts"
  expect_poll "control: the unlatched service host builds the bare service" 1 ipc smoke pluginInstances service acme.bare
  expect "control: on a host that never lets its slot go, a service disabled and enabled in one turn runs two instances" 2 ipc smoke reenablePlugin acme.bare service
  stop_shell
  start_shell "$repo" "$sandbox/unlatched-services-restored.log" || fail "the shell starts after the unlatched service host control"
  expect_poll "the restored shell builds the bare service once" 1 ipc smoke pluginInstances service acme.bare
else
  fail "the unlatched service host control could not prepare its copy"
fi
expect "the fixture service reads the manifest default" '"probe"' read_service label
expect "a placed widget reads its plugins row" '"ddd d MMM  HH:mm"' read_tick format

active_ws() { hypr -j activeworkspace | py_reply 'import json,sys; print(json.load(sys.stdin)["id"])'; }

# A settings change reaches the running instance and builds nothing: the
# fixture's plugins[] row, which its service and its widget both read, then
# the clock's row.
if before="$(builds)"; then
  python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
p = sys.argv[1]
d = json.load(open(p))
d["plugins"] = [e for e in d.get("plugins", []) if e["id"] != "acme.probe"] + [{"id": "acme.probe", "label": "changed-service-setting"}]
json.dump(d, open(p + ".tmp", "w"), indent=2)
os.replace(p + ".tmp", p)
PY
  expect_poll "the running service received its changed setting" '"changed-service-setting"' read_service label
  expect_poll "the running widget received the same changed setting" '"changed-service-setting"' read_widget label
  expect "a service settings change rebuilds nothing" "$before" builds
  python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
p = sys.argv[1]
d = json.load(open(p))
d["plugins"] = [e for e in d.get("plugins", []) if e["id"] != "acme.tick"] + [{"id": "acme.tick", "format": "HH:mm:ss"}]
json.dump(d, open(p + ".tmp", "w"), indent=2)
os.replace(p + ".tmp", p)
PY
  expect_poll "the running widget received its changed plugins row" '"HH:mm:ss"' read_tick format
  expect "a widget settings change rebuilds nothing" "$before" builds
  python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
p = sys.argv[1]
d = json.load(open(p))
next(e for e in d["plugins"] if e["id"] == "vgs.clock")["clockFormat"] = "HH:mm:ss"
json.dump(d, open(p + ".tmp", "w"), indent=2)
os.replace(p + ".tmp", p)
PY
  expect_poll "Clock received its changed format" '"HH:mm:ss"' bar_clock_format
  clock_last="$(ipc smoke readDescendant "$(bar_key)" vgs.clock BarItem text)" || fail "clock text unreadable before seconds poll"
  clock_first="$clock_last"
  clock_changes=0
  clock_deadline=$(( $(now_ms) + 15000 ))
  while ((clock_changes < 2 && $(now_ms) < clock_deadline)); do
    if clock_now="$(ipc smoke readDescendant "$(bar_key)" vgs.clock BarItem text)" && [[ $clock_now != "$clock_last" ]]; then
      clock_changes=$((clock_changes + 1))
      clock_last="$clock_now"
    fi
    ((clock_changes >= 2)) || sleep 0.2
  done
  if ((clock_changes >= 2)); then ok "the shared clock ticks seconds for a seconds format"; else fail "clock text changed $clock_changes times before the deadline: first=$clock_first last=$clock_last"; fi
  expect "a Clock settings change rebuilds nothing" "$before" builds
else
  fail "buildCount unreadable before the settings rows"
fi

# Controls: bin/vgshell-scan, in the sandbox copy, held behind a gate file.
# gated_scanner PATH MODE makes PATH a vgshell-scan that touches
# $scan_started and then waits for $scan_gate, up to 60 s: before it scans
# when MODE is `before`, so the held scan reads the files the gate opens
# on. In `after`, the first scan reads before its gate opens and the
# queued scan waits for the row to read the state it inherited.
# The real scanner is kept in $scan_real,
# beside a link to the bin/lib it imports.
scan_bin="$repo/bin/vgshell-scan"
scan_real="$sandbox/plugins-scan-kept/vgshell-scan"
mkdir -p -- "$sandbox/plugins-scan-kept"
ln -sfn -- "$repo/bin/lib" "$sandbox/plugins-scan-kept/lib"
scan_gate="${sandbox:?}/plugins-scan-gate"
scan_started="${sandbox:?}/plugins-scan-started"
scan_asked="${sandbox:?}/plugins-scan-asked"
scan_opened="${sandbox:?}/plugins-scan-opened"
scan_queue_ready="${sandbox:?}/plugins-scan-queue-ready"
scan_queue_release="${sandbox:?}/plugins-scan-queue-release"
cp -p -- "$scan_bin" "$scan_real"
gated_scanner() { # PATH MODE
  local hold
  hold="$(printf ': >%q\nn=0\nwhile [ ! -e %q ] && [ "$n" -lt 600 ]; do sleep 0.1; n=$((n + 1)); done' "$scan_started" "$scan_gate")"
  case $2 in
    before) printf '#!/bin/sh\n%s\nexec %q "$@"\n' "$hold" "$scan_real" >"$1" ;;
    after)
      printf '#!/usr/bin/env bash\nif [[ $1 != --core ]]; then exec %q "$@"; fi\n' "$scan_real" >"$1"
      printf 'if [[ -e %q ]]; then\n  printf "started\\n" >%q\n  IFS= read -r -t %d release <>%q && [[ $release == open ]] || exit 2\n  exec %q "$@"\nfi\n' \
        "$scan_started" "$scan_queue_ready" "$((smoke_poll_bound_ms / 1000))" "$scan_queue_release" "$scan_real" >>"$1"
      printf 'out="$(%q "$@")"\nstatus=$?\n%s\nprintf "%%s\\n" "$out"\nexit "$status"\n' "$scan_real" "$hold" >>"$1" ;;
    *) fail "gated_scanner: refused: mode=$2 want=before|after"; return 1 ;;
  esac
}
scan_hold() { rm -f -- "${sandbox:?}/plugins-scan-gate" "${sandbox:?}/plugins-scan-started" "${sandbox:?}/plugins-scan-asked" "${sandbox:?}/plugins-scan-opened" "$scan_queue_ready" "$scan_queue_release"; }
scan_started_seen() { if [[ -e $scan_started ]]; then echo started; else echo waiting; fi; }
# true when the opener read the named scan unreached, else what it read.
scan_opened_short() { local read; read="$(cat -- "$scan_opened")" || return; if [[ $read == scan=* ]]; then echo true; else echo "read=$read"; fi; }
# While a row runs plugins_rescan, plugins_scan_ipc also writes each
# rescanPlugins reply to $scan_asked. scan_open_when_asked, in the
# background, opens the gate once that reply is in and scanRevision still
# reads short of the scan it names, and writes what it read to
# $scan_opened; at its bound it opens the gate all the same, so no scan
# stays held past the row.
scan_ipc_vgshell="$repo/bin/vgshell"
plugins_scan_ipc() {
  local reply status=0
  reply="$(ipc_via "$scan_ipc_vgshell" "$@")" || status=$?
  if [[ ${2:-} == rescanPlugins ]]; then printf '%s\n' "$reply" >"$scan_asked"; fi
  printf '%s\n' "$reply"
  return "$status"
}
# Keep the real reply private until the failed attempt has advanced the
# revision. The observer must retain an outcome before scanBind can run.
plugins_scan_after_completion() {
  local reply failures=0
  if ! reply="$(ipc "$@")" || [[ ! $reply =~ $scan_reply_pattern || ${BASH_REMATCH[1]} != ok ]]; then
    printf 'failed scan request could not start: %s\n' "$reply"
    return 1
  fi
  expect_poll "control: the failed scan advanced its revision before binding" landed scan_landed "${BASH_REMATCH[2]}" >&2 || return
  if ((failures != 0)); then echo 'failed scan did not complete before binding'; return 1; fi
  printf '%s\n' "$reply"
}
scan_open_when_asked() {
  local reply short queued
  for _ in $(seq 1 200); do
    if [[ -s $scan_asked ]] && reply="$(cat -- "$scan_asked")" && [[ $reply =~ $scan_reply_pattern ]]; then
      short="$(scan_landed "${BASH_REMATCH[2]}")" || short=unread
      printf '%s\n' "$short" >"$scan_opened"
      : >"$scan_gate"
      if [[ ${1:-} == queued ]]; then
        if IFS= read -r -t "$((smoke_poll_bound_ms / 1000))" -u "$scan_queue_ready_fd" queued && [[ $queued == started ]]; then
          (expect "the queued scan lists the planted command" "$bare_present" bare_requirements) >"$sandbox/plugins-queued-first.log" 2>&1
        fi
        printf 'open\n' >&"$scan_queue_release_fd"
      fi
      return
    fi
    sleep 0.05
  done
  echo unasked >"$scan_opened"
  : >"$scan_gate"
  if [[ ${1:-} == queued ]]; then printf 'open\n' >&"$scan_queue_release_fd"; fi
}

# The reply names the next revision, which stays unreached, and the
# listing keeps the last scan's state, while the scan is held.
scan_hold
plugins_scanner_owned=true
gated_scanner "$scan_bin" before
plant_absent
if held_before="$(ipc shell scanRevision)" && [[ $held_before =~ ^[0-9]+$ ]]; then
  expect "control held scan: the reply names the next scan revision" "ok scan=$((held_before + 1))" plugins_scan_ipc shell rescanPlugins
  expect_poll "control held scan: the held scanner has started" started scan_started_seen
  expect "control held scan: scanRevision stays short of the named scan while it is held" "$held_before" ipc shell scanRevision
  expect "control held scan: listPlugins keeps the last scan's state while it is held" "$bare_absent" bare_requirements
  : >"$scan_gate"
  expect_poll "control held scan: the scan let end reaches the named revision" landed scan_landed "$((held_before + 1))"
  expect "control held scan: the landed scan lists the planted command" "$bare_present" bare_requirements
else
  fail "control held scan: scanRevision unreadable: ${held_before:-}"
fi

# An unwaited assertion reads the last scan's state while the scan is held.
# Then a receipt for a request queued behind that scan releases the same
# assertion. The opener verifies the requested revision was still pending.
scan_hold
plugins_remove_absent
if scan_unwaited="$(plugins_scan_ipc shell rescanPlugins)" && [[ $scan_unwaited =~ $scan_reply_pattern && ${BASH_REMATCH[1]} == ok ]]; then
  ok "control unwaited: the rescan without its wait is accepted"
  (expect "the waited rescan lists the removed command missing" "$bare_absent" bare_requirements) >"$sandbox/plugins-unwaited.log" 2>&1
  expect "control: a rescan that does not wait reads the last scan's state while the scan is held" \
    "  FAIL  the waited rescan lists the removed command missing: got $bare_present" \
    grep -Fx -- "  FAIL  the waited rescan lists the removed command missing: got $bare_present" "$sandbox/plugins-unwaited.log"
  control_output "$sandbox/plugins-unwaited.log"
else
  fail "control unwaited: rescanPlugins answered $scan_unwaited"
fi
rm -f -- "${sandbox:?}/plugins-scan-asked"
scan_open_when_asked &
scan_opener=$!
if plugins_rescan "a rescan over a held scan waits for it" plugins_scan_ipc; then
  expect "the waited rescan lists the removed command missing" "$bare_absent" bare_requirements
fi
wait "$scan_opener" || true
expect "the gate opened while the scan the rescan named was unreached" true scan_opened_short

# A rescan asked for while a held scan runs is queued, and the scan that
# lands it is the queued one: the held scan here read the files before the
# command was planted, so a reply naming the held scan's end reads the
# command missing.
scan_hold
mkfifo -- "$scan_queue_ready" "$scan_queue_release"
exec {scan_queue_ready_fd}<>"$scan_queue_ready" {scan_queue_release_fd}<>"$scan_queue_release"
gated_scanner "$scan_bin" after
if busy_before="$(ipc shell scanRevision)" && [[ $busy_before =~ ^[0-9]+$ ]]; then
  expect "control busy: the held scan's reply names the next scan revision" "ok scan=$((busy_before + 1))" plugins_scan_ipc shell rescanPlugins
  expect_poll "control busy: the held scan has read the files" started scan_started_seen
  plant_absent
  rm -f -- "${sandbox:?}/plugins-scan-asked"
  scan_open_when_asked queued &
  scan_opener=$!
  if plugins_rescan "a rescan behind a held scan waits for the queued scan" plugins_scan_ipc; then
    expect "the queued scan lists the planted command" "$bare_present" bare_requirements
  fi
  wait "$scan_opener" || true
  expect "the rescan behind the held scan was queued for the revision after it" "busy scan=$((busy_before + 2))" cat -- "$scan_asked"
  expect "the gate opened while the queued scan was unreached" true scan_opened_short
  expect "control: reading the first completion instead of the queued one fails" \
    "  FAIL  the queued scan lists the planted command: got $bare_absent" \
    grep -Fx -- "  FAIL  the queued scan lists the planted command: got $bare_absent" "$sandbox/plugins-queued-first.log"
  if [[ -f $sandbox/plugins-queued-first.log ]]; then control_output "$sandbox/plugins-queued-first.log"; fi
else
  fail "control busy: scanRevision unreadable: ${busy_before:-}"
fi
exec {scan_queue_ready_fd}>&- {scan_queue_release_fd}>&-

# Fail one requirements scan while leaving auxiliary scanner calls alone.
# It still advances the revision. The receipt must carry the producer's
# error even when the request reply reaches the waiter after completion.
scan_failed_error='vgshell-scan exited 42 status=0'
expected_errors+=("ERROR qml: plugins: $scan_failed_error\$")
printf '#!/bin/sh\nif [ "$1" = --core ]; then exit 42; fi\nexec %q "$@"\n' "$scan_real" >"$scan_bin"
if scan_failed_before="$(ipc shell scanRevision)" && [[ $scan_failed_before =~ ^[0-9]+$ ]]; then
  scan_failed_status=0
  scan_failed_read="$(scan_receipt "control: completed failed scan" plugins_scan_after_completion)" || scan_failed_status=$?
  expect "control: the matched failed scan reports its producer error" \
    "1:scan $((scan_failed_before + 1)) failed: \"$scan_failed_error\"" printf '%s:%s\n' "$scan_failed_status" "$scan_failed_read"
else
  fail "failed scan control: scanRevision unreadable: $scan_failed_before"
fi
plugins_restore_scanner
plugins_remove_absent
if plugins_rescan "a rescan after the busy control's command goes"; then
  expect "the busy control's command reads missing again" "$bare_absent" bare_requirements
fi

# Control: a copy of the tree whose Registry names, for a scan it starts,
# the revision before that scan ends, run as the guarded shell over the
# held scanner, its gate open while it starts. The receipt observer must
# refuse the stale reply while the requirements still show the old state.
copy_tree rescan-current
if python3 -B "$repo/scripts/smoke/mutate.py" rescan-current "$sandbox"; then
  ok "the rescan control uses the current revision in its copy"
  gated_scanner "$sandbox/tree-rescan-current/bin/vgshell-scan" before
  scan_hold
  : >"$scan_gate"
  scan_ipc_vgshell="$sandbox/tree-rescan-current/bin/vgshell"
  if stop_shell && start_shell "$sandbox/tree-rescan-current" "$sandbox/plugins-rescan-current-qs.log"; then
    expect "control rescan-current: the copy is the guarded shell" true ipc shell guarded
    expect "control rescan-current: the copy's first scan reads the command missing" "$bare_absent" bare_requirements
    scan_hold
    plant_absent
    scan_current_status=0
    scan_current_read="$(scan_receipt "control rescan-current: the copy's rescan is accepted" plugins_scan_ipc)" || scan_current_status=$?
    expect "control: a Registry naming the revision before its scan is refused as stale" \
      '1:scanBind: refused: scan-bind=stale' printf '%s:%s\n' "$scan_current_status" "$scan_current_read"
    expect "control: a Registry naming the revision before its scan still lists the last scan's state" "$bare_absent" bare_requirements
    : >"$scan_gate"
    expect_poll "control rescan-current: the held scan lists the planted command once let end" "$bare_present" bare_requirements
  fi
  scan_ipc_vgshell="$repo/bin/vgshell"
  stop_shell || :
  start_shell "$repo" "$sandbox/plugins-restart-qs.log" || fail "the shell starts again after the rescan-current control"
  expect "the restarted shell lists the planted command" "$bare_present" bare_requirements
else
  fail "the rescan control could not set the current revision in its copy"
fi
plugins_remove_absent
smoke_row_abandon=()
if plugins_rescan "a rescan after the controls' command goes"; then
  expect "the controls' command reads missing again" "$bare_absent" bare_requirements
fi
scan_hold
unset -f plugins_rescan

# The fixture's turnedOff() makes the mark once it holds the mark's path.
off_mark="$sandbox/probe-turned-off"
off_source="$home/.config/vgshell/plugins/acme.probe/Service.qml"
off_marked() { if [[ -e $off_mark ]]; then echo present; else echo absent; fi; }
off_arm() { expect_poll "$1: the fixture service takes its Off mark" ok ipc acme.probe invoke off-mark "$off_mark"; }
off_rebuilt() { local now; now="$(builds)" || { echo unread; return; }; if [[ $now != "$1" ]]; then echo rebuilt; else echo same; fi; }
# A changed source file and a rescan rebuild the fixture's service.
off_rebuild() { # LABEL
  local before
  before="$(builds)" || { fail "$1: the build count is unread"; return 1; }
  printf '// %s\n' "$1" >>"$off_source"
  rescan "$1: the changed fixture rescans"
  expect_poll "$1: the fixture's service is built again" rebuilt off_rebuilt "$before"
}
cp -- "$off_source" "$sandbox/probe-service-original"
off_arm "before a rebuild"
off_rebuild "a rebuild"
expect "a rebuilt service is not told it was turned off" absent off_marked
off_arm "before a shell stop"
stop_shell
expect "a shell stop tells no service it was turned off" absent off_marked
if copy_tree turned-off-on-destroy \
  && python3 -B "$repo/scripts/smoke/mutate.py" turned-off-on-destroy "$sandbox"; then
  start_shell "$sandbox/tree-turned-off-on-destroy" "$sandbox/turned-off-on-destroy.log" || fail "the turned-off control shell starts"
  off_arm "control"
  off_rebuild "control rebuild"
  expect_poll "control: a core that calls turnedOff for every destroyed instance marks a rebuild" present off_marked
  stop_shell
  rm -f -- "${off_mark:?}"
else
  fail "the turned-off control could not prepare its copy"
fi
start_shell "$repo" "$sandbox/turned-off-restored.log" || fail "the shell starts after the turned-off control"
off_arm "before a disable"
expect "the fixture disables" ok ipc shell setPluginEnabled acme.probe false
expect_poll "a disabled plugin's service is told it was turned off" present off_marked
rm -f -- "${off_mark:?}"
expect "the fixture enables again" ok ipc shell setPluginEnabled acme.probe true
cp -- "$sandbox/probe-service-original" "$off_source"
rescan "the fixture's own source returns"
expect_poll "the fixture is enabled and placed again" '[true, true]' probe_listed acme.probe
off_arm "after the restore"
expect "an enable tells no service it was turned off" absent off_marked
unset -f off_marked off_arm off_rebuild off_rebuilt
