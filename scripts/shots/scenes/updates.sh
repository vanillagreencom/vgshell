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
  # Words an older tree writes otherwise.
  updates_allow=Allow updates_allow_link="Allow system updates in Updates" updates_waiting_link="Show packages that wait"
  updates_restart_advice="Choose Update all before you restart VGS."
  if tree_has shell/plugins/vgs.updates/manifest.json '"label": "Set up access"'; then
    updates_allow="Set up access" updates_allow_link="Set up access in Updates" updates_waiting_link="Show prepared packages"
    updates_restart_advice="Run Update all before restarting VGS."
  fi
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
access = [row for row in rows if row["key"] in ("autoAccess", "accessState") and not row.get("kind")]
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

updates_access_attention() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r["key"] == "autoAccess" and r.get("kind")]
if not rows:
    print("clear")
elif len(rows) == 1 and any(
        b["enabled"] and b["text"] == sys.argv[1] for b in rows[0]["buttons"]):
    print(rows[0]["kind"])
else:
    print("pending")' "$updates_allow"
}

# updates_source_rows scroll|view: the four source rows with their texts in
# the page's view. `scroll` prints the position that centres them, `view`
# prints `whole` once they lie in the view clear of its fades.
updates_source_rows() {
  local label box view fade boxes=()
  for label in "System packages" "Developer tools (mise)" "AUR packages" "VGS"; do
    box="$(ipc smoke shownWindowGeometry "$settings_kind" vgs.settings Field "$label")" || return 1
    [[ $box == "["* ]] || { echo "row=$label $box"; return; }
    boxes+=("$box")
  done
  view="$(ipc smoke viewHolding "$settings_kind" vgs.settings "AUR packages")" || return 1
  fade="$(ipc smoke themeValue scrollArea.fadeHeight)" || return 1
  python3 -c 'import json,sys
view, fade, *rows = map(json.loads, sys.argv[2:])
top, height, y = view["box"][1], view["box"][3], view["contentY"]
start, end = min(r[1] for r in rows), max(r[1] + r[3] for r in rows)
if sys.argv[1] == "scroll":
    print(max(0, round(y + (start + end) / 2 - top - height / 2)))
else:
    above = top + (fade if y > 0 else 0)
    below = top + height - (fade if y + height < view["contentHeight"] else 0)
    whole = above <= start and end <= below and all(r[2] > 0 and r[3] > 0 for r in rows)
    print("whole" if whole else "cut rows=%s view=%s" % (rows, view))' "$1" "$view" "$fade" "${boxes[@]}"
}

