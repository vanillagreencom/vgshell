# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-role_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

scene_jarvis-role_setup() {
  expect_poll "Settings is enabled for the Jarvis role scenes" True plugin_enabled vgs.settings
}

# One scratch Jarvis home. Reuse the package doubles for role and session
# reads. The before tree hands its former Main Jarvis host setting back to
# the same double, and nobody can start a real session or reach a host.
jarvis_role_fixture() { # FOLDER MAIN CHECKED_AT
  local folder="$1" package="$1/.agents/skills/jarvis/scripts"
  "$node_bin" -e 'require(process.argv[1]).jarvisHome(process.argv[2], process.argv[3])' \
    "$repo/scripts/fixtures/jarvis/home.js" "$folder" "$repo" || return 1
  install -m 755 -- "$repo/scripts/fixtures/jarvis/satellite-package.py" "$package/satellite-fixture" || return 1
  install -m 755 -- "$repo/scripts/fixtures/jarvis/session-package.py" "$package/session-fixture" || return 1
  cat >"$package/jarvis-session" <<'ROLESESSION' || return 1
#!/usr/bin/env bash
case "${1:-}:${2:-}" in
  main-host:*|status:--main|forward:*|forward-wait:*) exec "${BASH_SOURCE[0]%/*}/satellite-fixture" "$@" ;;
  *) exec "${BASH_SOURCE[0]%/*}/session-fixture" "$@" ;;
esac
ROLESESSION
  chmod 755 -- "$package/jarvis-session" || return 1
  python3 - "$package" "$2" "$3" <<'PYROLE'
import json, sys
from pathlib import Path

package, main, checked = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
(package / "satellite.json").write_text(json.dumps(dict(main=main, reachable=True, checked_at=checked)))
state, reason = ("stopped", "never-started") if main else ("running", "existing")
answers = {
    "status": {"object": {"state": state, "reason": reason}},
    "stop": {"object": {"state": "stopping", "reason": "stop-requested"}},
}
(package / "answers.json").write_text(json.dumps(answers))
PYROLE
}

