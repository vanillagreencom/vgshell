# Sourced by scripts/sandbox-shots.sh.

scene_updates_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.updates && tree_has shell/plugins/vgs.settings/PluginPage.qml "detailScreens"; }
scene_updates_plan() { scene_use setup-tab; need_setup updates; }

scene_updates_init() {
  # The Updates page with every tool it requires found. Setup keeps
  # its completed Tools rows. Each missing command is stood in by
  # a stand-in no step runs: the service reads the planted snapshot
  # (updates_snapshot_plant), so it starts no check, and it only looks the
  # review agents up on the PATH. The smoke set starts Updates turned off
  # with no snapshot, and turning it on then would start a check.
  updates_requirement_standins=()
  return 0
}

# updates_outcome_plant ENDED TITLE TEXT REMEDY: the last run's outcome.json
# as tui/pipeline.sh writes it, by rename so the service never reads half.
updates_outcome_plant() {
  python3 - "${home:?}/.local/state/vgshell/updates/outcome.json" "$@" <<'PY' || fail "planting the updates outcome failed"
import json, os, sys, time
name, ended, title, text, remedy = sys.argv[1:]
staged = name + ".shots"
with open(staged, "w") as output:
    json.dump({"version": 1, "ended": ended, "title": title, "text": text,
               "remedy": remedy, "endedAt": int(time.time() * 1000)}, output)
os.replace(staged, name)
PY
}

updates_last_run() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; v=json.load(sys.stdin).get("lastRun"); print(v["ended"] if isinstance(v, dict) else "none")'; }

updates_setup_reading() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = json.load(sys.stdin)
tools = [row for row in rows if row["key"] in ("required-tools", "optional-tools")]
if not tools or any(not row["chips"] for row in tools):
    print("pending")
elif any(row["chips"][0][0] != "Done" for row in tools):
    print(json.dumps(tools))
else:
    access = next((row for row in rows if row["key"] == "autoAccess"), None)
    if access is None:
        print("tools ready")
    else:
        print(" / ".join(button["text"] for button in access["buttons"] if button["enabled"]))'
}

updates_auto_time() {
  ipc smoke invokeInstance "$settings_kind" vgs.settings fieldChoice '{"id":"vgs.updates","key":"autoTime"}' |
    py_reply 'import json,sys; text=sys.stdin.read().strip(); print(json.loads(text)["value"] if text.startswith("{") else text)'
}

updates_access_step() {
  status_row vgs.updates autoAccess | py_reply 'import json,sys; print(json.load(sys.stdin)["setup"])'
}

updates_auto_settings() { # MODE
  local box
  expect "the time is hidden while Auto update is off" absent updates_auto_time
  shots_baseline_safety expect "the schedule fixture turns Auto update on" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.updates","key":"autoUpdate","value":true}'
  expect_poll "the daily time reads its default" 03:00 updates_auto_time
  park_pointer
  take "updates-$1-settings-on"
  box="$(surface_box "$settings_surface")" || return 1
  record_item "updates-$1-settings-on" "$box"
  settings_setup
  expect_poll "Setup offers access for Auto update" "Set up access" updates_setup_reading
  expect "the access step is optional" optional updates_access_step
  settings_scroll_to 0 || return 1
  take "updates-$1-setup"
  box="$(surface_box "$settings_surface")" || return 1
  record_item "updates-$1-setup" "$box"
  settings_tab_click Settings || return 1
  expect_poll "Settings returns after the access shot" Settings settings_tab_text
  shots_baseline_safety expect "the schedule fixture turns Auto update off" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.updates","key":"autoUpdate","value":false}'
  expect_poll "the daily time is hidden again" absent updates_auto_time
}

updates_auto_notice() { # MODE COUNT
  local dir="$home/.local/state/vgshell/updates/auto" box name="updates-$1-auto"
  if [[ $2 == 7 ]]; then name+="-seven"; fi
  python3 - "$dir" "$2" <<'PY' || return 1
import json, pathlib, sys, time
folder = pathlib.Path(sys.argv[1])
run = "shots-1"
log = folder / run / "update.log"
log.parent.mkdir(parents=True)
now = int(time.time() * 1000)
packages = [dict(name=name, source="aur", pending=True, result=result, cause=cause)
            for name, result, cause in [
                ("vsys-bin", "excluded", "The review did not give a clean verdict."),
                ("example-git", "build-failed", "The build failed."),
                ("example-tools", "test-failed", "The package tests failed."),
                ("example-cli", "excluded", "Depends on vsys-bin."),
                ("example-docs", "build-failed", "The build failed."),
                ("example-qt", "test-failed", "The package tests failed."),
                ("example-utils", "excluded", "The review was interrupted.")][:int(sys.argv[2])]]
mise = dict(status="failed", cause="The download timed out.", exit=1)
log.write_text("Auto update\n" + "".join("{name} {result} {cause}\n".format(**row) for row in packages)
               + "mise {status} {cause}\n".format(**mise))
result = dict(run=run, startedAt=now-900000, endedAt=now-720000, status="finished", cause="",
              packages=packages, unchanged=len(packages), incomplete=False, snapshot="taken", restart=False, log=run+"/update.log", mise=mise)
(folder / "outcome.json").write_text(json.dumps(result))
PY
  ipc smoke invokeInstance service vgs.updates readAutoOutcome '' >/dev/null || return 1
  expect_poll "the notice offers the bound log" '"See log"' ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto linkText
  expect_poll "the notice counts the unchanged packages" "\"Last Auto update left $2 packages unchanged\"" ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto title
  if tree_has shell/plugins/vgs.updates/UpdatesLogic.js 'lines.push("mise tools: "'; then
    expect_poll "the notice shows the failed mise update" '"danger"' ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto tone
  fi
  park_pointer
  take "$name"
  box="$(surface_box window:Updates)" || return 1
  record_item "$name" "$box"
  rm -f -- "$dir/outcome.json" "$dir/shots-1/update.log"
  rmdir -- "$dir/shots-1" "$dir"
  ipc smoke invokeInstance service vgs.updates readAutoOutcome '' >/dev/null || return 1
  expect_poll "the notice fixture is gone" false ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto visible
}

