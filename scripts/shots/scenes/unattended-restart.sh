# Sourced by scripts/sandbox-shots.sh, whose mode this repeats.
set -euo pipefail

scene_unattended-restart_ships() {
  [[ $manager_scene == settings ]] && ships_plugin vgs.greeter
}

# The prefixed probe supplies the selected tree's report shape. Only the
# readings under review change. The replacement answers status alone.
unattended_restart_report() { # FIXTURE off|armed|leftover
  node - "$1/steps.json" "$2" >"$1/report.next" <<'JS' && mv -T -- "$1/report.next" "$1/report.json"
const [file, state] = process.argv.slice(2);
const report = JSON.parse(require("fs").readFileSync(file, "utf8"));
const steps = report.steps;
steps.greeter = { state: "ready", reason: "granted" };
const step = steps["unattended-restart"];
Object.assign(step, { state: state === "off" ? "needed" : "ready", reason: state });
if (step.values) {
    step.value = state === "off" ? null : step.values[step.values.length - 1];
    step.present = true;
}
console.log(JSON.stringify(report));
JS
}

unattended_restart_actions() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
t=sys.stdin.read()
rows=json.loads(t) if t.startswith("[") else []
actions=[b["text"] for r in rows if r["key"] in ("unattendedRestart", "restartRecovery") for b in r["buttons"] if b["enabled"]]
print(", ".join(sorted(actions)) if sys.argv[1] == "labels" else len(actions))' "$1"
}

unattended_restart_shot() { # NAME MODE
  local box
  box="$(surface_box "$settings_surface")" || return 1
  take "$1"
  record_item "$1" "$box"
  page_state_record "$1" "$2" vgs.greeter
}

scene_unattended-restart() { # MODE
  local name="unattended-restart-$1" fixture probe="$repo/bin/vgshell-system" was
  devices_require_system_tree || return 1
  # The sandbox's teardown removes this exclusively created directory.
  fixture="$sandbox/unattended-restart-$1"
  mkdir -m 0700 -- "$fixture" || return 1
  device_fixture_keep "$fixture" "$probe" "$shim/greetd" || return 1
  "${sandbox_env[@]}" "$probe" status --json >"$fixture/steps.json" || return 1
  local reads_disk=false
  if tree_has shell/plugins/vgs.greeter/GreeterLogic.js 'case "ready:leftover":'; then
    reads_disk=true
  fi
  unattended_restart_report "$fixture" off || return 1
  {
    printf '%s\n' '#!/bin/bash -p' '[[ $# == 2 && $1 == status && $2 == --json ]] || exit 2'
    printf 'exec cat -- %q\n' "$fixture/report.json"
  } >"$fixture/probe"
  printf '%s\n' '#!/bin/bash -p' 'exit 99' >"$fixture/greetd"
  chmod 755 "$fixture/probe" "$fixture/greetd"
  mv -T -- "$fixture/probe" "$probe"
  mv -T -- "$fixture/greetd" "$shim/greetd"

  was="$(plugin_enabled vgs.greeter)" || return 1
  tree_rescan "the Login screen's sandbox-only probe and tool are scanned"
  shots_baseline_safety expect "the Login screen enables" ok ipc shell setPluginEnabled vgs.greeter true
  shots_baseline_safety expect "Settings opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  shots_baseline_safety expect_poll "Settings maps" 1 settings_count
  shots_baseline_safety expect_poll "the Login screen reports its setup" True page_reported vgs.greeter
  shots_baseline_safety expect "Settings opens Login screen" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.greeter
  shots_baseline_safety expect_poll "Login screen is shown" '"vgs.greeter"' settings_page
  shots_baseline_safety expect_poll "the Login screen Settings tab is shown" Settings settings_tab_text

  if "$reads_disk"; then
    shots_baseline_safety expect_poll "Off offers only Turn on" "Turn on" unattended_restart_actions labels
  else
    shots_baseline_safety expect_poll "the unarmed row offers activation" 1 unattended_restart_actions count
  fi
  unattended_restart_shot "$name-settings" "$1"

  unattended_restart_report "$fixture" armed || return 1
  tree_rescan "the probe reads an armed record"
  shots_baseline_safety expect_poll "the armed row offers only Off" "Turn off" unattended_restart_actions labels
  unattended_restart_shot "$name-settings-on" "$1"

  if "$reads_disk"; then
    unattended_restart_report "$fixture" leftover || return 1
    tree_rescan "the probe reads a leftover disk key"
    shots_baseline_safety expect_poll "the leftover key offers only Turn off" "Turn off" unattended_restart_actions labels
    unattended_restart_shot "$name-settings-leftover" "$1"
  fi

  settings_close
  if [[ $was == False ]]; then
    shots_baseline_safety expect "the Login screen restores its prior enablement" ok ipc shell setPluginEnabled vgs.greeter false
  fi
  device_fixture_restore "$fixture" "$probe" "$shim/greetd" || return 1
  tree_rescan "the Login screen screenshot fixtures are removed"
}
