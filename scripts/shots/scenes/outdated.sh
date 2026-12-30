# Sourced by scripts/sandbox-shots.sh.

scene_outdated_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

# A command below its version floor on the Jarvis page. The daemon's world
# copies its stand-ins when the daemon starts (scripts/lib/jarvis-env.sh),
# so its Pi is written before Jarvis is enabled, and the shell's scan reads
# the same program from the sandbox PATH. Pi's folder is added to the
# account list by hand and chosen as the AI model. The optional tool's
# Update on Settings opens its notice. The before tree uses its grouped
# install action. A missing notice fails the scene and takes no notice shot.
# Its step is then run: the stand-in terminal runs
# the update as `true`, which ends with code 0, the driver stays below its
# floor, and the last shot is the notice that comes back.
scene_outdated() { # MODE
  local state="$home/.local/state/vgshell/jarvis" pi_dir="$home/.pi/agent" config="$home/.config/vgshell/shell.json"
  local pkg_real="$sandbox/outdated-vgshell-pkg.real" world_pi="$sandbox/jarvis-world/standins/pi" pi_line="$sandbox/jarvis-world/pi-version"
  local accounts_before="$sandbox/outdated-accounts-before" brain browser_driver_label before
  browser_driver_label="$(jarvis_status_label browserDriver)" ||
    { row_class=operation fail "the product revision's Jarvis browser tools label is unreadable"; return 1; }
  jarvis_setup_requirements
  printf '#!/bin/sh\necho "agent-browser 0.37.9"\n' >"$shim/agent-browser" && chmod 755 "$shim/agent-browser" || fail "the driver stand-in is not written"
  printf '1.0.2\n' >"$pi_line"
  printf '#!/bin/bash\n[[ $# == 1 && $1 == --version ]] || exit 2\nexec cat %q\n' "$pi_line" >"$world_pi" && chmod 755 "$world_pi" && cp -- "$world_pi" "$shim/pi" ||
    fail "the Pi stand-ins are not written"
  mkdir -p -- "$pi_dir" "$state" "$sandbox/outdated-no-path" && printf '{}\n' >"$pi_dir/auth.json" || fail "the Pi folder is not written"
  rm -f -- "${accounts_before:?}"
  [[ ! -e $state/accounts.json ]] || cp -- "$state/accounts.json" "$accounts_before"
  python3 - "$state/accounts.json" "$pi_dir" <<'PY' || fail "the Pi folder is not added to the account list"
import json,os,sys
held=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else []
open(sys.argv[1],"w").write(json.dumps(held + [{"provider": "pi", "directory": sys.argv[2], "label": "setup"}]))
PY
  cp -- "$repo/bin/vgshell-pkg" "$pkg_real"
  pkg_stub '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"}],"sources":[{"id":"mise","binary":"mise"}]}'
  tree_rescan "the outdated scene's stand-ins are scanned"
  brain="$(env -i PATH="$sandbox/outdated-no-path" HOME="$home" XDG_STATE_HOME="$home/.local/state" XDG_CONFIG_HOME="$home/.config" \
    XDG_DATA_HOME="$home/.local/share" "$node_bin" "$repo/shell/plugins/vgs.jarvis/backend/accounts.js" --tree "$repo" list |
    py_reply 'import json,sys; print(next(a["id"] for a in json.load(sys.stdin) if a["source"].get("directory")==sys.argv[1]))' "$pi_dir")" ||
    fail "the account helper lists no id for the Pi folder"
  outdated_brain "$config" "$brain"
  expect "enabling vgs.jarvis for the outdated scene is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello over the outdated stand-ins" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the outdated scene" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the outdated scene" 1 settings_count
  expect "the window opens the Jarvis page for the outdated scene" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown for the outdated scene" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready over the outdated stand-ins" True jarvis_page_ready
  jarvis_label_shot "outdated-$1-driver" "$browser_driver_label"
  # Details keeps the tools behind a closed disclosure on the new page.
  if ! "$has_setup_tab"; then
    settings_press --type "$disclosure_row" Tools || fail "the Tools list did not open"
    expect_poll "the Tools list expands" true ipc smoke readMatchingDescendant "$settings_kind" vgs.settings Disclosure text Tools expanded
  fi
  before=$failures
  shots_baseline_safety expect_poll "Details shows agent-browser as outdated" outdated outdated_requirement_state
  if [[ $failures == "$before" ]]; then
    jarvis_anchor_shot "outdated-$1-requirement" RequirementRow agent-browser
  fi
  page_setup
  expect_poll "the Jarvis page draws the steps it needs" True jarvis_setup_drawn
  if "$has_setup_tab"; then
    jarvis_anchor_shot "outdated-$1-setup" SectionHeader Setup
    expect "Install all missing is answered for the outdated scene" ok ipc smoke invokeInstance "$settings_kind" vgs.settings installRequirements vgs.jarvis
  else
    expect_poll "the optional driver offers its own Update" Update outdated_driver_action
    jarvis_anchor_shot "outdated-$1-extras" SectionHeader Extras
    settings_press Update Field agent-browser || fail "the driver Update could not be pressed"
  fi
  expect_poll "Jarvis's requirement notice shows for the outdated scene" 1 layer_count vgs:notice
  if [[ $(layer_count vgs:notice) == 1 ]]; then
    park_pointer
    take "outdated-$1-notice"
    terminal_stand_in
    forget_record
    expect_poll "the driver's notice holds the keyboard for its step" true ipc smoke noticeFocused
    type_keys -k Return || fail "Enter on the driver's notice failed"
    expect_poll "the driver's notice is back after a run that changed nothing" back outdated_notice_back
    take "outdated-$1-notice-unchanged"
  fi
  close_notices
  settings_close
  expect "disabling vgs.jarvis after the outdated scene is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after the outdated scene" absent ipc smoke jarvisProcess
  outdated_brain "$config" ""
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  rm -f -- "${shim:?}/agent-browser" "${shim:?}/pi" "${world_pi:?}" "${pi_line:?}" "${state:?}/accounts.json"
  [[ ! -e $accounts_before ]] || cp -- "$accounts_before" "$state/accounts.json"
  rm -f -- "${pi_dir:?}/auth.json"
  jarvis_restore_requirements
}

