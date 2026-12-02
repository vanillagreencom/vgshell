# Sourced by scripts/sandbox-shots.sh.

scene_sysmon_ships() { ships_plugin vgs.sysmon vgs.settings; }

scene_sysmon_launch() {
  [[ ${sysmon_fixture_started:-false} == false ]] || return 0
  sysmon_fixture_started=true
  # Presence draws See all; the scene never invokes this stand-in.
  printf '#!/usr/bin/env bash\nexit 1\n' >"$shim/btop"
  chmod 755 "$shim/btop"
  # The private copy keeps the live poller from replacing posed readings.
  cp -- "$checkout/scripts/smoke/fixtures/sysmon/Service.qml" "$repo/shell/plugins/vgs.sysmon/Service.qml"
}

scene_sysmon() {
  local mode="$1" mask name
  tree_rescan "the btop fixture is scanned"
  expect "System Monitor is enabled" ok ipc shell setPluginEnabled vgs.sysmon true
  for mask in 1 2 4 3 5 6 7 0; do
    sysmon_shot_settings "$mask" false false percent false
    sysmon_shot_fixture normal
    name="$(python3 -c 'import sys;m=int(sys.argv[1]);print("-".join(n for b,n in [(1,"cpu"),(2,"memory"),(4,"gpu")] if m&b) or "none")' "$mask")" || { fail "the sysmon reading combination is unreadable"; return; }
    park_pointer
    take "sysmon-$mode-combination-$name"
  done
  sysmon_shot_settings 7 true true percent false
  sysmon_shot_fixture normal
  take "sysmon-$mode-both-temperatures"
  sysmon_shot_settings 7 true false percent false
  take "sysmon-$mode-cpu-temperature"
  sysmon_shot_settings 7 false true percent false
  take "sysmon-$mode-gpu-temperature"
  sysmon_shot_settings 7 true true used true
  take "sysmon-$mode-used-gb-swap"
  sysmon_shot_settings 7 true true percent false
  for name in zero warning danger unknown no-gpu asleep; do
    sysmon_shot_fixture "$name"
    take "sysmon-$mode-$name"
    if [[ $name == asleep || $name == no-gpu || $name == unknown ]]; then
      expect "the widget opens its anchored flyout" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
      expect_poll "the System Monitor flyout is built" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
      take "sysmon-$mode-flyout-$name"
      expect "the flyout closes" ok ipc shell hide panel vgs.sysmon
    fi
  done
  sysmon_shot_fixture normal
  expect "the widget opens its detail flyout" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
  expect_poll "the System Monitor flyout is built" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
  take "sysmon-$mode-flyout-see-all"
  expect "the flyout closes" ok ipc shell hide panel vgs.sysmon
}
