# Remote desktop, vgs.remote-desktop, over stand-ins for systemd-cat,
# gliff and gliff-server and a loopback test sshd. No call reaches a host
# gliff, journal or remote computer: `systemd-cat` in the shell's PATH
# records its full argv, one JSON list a line in the existing gliff.argv,
# then execs the stand-in gliff with both output streams in a row-owned
# sink. This models command wrapping, not journal delivery or detached
# lifetime. `gliff` answers --version as gliff 0.4.1 and otherwise exits 0;
# `gliff-server` there is a python stand-in whose kernel name
# is gliff-server, which the row starts with SSH_CONNECTION naming a
# TEST-NET-1 viewer. The sandbox HOME's SSH settings name smoke-alpha and,
# through `Include %d/.ssh/config.d/*.conf`, smoke-beta (hashed in
# known_hosts), smoke-stale (not in it) and a 70-character alias, and
# smoke-sshd, the row's sshd on 127.0.0.1, which runs as this user with
# its own host key, takes keys alone and runs each command with HOME in the
# row's remote home. The fakes' systemctl answers sshd.service as stopped.
# Read back, as states and argv, never wording or pixels: the seed writes
# one profile per known host and one launcher row each, the long host's too;
# with SSH off, Remote access has its text and the SSH step offers its action;
# idle, the widget is hidden and the poll timer stopped; one grim frame in
# the nested session raises Hyprland's `screencast` event, which shows the
# widget with the viewer and starts the poll; the viewer leaving, with no
# event, hides it through the poll, which stops; Connect's one table
# refuses a missing remote server without opening gliff, passes the
# loopback server its systemd-cat identifier prefix, client and server info
# log settings and gliff profile argv, and keeps launching for unreachable
# smoke-beta; a copy that skips refusal fails the same missing-server
# assertion; the pane's Set up sign-in
# hands the terminal the sign-in script and the host; the script, run
# against smoke-sshd with the bootstrap key in an ssh-agent standing in
# for the typed password and an askpass for the typed passphrase, makes a
# key, installs it and signs in with it, keeps a key whose .pub is missing,
# signs in with a 0644 key that has no passphrase, with no agent, and
# makes it readable only by its owner, refuses a lone
# .pub and leaves it as it was, refuses a passphrase key while no agent
# runs with only an `ssh-add -L` call, which a copy of the script without
# its no-agent guard, the control, also loads the key with, and loads it
# into the agent when one does; with hosting off, the service ends a
# new session by SIGTERM, and while the core reads `pending-restart` the
# Remote access field has its text. The control, a tree whose poll never runs,
# restarts the shell: the widget stays shown after the viewer left.
# The script's ssh goes through a wrapper that names the sandbox's SSH
# files, since ssh reads ~/.ssh from the account's home, not HOME.
# No latency is measured; each reading polls every 200 ms for up to 30 s.
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan shell/plugins/vgs.remote-desktop/Service.qml -- loads past the mutation process the row runs
set -euo pipefail
rd_id=vgs.remote-desktop
rd_dir="$sandbox/remote-desktop"
# The runtime directory keeps the socket path inside the Unix socket limit,
# which a long caller TMPDIR pushes the sandbox past.
rd_agent_sock="$rt_dir/remote-desktop-agent.sock"
rd_user="$home/.config/vgshell/shell.json"
rd_remote="$rd_dir/remote-home"
rd_long="smoke-$(printf 'l%.0s' $(seq 1 64))"
rd_pid="" rd_sshd_pid="" rd_agent_pid=""
devices_ready remote-desktop || return 0
mkdir -p -- "$rd_dir/bin" "$rd_dir/remote-bin" "$rd_remote/.ssh"
rd_python="$(command -v python3)" || { fail "remote-desktop: python3 is unavailable"; return 0; }
rd_ssh_bin="$(command -v ssh)" || { fail "remote-desktop: ssh is unavailable"; return 0; }
rd_sshd_bin="$(command -v sshd)" || rd_sshd_bin=""
cp -p -- "$rd_user" "$rd_dir/shell.json.before"
ssh-keygen -q -t ed25519 -N '' -f "$rd_dir/host_key" && ssh-keygen -q -t ed25519 -N '' -f "$rd_dir/bootstrap" || { fail "remote-desktop: the test keys could not be made"; return 0; }
cp -- "$rd_dir/bootstrap.pub" "$rd_remote/.ssh/authorized_keys"
rd_port="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
# This private PATH keeps an installed host gliff-server out of the
# missing-server case. These are ssh-copy-id's remote script's tools.
for rd_tool in sh id uname dirname mkdir tail cat; do
  rd_tool_path="$(command -v "$rd_tool")" || { fail "remote-desktop: $rd_tool is unavailable"; return 0; }
  ln -s -- "$rd_tool_path" "$rd_dir/remote-bin/$rd_tool"