updates_auto_settings() { # MODE
  local box saved="$sandbox/updates-$1-shell.json" slot
  expect "the time is hidden while Auto update is off" absent updates_auto_time
  # A switch press can open an authorization terminal. Change only the
  # disposable user file and keep the next daily slot outside the shot.
  cp -- "$home/.config/vgshell/shell.json" "$saved" || return 1
  slot="$(python3 -c 'import time; print("15:00" if time.localtime().tm_hour == 2 else "03:00")')" || return 1
  user_config_write python3 - "$saved" "$slot" <<'PY' || return 1
import json, sys
with open(sys.argv[1]) as source:
    config = json.load(source)
plugins = config.setdefault("plugins", [])
rows = [row for row in plugins if row.get("id") == "vgs.updates"]
if len(rows) > 1:
    sys.exit("duplicate Updates settings")
if not rows:
    plugins.append({"id": "vgs.updates"})
row = rows[0] if rows else plugins[-1]
row.update(autoUpdate=True, autoTime=sys.argv[2])
json.dump(config, sys.stdout, indent=2)
print()
PY
  shots_baseline_safety expect "the schedule fixture reloads" ok ipc shell reloadConfig
  expect_poll "the daily time follows the fixture" "$slot" updates_auto_time
  if ! "$has_setup_tab"; then
    # The product that checks the narrow grant draws missing access once,
    # as a step to do. An earlier one draws an optional row at the switch.
    local attention=clear beside="$updates_allow" step=optional
    if tree_has shell/Core/PluginLogic.js 'function autoGrantReport('; then
      expect_poll "the grant probe reads inactive" '"inactive"' ipc smoke readInstance service vgs.updates grantState
      attention=todo beside="tools ready" step=required
    fi
    expect_poll "Needs attention reflects the saved choice and grant" "$attention" updates_access_attention
    expect_poll "the access row stands in one place" "$beside" updates_setup_reading
    expect "the access step has the product's kind" "$step" updates_access_step
  fi
  park_pointer
  take "updates-$1-settings-on"
  box="$(surface_box "$settings_surface")" || return 1
  record_item "updates-$1-settings-on" "$box"
  if tree_has shell/plugins/vgs.updates/manifest.json '"autoSystem"'; then
    local at
    at="$(updates_source_rows scroll)" && [[ $at =~ ^[0-9]+$ ]] || { fail "the source switches are unreadable: ${at:-no reply}"; return 1; }
    ipc smoke scrollTo "$settings_kind" vgs.settings "$at" >/dev/null || return 1
    expect_poll "the four source switches are whole in view" whole updates_source_rows view
    take "updates-$1-settings-sources"
    record_item "updates-$1-settings-sources" "$box"
    ipc smoke scrollTo "$settings_kind" vgs.settings 0 >/dev/null || return 1
  fi
  if "$has_setup_tab"; then
    page_setup
    expect_poll "Setup offers access for Auto update" "$updates_allow" updates_setup_reading
    expect "the access step is optional" optional updates_access_step
    settings_scroll_to 0 || return 1
    take "updates-$1-setup"
    box="$(surface_box "$settings_surface")" || return 1
    record_item "updates-$1-setup" "$box"
    settings_settings
  fi
  user_config_restore "$saved" || return 1
  shots_baseline_safety expect "the saved configuration reloads" ok ipc shell reloadConfig
  expect_poll "the daily time is hidden again" absent updates_auto_time
  expect_poll "the access action is gone" "tools ready" updates_setup_reading
  expect_poll "Auto update off has no problem" clear updates_access_attention
  if ! "$has_setup_tab"; then
    expect_poll "Needs attention is gone with Auto update off" absent ipc smoke sectionSpan "$settings_kind" vgs.settings "Needs attention"
  fi
  settings_press --type SemanticLabel "Auto update" SettingField "Auto update" || return 1
  shots_baseline_safety expect_poll "the Auto update help opens" true ipc smoke helpLabelRead "$settings_kind" vgs.settings "Auto update" infoOpen
  park_pointer
  take "updates-$1-auto-help"
  info_close_click "Auto update" || return 1
  shots_baseline_safety expect_poll "the Auto update help closes" false ipc smoke helpLabelRead "$settings_kind" vgs.settings "Auto update" infoOpen
  settings_scroll_to 0 || return 1
}

updates_prepared_empty='{"args":[{"run":null,"open":false,"reviewed":true,"ready":[],"flagged":[],"waiting":[]}]}'

# updates_prepared_shot NAME READING: the prompt over READING, planted as
# the answer of `vgshell pkg prepared`. Nothing here is built, and an empty
# answer ends the prompt, so no answer is written either.
updates_prepared_shot() {
  local layer box
  ipc smoke invokeInstanceArgs service vgs.updates takePrepared "{\"args\":[$2]}" >/dev/null || return 1
  expect_poll "the $1 prompt is mapped" 1 layer_count vgs:panel
  summon_drawn panel vgs.updates || return 1
  park_pointer
  take "$1"
  layer="$(surface_box vgs:panel)" || return 1
  box="$(ipc smoke descendantGeometry panel vgs.updates | py_reply 'import json,sys
layer = json.loads(sys.argv[1])
box = next(row["box"] for row in json.load(sys.stdin) if row["type"] == "PreparedNotice")
print(json.dumps([layer[0] + box[0], layer[1] + box[1], box[2], box[3]]))' "$layer")" || return 1
  record_item "$1" "$box"
  ipc smoke invokeInstanceArgs service vgs.updates takePrepared "$updates_prepared_empty" >/dev/null || return 1
  expect_poll "the $1 prompt is gone" 0 layer_count vgs:panel
}