jarvis_role_setting() { # CONFIG HOME_NAME MAIN LEGACY
  user_config_write python3 - "$@" <<'PYROLESETTING'
import json, sys
from pathlib import Path

config, home, main, legacy = sys.argv[1:]
settings = json.loads(Path(config).read_text())
rows = settings.setdefault("plugins", [])
row = next((row for row in rows if row["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}
    rows.append(row)
row.update(home="~/" + home, startAtBoot=False)
if legacy == "true":
    row["mainHost"] = main
print(json.dumps(settings))
PYROLESETTING
}

jarvis_role_setup_rows() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json, sys
text = sys.stdin.read()
if not text.startswith("["):
    print(text.strip())
    raise SystemExit
rows = {row["key"]: row for row in json.loads(text)}
session = rows.get("sessionStart")
stop = session is not None and any(button["enabled"] and button["tui"] == "stop-session" for button in session["buttons"])
print(" ".join(name for name, present in (("role", "jarvisMain" in rows), ("session", session is not None), ("stop", stop)) if present))'
}

jarvis_role_help_shown() { # LABEL
  ipc smoke helpParagraphGeometry "$settings_kind" vgs.settings "$1" vgs.jarvis |
    py_reply 'import sys; text=sys.stdin.read().strip(); print("shown" if text.startswith("[") else text)'
}

# The shipped presenter asks in real gum. A refusal in the terminal's own
# PATH keeps an accidental confirmation from reaching any vgshell IPC.
jarvis_role_stop_shot() { # WORLD NAME
  local world="$1"
  terminal_world_style "$world" || return 1
  terminal_world_gum "$world" confirm || return 1
  cat >"$world/bin/vgshell" <<'ROLEDENY' || return 1
#!/usr/bin/env bash
: >"${TERMINAL_SHOT_READY:?}.stop-attempted"
exit 71
ROLEDENY
  chmod 755 -- "$world/bin/vgshell" || return 1
  terminal_shot "$world" "$2" org.vgs.tui 'Stop Jarvis' \
    "$repo/bin/vgshell-tui" present --plugin vgs.jarvis --dir "$repo/shell/plugins/vgs.jarvis" -- \
    tui/stop-session.sh || return 1
  [[ ! -e $world/drawn.stop-attempted ]] || { fail "the Stop terminal tried to send IPC"; return 1; }
}

# shellcheck disable=SC2031 # The assertion functions update the caller's failure count.
scene_jarvis-role() { # MODE
  local mode="$1" world="$sandbox/jarvis-role-$1" config="$home/.config/vgshell/shell.json"
  local role folder main legacy=true stop=false key label entry clock checked_at=2026-11-26T14:20:00Z
  local before="$failures" want
  tree_has shell/plugins/vgs.jarvis/manifest.json '"jarvisMain":' && legacy=false
  [[ ! -x $repo/shell/plugins/vgs.jarvis/tui/stop-session.sh ]] || stop=true
  mkdir -p -- "$world"
  cp -- "$config" "$world/shell.json"
  shots_baseline_safety expect "Jarvis is off before planting the role fixture" False plugin_enabled vgs.jarvis
  [[ $failures == "$before" ]] || return 1
  jarvis_home_lease_on || { fail "the Jarvis sandbox home lease is not prepared"; return 1; }
  jarvis_setup_requirements || { fail "the Jarvis requirement stand-ins are not prepared"; return 1; }
  tree_rescan "the Jarvis role scene's requirements are scanned"
  for role in main satellite; do
    main=""
    [[ $role != satellite ]] || main=jarvis-main:/home/fixture/Jarvis
    folder="$home/jarvis-role-$mode-$role"
    jarvis_role_fixture "$folder" "$main" "$checked_at" || { fail "the Jarvis $role home fixture is not prepared"; return 1; }
    jarvis_role_setting "$config" "${folder##*/}" "$main" "$legacy" || { fail "the Jarvis $role home setting is not written"; return 1; }
    shots_baseline_safety expect "the Jarvis $role home setting is delivered" ok ipc shell reloadConfig
    shots_baseline_safety expect "Jarvis enables as $role" ok ipc shell setPluginEnabled vgs.jarvis true
    shots_baseline_safety expect_poll "the Jarvis $role daemon answers" ready jarvis_started
    shots_baseline_safety expect_poll "the Jarvis package reports $role" "$role" jarvis_reach_kind
    close_notices
    shots_baseline_safety expect "Settings opens for Jarvis $role" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.jarvis"}'
    shots_baseline_safety expect_poll "Settings maps for Jarvis $role" 1 settings_count
    shots_baseline_safety expect_poll "Settings shows Jarvis $role" '"vgs.jarvis"' settings_page
    page_setup

    key=sessionStart
    want=session
    if "$legacy"; then
      label=Running
      [[ $role != satellite ]] || label="Not started"
      shots_baseline_safety expect_poll "the old $role session row reports its session" "$label" jarvis_status_text sessionStart
    else
      key=jarvisMain
      label="This computer"
      want="role session"
      if [[ $role == satellite ]]; then
        want=role
        clock="$(env -u TZ date -d "$checked_at" +%H:%M)" || return 1
        label="jarvis-main: reachable · checked $clock"
        ! tree_has shell/plugins/vgs.jarvis/SetupGate.js '": answers"' || label="jarvis-main: answers · checked $clock"
      elif "$stop"; then
        want="role session stop"
        shots_baseline_safety expect_poll "Jarvis main shows its running session" Running jarvis_status_text sessionStart
      fi
      shots_baseline_safety expect_poll "the role row shows its $role reading" "$label" jarvis_status_text jarvisMain
    fi
    shots_baseline_safety expect_poll "the page shows the $role role and session controls for this revision" "$want" jarvis_role_setup_rows
    [[ $failures == "$before" ]] || return 1
    label="$(jarvis_status_label "$key")" || return 1
    jarvis_label_shot "jarvis-role-$mode-$role-setup" "$label" 96

    if [[ $role == main ]] && "$stop"; then
      jarvis_role_stop_shot "$world/terminal" "jarvis-role-$mode-main-stop" ||
        { fail "the Stop Jarvis confirmation could not be captured"; return 1; }
      shots_baseline_safety expect "the Stop question leaves the fixture session running" Running jarvis_status_text sessionStart
    fi

    settings_tab_click Settings || { fail "the click on the Jarvis Settings tab failed"; return 1; }
    shots_baseline_safety expect_poll "the Jarvis Settings tab is shown" Settings settings_tab_text
    jarvis_anchor_shot "jarvis-role-$mode-$role-home" SectionHeader Home
    if [[ $role == main ]]; then
      entry="$(info_entry vgs.jarvis brain)" || return 1
      IFS=$'\t' read -r _ label _ <<<"$entry"
      settings_press --type SemanticLabel "$label" SettingField "$label" ||
        { fail "the click on Jarvis's $label help failed"; return 1; }
      shots_baseline_safety expect_poll "Jarvis's $label help draws" shown jarvis_role_help_shown "$label"
      [[ $failures == "$before" ]] || return 1
      park_pointer
      take "jarvis-role-$mode-account"
      info_close_click "$label" || { fail "Jarvis's $label help Close failed"; return 1; }
      shots_baseline_safety expect_poll "Jarvis's $label help closes" absent jarvis_role_help_shown "$label"
    fi
    settings_close
    shots_baseline_safety expect "Jarvis disables after its $role captures" ok ipc shell setPluginEnabled vgs.jarvis false
    shots_baseline_safety expect_poll "the Jarvis $role daemon is gone" absent ipc smoke jarvisProcess
  done
  jarvis_home_lease_off
  jarvis_restore_requirements
  user_config_restore "$world/shell.json"
  shots_baseline_safety expect "the settings from before the Jarvis role scene are restored" ok ipc shell reloadConfig
}