done
printf 'Port %s\nListenAddress 127.0.0.1\nHostKey %s\nPidFile %s\nAuthorizedKeysFile %s\nUsePAM no\nPermitUserRC no\nStrictModes no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nForceCommand env HOME=%s PATH=%s /bin/sh -c "$SSH_ORIGINAL_COMMAND"\n' \
  "$rd_port" "$rd_dir/host_key" "$rd_dir/sshd.pid" "$rd_remote/.ssh/authorized_keys" "$rd_remote" "$rd_dir/remote-bin" >"$rd_dir/sshd_config"
rd_keep="$(mktemp -d "$rd_dir/state.XXXXXX")"
rd_shims=(gliff systemd-cat gliff-server ssh)
declare -A rd_pending=()
for rd_name in "${rd_shims[@]}"; do
  if [[ -e $shim/$rd_name || -L $shim/$rd_name ]]; then
    cp -a -- "$shim/$rd_name" "$rd_keep/$rd_name"
  fi
done
rd_systemctl_reply="$devices_dir/replies/systemctl.json"
if [[ -L $rd_systemctl_reply ]]; then
  fail "remote-desktop: systemctl's fixture reply is a symlink"
  return 1
fi
if [[ -e $rd_systemctl_reply ]]; then cp -a -- "$rd_systemctl_reply" "$rd_keep/systemctl.json"; fi
rd_ssh_owned=false
rd_reply_owned=false
rd_restore() {
  local name status=0
  for name in "${!rd_pending[@]}"; do
    if [[ -e $rd_keep/$name || -L $rd_keep/$name ]]; then
      mv -T -- "$rd_keep/$name" "$shim/$name" || { status=1; continue; }
    else
      rm -f -- "${shim:?}/$name" || { status=1; continue; }
    fi
    unset 'rd_pending[$name]'
  done
  if [[ $rd_ssh_owned == true ]]; then
    if rm -rf -- "${home:?}/.ssh"; then
      if [[ -e $rd_keep/ssh-home || -L $rd_keep/ssh-home ]]; then
        if mv -T -- "$rd_keep/ssh-home" "$home/.ssh"; then rd_ssh_owned=false; else status=1; fi
      else
        rd_ssh_owned=false
      fi
    else
      status=1
    fi
  fi
  if [[ $rd_reply_owned == true ]]; then
    if [[ -e $rd_keep/systemctl.json ]]; then
      if mv -T -- "$rd_keep/systemctl.json" "$rd_systemctl_reply"; then rd_reply_owned=false; else status=1; fi
    elif device_reply_clear systemctl; then
      rd_reply_owned=false
    else
      status=1
    fi
  fi
  { cp -p -- "$rd_dir/shell.json.before" "$rd_user.next" && mv -T -- "$rd_user.next" "$rd_user"; } || status=1
  return "$status"
}
smoke_row_abandon=(rd_restore)
if [[ -e $home/.ssh || -L $home/.ssh ]]; then mv -T -- "$home/.ssh" "$rd_keep/ssh-home"; fi
rd_ssh_owned=true
mkdir -p -- "$home/.ssh/config.d"
# smoke-sshd stands in the main file: ssh expands %d to the account's
# home, where the include names nothing.
printf 'Include %%d/.ssh/config.d/*.conf\nHost smoke-alpha\n  HostName 192.0.2.10\nHost smoke-sshd\n  HostName 127.0.0.1\n  Port %s\n  User %s\n' "$rd_port" "$(id -un)" >"$home/.ssh/config"
printf 'Host smoke-beta\n  HostName 192.0.2.20\nHost smoke-stale\n  HostName 192.0.2.30\nHost %s\n  HostName 192.0.2.40\n' "$rd_long" >"$home/.ssh/config.d/smoke.conf"
python3 - "$home/.ssh/known_hosts" "$rd_long" "$rd_port" "$rd_dir/host_key.pub" <<'PY'
import base64, hashlib, hmac, os, sys
path, long, port, host_key = sys.argv[1:]
salt = os.urandom(20)
hashed = "|1|%s|%s" % (base64.b64encode(salt).decode(), base64.b64encode(hmac.new(salt, b"192.0.2.20", hashlib.sha1).digest()).decode())
key = " ".join(open(host_key).read().split()[:2])
open(path, "w").write("smoke-alpha %s\n%s %s\n%s %s\n[127.0.0.1]:%s %s\n" % (key, hashed, key, long, key, port, key))
PY
printf '#!/usr/bin/env bash\n[[ ${1:-} == --version ]] && echo "gliff 0.4.1"\nexit 0\n' >"$rd_keep/gliff.next"
# systemd-cat(1), installed systemd 262.1: command mode connects stdout
# and stderr to the journal, sharing a channel at equal priorities. exec
# preserves the command's status; the fixture sink is not a journal.
printf '#!/usr/bin/env bash\nset -euo pipefail\n[[ ${1:-} == --version ]] && { echo "systemd 262.1"; exit 0; }\npython3 -c %q "$@" >>%q\n[[ ${1:-} == --identifier=* ]] || exit 64\nshift\nexec "$@" >>%q 2>&1\n' \
  'import json,sys; print(json.dumps(["systemd-cat"] + sys.argv[1:]))' "$rd_dir/gliff.argv" "$rd_dir/gliff.output" >"$rd_keep/systemd-cat.next"