updates_prepared_ready='{"base":"vsys-bin","tree":"a1","names":["vsys-bin"],"version":"1.4.2-1","reviewed":true}'
updates_prepared_unreviewed='{"base":"example-tools","tree":"c3","names":["example-tools"],"version":"2.4.1-1","reviewed":false}'

# updates_prepared_mixed OPEN: a reading with a package in each state.
updates_prepared_mixed() {
  printf '{"run":"shots-1","open":%s,"reviewed":true,"ready":[%s,%s],"flagged":[%s],"waiting":[%s]}' "$1" "$updates_prepared_ready" "$updates_prepared_unreviewed" \
    '{"base":"example-sync","tree":"b2","names":["example-sync"],"version":"0.9.3-2","reviewed":true,"concerns":["The recipe downloads a program that no checksum covers."],"brings":["example-helper"]}' \
    '{"names":["example-cli"],"reason":"It needs example-lib first. Use Update all."}'
}

updates_prepared_shots() { # MODE
  updates_prepared_shot "updates-$1-prepared" "$(updates_prepared_mixed true)" || return 1
  updates_prepared_shot "updates-$1-prepared-unreviewed" '{"run":"shots-1","open":true,"reviewed":false,"ready":['"$updates_prepared_unreviewed"'],"flagged":[],"waiting":[]}'
}

# Whether the notice names each package of the mixed reading by its state.
updates_prepared_named() {
  ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto text | py_reply 'import json,sys
lines = json.load(sys.stdin).split("\n")
want = ["vsys-bin: Ready to install.", "example-tools: Ready to install, but not reviewed.",
        "example-sync: The AI review found a concern.", "example-cli: It needs example-lib first. Use Update all."]
print(all(line in lines for line in want))'
}

updates_auto_notice() { # MODE CASE
  local dir="$home/.local/state/vgshell/updates/auto" box name="updates-$1-auto" title causes=old
  # Each tree's notice shows the causes its own runner writes.
  if tree_has bin/vgshell-pkg 'only when you press Install or Update all.'; then causes=new; fi
  case "$2" in
    3) title="Last Auto update left 3 packages unchanged" ;;
    7) name+="-seven"; title="Last Auto update left 7 packages unchanged" ;;
    prepared) name+="-prepared"; title="Last Auto update left 4 packages unchanged" ;;
    permission|qt) name+="-$2"; title="Auto update failed" ;;
    *) return 1 ;;
  esac
  python3 - "$dir" "$2" "$causes" <<'PY' || return 1
import json, pathlib, sys, time
folder = pathlib.Path(sys.argv[1])
run = "shots-1"
log = folder / run / "update.log"
log.parent.mkdir(parents=True)
now = int(time.time() * 1000)
aur, vgs = {
    "new": ("AUR packages install only when you press Install or Update all.", "VGS installs only when you press Install or Update all."),
    "old": ("Use Update all to review and install this AUR package.", "Use Update all to update VGS."),
}[sys.argv[3]]
case = sys.argv[2]
count = {"permission": 3, "qt": 3, "prepared": 4}.get(case) or int(case)
packages = [dict(name=name, source="aur", pending=True, result="unchanged", reason=reason, cause=cause)
            for name, reason, cause in [
                ("vsys-bin", "aur", aur),
                ("example-sync", "aur", aur) if case == "prepared" else ("vgshell-git", "vgs", vgs),
                ("example-tools", "aur", aur),
                ("example-cli", "aur", aur),
                ("example-docs", "aur", aur),
                ("example-qt", "aur", aur),
                ("example-utils", "aur", aur)][:count]]
mise = dict(status="failed", cause="The download timed out.", exit=1)
result = dict(run=run, startedAt=now-900000, endedAt=now-720000, status="finished", cause="",
              systemExit=0, incomplete=False, restart=False, log=run+"/update.log")
if case in ("permission", "qt", "prepared"):
    mise = dict(status="finished", cause="", exit=0)
if case in ("permission", "qt"):
    result["status"] = "failed"
    if case == "permission":
        del result["systemExit"]
        result["cause"] = "System updates need permission. Set up access in Updates."
    else:
        cause = "Quickshell needs a reviewed rebuild in Update all."
        result.update(cause=cause, engine=dict(state="mismatch", cause=cause))
        packages[-1].update(name="vgshell-quickshell", reason="qt-mismatch", cause=cause)
