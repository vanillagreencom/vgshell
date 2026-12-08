# Sourced by scripts/sandbox-shots.sh.

scene_updates-flyout_ships() { ships_plugin vgs.updates; }

scene_updates-flyout_setup() {
      # Each requirement command the shell does not find is stood in, as
      # scene_updates does, so the window is the one a machine with its
      # tools draws. The fresh cache keeps the startup check from running.
      local commands command
      commands="$(python3 -c 'import json,sys; print("\n".join(r["command"] for r in json.load(open(sys.argv[1]))["requirements"] if "command" in r))' "$repo/shell/plugins/vgs.updates/manifest.json")" ||
        fail "the Updates requirements are unreadable"
      while IFS= read -r command; do
        [[ -n $command && $(shell_resolves "$command") == none ]] || continue
        printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || fail "the $command stand-in is not written"
      done <<<"$commands"
      updates_snapshot_plant
      tree_rescan "the Updates flyout capture fixture is scanned"
      expect "Updates enables for its flyout pictures" ok ipc shell setPluginEnabled vgs.updates true
      expect_poll "Updates reads its flyout cache" 6 updates_pending
      close_notices
}

updates_flyout_connectivity() {
  "${shell_env[@]}" busctl --system call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.DBus.Mock UpdateProperties 'sa{sv}' org.freedesktop.NetworkManager 1 Connectivity u "$1"
}

updates_flyout_refresh_stamp() { ipc smoke readInstance service vgs.updates failedAt; }

updates_flyout_admission() {
  local stamp
  stamp="$(updates_flyout_refresh_stamp)" || return
  # A previous mode can already have published offline and idle.
  if [[ ! $stamp =~ ^[0-9]+$ || $stamp == "$1" ]]; then echo pending; return; fi
  ipc vgs.updates invoke status '' | py_reply 'import json,sys; v=json.load(sys.stdin); print("offline-idle" if v.get("admission")=="offline" and v.get("checking") is False else "pending")'
}

# The service writes only the status keys that differ from what it last
# published (UpdatesLogic.statusWrites over its `reported` record), and the
# flyout fixtures below write the held status behind it. After a mode's
# fixtures the held status says admission "online" while the service's
# record still says "offline", so the next mode's offline refresh writes no
# admission and the status read never sees it. Put the service's own last
# publication back first, so each key the refresh decides reaches the status.
# Each value goes inside an object (Probe.qml heldStatusSetWrapped), as
# docs/architecture/runtime.md § Process sends a list such as `sources` or
# an empty `rebootNotices`. A failed publication fails the scene in either
# baseline side, as heldStatusSet's does.
updates_flyout_status_resync() {
  local published key value
  published="$(ipc smoke readInstance service vgs.updates reported | py_reply 'import json,sys
v=json.load(sys.stdin)
if not isinstance(v, dict) or not v: sys.exit("the service has published nothing")
for key, value in v.items(): print(key + "\t" + json.dumps({"value": value}, separators=(",",":")))')" &&
    [[ $published == *$'\t'* ]] || { fail "the Updates service's published status is unreadable: ${published:-empty}"; return 1; }
  while IFS=$'\t' read -r key value; do
    shots_baseline_safety expect "the held Updates status takes back the service's published $key" ok ipc smoke heldStatusSetWrapped "$key" "$value"
  done <<<"$published"
}