printf '#!%s\nimport time\nwhile True: time.sleep(3600)\n' "$rd_python" >"$rd_keep/gliff-server.next"
printf '#!/usr/bin/env bash\nexec %q -F %q -o UserKnownHostsFile=%q -o IdentityFile=none "$@"\n' \
  "$rd_ssh_bin" "$home/.ssh/config" "$home/.ssh/known_hosts" >"$rd_dir/bin/ssh"
printf '#!/usr/bin/env bash\nexec %q -F %q -o UserKnownHostsFile=%q -o IdentitiesOnly=yes -i %q "$@"\n' \
  "$rd_ssh_bin" "$home/.ssh/config" "$home/.ssh/known_hosts" "$rd_dir/bootstrap" >"$rd_keep/ssh.next"
# The askpass answers ssh-add for the passphrase a user types.
printf '#!/bin/sh\necho smoke-pass\n' >"$rd_dir/askpass"
chmod 755 "$rd_dir/bin/ssh" "$rd_dir/askpass"
for rd_name in "${rd_shims[@]}"; do
  chmod 755 "$rd_keep/$rd_name.next"
  rd_pending["$rd_name"]=1
  mv -T -- "$rd_keep/$rd_name.next" "$shim/$rd_name"
done
rd_reply_owned=true
device_reply systemctl 3 "" is-active --quiet sshd.service
device_reply systemctl 0 loaded show --property=LoadState --value sshd.service
terminal_stand_in
printf 'import QtQuick\nQtObject {\n    property var service: null\n    readonly property var timer: service === null ? null : Array.from(service.resources).find(r => r.objectName === "remote-desktop-poll") || null\n    readonly property var running: timer === null ? null : timer.running\n}\n' >"$rd_dir/PollObserver.qml"

