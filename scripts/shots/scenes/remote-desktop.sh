# Sourced by scripts/sandbox-shots.sh.

scene_remote-desktop_ships() { ships_plugin vgs.system vgs.remote-desktop; }

# Remote desktop over stand-ins of its own, built as the remote-desktop
# smoke row builds its: `gliff`, a `gliff-server` session from 192.0.2.10
# raised by one grim frame, and SSH off, as the fakes' systemctl answers
# for sshd.service. Shots: the indicator, its tooltip, System Settings ›
# Remote desktop and the plugin's Settings tab while the session runs, the
# bar idle and the pane with nobody viewing, first with SSH off then on,
# then Settings
# with hosting off while the core reads pending-restart. No gliff runs;
# the session ends and the plugin is turned off after.
rd_shot_set() {
  python3 - "$home/.config/vgshell/shell.json" "$1" "$2" <<'PY'
import json, os, sys
path, key, value = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
d = json.load(open(path))
row = next(p for p in d["plugins"] if p["id"] == "vgs.remote-desktop")
row[key] = value
json.dump(d, open(path + ".next", "w"))
os.replace(path + ".next", path)
PY
  expect "the shell reads the remote desktop $1 change" ok ipc shell reloadConfig
  expect_poll "the shell has read the remote desktop $1 change" true ipc smoke configSettled
}

# rd_shot_page NAME: the Settings window on Remote desktop's Settings tab.
rd_shot_page() {
  expect "the Settings window opens for $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for $1" 1 settings_count
  expect "the window opens the Remote desktop page for $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.remote-desktop
  expect_poll "the Remote desktop page is shown for $1" '"vgs.remote-desktop"' settings_page
  settings_tab_click Settings || fail "the click on the Settings tab failed for $1"
  expect_poll "the Remote desktop page shows Settings for $1" 0 settings_tab
  take "$1"
  settings_close
}

scene_remote-desktop() { # MODE
  local dir="$sandbox/remote-desktop-shots" python pid
  python="$(command -v python3)" || { fail "remote desktop shots: python3 is unavailable"; return; }
  mkdir -p -- "$dir" "$home/.ssh"
  printf 'Host px13\n  HostName 192.0.2.10\nHost jarvis\n  HostName 192.0.2.20\n' >"$home/.ssh/config"
  printf 'px13 ssh-ed25519 AAAA\njarvis ssh-ed25519 AAAA\n' >"$home/.ssh/known_hosts"
  printf '#!/usr/bin/env bash\n[[ ${1:-} == --version ]] && echo "gliff 0.4.1"\n' >"$shim/gliff"
  printf '#!%s\nimport time\nwhile True: time.sleep(3600)\n' "$python" >"$shim/gliff-server"
  chmod 755 "$shim/gliff" "$shim/gliff-server"
  if devices_ready remote-desktop; then
    device_reply systemctl 3 "" is-active --quiet sshd.service
    device_reply systemctl 0 loaded show --property=LoadState --value sshd.service
  fi
  rescan "a rescan after the remote desktop stand-ins answers ok"
  expect "enabling Remote desktop for its shots is allowed" ok ipc shell setPluginEnabled vgs.remote-desktop true
  expect_poll "the Remote desktop service is built" True record_exists vgs.remote-desktop
  expect "Remote desktop is placed for its widget" ok ipc shell setPluginPlaced vgs.remote-desktop true
  expect_poll "idle, the indicator is hidden" false ipc smoke readInstance "$(bar_key)" vgs.remote-desktop shown
  spawn "$dir/server.log" env SSH_CONNECTION='192.0.2.10 52814 192.0.2.2 22' "$shim/gliff-server"
  pid="$spawn_pid"
  shot_grim "$SHOT_SOCKET" "$rt_dir" -t ppm "$dir/frame.ppm" 2>>"$sandbox/grim.log" || fail "the remote desktop capture frame failed"
  expect_poll "a session shows the indicator" true ipc smoke readInstance "$(bar_key)" vgs.remote-desktop shown
  take "remote-desktop-$1-bar-connected"
  if hover_widget "the pointer rests on the remote desktop indicator" vgs.remote-desktop; then
    expect_poll "the remote desktop tooltip opens" true tooltip_opened vgs.remote-desktop
    take_posed "remote-desktop-$1-bar-tooltip"
  fi
  park_pointer
  expect "System Settings opens Remote desktop" ok ipc shell summon window vgs.system '{"pane":"vgs.remote-desktop"}'
  expect_poll "System Settings mounts Remote desktop" '["vgs.remote-desktop"]' window_panes
  expect_poll "Hosting reports the stopped SSH service" '"needed"' ipc smoke readInstance service vgs.remote-desktop ssh
  take "remote-desktop-$1-pane"
  if tree_has shell/plugins/vgs.remote-desktop/Pane.qml 'EntryList {'; then
    expect_poll "The computer list has its first host" true ipc smoke readMatchingDescendant window vgs.remote-desktop NavigationRow text px13 visible
    ipc smoke revealText window vgs.system NavigationRow px13 >/dev/null || fail "The first host did not scroll into view"
    click_in 'window:System Settings' window vgs.remote-desktop NavigationRow px13 || fail "The first host did not open"
    expect_poll "The computer editor opens" true ipc smoke readMatchingDescendant window vgs.remote-desktop SettingField key host visible
    ipc smoke revealText window vgs.system Field Computer >/dev/null || fail "The computer field did not scroll into view"
    park_pointer
    take "remote-desktop-$1-pane-computer"
  fi
  expect "System Settings closes after Remote desktop" ok ipc shell hide window vgs.system
  rd_shot_page "remote-desktop-$1-settings"
  kill -TERM -- "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  # Idle draws nothing, so the bar reads as it did before the session.
  expect_poll "the indicator clears after the session ends" false ipc smoke readInstance "$(bar_key)" vgs.remote-desktop shown
  take "remote-desktop-$1-bar-idle"
  expect "System Settings opens Remote desktop with nobody viewing" ok ipc shell summon window vgs.system '{"pane":"vgs.remote-desktop"}'
  expect_poll "System Settings mounts Remote desktop with nobody viewing" '["vgs.remote-desktop"]' window_panes
  take "remote-desktop-$1-pane-idle"
  device_reply systemctl 0 "" is-active --quiet sshd.service
  tree_rescan "the remote desktop shot reads SSH on"
  expect_poll "Hosting reads SSH on" '"ready"' ipc smoke readInstance service vgs.remote-desktop ssh
  expect_poll "Hosting clears the warning" '""' ipc smoke readInstance service vgs.remote-desktop hostingProblem
  park_pointer
  take "remote-desktop-$1-pane-ssh-on"
  expect "System Settings closes with nobody viewing" ok ipc shell hide window vgs.system
  rd_shot_set hosting false
  expect_poll "hosting off reads pending-restart" '"pending-restart"' ipc smoke readInstance service vgs.remote-desktop permission
  rd_shot_page "remote-desktop-$1-settings-hosting-off"
  rd_shot_set hosting true
  expect "disabling Remote desktop after its shots is allowed" ok ipc shell setPluginEnabled vgs.remote-desktop false
  rm -f -- "${shim:?}/gliff" "${shim:?}/gliff-server"
  rm -rf -- "${home:?}/.ssh"
  device_reply_clear systemctl
}