updates_flyout_open_offline() {
  local connectivity stamp before="$failures" result=0
  updates_flyout_status_resync && ((failures == before)) || return 1
  connectivity="$("${shell_env[@]}" busctl --system --json=short get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Connectivity | py_reply 'import json,sys; v=json.load(sys.stdin); print(v["data"] if v.get("type")=="u" else "unreadable")')" &&
    [[ $connectivity =~ ^[0-4]$ ]] || { fail "the Updates NetworkManager fixture's Connectivity is unreadable"; return 1; }
  stamp="$(updates_flyout_refresh_stamp)" &&
    [[ $stamp =~ ^(-1|[0-9]+)$ ]] || { fail "the Updates refresh stamp is unreadable"; return 1; }

  if updates_flyout_connectivity 1; then
    if ! expect "Updates opens for its flyout pictures" ok ipc shell summon window vgs.updates '{}' ||
        ((failures != before)) ||
        ! expect_poll "the flyout refresh finishes offline before any package check" offline-idle updates_flyout_admission "$stamp" ||
        ((failures != before)); then
      # If the stop cannot be proved, keep the mock offline until the
      # enclosing screenshot world tears it down.
      stop_shell || return 1
      result=1
    fi
  else
    fail "the Updates NetworkManager fixture did not become offline"
    result=1
  fi
  updates_flyout_connectivity "$connectivity" || { fail "the Updates NetworkManager fixture's Connectivity could not be restored"; return 1; }
  return "$result"
}

updates_flyout_snapshot() {
  local current reply
  # The probe wraps the arguments in an object for qs IPC. Archived
  # services expose acceptText with an extra cached flag.
  current="$(py_reply 'import json,sys; print(json.dumps({"args": json.load(sys.stdin)["args"][:1]}))' <<<"$1")" || return
  reply="$(ipc smoke invokeInstanceArgs service vgs.updates acceptCache "$current")" || return
  if [[ $reply == no-function ]]; then
    ipc smoke invokeInstanceArgs service vgs.updates acceptText "$1"
  else
    printf '%s\n' "$reply"
  fi
}

updates_flyout_check_state() { # SNAPSHOT STATE
  "$node_bin" - "$repo" "$1" "$2" <<'JSCHECK'
const path = require("node:path");
const [tree, wrapped, state] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const logic = load(path.join(tree, "shell/plugins/vgs.updates/UpdatesLogic.js"), { "qs.Commons 1.0": { PageReference } });
const snapshot = JSON.parse(JSON.parse(wrapped).args[0]);
const failure = state === "retry" ? "compare=http status=429 url=fixture" : "";
const admission = state === "unavailable" ? "unavailable" : "online";
console.log(JSON.stringify(logic.checkState(snapshot, false, snapshot.checkedAt, 0, failure, admission)));
JSCHECK
}

updates_flyout_view_state() { # HOST
  ipc smoke readInstance "$1" vgs.updates values | py_reply 'import json,sys; v=json.load(sys.stdin); print(v["admission"], v["checkState"]["tone"], v["checking"])'
}