rd_service() { ipc smoke readInstance service "$rd_id" "$1"; }
rd_widget() { ipc smoke readInstance "$(bar_key)" "$rd_id" "$1"; }
# rd_polling: whether the service's poll timer runs.
rd_polling() {
  local reading
  ipc smoke popupLoad rd-poll-observer "$rd_dir/PollObserver.qml" service "$rd_id" '{"service":"@instance"}' >/dev/null || return 1
  reading="$(ipc smoke popupRead rd-poll-observer running)" || return 1
  ipc smoke popupDrop rd-poll-observer >/dev/null || return 1
  printf '%s\n' "$reading"
}
rd_settings() { python3 -c 'import json,sys; r=[p for p in json.load(open(sys.argv[1])).get("plugins", []) if p["id"] == "vgs.remote-desktop"]; print(json.dumps([p["host"] for p in r[0].get("profiles", [])]) if r else "absent")' "$rd_user"; }
# rd_values EXPRESSION: the python EXPRESSION over the plugin's status
# values `v`, as JSON.
rd_values() { ipc smoke statusValues "$rd_id" | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(eval(sys.argv[1])))' "$1"; }
# rd_set KEY JSON: one setting in the plugin's row, read by the shell; KEY
# beta merges JSON into smoke-beta's profile.
rd_set() {
  python3 - "$rd_user" "$1" "$2" <<'PY'
import json, os, sys
path, key, value = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
d = json.load(open(path))
row = next(p for p in d["plugins"] if p["id"] == "vgs.remote-desktop")
if key in ("beta", "sshd"):
    host = "smoke-beta" if key == "beta" else "smoke-sshd"
    row["profiles"] = [dict(p, **value) if p["host"] == host else p for p in row["profiles"]]
else:
    row[key] = value
json.dump(d, open(path + ".next", "w"))
os.replace(path + ".next", path)
PY
  expect "the shell reads the $1 change" ok ipc shell reloadConfig
  expect_poll "the shell has read the $1 change" true ipc smoke configSettled
}
rd_viewer() { spawn "$rd_dir/server.log" env SSH_CONNECTION='192.0.2.10 52814 192.0.2.2 22' "$shim/gliff-server"; rd_pid="$spawn_pid"; }
rd_first_row() { ipc smoke launcherRows overlay vgs.launcher | py_reply 'import json,sys; t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []; print(json.dumps(r[0][1]) if r else t.strip())'; }
rd_capture() { shot_grim "$(shot_socket "$rt_dir" "$nested_socket")" "$rt_dir" -t ppm "$rd_dir/frame.ppm" 2>>"$sandbox/grim.log"; }
# rd_gone PID: `gone` once the stand-in, this shell's child, has ended;
# rd_status PID: its exit status, read in this shell, 143 for SIGTERM.
rd_gone() { if [[ -e /proc/$1 && $(cut -d' ' -f3 "/proc/$1/stat" 2>/dev/null) != Z ]]; then echo running; else echo gone; fi; }
rd_status() { rd_exit=0; wait "$1" || rd_exit=$?; }
rd_listening() { python3 -c 'import socket,sys; socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1).close(); print("up")' "$rd_port" 2>/dev/null || echo down; }
# rd_sign_in [none|empty-control]: sign in to smoke-sshd with the row's
# agent, with no agent, or with a planted empty response to ssh-add -L.
# Each run starts a new record of its ssh-add calls.
rd_sign_in() {
  local agent=(SSH_AUTH_SOCK="$rd_agent_sock")
  case ${1:-} in
    none) agent=() ;;
    empty-control) agent=(RD_EMPTY_AGENT=1) ;;
  esac
  rm -f -- "$rd_dir/ssh-add.argv"
  env -i PATH="$rd_dir/bin:$PATH" HOME="$home" USER="$(id -un)" TERM=dumb "${agent[@]}" SSH_ASKPASS="$rd_dir/askpass" SSH_ASKPASS_REQUIRE=force \
    VGS_TUI_LIB="$repo/bin/lib/tui.sh" VGS_TUI_UNATTENDED=1 bash "$repo/shell/plugins/vgs.remote-desktop/tui/sign-in.sh" smoke-sshd </dev/null >>"$rd_dir/sign-in.log" 2>&1 && echo ok || echo "failed: $(tail -n 4 -- "$rd_dir/sign-in.log" | tr '\n' '|') sshd: $(tail -n 4 -- "$rd_dir/sshd.log" | tr '\n' '|')"
}
rd_refused() { [[ $(rd_sign_in "$@") == failed:* ]] && echo refused || echo ran; }
# rd_agent_calls: the last run's ssh-add argv lists, one JSON list each.
rd_agent_calls() { if [[ -f $rd_dir/ssh-add.argv ]]; then paste -sd' ' -- "$rd_dir/ssh-add.argv"; else echo none; fi; }
rd_new_key_signs_in() { SSH_AUTH_SOCK="$rd_agent_sock" "$rd_dir/bin/ssh" -o BatchMode=yes -o IdentitiesOnly=yes -i "$home/.ssh/id_ed25519" smoke-sshd true </dev/null && echo yes || echo no; }
rd_finish() {
  local pid active
  active=" $(jobs -pr) $(jobs -ps) "
  active="${active//$'\n'/ }"
  for pid in "$rd_pid" "$rd_sshd_pid" "$rd_agent_pid"; do
    [[ -n $pid ]] || continue
    if [[ $active == *" $pid "* ]]; then
      display_record_call stop-process "$pid" "$BASHPID" "$stop_lock_wait_s" >/dev/null || return
    fi
    wait "$pid" 2>/dev/null || :
  done
  ipc shell hide window vgs.system >/dev/null || true
  ipc shell setPluginEnabled "$rd_id" false >/dev/null || true
  [[ $rd_launcher_before == True ]] || ipc shell setPluginEnabled vgs.launcher false >/dev/null || true
  rd_restore || return
  ipc shell reloadConfig >/dev/null || true
}