result.update(packages=packages, unchanged=len(packages), mise=mise)
log.write_text("Auto update\n" + "".join("{name} {result} {cause}\n".format(**row) for row in packages)
               + "mise {status} {cause}\n".format(**mise))
(folder / "outcome.json").write_text(json.dumps(result))
PY
  ipc smoke invokeInstance service vgs.updates readAutoOutcome '' >/dev/null || return 1
  expect_poll "the notice offers the bound log" '"See log"' ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto linkText
  expect_poll "the notice shows the $2 outcome" "\"$title\"" ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto title
  if [[ $2 == prepared ]]; then
    ipc smoke invokeInstanceArgs service vgs.updates takePrepared "{\"args\":[$(updates_prepared_mixed false)]}" >/dev/null || return 1
    expect_poll "the notice names each prepared package by its state" True updates_prepared_named
    expect_poll "the notice links to the prompt" "[\"$updates_waiting_link\"]" ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto links
  elif [[ $2 == permission ]]; then
    expect_poll "the notice offers access recovery" "[\"$updates_allow_link\"]" ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto links
  elif [[ $2 == qt ]]; then
    expect_poll "the Qt notice has no access action" '[]' ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto links
    if tree_has shell/plugins/vgs.updates/Service.qml 'command: root.factsCommand.concat(["engine-qt"])'; then
      expect_poll "the compatibility probe reached the stand-in" --private-check-compat updates_qt_probe
    fi
    expect_poll "the Qt notice holds restart advice" True updates_qt_notice_held
  elif tree_has shell/plugins/vgs.updates/UpdatesLogic.js 'lines.push("mise tools: "'; then
    expect_poll "the notice shows the failed mise update" '"danger"' ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto tone
  fi
  park_pointer
  take "$name"
  box="$(surface_box window:Updates)" || return 1
  record_item "$name" "$box"
  if [[ $2 == prepared ]]; then
    ipc smoke invokeInstanceArgs service vgs.updates takePrepared "$updates_prepared_empty" >/dev/null || return 1
  fi
  rm -f -- "$dir/outcome.json" "$dir/shots-1/update.log"
  rmdir -- "$dir/shots-1" "$dir"
  ipc smoke invokeInstance service vgs.updates readAutoOutcome '' >/dev/null || return 1
  expect_poll "the notice fixture is gone" false ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto visible
}

updates_qt_probe() {
  if [[ -f $updates_qt_fixture/checked ]]; then cat -- "$updates_qt_fixture/checked"; else echo pending; fi
}

updates_qt_notice_held() {
  ipc smoke readMatchingDescendant window vgs.updates Callout objectName updates-auto text |
    py_reply 'import json,sys; print(sys.argv[1] in json.load(sys.stdin))' "$updates_restart_advice"
}

