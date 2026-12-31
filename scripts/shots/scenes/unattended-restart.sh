# Sourced by scripts/sandbox-shots.sh, whose mode this repeats.
set -euo pipefail

scene_unattended-restart_ships() {
  [[ $manager_scene == settings ]] && ships_plugin vgs.greeter
}

# Answer only the core's read-only status call. Use the selected revision's
# closed table so the Settings page gets a valid report on both sides.
unattended_restart_report() { # FILE off|always
  node - "$repo" "$2" >"$1.next" <<'JS' && mv -T -- "$1.next" "$1"
const [repo, mode] = process.argv.slice(2);
const { load } = require(repo + "/bin/lib/qml-library.js");
const { SYSTEM_STEPS, systemUnknown } = load(repo + "/shell/Core/PluginLogic.js");
const steps = systemUnknown("shot-fixture");
steps.greeter = { state: "ready", reason: "granted" };
if (SYSTEM_STEPS.includes("unattended-restart")) {
    steps["unattended-restart"] = {
        state: mode === "off" ? "needed" : "ready",
        reason: mode === "off" ? "off" : "armed",
        values: ["next", "always"],
        value: mode === "off" ? null : mode,
        present: true
    };
}
console.log(JSON.stringify({ steps }));
JS
}

unattended_restart_field() {
  ipc smoke invokeInstance "$settings_kind" vgs.settings fieldChoice '{"id":"vgs.greeter","key":"unattendedRestartMode"}' |
    py_reply 'import json,sys; t=sys.stdin.read(); print(json.loads(t)["shown"] if t.startswith("{") else t.strip())'
}

unattended_restart_action() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
t=sys.stdin.read()
buttons=[b["text"] for r in json.loads(t) if r["key"]=="unattendedRestart" for b in r["buttons"] if b["enabled"]] if t.startswith("[") else []
print(", ".join(buttons))'
}

unattended_restart_shot() { # NAME MODE
  local box
  box="$(surface_box "$settings_surface")" || return 1
  take "$1"
  record_item "$1" "$box"
  page_state_record "$1" "$2" vgs.greeter
}

scene_unattended-restart() { # MODE
  local name="unattended-restart-$1" fixture probe="$repo/bin/vgshell-system" was feature=false
  devices_require_system_tree || return 1
  # The sandbox's teardown removes this exclusively created directory.
  fixture="$sandbox/unattended-restart-$1"
  mkdir -m 0700 -- "$fixture" || return 1
  device_fixture_keep "$fixture" "$probe" "$shim/greetd" || return 1
  unattended_restart_report "$fixture/report.json" off || return 1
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

  if tree_has shell/Core/PluginLogic.js '"unattended-restart"'; then
    feature=true
    shots_baseline_safety expect_poll "next restart is the default choice" "Next restart only" unattended_restart_field
    if ! "$has_setup_tab"; then
      shots_baseline_safety expect_poll "the action beside the choice offers one restart" "Turn on for next restart" unattended_restart_action
      shots_baseline_safety expect_poll "the restart action is enabled on Settings" true ipc smoke readMatchingDescendant "$settings_kind" vgs.settings StepButton text "Turn on for next restart" enabled
    fi
  fi
  unattended_restart_shot "$name-settings" "$1"
  local tab=settings
  if "$has_setup_tab"; then
    tab=setup
    page_setup
    if [[ $feature == true ]]; then
      shots_baseline_safety expect_poll "Setup offers one restart by default" "Turn on for next restart" unattended_restart_action
    fi
    unattended_restart_shot "$name-setup" "$1"
  fi

  if [[ $feature == true ]]; then
    # Saving a choice does not run the privileged step. The second report
    # depicts the post-apply view without pressing its action or using root.
    shots_baseline_safety expect "Settings saves the Always choice" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.greeter","key":"unattendedRestartMode","value":"always"}'
    shots_baseline_safety expect_poll "the page offers Always after the deliberate choice" "Turn on for every restart" unattended_restart_action
    unattended_restart_shot "$name-$tab-always" "$1"
    unattended_restart_report "$fixture/report.json" always || return 1
    tree_rescan "the probe reads Always on"
    shots_baseline_safety expect_poll "the page offers Off while Always is on" "Turn off" unattended_restart_action
    unattended_restart_shot "$name-$tab-on" "$1"
    shots_baseline_safety expect "Settings restores the default choice" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.greeter","key":"unattendedRestartMode","value":""}'
  fi

  settings_close
  if [[ $was == False ]]; then
    shots_baseline_safety expect "the Login screen restores its prior enablement" ok ipc shell setPluginEnabled vgs.greeter false
  fi
  device_fixture_restore "$fixture" "$probe" "$shim/greetd" || return 1
  tree_rescan "the Login screen screenshot fixtures are removed"
}