rd_launcher_before="$(plugin_enabled vgs.launcher)" || rd_launcher_before=unread
rescan "a rescan after the stand-ins answers ok"
leak_plugin_setup vgs.launcher true vgs.system true "$rd_id" true || { fail "remote-desktop: fixture precondition failed"; return 1; }
expect_poll "the service is built" True record_exists "$rd_id"
expect_poll "the seed writes one profile per computer known_hosts holds" "[\"smoke-beta\", \"$rd_long\", \"smoke-alpha\", \"smoke-sshd\"]" rd_settings
expect_poll "the launcher lists one row per profile, the long host's too" 4 rd_values 'len(v.get("connectRows", []))'
expect_poll "with SSH off, Remote access has its text and the SSH step its action" '["info", true, true]' rd_values '[v["ssh"]["tone"], v["ssh"]["action"], v.get("hostingProblem") is not None] if "ssh" in v else "unpublished"'

# Idle: hidden, and no poll runs.
expect_poll "idle, the service reads no session" false rd_service active
expect "idle, the widget is hidden" false rd_widget shown
expect "idle, the poll timer is stopped" false rd_polling

# Someone views: the screencast event starts the probe.
rd_viewer
rd_capture || fail "the row's grim capture failed: $sandbox/grim.log"
expect_poll "a session after a capture shows the widget" true rd_widget shown
expect "the widget names the viewer by address and SSH name" '{"active":true,"peers":[{"address":"192.0.2.10","name":"smoke-alpha"}]}' rd_widget session
expect "the poll timer runs while a session is active" true rd_polling

# The viewer leaves with no event: the 2 s poll hides the widget.
kill -TERM -- "$rd_pid"
expect_poll "the stand-in session ends" gone rd_gone "$rd_pid"
rd_status "$rd_pid"
rd_pid=""
expect_poll "the poll hides the widget after the viewer left" false rd_widget shown
expect_poll "the poll timer stops once no session is active" false rd_polling

# One table observes Connect through the existing refusal key,
# notification delivery and detached viewer argv.
expected_errors+=('remote-desktop: connect refused: profile=.* server=missing host=smoke-sshd' 'notify: unsent plugin=vgs\.remote-desktop ')
rd_connect_reading() {
  python3 - "$instance_log" "$rd_connect_offset" "$rd_dir/gliff.argv" <<'PY'
import json, sys
log, offset, argv = sys.argv[1:]
with open(log, "rb") as stream:
    stream.seek(int(offset))
    text = stream.read().decode(errors="replace")
with open(argv) as stream:
    runs = [json.loads(line) for line in stream]
print(json.dumps([runs, " server=missing host=smoke-sshd" in text, text.count("notify: unsent plugin=vgs.remote-desktop ")]))
PY
}
rd_connect_expected() {
  printf '[[["systemd-cat", "--identifier=vgs-gliff", "env", "RUST_LOG=error,gliff=info", "gliff", "--release-hotkey", "shift+escape", "--no-clipboard", "--video", "cpu", "--headless", "--server-bin", "env RUST_LOG=error,gliff_server=info gliff-server --capture shm", "--", "%s"]], false, 0]\n' "$1"
}
rd_connect_table() {
  local only="${1:-}" state host expected
  while read -r state host; do
    [[ -z $only || $state == "$only" ]] || continue
    rm -f -- "$rd_dir/remote-bin/gliff-server"
    [[ $state != present ]] || ln -s -- "$shim/gliff-server" "$rd_dir/remote-bin/gliff-server"
    : >"$rd_dir/gliff.argv"
    rd_connect_offset="$(stat -c %s -- "$instance_log")"
    if [[ $state == missing ]]; then
      expected='[[], true, 1]'
    else
      expected="$(rd_connect_expected "$host")"
    fi
    expect "$state: the launcher opens the host" ok ipc shell summon overlay vgs.launcher "{\"query\":\"Connect to $host\"}"
    expect_poll "$state: the launcher holds the keyboard" true ipc smoke activeFocusIn overlay vgs.launcher
    expect_poll "$state: the launcher selects the host" "\"Connect to $host\"" rd_first_row
    type_keys -k Return || fail "$state: Return in the launcher failed"
    expect_poll "$state: Connect preserves refusal, notice and viewer argv" "$expected" rd_connect_reading
  done <<'CASES'
missing smoke-sshd
present smoke-sshd
unreachable smoke-beta
CASES
}
rd_set beta '{"screen":"private","video":"cpu","capture":"shm","clipboard":false}'
rd_set sshd '{"screen":"private","video":"cpu","capture":"shm","clipboard":false}'
if [[ -z $rd_sshd_bin ]]; then
  not_measured remote-desktop-connect "no sshd on PATH"