outdated_driver_action() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = [row for row in json.load(sys.stdin) if row["key"] == "tool:agent-browser"]
print(" / ".join(button["text"] for button in rows[0]["buttons"] if button["enabled"]) if len(rows) == 1 else "unreadable")'
}

outdated_requirement_state() {
  ipc smoke readMatchingDescendant "$settings_kind" vgs.settings RequirementRow label agent-browser requirement |
    py_reply 'import json,sys; row=json.load(sys.stdin); print(row["state"] if row["name"] == "agent-browser" else "unexpected-tool")'
}

# `back` once the notice's step reached the terminal, its run ended and
# the notice shows again with no run in flight.
outdated_notice_back() {
  local calls idle layers
  calls="$(recorded)" || return
  idle="$(key_idle core/requirements-update)" || return
  layers="$(layer_count vgs:notice)" || return
  [[ -n $calls && $calls != absent && $idle == idle && $layers == 1 ]] || { echo waiting; return 0; }
  ipc shell lent | py_reply 'import json,sys; s=json.load(sys.stdin)["notices"]["shown"]; print("back" if s is not None and not s["installing"] else "waiting")'
}

# outdated_brain CONFIG BRAIN: the Jarvis AI model setting in the user's
# shell.json, "" for none, delivered by a reload.
outdated_brain() {
  python3 - "$1" "$2" <<'PY' || fail "the Jarvis AI model setting is not written"
import json,os,sys
value=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else {"version": 2}
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
if sys.argv[2]: row["brain"]=sys.argv[2]
else: row.pop("brain",None)
open(sys.argv[1],"w").write(json.dumps(value))
PY
  expect "the Jarvis AI model setting is delivered" ok ipc shell reloadConfig
}