updates_flyout_retry_page() { # MODE CHECK_STATE
  local hint at before="$failures"
  hint="$(py_reply 'import json,sys; print(json.load(sys.stdin)["hint"])' <<<"$2")" || return 1
  expect "Settings opens the Updates check status in Details" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.updates","tab":"Details/checkState"}'
  shots_baseline_safety expect_poll "the Settings window maps for the Updates retry" 1 settings_count
  shots_baseline_safety expect_poll "Settings shows Updates Details" '"vgs.updates/Details"' ipc smoke readInstance "$settings_kind" vgs.settings shownPage
  # Opening this page can summon the reboot-notice choice. Dismiss that
  # panel without choosing so the Check status remains visible.
  shots_baseline_safety expect "the Updates choice panel hides for the Check status shot" ok ipc shell hide panel vgs.updates
  shots_baseline_safety expect_poll "the Updates choice panel is gone" absent ipc smoke readInstance panel vgs.updates problem
  at="$(ipc smoke revealText "$settings_kind" vgs.settings DisplayedText "$hint")" || at=unreadable
  [[ $at =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "the Updates retry hint is not in the Settings viewport: $at"
  if [[ $failures == "$before" ]]; then
    take "updates-flyout-$1-retry-settings"
    record_item "updates-flyout-$1-retry-settings" "$(surface_box "$settings_surface")"
  fi
  settings_close
}

updates_flyout_disabled_tip() { # SHOT
  local reason at x y before="$failures"
  reason="$(ipc smoke itemValues window vgs.updates Button text,disabledReason,lock.locked | py_reply 'import json,sys
buttons = [row for row in json.load(sys.stdin) if row["text"] == "Update all"]
print(buttons[0]["disabledReason"] if len(buttons) == 1 and buttons[0]["lock.locked"] else "")')" &&
    [[ -n $reason ]] || { fail "Update all has no locked reason for its screenshot"; return 1; }
  # A floating Wayland window does not know its desktop origin. Use its
  # compositor position, and observe hover on this reason's actual tooltip.
  at="$(window_point window:Updates window vgs.updates Button 'Update all')" && read -r x y <<<"$at" ||
    { fail "the Update all button's screen position is unreadable"; return 1; }
  hover "$((x - 6))" "$y" && hover "$x" "$y" || { fail "the Update all hover could not be sent"; return 1; }
  shots_baseline_safety expect_poll "the pointer reaches the Update all reason" true ipc smoke readMatchingDescendant window vgs.updates Tooltip text "$reason" pointerResting
  if [[ $failures == "$before" ]]; then
    shots_baseline_safety expect_poll "Update all shows its disabled reason" true ipc smoke readMatchingDescendant window vgs.updates Tooltip text "$reason" opened
  fi
  if [[ $failures == "$before" ]]; then take_posed "$1"; fi
  park_pointer
}

updates_flyout_unavailable_tip() { # MODE
  local bar old_box before="$failures"
  bar="$(bar_key)" && [[ -n $bar ]] || { fail "the Updates bar is unreadable"; return 1; }
  old_box="$(ipc smoke instanceGeometry "$bar" vgs.updates)" || return 1
  if [[ $old_box == absent ]]; then
    expect "Updates is placed for its unavailable tooltip" ok ipc shell setPluginPlaced vgs.updates true
  fi
  shots_baseline_safety expect_poll "the bar widget reads the unavailable admission" 'unavailable warning False' updates_flyout_view_state "$bar"
  if [[ $failures == "$before" ]] && hover_widget "the pointer rests on the Updates widget" vgs.updates; then
    shots_baseline_safety expect_poll "the unavailable Updates tooltip opens" true tooltip_opened vgs.updates
    if [[ $failures == "$before" ]]; then take_posed "updates-flyout-$1-unavailable-tooltip"; fi
  fi
  park_pointer
  if [[ $old_box == absent ]]; then
    expect "Updates restores its bar placement after the tooltip" ok ipc shell setPluginPlaced vgs.updates false
  fi
}

# Capture the production flyout over status fixtures, then the window and
# terminal plan before an Update that adds the system step.
scene_updates-flyout() { # MODE
  local mode="$1" state values key value check_state before
  devices_ready updates-flyout || return 0
  expect "the Updates provider is held for flyout pictures" held ipc smoke holdStatus service vgs.updates
  shots_baseline_safety updates_flyout_open_offline || return 1
  expect_poll "the Updates flyout maps" open updates_window
  for state in checking available current failed retry unavailable; do
    before=$failures
    values="$(python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" "$state" <<'PYSTATE'
import json, sys, time
snapshot = json.load(open(sys.argv[1]))
state = sys.argv[2]
now = int(time.time() * 1000) - 60000
rows = snapshot["sources"]
for row in rows:
    row.update(label={"pacman":"System", "aur":"AUR", "flatpak":"Flatpak", "mise":"mise", "vgs":"VGS", "plugins":"Plugins", "themes":"Themes"}[row["source"]], checkedAt=now)
    row["packages"] = []
    if state == "current": row["count"] = 0
    if row["source"] == "vgs" and state != "current": row.update(count=0, note={"kind":"aurUpgrade"})
    if state == "failed" and row["source"] == "pacman": row.update(count=None, error="exit=1 connection refused")
values = {"snapshot":{"args":[json.dumps({"checkedAt":now, "error":None, "sources":rows}), True]}, "admission":"unavailable" if state=="unavailable" else "online", "checking":state=="checking", "pending":sum(r["count"] or 0 for r in rows), "lastCheck":now}
if state in {"checking", "available", "current"}:
    values["checkState"] = {"tone":"ok", "text":"Up to date"}
for key, value in values.items(): print(key + "\t" + json.dumps(value, separators=(",",":")))
PYSTATE
)" || { fail "the flyout status fixture is unreadable"; return; }
    while IFS=$'\t' read -r key value; do
      if [[ $key == snapshot ]]; then
        expect "the $state flyout fixture reads its snapshot" true updates_flyout_snapshot "$value"
        if [[ $state == failed || $state == retry || $state == unavailable ]]; then
          check_state="$(updates_flyout_check_state "$value" "$state")" || { fail "the $state check state is unreadable"; return 1; }
        fi
      else
        expect "the $state flyout fixture writes $key" ok ipc smoke heldStatusSet "$key" "$value"
      fi
    done <<<"$values"
    if [[ $state == failed || $state == retry || $state == unavailable ]]; then
      expect "the $state flyout fixture writes its product check state" ok ipc smoke heldStatusSet checkState "$check_state"
    fi
    expect_poll "the $state flyout draws its sources" open updates_window
    case $state in
      retry) shots_baseline_safety expect_poll "the Updates window reads the failed check" 'online danger False' updates_flyout_view_state window ;;
      unavailable) shots_baseline_safety expect_poll "the Updates window reads the unavailable admission" 'unavailable warning False' updates_flyout_view_state window ;;
    esac
    [[ $failures == "$before" ]] || continue
    park_pointer
    take "updates-flyout-$mode-$state"
    record_item "updates-flyout-$mode-$state" "$(surface_box window:Updates)"
    case $state in
      retry)
        updates_flyout_disabled_tip "updates-flyout-$mode-retry-disabled"
        updates_flyout_retry_page "$mode" "$check_state" ;;
      unavailable)
        updates_flyout_disabled_tip "updates-flyout-$mode-unavailable-disabled"
        updates_flyout_unavailable_tip "$mode" ;;
    esac
  done
  updates_system_first_shots "$mode"
  expect "Updates closes after its flyout pictures" ok ipc shell hide window vgs.updates
  updates_plan_shot "$mode"
}