else
  spawn "$rd_dir/sshd.log" "$rd_sshd_bin" -D -e -f "$rd_dir/sshd_config"
  rd_sshd_pid="$spawn_pid"
  expect_poll "the test sshd listens" up rd_listening
  rd_connect_table
fi

rd_hosting_warning() {
  local warning
  warning="$(ipc smoke readMatchingDescendant window vgs.remote-desktop Field label "Remote access" error)" || return 1
  ipc smoke statusValues "$rd_id" | py_reply 'import json,sys
v=json.load(sys.stdin)
print(json.dumps(v.get("hostingProblem") is not None and v["hostingProblem"] == json.loads(sys.argv[1])))' "$warning"
}

# Set up sign-in: the pane hands the terminal the script and the host.
forget_record
expect "System Settings opens Remote desktop" ok ipc shell summon window vgs.system '{"pane":"vgs.remote-desktop"}'
expect_poll "the first computer appears" true ipc smoke readMatchingDescendant window vgs.remote-desktop NavigationRow text smoke-beta visible
ipc smoke revealText window vgs.system NavigationRow smoke-beta >/dev/null || fail "the first computer did not scroll into view"
expect_poll "Remote access shows its SSH warning" true rd_hosting_warning
expect "the closed computer has no editor" absent ipc smoke readMatchingDescendant window vgs.remote-desktop SettingField key host visible
expect "the computer offers Connect before opening" true ipc smoke readMatchingDescendant window vgs.remote-desktop RowAction text Connect visible
expect_poll "the computer shows its sign-in action" true ipc smoke readMatchingDescendant window vgs.remote-desktop RowAction text "Set up sign-in" visible
ipc smoke revealText window vgs.system RowAction "Set up sign-in" >/dev/null || fail "the sign-in action did not scroll into view"
click_scoped_in 'window:System Settings' window vgs.remote-desktop NavigationRow smoke-beta RowAction "Set up sign-in" || fail "the click on Set up sign-in failed"
expect_poll "Set up sign-in hands the terminal the sign-in script and the first computer" "$(words vgs.remote-desktop/sign-in tui/sign-in.sh smoke-beta)" recorded_tail
expect "System Settings closes" ok ipc shell hide window vgs.system

# The script against the test sshd: a key made, installed and used; a
# private key with no .pub kept, its .pub derived; a 0644 key made private
# and used with no agent; a lone .pub kept; a passphrase key with no agent
# refused before anything runs, and with one loaded into it.
if [[ -z $rd_sshd_bin ]]; then
  not_measured remote-desktop-sign-in "no sshd on PATH"
