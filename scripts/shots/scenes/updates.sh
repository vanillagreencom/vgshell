# Sourced by scripts/sandbox-shots.sh.

scene_updates_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.updates && tree_has shell/plugins/vgs.settings/PluginPage.qml "detailScreens"; }
scene_updates_plan() { scene_use needs-attention; need_setup updates; }

scene_updates_init() {
  # The Updates page with every required tool found. A before tree keeps
  # the completed Tools rows. Each missing command is stood in by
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

updates_required_tools() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
plugins = [row for row in json.load(sys.stdin) if row["id"] == "vgs.updates"]
tools = [tool for plugin in plugins for tool in plugin["requirements"] if not tool["optional"]]
print("ready" if tools and all(tool["state"] == "present" for tool in tools) else "pending")'
}

updates_setup_reading() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = json.load(sys.stdin)
tools = [row for row in rows if row["key"] in ("required-tools", "optional-tools")]
access = [row for row in rows if row["key"] == "autoAccess"]
if sys.argv[1] == "true" and (not tools or any(not row["chips"] or row["chips"][0][0] != "Done" for row in tools)):
    print("pending")
elif not access:
    print("tools ready")
elif len(access) == 1:
    print(" / ".join(button["text"] for button in access[0]["buttons"] if button["enabled"]))
else:
    print("duplicate access rows")' "$has_setup_tab"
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
  if ! "$has_setup_tab"; then
    expect_poll "Settings offers access beside Auto update" "Set up access" updates_setup_reading
    expect "the access step is optional" optional updates_access_step
    expect_poll "the access action is drawn beside the schedule" true ipc smoke readMatchingDescendant "$settings_kind" vgs.settings StepButton text "Set up access" enabled
  fi
  park_pointer
  take "updates-$1-settings-on"
  box="$(surface_box "$settings_surface")" || return 1
  record_item "updates-$1-settings-on" "$box"
  if "$has_setup_tab"; then
    page_setup
    expect_poll "Setup offers access for Auto update" "Set up access" updates_setup_reading
    expect "the access step is optional" optional updates_access_step
    settings_scroll_to 0 || return 1
    take "updates-$1-setup"
    box="$(surface_box "$settings_surface")" || return 1
    record_item "updates-$1-setup" "$box"
    settings_settings
  fi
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
  local command commands at fixture box power_fixture=false was before="$failures"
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
  was="$(plugin_enabled vgs.updates)" && [[ $was == True || $was == False ]] ||
    { fail "the Updates enablement is unreadable"; return 1; }
  updates_snapshot_plant || return 1
  tree_rescan "the Updates requirement stand-ins are scanned"
  expect "enabling vgs.updates for its page shots is allowed" ok ipc shell setPluginEnabled vgs.updates true
  # Panels can already have started Updates. Its cache reader runs once
  # at startup, so hand the new file to that service after its first read.
  if [[ $was == True ]]; then
    expect_poll "the running Updates service has read its startup cache" true ipc smoke readInstance service vgs.updates cacheRead
    [[ $failures == "$before" ]] || return 1
    fixture="$(python3 -c 'import json,sys; print(json.dumps({"args": [sys.stdin.read()]}))' <"$home/.local/state/vgshell/updates/status.json")" ||
      { fail "the planted Updates snapshot is unreadable"; return 1; }
    shots_baseline_safety expect "the running Updates service accepts the planted snapshot" true ipc smoke invokeInstanceArgs service vgs.updates acceptCache "$fixture"
    [[ $failures == "$before" ]] || return 1
  fi
  expect_poll "the updates service reads the planted snapshot" 6 updates_pending
  expect "the updates service runs no check" False updates_checking
  close_notices
  expect "the Settings window opens for the Updates page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Updates page" 1 settings_count
  settings_open_plugin_page vgs.updates
  park_pointer
  page_setup
  expect_poll "every required tool is present" ready updates_required_tools
  expect_poll "there is no access request with Auto update off" "tools ready" updates_setup_reading
  if "$has_setup_tab"; then
    expect "Setup has no warning with Auto update off" clear attention_warning
    settings_settings
  else
    expect_poll "the page has no Needs attention group" absent ipc smoke sectionSpan "$settings_kind" vgs.settings "Needs attention"
  fi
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
  if "$has_setup_tab"; then
    expect "Setup has no warning before the Details shot" clear attention_warning
  else
    expect "the access action is absent with Auto update off" absent ipc smoke windowGeometry "$settings_kind" vgs.settings StepButton "Set up access"
  fi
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