scene_updates() { # MODE
  local command commands at fixture box power_fixture=false
  devices_ready updates-shot || return 0
  updates_requirement_standins=()
  commands="$(python3 -c 'import json,sys; print("\n".join(r["command"] for r in json.load(open(sys.argv[1]))["requirements"] if "command" in r))' "$repo/shell/plugins/vgs.updates/manifest.json")" ||
    fail "the Updates requirements are unreadable"
  while IFS= read -r command; do
    [[ -n $command && $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || fail "the $command stand-in is not written"
    updates_requirement_standins+=("$command")
  done <<<"$commands"
  if tree_has shell/plugins/vgs.updates/manifest.json '"org.freedesktop.UPower"' && [[ $(power_bus_has org.freedesktop.UPower) == false ]]; then
    power_start_mocks shots-updates
    power_fixture=true
  fi
  updates_snapshot_plant
  tree_rescan "the Updates requirement stand-ins are scanned"
  expect "enabling vgs.updates for its page shots is allowed" ok ipc shell setPluginEnabled vgs.updates true
  expect_poll "the updates service reads the planted snapshot" 6 updates_pending
  expect "the updates service runs no check" False updates_checking
  close_notices
  expect "the Settings window opens for the Updates page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Updates page" 1 settings_count
  setup_tab_page vgs.updates
  park_pointer
  settings_setup
  expect_poll "Setup shows completed tools with no access request" "tools ready" updates_setup_reading
  expect "Setup has no warning with Auto update off" clear setup_tab_warning
  settings_tab_click Settings || return 1
  expect_poll "Settings returns after the tools reading" Settings settings_tab_text
  take "updates-$1-settings"
  box="$(surface_box "$settings_surface")" || return 1
  record_item "updates-$1-settings" "$box"
  if tree_has shell/plugins/vgs.updates/manifest.json '"autoTime"'; then
    updates_auto_settings "$1" || fail "the Auto update setting shots failed"
  fi
  page_details
  at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" || at=""
  [[ $at == "["* ]] || fail "the Updates Details tab did not scroll to its top: ${at:-no reply}"
  park_pointer
  expect "Setup has no warning before the Details shot" clear setup_tab_warning
  take "updates-$1-details"
  settings_close
  # The window after a run that stopped with nothing left to do.
  updates_outcome_plant stopped "Update stopped during System packages" "Nothing after it ran." ""
  ipc smoke invokeInstance service vgs.updates readOutcome '' >/dev/null || fail "the updates service could not read the planted outcome"
  expect_poll "the updates service publishes the stopped run" stopped updates_last_run
  expect "the Updates window opens after a stopped run" ok ipc shell summon window vgs.updates '{}'
  expect_poll "the Updates window maps after a stopped run" open updates_window
  park_pointer
  take "updates-$1-window"
  box="$(surface_box window:Updates)" || return 1
  record_item "updates-$1-window" "$box"
  if tree_has shell/plugins/vgs.updates/Service.qml 'function readAutoOutcome()'; then
    updates_auto_notice "$1" 3 || fail "the Auto update notice shot failed"
    updates_auto_notice "$1" 7 || fail "the seven-package Auto update notice shot failed"
  fi
  # A refresh can replace the cache while the window is open. Build the
  # partial check from the known packages with a fresh timestamp.
  fixture="$(python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" <<'PY'
import json, sys, time
with open(sys.argv[1]) as source:
    snapshot = json.load(source)
snapshot["checkedAt"] = int(time.time() * 1000)
for row in snapshot["sources"]:
    row["checkedAt"] = snapshot["checkedAt"]
aur = next(row for row in snapshot["sources"] if row["source"] == "aur")
aur["unchecked"] = 2
print(json.dumps({"args": [json.dumps(snapshot)]}))
PY
)" || fail "the partial AUR fixture is unreadable"
  expect "Updates reads the partial AUR check" true ipc smoke invokeInstanceArgs service vgs.updates acceptCache "$fixture"
  expect_poll "Updates keeps the known updates" 6 updates_pending
  click_in window:Updates window vgs.updates NavigationRow AUR || fail "the AUR row did not open"
  expect_poll "the AUR row lists the known update" True updates_aur_visible
  take "updates-$1-aur"
  box="$(surface_box window:Updates)" || fail "the Updates window box is unreadable"
  record_item "updates-$1-aur" "$box"
  expect "the Updates window hides" ok ipc shell hide window vgs.updates
  expect_poll "the Updates window is gone" closed updates_window
  rm -f -- "${home:?}/.local/state/vgshell/updates/outcome.json"
  ipc smoke invokeInstance service vgs.updates readOutcome '' >/dev/null || fail "the updates service could not drop the planted outcome"
  expect_poll "the updates service drops the planted outcome" none updates_last_run
  expect "the updates service ran no check" False updates_checking
  for command in "${updates_requirement_standins[@]}"; do
    rm -f -- "${shim:?}/$command"
  done
  if "$power_fixture"; then power_stop_mocks; fi
  tree_rescan "the Updates requirement stand-ins are removed"
}

updates_aur_visible() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
print(any(row.get("role") == "itemCode" and row.get("text", "").startswith("vsys-bin ")
          and row["visible"] and row["displayedOwner"] for row in json.load(sys.stdin)))'
}