else
  spawn "$rd_dir/agent.log" ssh-agent -D -a "$rd_agent_sock"
  rd_agent_pid="$spawn_pid"
  # An empty list answers 1. The real add still finds no agent and refuses.
  printf '#!/usr/bin/env bash\npython3 -c %q "$@" >>%q || exit\nif [[ ${RD_EMPTY_AGENT:-} == 1 && $# -eq 1 && $1 == -L ]]; then exit 1; fi\nexec %q "$@"\n' \
    'import json,sys; print(json.dumps(sys.argv[1:]))' "$rd_dir/ssh-add.argv" "$(command -v ssh-add)" >"$rd_dir/bin/ssh-add"
  chmod 755 "$rd_dir/bin/ssh-add"
  expect_poll "the agent takes the bootstrap key" ok bash -c 'SSH_AUTH_SOCK="$1" ssh-add -q "$2" 2>/dev/null && echo ok' _ "$rd_agent_sock" "$rd_dir/bootstrap"
  expect "Set up sign-in ends with sign-in working" ok rd_sign_in
  expect "the new key is in the remote authorized_keys" yes bash -c 'grep -qxF -- "$(cat "$1")" "$2" && echo yes' _ "$home/.ssh/id_ed25519.pub" "$rd_remote/.ssh/authorized_keys"
  expect "the new key alone signs in" yes rd_new_key_signs_in
  rd_key_sum="$(sha256sum <"$home/.ssh/id_ed25519")"
  rm -f -- "${home:?}/.ssh/id_ed25519.pub"
  expect "Set up sign-in with a key and no .pub ends with sign-in working" ok rd_sign_in
  expect "a key with no .pub stays as it was" "$rd_key_sum" bash -c 'sha256sum <"$1"' _ "$home/.ssh/id_ed25519"
  expect "the derived .pub adds no key line" 2 bash -c 'grep -c . "$1"' _ "$rd_remote/.ssh/authorized_keys"
  chmod 644 -- "$home/.ssh/id_ed25519"
  expect "Set up sign-in with a 0644 key and no agent ends with sign-in working" ok rd_sign_in none
  expect "the 0644 key becomes readable only by its owner" 600 stat -L -c %a -- "$home/.ssh/id_ed25519"
  rm -f -- "${home:?}/.ssh/id_ed25519"
  rd_pub_sum="$(sha256sum <"$home/.ssh/id_ed25519.pub")"
  expect "a .pub with no private key is refused" refused rd_refused
  expect "the refused run leaves the .pub as it was" "$rd_pub_sum" bash -c 'sha256sum <"$1"' _ "$home/.ssh/id_ed25519.pub"
  rm -f -- "${home:?}/.ssh/id_ed25519.pub"
  ssh-keygen -q -t ed25519 -N smoke-pass -f "$home/.ssh/id_ed25519" </dev/null || fail "the passphrase key could not be made"
  rd_key_sum="$(sha256sum <"$home/.ssh/id_ed25519")"
  expect "a passphrase key with no agent is refused" refused rd_refused none
  expect "the refused run only asks the agent for its keys" "$(words -L)" rd_agent_calls
  expect "the refused run copies no key" 2 bash -c 'grep -c . "$1"' _ "$rd_remote/.ssh/authorized_keys"
  # Control: reporting an empty agent instead of exit 2 reaches the add.
  expect "control: adding a key with no agent is refused" refused rd_refused empty-control
  expect "control: an empty agent reply leads to an add attempt" "$(words -L) $(words "$home/.ssh/id_ed25519")" rd_agent_calls
  expect "control: the failed add copies no key" 2 bash -c 'grep -c . "$1"' _ "$rd_remote/.ssh/authorized_keys"
  expect "Set up sign-in loads a passphrase key into the agent and signs in" ok rd_sign_in
  expect "the passphrase key stays as it was" "$rd_key_sum" bash -c 'sha256sum <"$1"' _ "$home/.ssh/id_ed25519"
  expect "the passphrase key alone signs in through the agent" yes rd_new_key_signs_in
fi

# The same missing-server row must fail under today's launch behavior.
rd_missing_control() {
  (failures=0
   rd_connect_table missing >"$rd_dir/missing-server-control.log"
   rd_connect_reading >"$rd_dir/missing-server-control.reading"
   echo "$failures")
}
if [[ -n $rd_sshd_bin ]] && copy_tree remote-desktop-no-server-check \
    && python3 -B "$repo/scripts/smoke/mutate.py" remote-desktop-no-server-check "$sandbox"; then
  stop_shell || :
  if start_shell "$sandbox/tree-remote-desktop-no-server-check" "$sandbox/remote-desktop-no-server-check-qs.log"; then
    expect_poll "control: the unchecked service is built" True record_exists "$rd_id"
    expect "control: launching without the remote server fails the missing-server row" 1 rd_missing_control
    expect "control: the failed row actually opened the viewer without a missing-server notice" "$(rd_connect_expected smoke-sshd)" cat -- "$rd_dir/missing-server-control.reading"
  fi
  stop_shell || :
  start_shell "$repo" "$sandbox/remote-desktop-server-check-restored-qs.log" || fail "the missing-server control restores the repository shell"
  expect_poll "the checked service is restored" True record_exists "$rd_id"