# The window before an Update that adds the system step: 123 system
# updates, one AUR package the system step joins and the VGS row's
# aurUpgrade note, then the same rows under a failed run's last-run
# banner. The banner's outcome has the shape the captured tree's pipeline
# writes for a failed shell restart: a title apart from its sentence where
# the pipeline stores one, else the one sentence the older pipeline wrote.
updates_system_first_shots() { # MODE
  local mode="$1" titled=false state values key value
  ! tree_has shell/plugins/vgs.updates/tui/pipeline.sh 'version: 1, ended, title' || titled=true
  for state in available banner; do
    values="$(python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" "$state" "$titled" <<'PYSYSTEMFIRST'
import json, sys, time
snapshot = json.load(open(sys.argv[1]))
state, titled = sys.argv[2], sys.argv[3] == "true"
now = int(time.time() * 1000) - 60000
rows = snapshot["sources"]
for row in rows:
    row.update(label={"pacman":"System", "aur":"AUR", "flatpak":"Flatpak", "mise":"mise", "vgs":"VGS", "plugins":"Plugins", "themes":"Themes"}[row["source"]], checkedAt=now, error=None, packages=[])
    if row["source"] == "pacman": row["count"] = 123
    elif row["source"] == "aur": row.update(count=1, packages=[{"name":"sample-package", "old":"1.0", "new":"2.0"}])
    elif row["source"] == "vgs": row.update(count=0, note={"kind":"aurUpgrade"}, packages=[{"name":"vgshell-git", "old":"0.1.0", "new":"0.2.0"}])
    else: row["count"] = 0
outcome = ({"version":1, "ended":"failed", "title":"VGS could not restart", "text":"Restart the computer when you are ready.", "remedy":"computer-restart", "endedAt":now}
           if titled else {"ended":"failed", "text":"VGS could not restart. Restart the computer when you are ready."})
values = {"snapshot":{"args":[json.dumps({"checkedAt":now, "error":None, "sources":rows}), True]}, "admission":"online", "checking":False,
          "pending":sum(r["count"] or 0 for r in rows), "lastCheck":now, "checkState":{"tone":"ok", "text":"Updates available"},
          "lastRun":outcome if state == "banner" else None}
for key, value in values.items(): print(key + "\t" + json.dumps(value, separators=(",",":")))
PYSYSTEMFIRST
)" || { fail "the system-first status fixture is unreadable"; return; }
    while IFS=$'\t' read -r key value; do
      if [[ $key == snapshot ]]; then
        expect "the $state system-first fixture reads its snapshot" true updates_flyout_snapshot "$value"
      else
        expect "the $state system-first fixture writes $key" ok ipc smoke heldStatusSet "$key" "$value"
      fi
    done <<<"$values"
    expect_poll "the $state system-first window draws its sources" open updates_window
    park_pointer
    take "updates-$mode-$state"
    record_item "updates-$mode-$state" "$(surface_box window:Updates)"
  done
  expect "the system-first pictures clear the last run" ok ipc smoke heldStatusSet lastRun null
}