# The live compatibility reader asks pacman for the installed executable.
# The disposable executable answers only the compatibility query.
updates_qt_shot() {
  local updates_qt_fixture target="$shim/pacman" status=0
  updates_qt_fixture="$(mktemp -d "$sandbox/updates-$1-qt.XXXXXXXX")" || return 1
  local saved="$updates_qt_fixture/original" engine="$updates_qt_fixture/bin/quickshell"
  mkdir -p -- "$updates_qt_fixture/bin" || return 1
  cat >"$engine" <<'SH' || return 1
#!/bin/sh
test "$#" = 1 && test "$1" = --private-check-compat || exit 2
printf '%s\n' "$1" >"${0%/bin/quickshell}/checked" || exit 2
printf '\033[31mCOMPATIBILITY WARNING: Quickshell was built against Qt 6.9.0 but the system has updated to Qt 6.9.1 without rebuilding the package. This is likely to cause crashes, so you must rebuild the quickshell package.\n\033[0m'
exit 1
SH
  printf '#!/bin/bash\n[[ $# == 3 && $1 == -Qql && $2 == -- && $3 == vgshell-quickshell ]] || exit 2\nprintf "%%s\\n" %q\n' "$engine" >"$updates_qt_fixture/pacman" || return 1
  chmod 755 -- "$engine" "$updates_qt_fixture/pacman" || return 1
  if [[ -e $target || -L $target ]]; then cp -a -- "$target" "$saved" || return 1; fi
  mv -T -- "$updates_qt_fixture/pacman" "$target" || return 1
  if [[ $(shell_resolves pacman) == "$target" ]]; then
    updates_auto_notice "$1" qt || status=1
  else
    status=1
  fi
  if [[ -e $saved || -L $saved ]]; then
    mv -T -- "$saved" "$target" || return 1
  else
    rm -f -- "$target" || return 1
  fi
  return "$status"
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
    expect "the access action is absent with Auto update off" absent ipc smoke windowGeometry "$settings_kind" vgs.settings StepButton "$updates_allow"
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
    updates_auto_notice "$1" permission || fail "the missing access notice shot failed"
    if tree_has shell/plugins/vgs.updates/Service.qml 'function takePrepared('; then
      updates_auto_notice "$1" prepared || fail "the prepared packages notice shot failed"
    fi
    updates_qt_shot "$1" || fail "the Qt mismatch notice shot failed"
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
  click_in window:Updates window vgs.updates Disclosure AUR || fail "the AUR row did not open"
  expect_poll "the AUR row lists the known update" True updates_aur_visible
  take "updates-$1-aur"
  box="$(surface_box window:Updates)" || fail "the Updates window box is unreadable"
  record_item "updates-$1-aur" "$box"
  updates_dependencies_shot "$1" || fail "the VGS dependencies shot failed"
  expect "the Updates window hides" ok ipc shell hide window vgs.updates
  expect_poll "the Updates window is gone" closed updates_window
  if tree_has shell/plugins/vgs.updates/Service.qml 'function takePrepared('; then
    updates_prepared_shots "$1" || fail "the prepared packages shots failed"
  fi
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

updates_dependencies_shot() {
  local fixture
  fixture="$(node - "$repo" <<'JS'
const root = process.argv[2];
const { load } = require(root + "/bin/lib/qml-library.js");
const PageReference = load(root + "/shell/Commons/PageReference.js");
const Logic = load(root + "/shell/plugins/vgs.updates/UpdatesLogic.js", { "qs.Commons 1.0": { PageReference } });
const checkedAt = Date.now();
const aur = Logic.sourceRow("aur", 2, [
    { name: "vsys-git", old: "1-1", new: "2-1" },
    { name: "example-sync", old: "1-1", new: "2-1" }
], checkedAt);
const status = { method: "package", package: "vgshell-git", behind: false, step: "none", reason: null, error: null, parts: ["vsys-git"] };
const vgs = Logic.normalizeSelf({ status: 0, stdout: JSON.stringify(status) }, checkedAt, [aur]);
const snapshot = { checkedAt, error: null, sources: [aur, vgs] };
process.stdout.write(JSON.stringify({ args: [JSON.stringify(snapshot)] }));
JS
)" || return 1
  expect "Updates reads the same package candidates" true ipc smoke invokeInstanceArgs service vgs.updates acceptCache "$fixture"
  expect_poll "Updates counts both packages" 2 updates_pending
  local label
  for label in AUR VGS; do
    if [[ $(ipc smoke readMatchingDescendant window vgs.updates Disclosure text "$label" expandable) == true &&
          $(ipc smoke readMatchingDescendant window vgs.updates Disclosure text "$label" expanded) == false ]]; then
      click_in window:Updates window vgs.updates Disclosure "$label" || return 1
    fi
  done
  expect_poll "the package list shows vsys-git" True updates_dependency_visible
  park_pointer
  take "updates-$1-dependencies"
}

updates_dependency_visible() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
print(any(row.get("role") == "itemCode" and row.get("text", "").startswith("vsys-git ")
          and row["visible"] and row["displayedOwner"] for row in json.load(sys.stdin)))'
}

updates_aur_visible() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
print(any(row.get("role") == "itemCode" and row.get("text", "").startswith("vsys-bin ")
          and row["visible"] and row["displayedOwner"] for row in json.load(sys.stdin)))'
}