elif [[ -n $rd_sshd_bin ]]; then
  fail "the missing-server control could not prepare its copy"
fi

# Removing only the wrapper prefix must fail the same present argv case.
if [[ -n $rd_sshd_bin ]] && copy_tree remote-desktop-no-journal-prefix \
  && python3 -B "$repo/scripts/smoke/mutate.py" remote-desktop-no-journal-prefix "$sandbox"; then
  stop_shell || :
  if start_shell "$sandbox/tree-remote-desktop-no-journal-prefix" "$sandbox/remote-desktop-no-journal-prefix-qs.log"; then
    expect_poll "control: the service without the prefix is built" True record_exists "$rd_id"
    rd_prefix_failures="$(
      failures=0
      rd_connect_table present >"$rd_dir/journal-prefix-control.log"
      rd_connect_reading >"$rd_dir/journal-prefix-control.reading"
      printf '%s\n' "$failures"
    )"
    expect "control: removing the prefix fails the present argv case" 1 echo "$rd_prefix_failures"
    expect "control: the prefix-free case records no wrapper argv or missing-server refusal" '[[], false, 0]' cat -- "$rd_dir/journal-prefix-control.reading"
  fi
  stop_shell || :
  start_shell "$repo" "$sandbox/remote-desktop-journal-prefix-restored-qs.log" || fail "the prefix control restores the repository shell"
  expect_poll "the service with its prefix is restored" True record_exists "$rd_id"
elif [[ -n $rd_sshd_bin ]]; then
  fail "the journal-prefix control could not prepare its copy"
fi

# Remote access off: a session is ended, and pending-restart has its text.
# The sandbox has no notification server, so the core logs the notice
# unsent: that line is the service's one notice.
read_count rd_notices_before "hosting off reads the prior notices" log_lines 'notify: unsent plugin=vgs\.remote-desktop '
rd_viewer
rd_set hosting false
expect_poll "hosting off ends the session" gone rd_gone "$rd_pid"
rd_status "$rd_pid"
expect "the session ended by SIGTERM" 143 echo "$rd_exit"
rd_pid=""
expect_log "the service sends one notice for the ended session" "$((rd_notices_before + 1))" 'notify: unsent plugin=vgs\.remote-desktop '
expect_poll "the core reads the permission block as pending-restart" '"pending-restart"' rd_service permission
expect_poll "while pending-restart, the Remote access field has its text" true rd_values 'v.get("hostingProblem") is not None'

# Control: with a poll that never runs, the widget stays shown after the
# viewer left, and the hiding assertion fails.
rd_hides_after_leaving() {
  (failures=0
   expect_poll "the poll hides the widget after the viewer left" false rd_widget shown >"$rd_dir/control.log"
   echo "$failures")
}
if copy_tree remote-desktop-no-poll \
    && python3 -B "$repo/scripts/smoke/mutate.py" remote-desktop-no-poll "$sandbox"; then
  rd_set hosting true
  stop_shell || :
  if start_shell "$sandbox/tree-remote-desktop-no-poll" "$sandbox/remote-desktop-no-poll-qs.log"; then
    expect_poll "control: the no-poll service is built" True record_exists "$rd_id"
    rd_viewer
    rd_capture || fail "control: the row's grim capture failed: $sandbox/grim.log"
    expect_poll "control: a session shows the widget" true rd_widget shown
    kill -TERM -- "$rd_pid"
    expect_poll "control: the stand-in session ends" gone rd_gone "$rd_pid"
    rd_status "$rd_pid"
    rd_pid=""
    expect "control: with no poll, the hiding assertion fails" 1 rd_hides_after_leaving
  fi
  stop_shell || :
  start_shell "$repo" "$sandbox/remote-desktop-restored-qs.log" || fail "the remote desktop control restores the repository shell"
else
  fail "the no-poll control could not prepare its copy"
fi

rd_finish
smoke_row_abandon=()