# The terminal's plan for an Update of VGS alone that adds the system
# step, stopped at the pipeline's own start question. The captured tree's
# tui/update-source.sh runs over a tree whose bin/vgshell answers the
# plan's reads: pacman with paru, 123 system updates, vgshell-git to
# rebuild and snapshots off. Its other files link the captured tree.
updates_plan_shot() { # MODE
  local mode="$1" world="$sandbox/updates-plan-$1" tool
  terminal_world_style "$world" || { fail "the Updates plan terminal colours could not be rendered"; return; }
  mkdir -p -- "$world/tree/bin" "$world/runs" && mkdir -m 700 -- "$world/rt" &&
    ln -s -- "$repo/shell" "$world/tree/shell" && ln -s -- "$repo/bin/lib" "$world/tree/bin/lib" ||
    { fail "the Updates plan tree is not made"; return; }
  cat >"$world/tree/bin/vgshell" <<'PLANVGSHELL'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "pkg review-run") mktemp -d "$PLAN_RUNS/run.XXXXXX" ;;
  "plugin settings") printf '%s\n' '{"intervalHours":6,"hideWhenCurrent":false,"aurCommand":"","snapshot":"off","trustPluginUpdates":false,"placement":"center"}' ;;
  "pkg detect") printf '%s\n' '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"}],"sources":[]}' ;;
  "self status") printf '%s\n' '{"version":"0.1.0","method":"package","package":"vgshell-git","current":"0.1.0.r1.gabc1234","latest":"0.1.0.r2.gdef5678","behind":true,"step":"rebuild","reason":null,"error":null}' ;;
  "pkg plan") [[ ${4:-} == pacman ]] && printf '%s\n' '{"manager":"pacman","binary":"pacman","action":"upgrade","elevate":true,"steps":[["pacman","-Syu"]],"elevator":{"ok":true,"command":"sudo"}}' ;;
  "pkg check") [[ ${5:-} == pacman ]] && printf '%s\n' '[{"source":"pacman","count":123,"packages":[],"checkedAt":"x","error":null}]' ;;
  *) printf 'vgshell: refused: fixture=unanswered args=%s\n' "$*" >&2; exit 70 ;;
esac
PLANVGSHELL
  chmod 755 "$world/tree/bin/vgshell" || { fail "the Updates plan vgshell is not made"; return; }
  # Nothing before the question elevates or touches a package manager; a
  # pipeline that did would meet these, never the host's.
  for tool in sudo doas run0 pacman paru yay; do
    printf '#!/bin/sh\nexit 1\n' >"$world/bin/$tool" && chmod 755 "$world/bin/$tool" || { fail "the $tool stand-in is not written"; return; }
  done
  terminal_world_gum "$world" confirm || return
  terminal_shot "$world" "updates-$mode-plan" org.vgs.tui 'Update VGS' \
    env XDG_RUNTIME_DIR="$world/rt" PLAN_RUNS="$world/runs" VGS_TUI_LIB="$world/tree/bin/lib/tui.sh" VGS_PLUGIN_ID=vgs.updates \
    "$BASH" "$repo/shell/plugins/vgs.updates/tui/update-source.sh" vgs || return
}
