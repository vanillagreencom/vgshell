# Sourced by scripts/sandbox-shots.sh.

scene_updates_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.updates && tree_has shell/plugins/vgs.settings/PluginPage.qml "detailScreens"; }

scene_updates_init() {
  # The Updates page with every tool it requires found: its tab strip holds
  # Settings and Details alone. Each
  # requirement command the shell does not find, optional ones included,
  # since any tool not present gives the page its Setup tab, is stood in by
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

updates_tabs() { ipc smoke itemValues "$settings_kind" vgs.settings TabPages model | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v[0]["model"]) if len(v) == 1 else "tabs=%d" % len(v))'; }

scene_updates() { # MODE
  local command commands at fixture box
  updates_requirement_standins=()
  commands="$(python3 -c 'import json,sys; print("\n".join(r["command"] for r in json.load(open(sys.argv[1]))["requirements"] if "command" in r))' "$repo/shell/plugins/vgs.updates/manifest.json")" ||
    fail "the Updates requirements are unreadable"
  while IFS= read -r command; do
    [[ -n $command && $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || fail "the $command stand-in is not written"
    updates_requirement_standins+=("$command")
  done <<<"$commands"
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
  expect_poll "the Updates page draws no Setup tab before its Settings shot" '["Settings", "Details"]' updates_tabs
  take "updates-$1-settings"
  page_details
  at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" || at=""
  [[ $at == "["* ]] || fail "the Updates Details tab did not scroll to its top: ${at:-no reply}"
  park_pointer
  expect_poll "the Updates page draws no Setup tab before its Details shot" '["Settings", "Details"]' updates_tabs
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
  fixture="$(python3 - "$home/.local/state/vgshell/updates/status.json" <<'PY'
import json, sys
with open(sys.argv[1]) as source:
    snapshot = json.load(source)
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
  tree_rescan "the Updates requirement stand-ins are removed"
}

updates_aur_visible() {
  ipc smoke descendantGeometry window vgs.updates | py_reply 'import json,sys
print(any(row.get("role") == "itemCode" and row.get("text", "").startswith("vsys-bin ")
          and row["visible"] and row["displayedOwner"] for row in json.load(sys.stdin)))'
}
