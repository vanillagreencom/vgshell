#!/usr/bin/env bash
# Controls for bin/vgshell-system, the closed table of system steps reached
# through `vgshell system`: the verbs and their arguments, each step's probe,
# root commands and record bytes, the one question before any write, the
# refusal of a destination VGS did not write, an undo that reverts only
# what VGS changed, the record's owner, and the NixOS configuration-only
# path. Every row runs a copy of vgshell and of the helper whose `prefix` is a
# temporary tree, so its /etc, /sys, /dev, /proc, /var and /usr are that
# tree's: sudo, gum, stat, udevadm, systemctl, modprobe, tailscale, getent,
# greetd and start-hyprland are stand-ins there, and the sudo stand-in runs
# each command under `unshare -r`, where the tree reads as root's and
# nothing outside it is writable, so no row reaches the real /etc, /dev,
# sudo, udev, systemd, greetd, PAM or tailscaled. NixOS rows bind a fixture
# over /etc/os-release in a private mount namespace, as
# scripts/test-vgshell-sudo-grant.sh does. The controls are copies of the
# helper missing one rule each.
# loads: bin/lib/unattended-restart.py -- the transaction runs from the copied library tree
set -euo pipefail

source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
suite=test-vgshell-system
source_file="$repo/bin/vgshell-system"
case "${1-}" in
  "") (($# == 0)) || exit 2 ;;
  --tailscale|--greeter) (($# == 1)) || exit 2 ;;
  *) exit 2 ;;
esac
uid="$(id -u)"; gid="$(id -g)"; user="$(id -un)"
((uid != 0)) || { echo "$suite: status=not-measured reason=runs-as-root"; exit 77; }
for tool in unshare setsid script find mount sh sha256sum jq; do
  command -v "$tool" >/dev/null || { echo "$suite: status=not-measured missing=$tool"; exit 77; }
done
unshare_bin="$(command -v unshare)"; setsid_bin="$(command -v setsid)"; script_bin="$(command -v script)"
mount_bin="$(command -v mount)"; sh_bin="$(command -v sh)"; stat_bin="$(command -v stat)"
"$unshare_bin" -r true 2>/dev/null || { echo "$suite: status=not-measured missing=user-namespaces"; exit 77; }

root="$tmp/root"; bin="$root/usr/bin"
vgs="$tmp/vgshell"; helper="$vgs/bin/vgshell-system"
rule_src="$vgs/config/system/udev/60-vgs-apple-displays.rules"
rule="$root/etc/udev/rules.d/60-vgs-apple-displays.rules"
disk_rule="$root/etc/udev/rules.d/69-vgs-disk-sleep.rules"
disk_rule_src="$vgs/config/system/udev/69-vgs-disk-sleep.rules"
wake_src="$vgs/config/system/udev/90-vgs-wake.rules"
wake_rule="$root/etc/udev/rules.d/90-vgs-wake.rules"
records="$root/var/lib/vgshell/system"
hidraw="$root/dev/hidraw0"
greeter_src="$vgs/config/system/greeter"
greeter_toml="$root/etc/greetd/vgshell.toml"
greeter_pam="$root/etc/pam.d/vgs-greeter"
dropin_dir="$root/etc/systemd/system/greetd.service.d"
greeter_dropin="$dropin_dir/vgs.conf"
greeter_dir="$root/var/lib/vgshell/greeter"
mkdir -p "$bin" "$vgs/bin" "$vgs/shell/Core" "$vgs/shell/plugins/vgs.greeter" "$vgs/config/system/udev" "$tmp/home"
cp -- "$repo/bin/vgshell" "$vgs/bin/vgshell"
cp -- "$repo/bin/vgshell-greeter-layout" "$vgs/bin/vgshell-greeter-layout"
cp -- "$repo/bin/vgshell-pkg" "$vgs/bin/vgshell-pkg"
cp -R -- "$repo/bin/lib" "$vgs/bin/lib"
cp -- "$repo/shell/Core/PackageManagers.js" "$vgs/shell/Core/PackageManagers.js"
cp -- "$repo/shell/Core/MonitorLogic.js" "$vgs/shell/Core/MonitorLogic.js"
cp -- "$repo/config/system/udev/60-vgs-apple-displays.rules" "$rule_src"
cp -- "$repo/config/system/udev/69-vgs-disk-sleep.rules" "$disk_rule_src"
cp -- "$repo/config/system/udev/90-vgs-wake.rules" "$wake_src"
cp -R -- "$repo/config/system/greeter" "$greeter_src"
cp -R -- "$repo/config/system/kill-switch" "$vgs/config/system/kill-switch"
# The first root probe must read the fixture even on an unsupported setup.
cat >"$bin/findmnt" <<EOF
#!/bin/sh
[ "\$*" = "-rn --mountpoint / -o FSTYPE" ] || exit 1
if [ -e "$tmp/overlay" ]; then echo overlay; else echo btrfs; fi
EOF
chmod +x "$bin/findmnt"
cp -- "$repo/shell/plugins/vgs.greeter/Greeter.qml" "$vgs/shell/plugins/vgs.greeter/Greeter.qml"
cp -- "$repo/shell/greeter.qml" "$vgs/shell/greeter.qml"
# The greeter account runs the install tree, so only its owner, root as the
# stat stand-in reads it, may write it, and other users read it.
chmod -R go-w "$vgs"
chmod 0755 "$vgs" "$vgs/shell" "$vgs/config" "$vgs/config/system" "$greeter_src"
for tool in python3 awk cat chmod chown env flock id install ln mkdir mv od readlink rm rmdir sed sha256sum sleep kill tee timeout touch tr; do
  tool_bin="$(command -v "$tool")" || { echo "$suite: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$tool_bin" "$bin/$tool"
done
# stat reports owner 0 for the suite's own files in an owner-and-mode read,
# as the tree reads under unshare -r, and the owner a line `<uid> <path>`
# of $tmp/owners names for that path in any read. A directory above the
# suite's tree, $tmp itself included, reads `0 755`, as the directories
# above an install under /usr do, so the greeter's install-untrusted rows
# turn on the tree's own owners and modes alone.
cat >"$bin/stat" <<EOF
#!/bin/sh
for last; do :; done
if [ "\$1 \$2" = "-c %u %a" ]; then
  case "$tmp/" in "\$last"/*) echo "0 755"; exit 0 ;; esac
  [ "\$last" = / ] && { echo "0 755"; exit 0; }
fi
out="\$($stat_bin "\$@")" || exit \$?
owner=""
[ -f "$tmp/owners" ] && owner="\$(awk -v p="\$last" '{ u = \$1; sub(/^[^ ]* /, ""); if (\$0 == p) o = u } END { print o }' "$tmp/owners")"
if [ -n "\$owner" ] && { [ "\$1 \$2" = "-c %u" ] || [ "\$1 \$2" = "-c %u %a" ]; }; then
  printf '%s\n' "\$out" | sed "s/^[0-9][0-9]*/\$owner/"
else
  printf '%s\n' "\$out" | sed 's/^$uid /0 /'
fi
EOF
# sudo: -k and -n are recorded and answer at once; any other call is
# recorded, exits with $tmp/sudo-exit when present, else runs its command
# as the namespace's root. $tmp/sudo-fail-command names an exact argv line
# and occurrence to refuse, leaving that argv in sudo-refused.
# Only root maps under unshare -r, so an install's
# -o and -g owner reads 0 there, which is the suite's own account outside;
# the log keeps the owner the step asked for.
cat >"$bin/sudo" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/sudo.log"
if [ "\$1 \${2-}" = "-k --" ]; then
  [ -f "$tmp/release-status" ] || exit 1
  cat "$tmp/release-reply"
  exit "\$(cat "$tmp/release-status")"
fi
case "\$1" in -k|-n) exit 0 ;; esac
[ "\$1" = -- ] && shift
if [ -f "$tmp/sudo-exit" ]; then read -r st <"$tmp/sudo-exit"; exit "\$st"; fi
if [ -f "$tmp/sudo-fail-command" ]; then
  { IFS= read -r fail_command; IFS= read -r fail_call; } <"$tmp/sudo-fail-command"
  if [ "\$*" = "\$fail_command" ] && [ "\$(awk -v command="-- \$*" '\$0 == command { n++ } END { print n }' "$tmp/sudo.log")" = "\$fail_call" ]; then
    printf '%s\n' "\$*" >"$tmp/sudo-refused"
    exit 1
  fi
fi
if [ "\$1 \${2-}" = "$bin/tailscale login" ] && [ -f "$tmp/login-mode" ]; then
  read -r login_mode <"$tmp/login-mode" || :
  [ "\$login_mode" != failed-start ] || exit 127
fi
if [ "\${1##*/}" = install ]; then
  args="" prev=""
  for a; do
    case "\$prev" in -o|-g) a=0 ;; esac
    args="\$args '\$a'"
    prev="\$a"
  done
  eval "set -- \$args"
fi
exec $unshare_bin -r "\$@"
EOF
# udevadm: a trigger gives the Apple node the access the rule grants while
# the VGS rule or $tmp/other-rule exists, and takes it away otherwise; it
# fails while $tmp/udev-fail exists.
cat >"$bin/udevadm" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/udevadm.log"
[ -e "$tmp/udev-fail" ] && exit 1
if [ "\$1" = trigger ]; then
  if [ -e "$rule" ] || [ -e "$tmp/other-rule" ]; then chmod 0600 "$hidraw"; else chmod 0000 "$hidraw"; fi
  if [ "\$2" = --subsystem-match=usb ] && [ -f "$tmp/wake-expected" ]; then
    while read -r device state; do
      [ -e "$wake_rule" ] || state=disabled
      printf '%s\\n' "\$state" >"$root/sys/bus/usb/devices/\$device/power/wakeup"
    done <"$tmp/wake-expected"
  fi
fi
exit 0
EOF
# systemctl answers from $tmp/units/<unit>.{active,enabled,failed,masked,missing},
# and enable --now leaves a unit with <unit>.no-start inactive;
# reload fails for a unit with <unit>.no-reload; ollama.service started at the
# time $tmp/units/ollama-start holds, and a restart puts the one of
# $tmp/units/ollama-restart there;
# display-manager.service is an alias of the unit $tmp/units/display-manager
# names, else of an enabled greetd.service, else of no unit; the default
# target is the one $tmp/units/default-target names, else graphical.target.
cat >"$bin/systemctl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/systemctl.log"
u="$tmp/units"
case "\$1 \$2" in
  "is-active --quiet") [ -e "\$u/\$3.active" ] ;;
  "is-active --")
    if [ -e "\$u/\$3.unreadable" ]; then exit 1
    elif [ -e "\$u/\$3.active" ]; then echo active
    elif [ -e "\$u/\$3.failed" ]; then echo failed; exit 3
    else echo inactive; exit 3
    fi ;;
  "is-enabled --quiet") [ -e "\$u/\$3.enabled" ] ;;
  "is-enabled systemd-resolved.service")
    if [ -e "\$u/\$2.static" ]; then echo static; exit 1
    elif [ -e "\$u/\$2.enabled" ]; then echo enabled
    else echo disabled; exit 1
    fi ;;
  "is-failed --quiet") [ -e "\$u/\$3.failed" ] ;;
  "show --property=LoadState")
    if [ -e "\$u/\$4.missing" ]; then echo not-found; elif [ -e "\$u/\$4.masked" ]; then echo masked; else echo loaded; fi ;;
  "show --property=ExecMainStartTimestamp")
    [ "\$3 \$4 \$5" = "--value --timestamp=unix ollama.service" ] || exit 64
    cat "\$u/ollama-start" ;;
  "show --property=Id")
    [ "\$4" = display-manager.service ] || exit 64
    if [ -e "\$u/display-manager" ]; then cat "\$u/display-manager"; elif [ -e "\$u/greetd.service.enabled" ]; then echo greetd.service; else echo display-manager.service; fi ;;
  "enable --now")
    touch "\$u/\$3.enabled"
    if [ ! -e "\$u/\$3.no-start" ]; then
      touch "\$u/\$3.active"
      if [ "\$3" = systemd-resolved.service ]; then touch "$root/run/systemd/resolve/stub-resolv.conf"; fi
    fi ;;
  "disable --now") rm -f "\$u/\$3.enabled" "\$u/\$3.active" ;;
  "restart "*) touch "\$u/\$2.active"; [ ! -e "\$u/ollama-restart" ] || cat "\$u/ollama-restart" >"\$u/ollama-start" ;;
  "reset-failed "*) rm -f "\$u/\$2.failed" ;;
  "enable "*) touch "\$u/\$2.enabled" ;;
  "disable "*) rm -f "\$u/\$2.enabled" ;;
  "stop "*) rm -f "\$u/\$2.active" ;;
  "reload "*)
    [ ! -e "\$u/\$2.no-reload" ] || exit 1
    if [ "\$2" = systemd-logind.service ] && [ ! -e "$tmp/logind-stale" ]; then
      : >"$tmp/logind-values"
      for spec in power-key:HandlePowerKey:poweroff lid-switch:HandleLidSwitch:suspend; do
        step="\${spec%%:*}"; rest="\${spec#*:}"; prop="\${rest%%:*}"; value="\${rest#*:}"
        file="$root/etc/systemd/logind.conf.d/60-vgs-\$step.conf"
        if [ -f "\$file" ]; then value="\$(sed -n "s/^\$prop=//p" "\$file")"; fi
        printf '%s=%s\n' "\$prop" "\$value" >>"$tmp/logind-values"
      done
    fi ;;
  "restart "*) touch "\$u/\$2.active" ;;
  "daemon-reload ") ;;
  "get-default ") if [ -e "\$u/default-target" ]; then cat "\$u/default-target"; else echo graphical.target; fi ;;
  "set-default "*) printf '%s\n' "\$2" >"\$u/default-target" ;;
  *) exit 64 ;;
esac
EOF
# No request can reach the host login service. This fake reads only the
# state the fake synchronous reload above publishes.
cat >"$bin/loginctl" <<EOF
#!/bin/sh
[ -f "$tmp/logind-values" ] || exit 1
[ "\$1" = show-session ] && [ "\$3 \$4" = "--value --no-pager" ] || exit 64
case "\$2" in --property=HandlePowerKey|--property=HandleLidSwitch) ;; *) exit 64 ;; esac
sed -n "s/^\${2#--property=}=//p" "$tmp/logind-values"
EOF
chmod +x "$bin/loginctl"
# getent answers one greeter account, the one $tmp/greeter-name names, else
# `greeter`; none while $tmp/no-greeter exists, and it fails while
# $tmp/getent-fail exists.
cat >"$bin/getent" <<EOF
#!/bin/sh
[ -e "$tmp/getent-fail" ] && exit 3
[ "\$1" = passwd ] || exit 64
[ -e "$tmp/no-greeter" ] && exit 2
name=greeter
[ -e "$tmp/greeter-name" ] && read -r name <"$tmp/greeter-name"
[ "\$2" = "\$name" ] || exit 2
echo "\$name:x:958:958:greetd greeter user:/:/bin/bash"
EOF
# greetd and start-hyprland are only found; no row runs them.
printf '#!/bin/sh\nexit 64\n' >"$bin/greetd"
printf '#!/bin/sh\nexit 64\n' >"$bin/start-hyprland"
# nft records its argv and stdin in $tmp/nft.log; no call reaches the
# kernel's rules, which scripts/test-vpn-kill-switch.sh holds.
cat >"$bin/nft" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/nft.log"
cat >>"$tmp/nft.log"
EOF
chmod +x "$bin/nft"
# These stand-ins store capability text beside the fixture binary. They
# never read or write security.capability, and bandwhich never captures.
cat >"$bin/getcap" <<EOF
#!/bin/sh
[ -e "$tmp/getcap-fail" ] && exit 1
for last; do :; done
printf '%s\n' "\$last" >>"$tmp/capture-probes"
caps="$tmp/capture-caps"
case "\$last" in "$root/run/wrappers/"*) caps="$tmp/wrapper-caps" ;; esac
[ -s "\$caps" ] || exit 0
printf '%s %s\n' "\$last" "\$(cat "\$caps")"
EOF
cat >"$bin/setcap" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/setcap.log"
[ -e "$records/bandwhich-capture" ] || exit 64
[ -e "$tmp/setcap-fail" ] && exit 1
case "\$1" in
  -r) : >"$tmp/capture-caps" ;;
  *) printf '%s\n' 'cap_dac_read_search,cap_net_admin,cap_net_raw,cap_sys_ptrace=ep' >"$tmp/capture-caps" ;;
esac
EOF
# modprobe i2c-dev registers the class and the display adapter's node,
# readable while $tmp/i2c-rule exists; -r takes both away.
cat >"$bin/modprobe" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/modprobe.log"
case "\$*" in
  i2c-dev)
    mkdir -p "$root/sys/class/i2c-dev"; : >"$root/dev/i2c-5"
    if [ -e "$tmp/i2c-rule" ]; then chmod 0600 "$root/dev/i2c-5"; else chmod 0000 "$root/dev/i2c-5"; fi ;;
  "-r i2c-dev") rm -rf "$root/sys/class/i2c-dev" "$root/dev/i2c-5" ;;
  *) exit 64 ;;
esac
EOF
# Per-profile fixture: login switches selection before reporting refusal,
# matching cli/login.go in Tailscale v1.104.1. No call reaches a daemon.
cat >"$bin/tailscale" <<EOF
#!$(command -v python3)
import json, os, signal, sys, time
from pathlib import Path
root = Path("$tmp")
args = sys.argv[1:]
with (root / "tailscale.log").open("a") as log:
    log.write(" ".join(args) + "\n")
# newUpFlagSet in v1.104.1 registers --json only for up, never login.
if args and args[0] == "login" and "--json" in args:
    (root / "unsupported-login-json").touch()
    sys.exit(2)
if (root / "tailscaled-down").exists():
    sys.exit(1)
state_path = root / "profiles"
state = json.loads(state_path.read_text()) if state_path.exists() else {"selected": "a1b2", "ids": ["a1b2"], "operators": {}, "running": True}
operator = root / "operator"
mode_path = root / "login-mode"
mode = mode_path.read_text().strip() if mode_path.exists() else "success"
def save():
    state_path.write_text(json.dumps(state))
if args == ["get", "operator"]:
    print(operator.read_text())
elif len(args) == 2 and args[0] == "set" and args[1].startswith("--operator="):
    operator.write_text(args[1].partition("=")[2])
elif args == ["switch", "--list", "--json"]:
    if mode == "bad-preflight" and state["selected"] == "a1b2":
        print("unreadable")
    else:
        print(json.dumps([{"id": ident, "selected": ident == state["selected"]} for ident in state["ids"]]))
elif args == ["debug", "prefs"]:
    print(json.dumps({"WantRunning": state["running"]}))
elif args == ["status", "--json"]:
    backend = "NeedsLogin" if not state["selected"] else ("Running" if state["running"] else "Stopped")
    waiting = state["selected"] == "b2c3" and not (root / "browser-opened").exists()
    if waiting and mode == "cancel-group":
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        os.killpg(os.getpgrp(), signal.SIGINT)
        sys.exit(1)
    if waiting:
        backend = "NeedsLogin"
    if mode == "device-approval" and state["selected"] == "b2c3":
        backend = "NeedsMachineAuth"
    authenticated = bool(state["selected"]) and not waiting and not (mode == "unauthenticated" and state["selected"] == "b2c3")
    address = "https://login.tailscale.com/a/fixture-secret" if waiting and mode != "missing-address" else ""
    print(json.dumps({"BackendState": backend, "HaveNodeKey": authenticated, "AuthURL": address}))
elif len(args) == 2 and args[0] == "switch":
    if mode == "restore-fail":
        sys.exit(1)
    state["operators"][state["selected"]] = operator.read_text()
    if args[1] not in state["ids"]:
        sys.exit(1)
    state["selected"] = args[1]
    operator.write_text(state["operators"].get(args[1], ""))
    state["running"] = True
    save()
elif args in (["up"], ["down"]):
    state["running"] = args[0] == "up"
    save()
elif args == ["logout"]:
    state["ids"] = [ident for ident in state["ids"] if ident != state["selected"]]
    state["selected"] = ""
    state["running"] = False
    operator.write_text("")
    save()
elif len(args) == 4 and args[0] == "login" and args[1].startswith("--operator=") and args[2:] == ["--timeout", "0"]:
    state["operators"][state["selected"]] = operator.read_text()
    state["selected"] = "b2c3"
    state["ids"] = list(dict.fromkeys(state["ids"] + ["b2c3"]))
    state["running"] = True
    operator.write_text(args[1].partition("=")[2])
    save()
    if mode in ("refused", "restore-fail"):
        sys.exit(1)
    if mode == "missing-address":
        sys.exit(0)
    print("To authenticate, visit: https://login.tailscale.com/a/private-cli-text", flush=True)
    def ended(signum, frame):
        (root / "login-ended").touch()
        sys.exit(1)
    signal.signal(signal.SIGTERM, ended)
    if mode == "cancel":
        os.kill(os.getppid(), signal.SIGTERM)
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if mode not in ("deadline", "cancel", "cancel-group", "device-approval") and (root / "browser-opened").exists():
            sys.exit(0)
        time.sleep(0.01)
    sys.exit(1)
else:
    sys.exit(64)
EOF
# nmcli answers from the profiles and devices of $tmp/nm.json and logs each
# call; it fails while $tmp/nm-down exists. A modify refuses a list of
# servers for a method that takes none, as NetworkManager 1.58.1's
# nm-setting-ip4-config.c and nm-setting-ip6-config.c verify() do, and any
# modify before the DNS record exists. A profile with no ipv4 or ipv6
# setting prints no line for its fields, as src/nmcli/connections.c in
# 1.58.1 does. The modify of the profile $tmp/nm-modify-fails names fails
# once, and the reapply of the device $tmp/nm-reapply-refused names fails.
# No call reaches NetworkManager. dns_fixture installs it.
cat >"$tmp/nmcli-standin" <<EOF
#!$(command -v python3)
import json, sys
from pathlib import Path
root = Path("$tmp")
args = sys.argv[1:]
with (root / "nmcli.log").open("a") as log:
    log.write(" ".join(args) + "\\n")
if (root / "nm-down").exists():
    sys.exit(8)
path = root / "nm.json"
state = json.loads(path.read_text())
profiles = {p["connection.uuid"]: p for p in state["profiles"]}
no_servers = {"ipv4": ("link-local", "shared", "disabled"), "ipv6": ("ignore", "link-local", "disabled")}
columns = {"UUID": "connection.uuid", "TYPE": "connection.type", "PORT": "connection.port-type"}
def refused(name, value):
    path = root / name
    return path.exists() and path.read_text().strip() == value
if args[:2] == ["-t", "-f"] and args[3:] == ["connection", "show"] and set(args[2].split(",")) <= set(columns):
    for p in state["profiles"]:
        print(":".join(p.get(columns[c], "") for c in args[2].split(",")))
elif args[:3] == ["--escape", "no", "-g"] and args[4:6] == ["connection", "show"] and args[6::2] == ["uuid"] * (len(args[6:]) // 2):
    print("\\n\\n".join("\\n".join(profiles[u][f] for f in args[3].split(",") if f in profiles[u]) for u in args[7::2]))
elif args == ["-t", "-f", "DEVICE,TYPE,STATE", "device", "status"]:
    for d in state["devices"]:
        print(":".join((d["device"], d["type"], d["state"])))
elif args[:3] == ["connection", "modify", "uuid"] and len(args) % 2 == 0:
    if not Path("$records/dns").exists():
        sys.exit(64)
    if refused("nm-modify-fails", args[3]):
        (root / "nm-modify-fails").unlink()
        sys.exit(1)
    p = profiles[args[3]]
    for key, value in zip(args[4::2], args[5::2]):
        family = key.split(".")[0]
        if key in ("ipv4.dns", "ipv6.dns"):
            value = ",".join(value.replace(",", " ").split())
            if value and p[family + ".method"] in no_servers[family]:
                sys.exit(4)
        elif key not in ("ipv4.ignore-auto-dns", "ipv6.ignore-auto-dns") or value not in ("yes", "no"):
            sys.exit(64)
        p[key] = value
    path.write_text(json.dumps(state, indent=1))
elif args[:2] == ["device", "reapply"] and len(args) == 3:
    if refused("nm-reapply-refused", args[2]):
        sys.exit(1)
elif args in (["general", "reload", "conf"], ["general", "reload", "dns-full"]):
    pass
else:
    sys.exit(64)
EOF
chmod +x "$tmp/nmcli-standin"
cat >"$bin/xdg-open" <<EOF
#!/bin/sh
printf '%s\n' "\$(id -u)" >"$tmp/browser-uid"
printf '%s\n' "\$1" >"$tmp/browser-address"
: >"$tmp/browser-opened"
[ ! -e "$tmp/browser-fail" ]
EOF
chmod +x "$bin/xdg-open"
# gum confirm records its arguments, runs $tmp/gum-hook when present and
# answers with $tmp/gum-answer; gum input answers the terminal's next line.
cat >"$bin/gum" <<EOF
#!/bin/sh
if [ "\$1" = input ]; then IFS= read -r line || exit 130; printf '%s\n' "\$line"; exit 0; fi
[ "\$1" = confirm ] || exit 0
printf '%s\n' "\$@" >"$tmp/gum.log"
[ -x "$tmp/gum-hook" ] && "$tmp/gum-hook"
read -r st <"$tmp/gum-answer"
exit "\$st"
EOF
chmod +x "$bin"/stat "$bin"/sudo "$bin"/udevadm "$bin"/systemctl "$bin"/modprobe "$bin"/tailscale "$bin"/gum "$bin"/getent "$bin"/greetd "$bin"/start-hyprland
chmod +x "$bin/getcap" "$bin/setcap"

# SOURCE's `prefix=` line, which must occur once, names the tree.
place() { # SOURCE
  check "the helper's prefix line occurs once" test "$(grep -c '^prefix=$' "$1")" == 1
  sed "s|^prefix=\$|prefix=$root|" "$1" >"$helper"
  chmod +x "$helper"
  python3 - "$repo/bin/lib/tailscale-account.py" "$vgs/bin/lib/tailscale-account.py" "$root" <<'PYACCOUNT'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
for before, after in [('PREFIX = ""', 'PREFIX = ' + repr(sys.argv[3])), ('LOGIN_TIMEOUT = 300', 'LOGIN_TIMEOUT = 1'), ('ADDRESS_TIMEOUT = 30', 'ADDRESS_TIMEOUT = 0.5')]:
    assert source.count(before) == 1
    source = source.replace(before, after)
Path(sys.argv[2]).write_text(source)
PYACCOUNT
  check "the placed helper names the tree" test "$(grep -c "^prefix=$root\$" "$helper")" == 1
}
boot_a=11111111-2222-3333-4444-555555555555
boot_b=99999999-8888-7777-6666-555555555555
grant_a=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
grant_b=ffffffff-bbbb-cccc-dddd-eeeeeeeeeeee
# A tree with one Apple display whose hidraw node is closed to the user,
# one other HID device, one display-class i2c adapter beside one that is
# not, no i2c-dev module, bluetooth and sshd.service installed and stopped,
# no Debian ssh.service, no tailscaled,
# no operator, greetd installed and disabled with no display manager
# enabled, and every record cleared.
fresh() {
  rm -rf -- "${root:?}/etc" "${root:?}/sys" "${root:?}/dev" "${root:?}/var" "${root:?}/proc" "${root:?}/run" "${root:?}/nix" "${root:?}/usr/share" "$tmp/units"
  mkdir -p "$root/etc/udev/rules.d" "$root/etc/greetd" "$root/etc/pam.d" "$root/etc/systemd/system" "$root/dev" "$root/var/lib" "$root/proc/sys/kernel/random" "$root/run" "$tmp/units"
  chmod 0755 "$root/etc" "$root/etc/udev" "$root/etc/udev/rules.d" "$root/etc/greetd" "$root/etc/pam.d" "$root/etc/systemd" "$root/etc/systemd/system" "$root/var" "$root/var/lib" "$root/run"
  rm -rf -- "${root:?}/usr/local" "${tmp:?}/nft.log"; mkdir -p "$root/usr/local/bin"; chmod 0755 "$root/usr/local" "$root/usr/local/bin"
  mkdir -p "$root/sys/block" "$root/sys/class/hidraw/hidraw0/device" "$root/sys/class/hidraw/hidraw1/device"
  printf 'DRIVER=hid-generic\nHID_ID=0003:000005AC:00009243\nHID_NAME=Apple Inc. Pro Display XDR\n' >"$root/sys/class/hidraw/hidraw0/device/uevent"
  printf 'HID_ID=0003:0000046D:0000C52B\n' >"$root/sys/class/hidraw/hidraw1/device/uevent"
  : >"$hidraw"; : >"$root/dev/hidraw1"; chmod 0000 "$hidraw"; chmod 0600 "$root/dev/hidraw1"
  local gpu="$root/sys/devices/pci0000:00/0000:00:01.0"
  mkdir -p "$gpu/drm/card1/card1-DP-1/i2c-5" "$root/sys/devices/platform/i2c-0" "$root/sys/bus/i2c/devices"
  printf '0x030000\n' >"$gpu/class"
  ln -s ../../../devices/pci0000:00/0000:00:01.0/drm/card1/card1-DP-1/i2c-5 "$root/sys/bus/i2c/devices/i2c-5"
  ln -s ../../../devices/platform/i2c-0 "$root/sys/bus/i2c/devices/i2c-0"
  printf '%s\n' "$boot_a" >"$root/proc/sys/kernel/random/boot_id"
  printf '%s\n' "$grant_a" >"$root/proc/sys/kernel/random/uuid"
  touch "$tmp/units/tailscaled.service.missing" "$tmp/units/ssh.service.missing"
  : >"$tmp/operator"
  rm -f -- "${tmp:?}"/{profiles,login-mode,browser-opened,browser-fail,browser-uid,browser-address,login-ended,unsupported-login-json}
  rm -f -- "$tmp"/{sudo.log,udevadm.log,systemctl.log,modprobe.log,tailscale.log,gum.log,gum-hook,foreign,sudo-exit,udev-fail,other-rule,i2c-rule,tailscaled-down,before-tree,after-tree,no-greeter,getent-fail,owners,greeter-name}
  rm -f -- "$tmp/sudo-fail-command" "$tmp/sudo-refused"
  printf '0\n' >"$tmp/gum-answer"
  rm -f -- "${bin:?}/hdparm"
  rm -f -- "${root:?}/usr/sbin/hdparm"
  rm -rf -- "${root:?}/usr/lib/ollama"
  rm -f -- "$bin/bandwhich" "$tmp/capture-caps" "$tmp/wrapper-caps" "$tmp/capture-probes" "$tmp/getcap-fail" "$tmp/setcap-fail" "$tmp/setcap.log"
  rm -f -- "$tmp/wake-expected"
  rm -f -- "$tmp/logind-values" "$tmp/logind-stale"
  rm -f -- "${bin:?}/iw" "${bin:?}/ufw" "${tmp:?}/iw-phy" "${tmp:?}/iw-ap" "${tmp:?}/iw.log" "${tmp:?}/ufw.log" "${tmp:?}/iw-info-fail" "${tmp:?}/ufw-show-header"
  rm -f -- "${bin:?}/nmcli" "${tmp:?}/nm.json" "${tmp:?}/nmcli.log" "${tmp:?}/nm-down" "${tmp:?}/nm-modify-fails" "${tmp:?}/nm-reapply-refused"
}
wake_fixture() {
  local device class state interface protocol
  while read -r device class state interface protocol; do
    mkdir -p "$root/sys/bus/usb/devices/$device/power"
    printf '%s\n' "$class" >"$root/sys/bus/usb/devices/$device/bDeviceClass"
    printf '%s\n' "$state" >"$root/sys/bus/usb/devices/$device/power/wakeup"
    printf '%s %s\n' "$device" "$state" >>"$tmp/wake-expected"
    [[ $interface != - ]] || continue
    mkdir -p "$root/sys/bus/usb/devices/$device/$device:$interface"
    printf '03\n' >"$root/sys/bus/usb/devices/$device/$device:$interface/bInterfaceClass"
    printf '%s\n' "$([[ $protocol == 00 ]] && echo 00 || echo 01)" >"$root/sys/bus/usb/devices/$device/$device:$interface/bInterfaceSubClass"
    printf '%s\n' "$protocol" >"$root/sys/bus/usb/devices/$device/$device:$interface/bInterfaceProtocol"
  done <<'USB_DEVICES'
usb1 09 enabled - -
1-1 09 enabled - -
1-2 e0 enabled - -
1-3 00 enabled 1.1 01
1-4 00 enabled 1.0 02
1-5 00 disabled 1.0 00
1-6 00 disabled - -
USB_DEVICES
  # No wake capability, a non-USB wake source, and ACPI are not changed.
  mkdir -p "$root/sys/bus/usb/devices/1-7/power" "$root/sys/bus/pci/devices/0000:00:01.0/power" "$root/proc/acpi"
  printf '00\n' >"$root/sys/bus/usb/devices/1-7/bDeviceClass"
  : >"$root/sys/bus/usb/devices/1-7/power/wakeup"
  printf 'enabled\n' >"$root/sys/bus/pci/devices/0000:00:01.0/power/wakeup"
  printf 'XHC enabled\n' >"$root/proc/acpi/wakeup"
}
capture_fixture() { printf '#!/bin/sh\nexit 64\n' >"$bin/bandwhich"; chmod 0755 "$bin/bandwhich"; }
disk_fixture() {
  local executable_dir="${1:-$bin}"
  mkdir -p "$root/sys/block/sda/queue" "$root/sys/block/sda/sda1/queue"
  printf '1\n' >"$root/sys/block/sda/queue/rotational"
  printf '1\n' >"$root/sys/block/sda/sda1/queue/rotational"
  mkdir -p "$executable_dir"
  printf '#!/bin/sh\nexit 97\n' >"$executable_dir/hdparm"
  chmod 0755 "$executable_dir/hdparm"
}
logind_fixture() {
  mkdir -p "$root/proc/acpi/button/lid/LID0"
  printf 'state: open\n' >"$root/proc/acpi/button/lid/LID0/state"
  printf 'HandlePowerKey=poweroff\nHandleLidSwitch=suspend\n' >"$tmp/logind-values"
  touch "$tmp/units/systemd-logind.service.active"
}
# NixOS activation publishes its generated wrapper directory through bin.
capture_wrapper="$root/run/wrappers/wrappers.fixture/bandwhich"
capture_wrapper_fixture() {
  mkdir -p -- "${capture_wrapper%/*}"
  chmod 0755 "$root/run" "$root/run/wrappers" "${capture_wrapper%/*}"
  ln -s -- wrappers.fixture "$root/run/wrappers/bin"
  printf '#!/bin/sh\nexit 64\n' >"$capture_wrapper"
  chmod 0755 "$capture_wrapper"
}
caller="$tmp/caller"; mkdir -p "$caller"
ln -s -- "$node_bin" "$caller/node"
nixos_path="$tmp/nixos-path"; mkdir -p "$nixos_path"
printf '#!/bin/sh\nexit 0\n' >"$nixos_path/nix"; chmod +x "$nixos_path/nix"
no_node_path="$tmp/no-node-path"; mkdir -p "$no_node_path"
for tool in bash readlink dirname id; do
  tool_bin="$(command -v "$tool")" || { echo "$suite: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$tool_bin" "$no_node_path/$tool"
done
nixos_os_release="$tmp/os-release-nixos"
printf 'NAME=NixOS\nID=nixos\n' >"$nixos_os_release"
nixos_mount_script="$mount_bin --bind \"\$1\" /etc/os-release && shift && exec $unshare_bin --user --map-user=$uid --map-group=$gid \"\$@\""
nixos_probe=0
"$unshare_bin" -rm "$sh_bin" -c "$nixos_mount_script" sh "$nixos_os_release" "$sh_bin" -c "[ \"\$(id -u)\" = \"$uid\" ] && grep -qx ID=nixos /etc/os-release" 2>/dev/null || nixos_probe=$?
((nixos_probe == 0)) || { echo "$suite: status=not-measured missing=nixos-os-release-namespace"; exit 77; }
row_env=(env -i HOME="$tmp/home" PATH="$caller:/usr/bin:/bin" LANG=C.UTF-8)
verdict() { # NAME WANT_EXIT WANT_FIRST_STDERR STATUS
  local err=""
  [[ -s $tmp/err ]] && IFS= read -r err <"$tmp/err"
  if [[ $4 == "$2" && ($3 == "*" || $err == "$3") ]]; then ok "$1"; else fail "$1: exit=$4 want=$2 stderr=[$err] want=[$3]"; fi
}
# run NAME WANT_EXIT WANT_FIRST_STDERR ARGS...: vgshell system ARGS in a
# session with no terminal; `*` takes any stderr. Stdout lands in $tmp/out.
run() {
  local name="$1" want_exit="$2" want_err="$3" status=0
  shift 3
  "${row_env[@]}" "$setsid_bin" -w "$vgs/bin/vgshell" system "$@" </dev/null >"$tmp/out" 2>"$tmp/err" || status=$?
  verdict "$name" "$want_exit" "$want_err" "$status"
}
# run_tty NAME WANT_EXIT ARGS...: the same on a pseudo-terminal; stdout and
# stderr together land in $tmp/out, carriage returns dropped.
tty_env=()
run_tty() {
  local name="$1" want_exit="$2" status=0 input=/dev/null
  shift 2
  local command=("$vgs/bin/vgshell" system)
  if [[ $1 == vpn-kill-switch-off ]]; then command=("$helper"); fi
  if [[ -n ${TTY_INPUT+x} ]]; then
    printf '%s\n' "$TTY_INPUT" >"$tmp/tty-input"
    input="$tmp/tty-input"
  fi
  "${row_env[@]}" SHELL="$BASH" "${tty_env[@]}" "$script_bin" -qec "$(printf '%q ' "${command[@]}" "$@")" /dev/null <"$input" >"$tmp/raw" 2>&1 || status=$?
  tr -d '\r' <"$tmp/raw" >"$tmp/out"
  if [[ $status == "$want_exit" ]]; then ok "$name"; else fail "$name: exit=$status want=$want_exit output=[$(cat "$tmp/out")]"; fi
}
tree_snapshot() { find "$root" "$tmp/units" -printf '%P %y %s %m %T@\n' | sort; }
# run_nixos NAME WANT_EXIT WANT_FIRST_STDERR PATH ARGS...: vgshell system with
# NixOS's os-release bound, the tree snapshotted around it.
run_nixos() {
  local name="$1" want_exit="$2" want_err="$3" path_value="$4" status=0
  shift 4
  tree_snapshot >"$tmp/before-tree"
  env -i HOME="$tmp/home" PATH="$path_value" LANG=C.UTF-8 \
    "$unshare_bin" -rm "$sh_bin" -c "$nixos_mount_script" sh "$nixos_os_release" "$setsid_bin" -w "$vgs/bin/vgshell" system "$@" \
    </dev/null >"$tmp/out" 2>"$tmp/err" || status=$?
  tree_snapshot >"$tmp/after-tree"
  verdict "$name" "$want_exit" "$want_err" "$status"
}
untouched() { cmp -s -- "$tmp/before-tree" "$tmp/after-tree"; }
out_has() { grep -qF -- "$1" "$tmp/out"; }
out_is() { test "$(cat "$tmp/out")" == "$1"; }
last_out_is() { test "$(tail -n 1 "$tmp/out")" == "$1"; }
sudo_calls() { cat -- "$tmp/sudo.log" 2>/dev/null; }
no_sudo() { test ! -e "$tmp/sudo.log"; }
state_json() { # STATE-REASON per step, table order
  printf '{"steps":{"apple-displays":{"state":"%s","reason":"%s"},"disk-sleep":{"state":"absent","reason":"no-disk"},"i2c-dev":{"state":"%s","reason":"%s"},"service-bluetooth":{"state":"%s","reason":"%s"},"service-avahi":{"state":"%s","reason":"%s"},"service-tailscaled":{"state":"%s","reason":"%s"},"service-cups":{"state":"%s","reason":"%s"},"service-sshd":{"state":"%s","reason":"%s"},"service-ollama":{"state":"%s","reason":"%s"},"service-resolved":{"state":"denied","reason":"resolv-conf-not-stub"},"tailscale-operator":{"state":"%s","reason":"%s"},"tailscale-account-add":{"state":"needed","reason":"account-add"},"greeter":{"state":"%s","reason":"%s"},"bandwhich-capture":{"state":"absent","reason":"bandwhich-missing"},"reboot-notice":{"state":"absent","reason":"hook-missing"},"vgs-quickshell-repository":{"state":"absent","reason":"command-missing"},"wake-sources":{"state":"absent","reason":"no-device"},"dns-cloudflare":{"state":"absent","reason":"networkmanager-missing"},"dns-google":{"state":"absent","reason":"networkmanager-missing"},"dns-custom":{"state":"absent","reason":"networkmanager-missing"},"vpn-kill-switch":{"state":"%s","reason":"%s"},"power-key":{"state":"unknown","reason":"logind-unavailable","values":["poweroff","suspend","hibernate","ignore"],"value":null,"present":true},"lid-switch":{"state":"unknown","reason":"logind-unavailable","values":["suspend","hibernate","ignore"],"value":null,"present":false},"wifi-hotspot":{"state":"absent","reason":"wifi-missing"},"airplay-send-ports":{"state":"ready","reason":"firewall-off"},"airplay-ports":{"state":"ready","reason":"firewall-off"},"unattended-restart":{"state":"absent","reason":"boot-setup-unsupported"}}}' "$@"
}
step_state() { # STEP: the state status --json reads for it
  "${row_env[@]}" "$vgs/bin/vgshell" system status --json </dev/null 2>/dev/null |
    python3 -c 'import json,sys; s=json.load(sys.stdin)["steps"][sys.argv[1]]; print(s["state"] + " " + s["reason"])' "$1"
}
# The sudo calls one session makes: the cold start, the password check,
# each COMMAND as one line, and the credential dropped at the end.
session() { printf '%s\n' -k /usr/bin/true "$@" -k; }
p() { printf '%s' "$bin/$1"; }
descriptions_complete() { # FILE: each declared step has apply and undo copy
  python3 - "$1" <<'PY'
import pathlib, re, sys

source = pathlib.Path(sys.argv[1]).read_text()
steps = re.search(r"^steps=\(([^\n]+)\)$", source, re.M).group(1).split()
assert "tailscale-operator" in steps
descriptions = dict(re.findall(r"^  \[([^]]+)\]='([^']*)'$", source, re.M))
for step in steps:
    for verb in ("apply", "undo"):
        assert descriptions.get(verb + ":" + step, "").strip(), (verb, step)
PY
}
shown_commands() { # the shared block's commands, with display wrapping removed
  python3 - "$tmp/out" <<'PY'
import pathlib, re, sys

text = re.sub(r"\x1b\[[0-9;:]*m", "", pathlib.Path(sys.argv[1]).read_text())
current = ""
for line in text.splitlines():
    if line == "   │":
        if current:
            print(current)
            current = ""
    elif line.startswith("   │ ↳ "):
        current += " " + line[7:]
    elif line.startswith("   │ "):
        current += ("\n" if current else "") + line[5:]
if current:
    print(current)
PY
}
shown_greeter_configuration() {
  local preview body header
  preview="$(shown_commands)" || return
  body="$(cat -- "$greeter_toml")" || return
  header="sudo $(p tee) -- $root/etc/greetd/.vgshell.toml <<'VGS_SYSTEM_INPUT'"
  [[ $preview == *"$header"$'\n'"$body"$'\n''VGS_SYSTEM_INPUT'* ]]
}
description_precedes_commands() { # VERB STEP: copy is present before the block
  python3 - "$source_file" "$tmp/out" "$1:$2" <<'PY'
import pathlib, re, sys

source, output = (pathlib.Path(p).read_text() for p in sys.argv[1:3])
descriptions = dict(re.findall(r"^  \[([^]]+)\]='([^']*)'$", source, re.M))
plain = re.sub(r"\x1b\[[0-9;:]*m", "", output)
assert "│" in plain
before = " ".join(plain.split("│", 1)[0].split())
assert " ".join(descriptions[sys.argv[3]].split()) in before
PY
}
tailscale_rows() {
# The operator: the caller's own login name; undo resets it only while it
# still names the caller.
fresh
run_tty "apply tailscale-operator succeeds" 0 apply tailscale-operator
check "the step's description precedes the Tailscale commands" description_precedes_commands apply tailscale-operator
check "the grant names the selected profile" json_is "$records/tailscale-operator" 'd["version"] == 2 and d["profiles"]["a1b2"]["previous"] == ""'
check "the operator is the caller" test "$(cat "$tmp/operator")" == "$user"
rm -f -- "$tmp/sudo.log"
run_tty "undo tailscale-operator" 0 undo tailscale-operator
check "undo resets the operator VGS set" grep -qxF -- "-- $(p tailscale) set --operator=" "$tmp/sudo.log"
check "the operator is unset again" test ! -s "$tmp/operator"
fresh
run_tty "apply the operator before another change" 0 apply tailscale-operator
printf 'someone' >"$tmp/operator"; rm -f -- "$tmp/sudo.log"
run_tty "undo after someone else set the operator" 0 undo tailscale-operator
check "undo never resets an operator it did not set" test "$(grep -c -- 'tailscale set' "$tmp/sudo.log" || true)" == 0
check "the other operator stays" test "$(cat "$tmp/operator")" == someone
fresh; printf 'someone' >"$tmp/operator"
run "apply refuses another user's operator" 1 "vgs-system: refused: state=denied reason=operator-other step=tailscale-operator" apply tailscale-operator

# Add owns the real transaction helper through the simulated profile change.
# The fixtures replace only command boundaries and deadlines in scratch copies.
account_restored() { # JSON boolean intent [JSON saved profile IDs]
  json_is "$tmp/profiles" 'd["selected"] == "a1b2" and d["ids"] == '"${2:-[\"a1b2\", \"b2c3\"]}"' and d["running"] == '"$1" &&
    [[ $(cat "$tmp/operator") == "$user" && ! -e $records/tailscale-account-add ]]
}
fresh; printf '%s' "$user" >"$tmp/operator"
run_tty "Add verifies the new authenticated account" 0 apply tailscale-account-add
check "Add retains the old account and selects the new one" json_is "$tmp/profiles" 'd["selected"] == "b2c3" and d["ids"] == ["a1b2", "b2c3"]'
check "Add records the new profile grant" json_is "$records/tailscale-operator" 'd["profiles"]["b2c3"]["previous"] == ""'
check "the browser runs as the desktop user" test "$(cat "$tmp/browser-uid")" == "$uid"
check "the browser uses typed public status instead of CLI prose" test "$(cat "$tmp/browser-address")" == 'https://login.tailscale.com/a/fixture-secret'
check "the provider uses only supported login flags" test ! -e "$tmp/unsupported-login-json"
check "the authentication address never enters the transcript" test "$(grep -cF 'fixture-secret' "$tmp/out" || true)" == 0
check "success clears the recovery record" test ! -e "$records/tailscale-account-add"
check "success asks once" test "$(grep -c -- '^Change Tailscale now?' "$tmp/gum.log")" == 1
for account_case in refused failed-start missing-address browser-fail cancel cancel-group deadline unauthenticated; do
  fresh; printf '%s' "$user" >"$tmp/operator"
  printf '%s' "$account_case" >"$tmp/login-mode"
  [[ $account_case != browser-fail ]] || touch "$tmp/browser-fail"
  account_exit=1
  account_profiles='["a1b2", "b2c3"]'
  [[ $account_case != failed-start ]] || account_profiles='["a1b2"]'
  [[ $account_case != cancel && $account_case != cancel-group ]] || account_exit=130
  run_tty "Add $account_case returns unsuccessful" "$account_exit" apply tailscale-account-add
  check "Add $account_case restores selection, accounts, access and connected intent" account_restored True "$account_profiles"
  if [[ $account_case == cancel || $account_case == deadline ]]; then
    check "Add $account_case reaps the waiting login" test -e "$tmp/login-ended"
  fi
done
fresh; printf '%s' "$user" >"$tmp/operator"; printf 'device-approval' >"$tmp/login-mode"
run_tty "an authenticated account waiting for device approval stays selected" 0 apply tailscale-account-add
check "approval remains a distinct pending state" out_has 'vgs-system: account-add state=needs-approval reason=device-approval'
check "pending approval retains the authenticated account" json_is "$tmp/profiles" 'd["selected"] == "b2c3" and d["ids"] == ["a1b2", "b2c3"]'
check "pending approval ends its CLI wait" test -e "$tmp/login-ended"
fresh; printf '%s' "$user" >"$tmp/operator"
printf '%s\n' '{"selected":"a1b2","ids":["a1b2"],"operators":{},"running":false}' >"$tmp/profiles"
printf 'refused' >"$tmp/login-mode"
run_tty "failed Add preserves an intentionally stopped account" 1 apply tailscale-account-add
check "recovery restores stopped intent" account_restored False
fresh
printf '%s\n' '{"selected":"","ids":[],"operators":{},"running":false}' >"$tmp/profiles"
printf 'refused' >"$tmp/login-mode"
run_tty "first sign-in failure stays explicitly signed out" 1 apply tailscale-account-add
check "no previous profile leaves an empty signed-out selection" json_is "$tmp/profiles" 'd["selected"] == "" and d["ids"] == [] and not d["running"]'
check "the completion distinguishes signed out" out_has 'vgs-system: account-add state=signed-out reason=login-refused'
fresh
printf '%s\n' '{"selected":"","ids":["c3d4"],"operators":{},"running":false}' >"$tmp/profiles"
printf 'refused' >"$tmp/login-mode"
run_tty "failed sign-in with no selected account preserves other saved accounts" 1 apply tailscale-account-add
check "signed-out recovery keeps every pre-existing saved account" json_is "$tmp/profiles" 'd["selected"] == "" and d["ids"] == ["c3d4"]'
fresh; printf '%s' "$user" >"$tmp/operator"; printf 'bad-preflight' >"$tmp/login-mode"
run_tty "Add refuses an unreadable profile preflight" 1 apply tailscale-account-add
check "unreadable preflight starts no login" test "$(grep -c '^login ' "$tmp/tailscale.log" || true)" == 0
fresh; printf '%s' "$user" >"$tmp/operator"; printf 'restore-fail' >"$tmp/login-mode"
run_tty "failed restore never reports success" 1 apply tailscale-account-add
check "failed restore retains previous identity for retry" json_is "$records/tailscale-account-add" 'd["profile"] == "a1b2" and d["running"]'
check "failed restore reports its typed cause" out_has 'vgs-system: refused: account=recovery-failed'
printf 'success' >"$tmp/login-mode"
run_tty "the next press retries the retained recovery" 1 apply tailscale-account-add
check "retry restores the previous account before releasing authority" account_restored True
fresh; mkdir -p "$records"
printf 'uid=%s\noperator=%s\nprevious=\n' "$uid" "$user" >"$records/tailscale-operator"
printf '%s' "$user" >"$tmp/operator"
run_tty "legacy operator records migrate without guessing a profile" 1 undo tailscale-operator
check "migration retains the old grant as unbound" json_is "$records/tailscale-operator" 'd["version"] == 2 and d["profiles"] == {} and d["unbound"]["previous"] == ""'
check "unbound migration cannot reset the selected operator" test "$(cat "$tmp/operator")" == "$user"
fresh
run_tty "record the grant on the original profile" 0 apply tailscale-operator
printf '%s\n' '{"selected":"b2c3","ids":["a1b2","b2c3"],"operators":{},"running":true}' >"$tmp/profiles"
run_tty "undo on a different profile leaves its access alone" 0 undo tailscale-operator
check "another profile cannot consume the original grant" json_is "$records/tailscale-operator" '"a1b2" in d["profiles"]'
check "another profile keeps its current operator" test "$(cat "$tmp/operator")" == "$user"
fresh; printf '1\n' >"$tmp/gum-answer"
run_tty "declined Add changes no profile" 1 apply tailscale-account-add
check "declined Add runs no sudo" no_sudo
check "declined Add performs no daemon read or write" test ! -e "$tmp/tailscale.log"

# The restoration assertion rejects a production copy that never switches.
fresh; printf '%s' "$user" >"$tmp/operator"; printf 'refused' >"$tmp/login-mode"
python3 - "$vgs/bin/lib/tailscale-account.py" <<'PYACCOUNTCONTROL'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
before = 'self.ts("switch", saved["profile"])'
assert text.count(before) == 1
path.write_text(text.replace(before, 'self.ts("status", "--json")'))
PYACCOUNTCONTROL
run_tty "the recovery mutant fails Add" 1 apply tailscale-account-add
check "the restoration assertion kills the recovery mutant" test "$(account_restored True && echo green || echo red)" == red
place "$source_file"

}

# The focused route executes these same production-owner rows before the core
# manifest admission arrives; the full suite still checks table consistency.
if [[ ${1-} == --tailscale ]]; then
  place "$source_file"
  tailscale_rows
  if ((failures)); then printf '%s: failed=%s\n' "$suite" "$failures"; exit 1; fi
  printf '%s: tailscale rows passed\n' "$suite"
  exit 0
fi

check "every system step has its own apply and undo description" descriptions_complete "$source_file"

# The real stdin planner and runner, with only main omitted and sudo
# recording argv and bytes. Records from the closed table must fit an
# 80-column terminal without terminal-driven wrapping inside a word.
stdin_preview_rows() { # SOURCE
  local text command hash payloads=()
  hash="$(sha256sum <"$rule_src")" || return
  hash="${hash%% *}"
  payloads=("uid=$uid"$'\n'"rule=$hash"
    "uid=$uid"$'\n'"enabled=1"$'\n'"started=1"$'\n'"boot=$boot_a"
    "uid=$uid"$'\n'"binary=/usr/bin/bandwhich"$'\n'"hash=$hash"
    "uid=$uid"$'\n'"config=$hash"$'\n'"pam=$hash"$'\n'"dropin=$hash"
    "uid=$uid"$'\n'"pam=$hash"$'\n'"state-dir=1"$'\n'"deferred=$boot_a")
  python3 - "$1" "$vgs/bin/stdin-preview-owner" <<'PY' || return
import pathlib, sys
source = pathlib.Path(sys.argv[1]).read_text()
assert source.count('\nmain "$@"\n') == 1
pathlib.Path(sys.argv[2]).write_text(source.replace('\nmain "$@"\n', '\n'))
PY
  cat >"$tmp/stdin-preview.sh" <<'SH'
set -euo pipefail
source "$1"
source "$lib_dir/tui.sh"
stty cols 80
mode=show shown="" shown_commands=()
cmd_in "$2" /usr/bin/tee -- /var/lib/vgshell/system/.greeter
cmd /usr/bin/mv -- /var/lib/vgshell/system/.greeter /var/lib/vgshell/system/greeter
printf '%s' "$shown" >"$3/stdin-shown"
vgs_tui_commands "${shown_commands[@]}" >"$3/stdin-block"
mode=run
# The stub records this run alone and writes only in the suite's scratch.
scratch=$3
sudo() { printf '%s\0' "$@" >"$scratch/stdin-argv"; cat >"$scratch/stdin-bytes"; }
cmd_in "$2" /usr/bin/tee -- /var/lib/vgshell/system/.greeter
SH
  for text in "${payloads[@]}"; do
    printf -v command '%q ' "$BASH" "$tmp/stdin-preview.sh" "$vgs/bin/stdin-preview-owner" "$text" "$tmp"
    "${row_env[@]}" SHELL="$BASH" "$script_bin" -qec "$command" /dev/null </dev/null >"$tmp/stdin-terminal" 2>&1 || { cat "$tmp/stdin-terminal" >&2; return 1; }
    python3 - "$tmp" "$text" <<'PY' || return
import pathlib, sys
scratch, payload = pathlib.Path(sys.argv[1]), sys.argv[2]
lines = (scratch / "stdin-block").read_text().splitlines()
assert lines and all(line.startswith("   │") and len(line) <= 80 for line in lines)
assert lines.count("   │") == 1
assert all(any(field in line for line in lines) for field in payload.splitlines())
shown = (scratch / "stdin-shown").read_text()
assert "<<'VGS_SYSTEM_INPUT'\n" + payload + "\nVGS_SYSTEM_INPUT\n" in shown
assert (scratch / "stdin-bytes").read_bytes() == (payload + "\n").encode()
assert (scratch / "stdin-argv").read_bytes().split(b"\0") == [
    b"--", b"/usr/bin/tee", b"--", b"/var/lib/vgshell/system/.greeter", b""]
PY
  done
}
place "$source_file"
if [[ ${1-} != --greeter ]]; then
check "record previews fit physical rows and preserve stdin and argv" stdin_preview_rows "$source_file"

# vgshell's own refusal of a subcommand it does not route.
fresh
run "vgshell system with no subcommand is refused" 2 "vgshell: refused: system-subcommand=missing"
run "an unknown system subcommand is refused" 2 "vgshell: refused: system-subcommand=grant" grant

# Arguments, refused before any probe or sudo.
run "apply with no step is refused" 2 "vgs-system: refused: count=0 verb=apply" apply
run "apply takes one step" 2 "vgs-system: refused: count=2 verb=apply" apply apple-displays i2c-dev
run "an unknown step is refused" 2 "vgs-system: refused: step=etc-shadow" apply etc-shadow
run "undo refuses an unknown step" 2 "vgs-system: refused: step=apple" undo apple
run "a step name with a path is refused" 2 "vgs-system: refused: step=../apple-displays" apply ../apple-displays
run "status takes only --json" 2 "vgs-system: refused: argument=x" status x
check "a refused invocation runs no sudo" no_sudo
check "a refused invocation asks nothing" test ! -e "$tmp/gum.log"
for value_step in power-key lid-switch; do
  run "a value step requires its value: $value_step" 2 "vgs-system: refused: count=1 verb=apply" apply "$value_step"
  run "a value step rejects extra arguments: $value_step" 2 "vgs-system: refused: count=3 verb=apply" apply "$value_step" ignore extra
  for invalid in "" reboot 'suspend; true' $'ignore\npoweroff'; do
    run "a value step rejects an unlisted value: $value_step [$invalid]" 2 "vgs-system: refused: value=$(printf '%q' "$invalid") step=$value_step" apply "$value_step" "$invalid"
  done
done
run "lid has no poweroff choice" 2 "vgs-system: refused: value=poweroff step=lid-switch" apply lid-switch poweroff
for verb in apply undo; do
  for value in next always; do
    run "unattended restart $verb rejects the old $value argument" 2 "vgs-system: refused: count=2 verb=$verb" "$verb" unattended-restart "$value"
  done
done
check "invalid values never authorize sudo" no_sudo
check "invalid values never ask a root question" test ! -e "$tmp/gum.log"

# A snapshot menu's overlay refuses before consent, even without a journal.
tree_snapshot >"$tmp/before-tree"
run_tty "unattended restart needs a supported boot setup" 1 apply unattended-restart
check "the unsupported boot setup refuses" out_has "vgs-system: refused: state=absent reason=boot-setup-unsupported step=unattended-restart"
touch "$tmp/overlay"
for verb in apply undo; do
  run_tty "the snapshot overlay refuses $verb" 1 "$verb" unattended-restart
  check "$verb reports the overlay root" out_has "vgs-system: refused: state=denied reason=overlay-root step=unattended-restart"
done
rm -f -- "$tmp/overlay"
tree_snapshot >"$tmp/after-tree"
check "the unsupported root and overlay write nothing" untouched
check "the refused disk operations authorize no sudo" no_sudo
check "the refused disk operations ask nothing" test ! -e "$tmp/gum.log"
# Without a readable root, an unsupported setup still reads unsupported.
# Only a supported one reads unknown.
mv -- "$bin/findmnt" "$tmp/findmnt.away"
check "an unsupported setup with an unreadable root reads unsupported" test "$(step_state unattended-restart)" == "absent boot-setup-unsupported"
mkdir -p "$root/sys/firmware/efi" "$root/sys/class/tpm/tpm0"
printf '2\n' >"$root/sys/class/tpm/tpm0/tpm_version_major"
: >"$root/etc/mkinitcpio.conf"
check "a supported setup with an unreadable root reads unknown" test "$(step_state unattended-restart)" == "unknown root-unreadable"
mv -- "$tmp/findmnt.away" "$bin/findmnt"
fresh

# Status is the two-word contract consumed by the system-step table.
unattended_lib="$vgs/bin/lib/unattended-restart.py"
cp -- "$unattended_lib" "$tmp/unattended-restart.py.orig"
while IFS='|' read -r reading want; do
  printf 'print(%s)\n' "$(python3 -c 'import sys; print(repr(sys.argv[1]))' "$reading")" >"$unattended_lib"
  check "unattended restart reading [$reading] reads $want" test "$(step_state unattended-restart)" == "$want"
done <<'READINGS'
ready armed|ready armed
needed off|needed off
ready leftover|ready leftover
unknown status-unavailable|unknown status-unavailable
unknown reconcile|unknown reconcile
ready armed always true|unknown probe-malformed
ready Armed|unknown probe-malformed
granted armed|unknown probe-malformed
ready armed extra|unknown probe-malformed
|unknown probe-malformed
READINGS
printf 'print("ready armed")\n' >"$unattended_lib"
run "an armed journal alone cannot confirm repeat Apply" 1 "vgs-system: refused: state=ready reason=armed step=unattended-restart" apply unattended-restart
check "repeat Apply asks nothing and authorizes no sudo" test ! -e "$tmp/gum.log" -a ! -e "$tmp/sudo.log"
printf 'print("ready leftover")\n' >"$unattended_lib"
run "a leftover key must be removed before Apply" 1 "vgs-system: refused: state=ready reason=leftover step=unattended-restart" apply unattended-restart
printf 'raise SystemExit(1)\n' >"$unattended_lib"
check "a failed unattended restart reading reads unknown" test "$(step_state unattended-restart)" == "unknown probe-failed"

# The attended check runs under fresh sudo even without a boot reading.
# The stub has no device commands and accepts only the two verbs.
cat >"$unattended_lib" <<'PYRESTART'
import sys
if sys.argv[1] == "status":
    print(open(sys.argv[2] + "/restart-reading").read().strip())
else:
    assert sys.argv[1] in {"apply", "undo"} and len(sys.argv) == 3
PYRESTART
for request in apply:unknown:status-unavailable undo:unknown:status-unavailable apply:needed:off undo:ready:leftover; do
  verb="${request%%:*}"
  reading="${request#*:}"
  printf '%s\n' "${reading/:/ }" >"$root/restart-reading"
  rm -f -- "$tmp/sudo.log" "$tmp/gum.log"
  printf '1\n' >"$tmp/gum-answer"
  run_tty "declining $verb with $reading" 1 "$verb" unattended-restart
  # Turning it on gives up the passwords, so each direction asks its own question.
  unattended_question="Let this computer start without any password?"
  [[ $verb == apply ]] || unattended_question="Ask for your passwords again when the computer starts?"
  check "$verb asks its own question on $reading" test "$(cat "$tmp/gum.log")" == "$(printf '%s\n' confirm "${confirm_margins[@]}" -- "$(confirm_prompt "$unattended_question")")"
  check "declining $verb on $reading authorizes no sudo" no_sudo
  printf '0\n' >"$tmp/gum-answer"
  # A committed Apply can lack its advisory reading. A contradictory Off
  # reading still fails the final check.
  result=0
  [[ $request != apply:needed:off ]] || result=1
  run_tty "$verb checks $reading under sudo" "$result" "$verb" unattended-restart
  check "$verb on $reading uses fresh sudo and no mode" test "$(sudo_calls)" == "$(session "-- $(p python3) -I $unattended_lib $verb $uid")"
  if [[ $request == apply:unknown:status-unavailable ]]; then
    check "a committed enrollment reports unavailable status separately" out_has "ok system=unattended-restart state=unknown reason=status-unavailable enrollment=committed"
    check "an unavailable reading offers a fresh check" out_has "Start without passwords is on. VGS could not read the status for Settings. Open Settings again to check."
  fi
done
rm -f -- "$root/restart-reading"
cp -- "$tmp/unattended-restart.py.orig" "$unattended_lib"

# This fixture crosses the real transaction and login boundary. Its only
# executables are stand-ins. The password pipe carries a synthetic answer.
restart_fixture() {
  timeout 20 python3 -I -B - "$1" "$tmp" "${2:-}" <<'PYRESTART'
import contextlib, copy, importlib.util, io, json, os, stat, subprocess, sys, tempfile, tomllib
from pathlib import Path
from types import SimpleNamespace

spec = importlib.util.spec_from_file_location("restart", sys.argv[1])
owner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(owner)
put = owner.put
uid = 1000
identity = "11111111-2222-3333-4444-555555555555"
recovery = {"type": "luks2", "area": {"offset": "1"}}
original = {"keyslots": {"4": recovery}, "tokens": {}}
new_token = {"type": "systemd-tpm2", "keyslots": ["8"], "tpm2-pcrs": [7],
             "tpm2-pcr-bank": "sha256", "tpm2-blob": "fixture"}

def prepare(root):
    owner.put = put
    owner.RECORD_DIR = root / "system"
    owner.RECORD = owner.RECORD_DIR / "unattended-restart.json"
    owner.CONSUMED = root / "consumed"
    owner.READING = root / "reading"
    owner.LOGIN_CONFIG = root / "login"
    owner.GREETER_CONFIG = root / "base"
    owner.GREETER_CONFIG.write_bytes(b"[general]\nservice = 'vgs-greeter'\n[default_session]\n")
    owner.RECORD_DIR.mkdir()
    def trusted(path):
        path.relative_to(root)
        owner.require(not path.is_symlink() and not path.lstat().st_mode & 0o022, "untrusted-file")
    owner.trusted = trusted
    def fixture_path(path):
        if path == owner.__file__:
            return Path(path)
        return root / str(path).lstrip("/")
    owner.Path = fixture_path
    owner.stat = SimpleNamespace(S_ISBLK=lambda mode: True, S_IMODE=stat.S_IMODE)
    owner.GREETER_DIR = root / "dropins"
    owner.GREETER_DIR.mkdir()
    dropin = f"ExecStart=/usr/bin/python3 -I {Path(owner.__file__).resolve()} greetd /usr/bin/greetd\n"
    (owner.GREETER_DIR / "vgs.conf").write_text(dropin)
    (owner.RECORD_DIR / "greeter").write_text(
        f"uid={uid}\nconfig={owner.digest(owner.GREETER_CONFIG.read_bytes())}\n"
        f"dropin={owner.digest(dropin.encode())}\n")
    for directory in ("proc", "etc/systemd/system", "usr/bin", "sys/firmware/efi",
                      "sys/class/tpm/tpm0", "sys/class/block/dm-0/dm",
                      "sys/class/block/dm-0/slaves", "dev/mapper", "dev/disk/by-uuid"):
        (root / directory).mkdir(parents=True)
    (root / "etc/passwd").write_text("user:x:1000:1000::/home/user:/bin/bash\n")
    (root / "usr/bin/start-hyprland").touch()
    (root / "etc/mkinitcpio.conf").touch()
    (root / "sys/class/tpm/tpm0/tpm_version_major").write_text("2")
    (root / "proc/cmdline").write_text(f"rd.luks.name={identity}=root")
    (root / "dev/dm-0").touch()
    (root / "dev/mapper/root").symlink_to("../dm-0")
    (root / "device").touch()
    (root / "dev/disk/by-uuid" / identity).symlink_to(root / "device")
    (root / "sys/class/block/dm-0/slaves/device").touch()
    (root / "sys/class/block/dm-0/dm/uuid").write_text(f"CRYPT-LUKS2-{identity.replace('-', '')}-root")
    (root / "etc/systemd/system/display-manager.service").symlink_to(
        root / "usr/lib/systemd/system/greetd.service")
    owner.ENV = {"PATH": str(root), "LC_ALL": "C"}
    for name, program in {
        "systemd-ask-password": """assert sys.argv[1:] == ['-n', '--echo=no', 'Disk passphrase']
Path('asked').touch(exist_ok=False)
sys.stdout.buffer.write(b'fixture answer')""",
        "systemd-cryptenroll": """assert sys.argv[1:] == ['--unlock-key-file=/dev/stdin', '--tpm2-device=auto',
    '--tpm2-pcrs=7:sha256', '--tpm2-public-key=', '--tpm2-pcrlock=', '--tpm2-with-pin=no', str(Path.cwd() / 'device')]
assert Path('/dev/stdin').read_bytes() == b'fixture answer'
assert json.loads(Path('system/unattended-restart.json').read_bytes())['phase'] == 'enrolling'
if Path('reject').exists():
    sys.exit(1)
Path('enrolled').touch(exist_ok=False)""",
    }.items():
        standin = root / name
        standin.write_text(f"#!{sys.executable} -I\nimport sys,json\nfrom pathlib import Path\n{program}\n")
        standin.chmod(0o700)
    # Resolve only the fixture executables, even if an argument changes.
    def launch(fn, args, **kwargs):
        assert args[0] in ("systemd-ask-password", "systemd-cryptenroll")
        return fn((root / args[0], *args[1:]), cwd=root, **kwargs)
    owner.subprocess = SimpleNamespace(PIPE=subprocess.PIPE, DEVNULL=subprocess.DEVNULL,
        TimeoutExpired=subprocess.TimeoutExpired,
        Popen=lambda args, **kw: launch(subprocess.Popen, args, **kw),
        run=lambda args, **kw: launch(subprocess.run, args, **kw))
    return root / "device"

CRYPTTAB = {
    "crypttab-installer": ("crypttab", "{name}\tUUID={uuid} none\n", True),
    "crypttab-installer-crlf": ("crypttab", "# Root disk\r\n{name}\tUUID={uuid} none\r\n", True),
    "crypttab-no-key": ("crypttab", "# Root disk\n\n{name} UUID={uuid}  \n", True),
    "crypttab-dash": ("crypttab", "{name} UUID={uuid} -\n", True),
    "crypttab-key-file": ("crypttab", "{name} UUID={uuid} /keys/root.key\n", False),
    "crypttab-tpm": ("crypttab", "{name} UUID={uuid} none tpm2-device=auto\n", False),
    "crypttab-early": ("crypttab", "{name} UUID={uuid} none x-initrd.attach\n", False),
    "crypttab-second-disk": ("crypttab", "{name} UUID={uuid} none\nother UUID=22222222-2222-3333-4444-555555555555 none\n", False),
    "crypttab-duplicate": ("crypttab", "{name} UUID={uuid} none\n{name} UUID={uuid} none\n", False),
    "crypttab-wrong-name": ("crypttab", "other UUID={uuid} none\n", False),
    "crypttab-wrong-uuid": ("crypttab", "{name} UUID=22222222-2222-3333-4444-555555555555 none\n", False),
    "crypttab-initramfs": ("crypttab.initramfs", "{name} UUID={uuid} none\n", False),
}
for filename in ("crypttab", "crypttab.initramfs"):
    for ending, delimiter in (("bare-cr", "\r"), ("nul", "\0")):
        CRYPTTAB[f"{filename}-{ending}"] = (
            filename, delimiter.join(("# Root disk", "{name} UUID={uuid} none x-initrd.attach", "")), False
        )

def refusal_lines(error):
    diagnostics = io.StringIO()
    with contextlib.redirect_stderr(diagnostics):
        owner.report_refusal(error)
    return diagnostics.getvalue().splitlines()

def check_repair_messages():
    original_load = owner.load
    try:
        owner.load = lambda: None
        cases = {
            "enrollment-commit-unverified": "could not verify that the new disk key was saved",
            "enrollment-ownership-uncertain": "cannot tell which disk key belongs to VGS",
            "enrollment-revocation-unverified": "could not verify that the disk key was removed",
            "incomplete-operation": "could not finish the disk key change",
            "journal-invalid": "record of the disk key change is invalid",
            "luks-header-changed": "disk encryption settings changed during the check",
            "unmarked-key token=3 slot=8": "disk key has no VGS mark",
        }
        for reason, expected in cases.items():
            lines = refusal_lines(owner.Refusal(reason))
            assert len(lines) == 2 and expected in lines[0], lines
            assert "before restarting" in lines[0] and "disk password" in lines[0], lines
            assert "still works" not in lines[0] and "slot=" not in lines[0], lines
            assert lines[-1] == f"{owner.TAG}: refused: {reason}"
        for phase in ("arming", "armed", "enrolling", "disarming", "unreadable"):
            def read_record():
                if phase == "unreadable":
                    raise OSError()
                return {"phase": phase}
            owner.load = read_record
            lines = refusal_lines(owner.Refusal("root-required"))
            if phase in {"arming", "armed"}:
                assert len(lines) == 2, lines
            else:
                assert len(lines) == 3 and "before restarting" in lines[1], lines
                assert ("could not read" if phase == "unreadable" else "unfinished") in lines[1], lines
                assert "still works" not in lines[1], lines
            assert lines[-1] == f"{owner.TAG}: refused: root-required"
    finally:
        owner.load = original_load

check_repair_messages()

def exercise(case, root):
    device = prepare(root)
    disk = copy.deepcopy(original)
    events = []
    name = f"luks-{identity}" if case in CRYPTTAB else "root"
    def commands(*argv, data=None, prompt=False, deadline=None):
        if argv == ("/usr/bin/findmnt", "-rn", "--mountpoint", "/", "-o", "FSTYPE"):
            return b"btrfs\n"
        if argv == ("findmnt", "-rn", "--mountpoint", "/", "-o", "SOURCE"):
            return f"/dev/mapper/{name}[/@]\n".encode()
        if argv == ("cryptsetup", "luksUUID", device):
            return identity.encode()
        if argv == ("cryptsetup", "luksDump", "--dump-json-metadata", device):
            if case == "blocked-header" and deadline is not None:
                raise subprocess.TimeoutExpired(argv, 0.2)
            if case == "failed-header" and deadline is not None:
                raise owner.Refusal("cryptsetup-failed")
            if (root / "enrolled").exists():
                (root / "enrolled").unlink()
                disk["keyslots"]["8"] = {"type": "luks2", "area": {"offset": "2"}}
                disk["tokens"]["3"] = copy.deepcopy(new_token)
                if case == "cut-before-mark":
                    raise SystemExit("cut")
            return json.dumps(disk).encode()
        if argv == ("cryptsetup", "open", "--type", "luks2", "--batch-mode", "--test-passphrase",
                   "--token-only", "--token-id", "3", "--key-slot", "8", device):
            events.append("test")
            if case == "token-failure" and owner.load()["phase"] == "armed":
                raise owner.Refusal("token-failed")
        elif argv == ("cryptsetup", "token", "import", "--token-replace", "--token-id", "3",
                      "--json-file", "-", device):
            assert events == ["test"]
            disk["tokens"]["3"] = json.loads(data)
            if case == "cut-after-mark":
                raise SystemExit("cut")
        elif argv == ("cryptsetup", "open", "--type", "luks2", "--disable-external-tokens",
                      "--tries", "1", "--test-passphrase", "--key-slot", "4", device):
            assert prompt
            events.append("recovery")
            if case in {"bad-password", "bad-password-disarming"}:
                raise owner.Refusal("cryptsetup-failed")
        elif argv == ("systemd-cryptenroll", "--wipe-slot=8", device):
            rec = owner.load()
            assert not owner.READING.exists()
            assert events[-1] == "recovery" and rec is not None and rec["phase"] == "disarming"
            assert rec["slot"] == "8" and rec["token"] == "3" and rec["uid"] == uid
            events.append("wipe")
            if case == "failed-wipe":
                raise owner.Refusal("wipe-failed")
            disk["keyslots"].pop("8")
            disk["tokens"].pop("3")
            if case == "changed-recovery":
                disk["keyslots"]["4"]["area"]["offset"] = "9"
        elif argv != ("sync", device):
            raise AssertionError(argv)
        return b""
    owner.run = commands
    assert owner.status("", uid) == "unknown status-unavailable"
    if case in {"blocked-header", "failed-header"}:
        owner.READING.write_text("off\n")
        assert owner.greeter_login() == owner.GREETER_CONFIG
        assert not owner.READING.exists() and not events
        return
    if case == "unreadable-root":
        def unreadable(*args, **kwargs):
            raise FileNotFoundError(args[0])
        owner.run = unreadable
        assert owner.status("", uid) == "unknown root-unreadable"
        (root / "etc/mkinitcpio.conf").unlink()
        assert owner.status("", uid) == "absent boot-setup-unsupported"
        return
    if case == "untrusted-reading":
        owner.READING.write_text("off\n")
        owner.READING.chmod(0o666)
        assert owner.status("", uid) == "unknown status-unavailable"
        owner.READING.chmod(0o644)
        owner.READING.write_text("off\nextra\n")
        assert owner.status("", uid) == "unknown status-unavailable"
        owner.READING.unlink()
        forged = root / "forged"
        forged.write_text("off\n")
        forged.chmod(0o644)
        owner.READING.symlink_to(forged)
        assert owner.status("", uid) == "unknown status-unavailable"
        return
    if case in {"wrong-mapping", "legacy-encrypt", "cloned-device"}:
        if case == "wrong-mapping":
            (root / "sys/class/block/dm-0/dm/uuid").write_text("CRYPT-LUKS1-foreign")
        if case == "legacy-encrypt":
            (root / "proc/cmdline").write_text(f"cryptdevice=UUID={identity}:root")
        if case == "cloned-device":
            (root / "sys/class/block/dm-0/slaves/device").rename(root / "sys/class/block/dm-0/slaves/clone")
        try:
            owner.undo(uid)
        except owner.Refusal:
            assert not events and disk == original
            return
        raise AssertionError("unverified root mapping")
    if case == "already-off":
        owner.undo(uid)
        assert events == ["recovery"] and disk == original
        assert owner.status("", uid) == "needed off"
        return
    if case in {"off-at-start", "rejected-enrollment"}:
        assert owner.greeter_login() == owner.GREETER_CONFIG
        assert owner.READING.read_bytes() == b"off\n"
        assert stat.S_IMODE(owner.READING.stat().st_mode) == 0o644
        assert owner.status("", uid) == "needed off"
    if case == "rejected-enrollment":
        (root / "reject").touch()
    if case in CRYPTTAB:
        # Match the installer's rd.luks.uuid and generated mapping name.
        (root / "proc/cmdline").write_text(f"rd.luks.uuid={identity}")
        (root / "dev/mapper/root").rename(root / "dev/mapper" / name)
        (root / "sys/class/block/dm-0/dm/uuid").write_text(f"CRYPT-LUKS2-{identity.replace('-', '')}-{name}")
        filename, text, allowed = CRYPTTAB[case]
        (root / "etc" / filename).write_text(text.format(name=name, uuid=identity))
    try:
        owner.apply(uid)
    except owner.Refusal as error:
        if case in CRYPTTAB and not allowed:
            assert str(error) == "foreign-unlock-policy"
            assert disk == original and not events and owner.load() is None and not (root / "asked").exists()
            lines = refusal_lines(error)
            assert lines[-1] == f"{owner.TAG}: refused: {error}" and len(lines) == 2, lines
            return
        assert case == "rejected-enrollment" and str(error) == "enrollment-failed"
        assert disk == original and owner.load() is None
        assert owner.READING.read_bytes() == b"off\n" and owner.status("", uid) == "needed off"
        return
    except SystemExit as error:
        assert str(error) == "cut" and case in {"cut-before-mark", "cut-after-mark"}
    assert (root / "asked").exists()
    rec = owner.load()
    if case in CRYPTTAB:
        assert allowed and rec["phase"] == "armed" and events == ["test"]
        assert disk["tokens"]["3"][owner.TAG]["name"] == name
        return
    if case.startswith("cut-"):
        assert rec["phase"] == "enrolling"
        assert not owner.READING.exists() and owner.status("", uid) == "unknown reconcile"
    else:
        assert rec["phase"] == "armed" and events == ["test"]
        assert owner.READING.read_bytes() == b"on\n" and owner.status("", uid) == "ready armed"
        assert owner.status("", uid + 1) == "denied other-account"
        mark = disk["tokens"]["3"][owner.TAG]
        assert mark["uid"] == uid and mark["uuid"] == identity and mark["name"] == "root"
        assert mark["slot"] == "8" and mark["recovery"] == "4" and mark["token"] == "3"
        assert mark["generation"] == rec["generation"]
        assert disk["keyslots"]["4"] == recovery
    if case in {"missing", "failed-wipe", "changed-recovery", "unmarked"}:
        owner.RECORD.unlink()
        assert owner.status("", uid) == "unknown status-unavailable"
    if case == "stale-off":
        disk = copy.deepcopy(original)
    if case == "missing-reading":
        owner.READING.unlink()
        assert owner.status("", uid) == "unknown status-unavailable"
    if case == "failed-publication":
        write = owner.put
        def failed_write(path, *args):
            if path == owner.READING:
                raise OSError("fixture write failure")
            write(path, *args)
        owner.put = failed_write
    if case == "missing":
        (root / "sys/class/tpm/tpm0/tpm_version_major").unlink()
        (owner.GREETER_DIR / "vgs.conf").unlink()
    if case == "stale":
        rec.update(generation="f" * 32, slot="2", token="9")
        owner.save(rec, "armed")
    if case == "bad-password-disarming":
        owner.save(rec, "disarming")
    if case == "unmarked":
        del disk["tokens"]["3"][owner.TAG]
    if case == "other-account":
        owner.RECORD.unlink()
        uid_to_remove = uid + 1
    else:
        uid_to_remove = uid
    if case == "wrong-disk":
        (root / "proc/cmdline").write_text(f"rd.luks.uuid={identity} rd.luks.name={identity}=other")
        (root / "dev/mapper/other").symlink_to("../dm-0")
    if case == "other-token":
        disk["tokens"]["5"] = copy.deepcopy(new_token)
    if case == "changed-token":
        disk["tokens"]["3"]["tpm2-blob"] = "changed"
    if case == "changed-slot":
        disk["keyslots"]["8"]["area"]["offset"] = "7"
    if case == "replaced-recovery":
        disk["keyslots"]["4"]["area"]["offset"] = "7"
    if case == "moved-slot":
        disk["keyslots"]["9"] = disk["keyslots"].pop("8")
        disk["tokens"]["3"]["keyslots"] = ["9"]
    if case == "moved-token":
        disk["tokens"]["9"] = disk["tokens"].pop("3")
    if case == "stale-greeter":
        owner.GREETER_CONFIG.write_bytes(b"changed")
    events.clear()
    if case in {"first-start", "bad-password", "missing-reading", "failed-publication"}:
        assert owner.greeter_login() == owner.LOGIN_CONFIG
        initial = tomllib.loads(owner.LOGIN_CONFIG.read_text())["initial_session"]
        assert initial == {"user": "user", "command": "/usr/bin/start-hyprland -- --locked-cmd true"}, initial
        assert events == ["test"]
    else:
        assert owner.greeter_login() == owner.GREETER_CONFIG
        assert events == (["test"] if case == "token-failure" else [])
    assert owner.greeter_login() == owner.GREETER_CONFIG
    assert events.count("test") <= 1
    if case in {"missing", "stale", "failed-wipe", "changed-recovery", "other-account"}:
        assert owner.READING.read_bytes() == b"leftover\n"
        assert owner.status("", uid) == "ready leftover"
    if case == "stale-off":
        assert owner.status("", uid) == "needed off"
        owner.undo(uid)
        assert events == ["recovery"] and owner.load() is None
        return
    if case in {"failed-publication", "unmarked", "changed-token", "changed-slot", "other-token",
                "replaced-recovery", "moved-token", "moved-slot", "wrong-disk"}:
        assert not owner.READING.exists()
    if case == "first-start":
        # Reboot with the same installed drop-in and enrolled key, but no /run state.
        owner.CONSUMED.rmdir()
        owner.LOGIN_CONFIG.unlink()
        assert owner.greeter_login() == owner.LOGIN_CONFIG
        assert tomllib.loads(owner.LOGIN_CONFIG.read_text())["initial_session"] == initial
        assert events == ["test", "test"]
    before = copy.deepcopy(disk)
    try:
        owner.undo(uid_to_remove)
    except owner.Refusal as error:
        diagnostics = io.StringIO()
        with contextlib.redirect_stderr(diagnostics):
            owner.report_refusal(error)
        if case in {"failed-wipe", "changed-recovery"}:
            assert "before restarting" in diagnostics.getvalue()
            assert ("could not verify that the disk key was removed" if case == "changed-recovery"
                    else "unfinished attempt at removing a disk key") in diagnostics.getvalue()
            assert owner.load()["phase"] == "disarming"
            assert not owner.READING.exists() and owner.status("", uid) == "unknown reconcile"
            owner.CONSUMED.rmdir()
            assert owner.greeter_login() == owner.GREETER_CONFIG
        else:
            assert case in {"other-token", "changed-token", "changed-slot", "replaced-recovery",
                            "moved-slot", "moved-token", "other-account", "wrong-disk", "unmarked",
                            "bad-password", "bad-password-disarming"}
            assert "wipe" not in events and disk == before
            if case in {"bad-password", "bad-password-disarming"}:
                assert str(error) == "recovery-check-failed"
                assert ("unfinished attempt at removing a disk key" in diagnostics.getvalue()) == (case == "bad-password-disarming")
                assert owner.load() == rec and events[-1] == "recovery"
            if case == "unmarked":
                assert str(error) == "unmarked-key token=3 slot=8"
        return
    assert case in {"first-start", "off-at-start", "token-failure", "stale-greeter",
                    "missing-reading", "failed-publication",
                    "missing", "stale", "cut-before-mark", "cut-after-mark"}
    assert events[-2:] == ["recovery", "wipe"] and disk == original and owner.load() is None
    if case != "failed-publication":
        assert owner.READING.read_bytes() == b"off\n" and owner.status("", uid) == "needed off"

cases = (*CRYPTTAB, "first-start", "off-at-start", "token-failure", "stale-greeter", "already-off",
             "rejected-enrollment",
             "blocked-header", "failed-header", "untrusted-reading", "unreadable-root", "stale-off",
             "missing-reading", "failed-publication",
             "wrong-mapping", "legacy-encrypt", "cloned-device",
             "missing", "stale", "cut-before-mark", "cut-after-mark", "unmarked",
             "other-token", "changed-token", "changed-slot", "replaced-recovery", "moved-slot",
             "moved-token", "other-account", "wrong-disk", "bad-password", "bad-password-disarming",
             "failed-wipe", "changed-recovery", "generic-refusal")
for case in (sys.argv[3],) if sys.argv[3] else cases:
    with tempfile.TemporaryDirectory(dir=sys.argv[2]) as scratch:
        try:
            if case == "generic-refusal":
                prepare(Path(scratch))
                error = owner.Refusal("root-required")
                lines = refusal_lines(error)
                assert lines[-1] == f"{owner.TAG}: refused: {error}" and len(lines) == 2, lines
            else:
                exercise(case, Path(scratch))
        except Exception:
            print("restart fixture failed:", case, file=sys.stderr)
            raise
PYRESTART
}
check "the live disk, journal, passphrase and first login agree across interruptions and restores" restart_fixture "$unattended_lib"
fresh

# status: each probe reads real access, in table order.
run "status reads every step" 0 "" status --json
check "status names each step's state and reason" out_is "$(state_json needed hidraw-denied needed module-not-loaded needed inactive needed inactive absent unit-missing needed inactive needed inactive needed inactive needed operator-unset needed not-set-up needed never-set-up)"
# The manifest judge names steps from PluginLogic.SYSTEM_STEPS; the
# script's own table must be that list, in that order.
table_keys() { python3 -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["steps"]))' "$tmp/out"; }
judge_steps() { "$node_bin" -e 'const { load } = require(process.argv[1]); process.stdout.write(load(process.argv[2]).SYSTEM_STEPS.join(" "))' "$repo/bin/lib/qml-library.js" "$repo/shell/Core/PluginLogic.js"; }
check "the script's step table is the manifest judge's" test "$(table_keys)" == "$(judge_steps)"
run "status prints one line per step" 0 "" status
check "the line form names the Apple step first" test "$(head -n 1 "$tmp/out")" == "system=apple-displays state=needed reason=hidraw-denied"
check "status runs no sudo" no_sudo
chmod 0600 "$hidraw"; : >"$tmp/other-rule"; printf 'other rule\n' >"$root/etc/udev/rules.d/60-other-apple-displays.rules"
check "an Apple node another rule opened reads ready" test "$(step_state apple-displays)" == "ready granted"
rm -f -- "$hidraw"
check "an Apple display with no node reads unknown" test "$(step_state apple-displays)" == "unknown node-missing"
rm -rf -- "$root/sys/class/hidraw/hidraw0"
check "no Apple display reads absent" test "$(step_state apple-displays)" == "absent no-device"
fresh; chmod 0000 "$root/sys/class/hidraw/hidraw0/device/uevent"
check "an unreadable HID device reads unknown, never ready" test "$(step_state apple-displays)" == "unknown sysfs-unreadable"
fresh; mkdir -p "$root/sys/class/i2c-dev"; : >"$root/dev/i2c-5"; chmod 0000 "$root/dev/i2c-5"
check "a loaded module with a closed display node reads denied" test "$(step_state i2c-dev)" == "denied no-uaccess-rule"
chmod 0600 "$root/dev/i2c-5"
check "an open display node reads ready" test "$(step_state i2c-dev)" == "ready granted"
rm -f -- "$root/sys/bus/i2c/devices/i2c-5"
check "no display-class adapter reads absent" test "$(step_state i2c-dev)" == "absent no-adapter"
fresh; touch "$tmp/units/bluetooth.service.masked"
check "a masked unit reads denied" test "$(step_state service-bluetooth)" == "denied unit-masked"
touch "$tmp/units/bluetooth.service.active"
check "an active unit reads ready" test "$(step_state service-bluetooth)" == "ready active"
# Printing reads ready from cups.service, or from cups.socket, which
# starts the service on demand; a masked service stays denied.
fresh
check "a stopped cups.service with no socket reads needed" test "$(step_state service-cups)" == "needed inactive"
touch "$tmp/units/cups.socket.active"
check "an active cups.socket reads printing ready" test "$(step_state service-cups)" == "ready socket-active"
touch "$tmp/units/cups.service.masked"
check "a masked cups.service stays denied beside an active socket" test "$(step_state service-cups)" == "denied unit-masked"
fresh; touch "$tmp/units/cups.service.active"
check "an active cups.service reads ready" test "$(step_state service-cups)" == "ready active"
# Ollama finds its NVIDIA libraries at its start alone, so a running
# server older than they are is not ready. Their change time decides: a
# package keeps the old modification time this file has.
ollama_library="$root/usr/lib/ollama/cuda_v13/libggml-cuda.so"
ollama_world() { # OFFSET: a server started OFFSET seconds from its libraries' install
  local changed
  fresh; touch "$tmp/units/ollama.service.active"
  mkdir -p "${ollama_library%/*}"; : >"$ollama_library"; touch -d 2020-01-01 "$ollama_library"
  changed="$("$stat_bin" -c %Z "$ollama_library")"
  printf '@%s\n' "$((changed + $1))" >"$tmp/units/ollama-start"
  printf '@%s\n' "$((changed + 60))" >"$tmp/units/ollama-restart"
}
fresh; touch "$tmp/units/ollama.service.active"
check "a running Ollama with no NVIDIA libraries reads ready" test "$(step_state service-ollama)" == "ready active"
ollama_world 60
check "an Ollama started after its NVIDIA libraries came reads ready" test "$(step_state service-ollama)" == "ready active"
ollama_world -60
check "an Ollama started before its NVIDIA libraries came needs a restart" test "$(step_state service-ollama)" == "needed restart-needed"
# The step then restarts Ollama alone, so it promises no start with the computer.
printf '1\n' >"$tmp/gum-answer"
run_tty "declining the Ollama restart" 1 apply service-ollama
check "the restart says why it restarts and nothing of a start" test "$(grep -c 'Ollama runs, but it started before' "$tmp/out") $(grep -c 'Ollama starts now' "$tmp/out")" == "1 0"
rm -f -- "${tmp:?}/gum-answer"
rm -f -- "${tmp:?}/units/ollama-start"
check "an Ollama whose start cannot be read reads unknown, never ready" test "$(step_state service-ollama)" == "unknown start-time-unreadable"
fresh; printf 'someone' >"$tmp/operator"
check "another user's operator reads denied" test "$(step_state tailscale-operator)" == "denied operator-other"
printf '%s' "$user" >"$tmp/operator"
check "the caller as operator reads ready" test "$(step_state tailscale-operator)" == "ready granted"
touch "$tmp/tailscaled-down"
check "an unreachable tailscaled reads unknown" test "$(step_state tailscale-operator)" == "unknown tailscaled-unreachable"
# A login name the operator cannot take reads that step unknown, the rest
# as before; id answers -un with it while $tmp/odd-user exists.
id_real="$(readlink -- "$bin/id")"
rm -f -- "${bin:?}/id"
printf '#!/bin/sh\nif [ -e %q ] && [ "$1" = -un ]; then echo john.doe; exit 0; fi\nexec %q "$@"\n' "$tmp/odd-user" "$id_real" >"$bin/id"
chmod +x "$bin/id"
fresh; touch "$tmp/odd-user"
run "status with an unsupported login name" 0 "" status --json
check "an unsupported login name refuses both account operations" out_has '"tailscale-account-add":{"state":"unknown","reason":"user-unsupported"}'
check "an unsupported login name refuses the operator" test "$(step_state tailscale-operator)" == 'unknown user-unsupported'
run "apply refuses the operator for an unsupported login name" 1 "vgs-system: refused: state=unknown reason=user-unsupported step=tailscale-operator" apply tailscale-operator
check "the refused operator runs no sudo" no_sudo
rm -f -- "${tmp:?}/odd-user"

# apply asks before anything: with no terminal, declined or cancelled,
# nothing is written and no sudo runs.
fresh; tree_snapshot >"$tmp/before-tree"
run "apply with no terminal is refused at the question" 2 "*" apply apple-displays
check "the no-terminal refusal is the library's" grep -qxF -- "vgs-tui: refused: confirm=no-terminal" "$tmp/err"
tree_snapshot >"$tmp/after-tree"
check "apply with no answer writes nothing" untouched
check "apply with no answer runs no sudo" no_sudo
fresh; printf '1\n' >"$tmp/gum-answer"; tree_snapshot >"$tmp/before-tree"
run_tty "a declined apply is refused" 1 apply apple-displays
check "a declined apply names the decline" out_has "vgs-system: refused: declined=apply step=apple-displays"
tree_snapshot >"$tmp/after-tree"
check "a declined apply writes nothing" untouched
check "a declined apply runs no sudo" no_sudo
fresh; printf '130\n' >"$tmp/gum-answer"; tree_snapshot >"$tmp/before-tree"
run_tty "a cancelled apply exits 130" 130 apply apple-displays
tree_snapshot >"$tmp/after-tree"
check "a cancelled apply writes nothing" untouched
check "a cancelled apply runs no sudo" no_sudo
fresh; tty_env=(VGS_TUI_UNATTENDED=1); printf '1\n' >"$tmp/gum-answer"
run_tty "an unattended apply is still asked" 1 apply apple-displays
check "the unattended apply asked gum" test -e "$tmp/gum.log"
check "the unattended decline runs no sudo" no_sudo
tty_env=()

# All policy writes and reloads below stay in the existing scratch-root
# boundary. These assertions prove no real daemon or session continuity.
for value_step in power-key lid-switch; do
  fresh
  check "$value_step without logind is unknown" test "$(step_state "$value_step")" == "unknown logind-unavailable"
  run "$value_step cannot apply without a live reading" 1 "vgs-system: refused: state=unknown reason=logind-unavailable step=$value_step" apply "$value_step" ignore
  check "$value_step unknown state runs no sudo" no_sudo
  logind_fixture
  rm -- "$tmp/units/systemd-logind.service.active"
  check "$value_step cannot activate a stopped daemon for a property reading" test "$(step_state "$value_step")" == "unknown logind-unavailable"
  touch "$tmp/units/systemd-logind.service.active"
  if [[ $value_step == power-key ]]; then default=poweroff; choices='suspend hibernate ignore'; property=HandlePowerKey
  else default=suspend; choices='hibernate ignore'; property=HandleLidSwitch
  fi
  value_dropin="$root/etc/systemd/logind.conf.d/60-vgs-$value_step.conf"
  run "$value_step untouched default needs no terminal" 0 "" apply "$value_step" "$default"
  check "$value_step untouched default writes no override or record" test ! -e "$value_dropin" -a ! -e "$records/$value_step"
  check "$value_step untouched default uses no sudo" no_sudo
  for choice in $choices; do
    run_tty "$value_step applies $choice through the fake reload" 0 apply "$value_step" "$choice"
    check "$value_step records $choice" grep -qxF "value=$choice" "$records/$value_step"
    check "$value_step writes only its selected property" grep -qxF "$property=$choice" "$value_dropin"
    check "$value_step reads the fresh live choice" grep -qxF "$property=$choice" "$tmp/logind-values"
  done
  check "$value_step never restarts logind" test "$(grep -c '^restart systemd-logind.service$' "$tmp/systemctl.log" || true)" == 0
  run_tty "$value_step choosing the default undoes its override" 0 apply "$value_step" "$default"
  check "$value_step default undo removes its file and record" test ! -e "$value_dropin" -a ! -e "$records/$value_step"
  check "$value_step default undo reloads the underlying policy" grep -qxF "$property=$default" "$tmp/logind-values"
  run_tty "$value_step applies before explicit undo" 0 apply "$value_step" ignore
  run_tty "$value_step explicit undo" 0 undo "$value_step"
  check "$value_step explicit undo removes only the owned override" test ! -e "$value_dropin" -a ! -e "$records/$value_step"
  fresh; logind_fixture
  run_tty "$value_step applies before another account reads its record" 0 apply "$value_step" ignore
  run "$value_step reports every step before changing the record account" 0 "" status --json
  cp -- "$tmp/out" "$tmp/logind-report-before"
  sed -i "s/^uid=.*/uid=4242/" "$records/$value_step"
  rm -- "$tmp/sudo.log"
  run "$value_step another account still gets a complete report" 0 "" status --json
  check "$value_step another account keeps live values and every unrelated reading" python3 -c '
import json,sys
with open(sys.argv[1]) as f: expected=json.load(f)
with open(sys.argv[2]) as f: actual=json.load(f)
expected["steps"][sys.argv[3]].update(state="denied", reason="other-account")
assert actual == expected
' "$tmp/logind-report-before" "$tmp/out" "$value_step"
  run "$value_step another account cannot apply" 1 "vgs-system: refused: state=denied reason=other-account step=$value_step" apply "$value_step" hibernate
  run "$value_step another account cannot undo" 1 "vgs-system: refused: record=other-uid uid=4242 path=$records/$value_step" undo "$value_step"
  check "$value_step another account uses no sudo" no_sudo
  while read -r failure tool target occurrence remaining reason recovery; do
    fresh; logind_fixture
    run_tty "$value_step applies before $failure failure" 0 apply "$value_step" ignore
    if [[ $target == record ]]; then
      if [[ $tool == tee ]]; then fail_args="$bin/tee -- $records/.$value_step"
      else fail_args="$bin/mv -fT -- $records/.$value_step $records/$value_step"
      fi
    else
      if [[ $tool == tee ]]; then fail_args="$bin/tee -- ${value_dropin%/*}/.${value_dropin##*/}"
      else fail_args="$bin/mv -fT -- ${value_dropin%/*}/.${value_dropin##*/} $value_dropin"
      fi
    fi
    rm -- "$tmp/sudo.log"
    printf '%s\n' "$fail_args" "$occurrence" >"$tmp/sudo-fail-command"
    run_tty "$value_step returns a $failure error during replacement" 1 apply "$value_step" hibernate
    check "$value_step reaches the selected $failure failure" grep -qxF -- "$fail_args" "$tmp/sudo-refused"
    check "$value_step $failure leaves the $remaining owned file" grep -qxF "$property=$remaining" "$value_dropin"
    check "$value_step $failure keeps the remaining version recognized" test "$(step_state "$value_step")" == "ready $reason"
    rm -- "$tmp/sudo-fail-command"
    if [[ $recovery == retry ]]; then
      run_tty "$value_step retries after $failure" 0 apply "$value_step" hibernate
      check "$value_step retry after $failure publishes the choice" grep -qxF "$property=hibernate" "$value_dropin"
      check "$value_step successful retry retires the prior identity after $failure" test "$(grep -c '^prior-dropin=' "$records/$value_step" || true)" == 0
    fi
    run_tty "$value_step undoes after $failure" 0 undo "$value_step"
    check "$value_step $failure recovery removes its override and record" test ! -e "$value_dropin" -a ! -e "$records/$value_step"
  done <<'LOGIND_WRITE_FAILURES'
intent-write tee record 1 ignore live retry
intent-publish mv record 1 ignore live undo
dropin-write tee dropin 1 ignore reconcile retry
dropin-publish mv dropin 1 ignore reconcile undo
finish-write tee record 2 hibernate reconcile retry
finish-publish mv record 2 hibernate reconcile undo
LOGIND_WRITE_FAILURES
  fresh; logind_fixture
  printf 'HandlePowerKey=ignore\nHandleLidSwitch=ignore\n' >"$tmp/logind-values"
  run "$value_step never overwrites another default policy" 1 "vgs-system: refused: state=denied reason=default-managed-elsewhere step=$value_step" apply "$value_step" "$default"
  check "$value_step default conflict runs no sudo" no_sudo
  fresh; logind_fixture
  run_tty "$value_step applies before an administrator edits its file" 0 apply "$value_step" ignore
  printf 'foreign\n' >"$value_dropin"
  run "$value_step refuses an edited owned file on apply" 1 "vgs-system: refused: state=denied reason=foreign step=$value_step" apply "$value_step" "$default"
  run "$value_step refuses an edited owned file on undo" 1 "vgs-system: refused: destination=foreign path=$value_dropin" undo "$value_step"
  check "$value_step keeps the edited file and ownership record" test -e "$value_dropin" -a -e "$records/$value_step"
  for kind in file symlink; do
    fresh; logind_fixture
    mkdir -p "$root/etc/systemd/logind.conf.d"
    printf 'foreign\n' >"$tmp/foreign"
    if [[ $kind == file ]]; then cp "$tmp/foreign" "$value_dropin"; else ln -s "$tmp/foreign" "$value_dropin"; fi
    run "$value_step refuses a foreign $kind on apply" 1 "vgs-system: refused: state=denied reason=foreign step=$value_step" apply "$value_step" ignore
    if [[ $kind == file ]]; then refusal=foreign; else refusal=symlink; fi
    run "$value_step refuses a foreign $kind on undo" 1 "vgs-system: refused: destination=$refusal path=$value_dropin" undo "$value_step"
    check "$value_step keeps the foreign $kind unchanged" cmp -s "$tmp/foreign" "$value_dropin"
    check "$value_step foreign $kind refusal runs no sudo" no_sudo
  done
  fresh; logind_fixture
  touch "$tmp/logind-stale"
  run_tty "$value_step never reports success from file bytes alone" 1 apply "$value_step" ignore
  check "$value_step failed live confirmation keeps the recovery record" grep -qxF 'value=ignore' "$records/$value_step"
  for previous in "$default" ignore; do
    fresh; logind_fixture
    attempted=ignore
    if [[ $previous != "$default" ]]; then
      run_tty "$value_step applies before a replacement reload fails" 0 apply "$value_step" "$previous"
      attempted=hibernate
    fi
    touch "$tmp/units/systemd-logind.service.no-reload"
    run_tty "$value_step refuses a failed synchronous reload of $attempted" 1 apply "$value_step" "$attempted"
    check "$value_step failed reload leaves $attempted on disk" grep -qxF "$property=$attempted" "$value_dropin"
    check "$value_step failed reload keeps its undo record" grep -qxF "value=$attempted" "$records/$value_step"
    check "$value_step failed reload leaves $previous live" grep -qxF "$property=$previous" "$tmp/logind-values"
    check "$value_step failed reload needs reconciliation" test "$(step_state "$value_step")" == "ready reconcile"
    check "$value_step failed reload never falls back to restart" test "$(grep -c '^restart systemd-logind.service$' "$tmp/systemctl.log" || true)" == 0
    rm -- "$tmp/units/systemd-logind.service.no-reload"
    run_tty "$value_step reapplies $previous even though it is still live" 0 apply "$value_step" "$previous"
    if [[ $previous == "$default" ]]; then
      check "$value_step recovery to $previous removes the override and record" test ! -e "$value_dropin" -a ! -e "$records/$value_step"
    else
      check "$value_step recovery restores $previous on disk" grep -qxF "$property=$previous" "$value_dropin"
      check "$value_step recovery records $previous" grep -qxF "value=$previous" "$records/$value_step"
    fi
    check "$value_step recovered $previous needs no further apply" test "$(step_state "$value_step")" == "ready live"
  done
  fresh; logind_fixture
  run_tty "$value_step applies before a default reload fails" 0 apply "$value_step" ignore
  touch "$tmp/units/systemd-logind.service.no-reload"
  run_tty "$value_step refuses a failed synchronous reload of its default" 1 apply "$value_step" "$default"
  check "$value_step failed default reload keeps only its recovery record" test ! -e "$value_dropin" -a -e "$records/$value_step"
  check "$value_step missing owned file needs reconciliation" test "$(step_state "$value_step")" == "ready reconcile"
  rm -- "$tmp/units/systemd-logind.service.no-reload"
  run_tty "$value_step restores the still-live choice after the failed default reload" 0 apply "$value_step" ignore
  check "$value_step restores its missing drop-in" grep -qxF "$property=ignore" "$value_dropin"
  check "$value_step restored drop-in agrees with the live policy" test "$(step_state "$value_step")" == "ready live"
  fresh; logind_fixture
  run_nixos "$value_step on NixOS is snippet only" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply "$value_step" ignore
  check "$value_step NixOS snippet carries the selected value" out_has "services.logind.settings.Login.$property = \"ignore\";"
  check "$value_step NixOS changes no scratch file" untouched
  check "$value_step NixOS uses no sudo" no_sudo
done
fresh; logind_fixture
rm -rf -- "$root/proc/acpi/button/lid"
check "lid policy does not infer a lid from chassis type" test "$(step_state lid-switch)" == "absent no-lid"
mkdir -p "$root/sys/class/input/input0/capabilities"
printf '1\n' >"$root/sys/class/input/input0/capabilities/sw"
check "an input SW_LID device offers lid policy without ACPI" test "$(step_state lid-switch)" == "ready live"
printf '2\n' >"$root/sys/class/input/input0/capabilities/sw"
check "another switch bit is not a lid" test "$(step_state lid-switch)" == "absent no-lid"
chmod 0000 "$root/sys/class/input/input0/capabilities/sw"
check "an unreadable lid capability is unknown, not absent" test "$(step_state lid-switch)" == "unknown lid-unreadable"

# Disk sleep reads only sysfs and installed bytes; no command opens a disk.
fresh
check "disk sleep with no disks reads absent" test "$(step_state disk-sleep)" == "absent no-disk"
disk_fixture
printf '0\n' >"$root/sys/block/sda/queue/rotational"
check "a nonrotational whole disk hides disk sleep even with a rotational partition" test "$(step_state disk-sleep)" == "absent no-disk"
printf '1\n' >"$root/sys/block/sda/queue/rotational"
check "a rotational disk needs setup" test "$(step_state disk-sleep)" == "needed not-set-up"
rm -- "${bin:?}/hdparm"
check "a rotational disk without hdparm keeps setup visible" test "$(step_state disk-sleep)" == "needed hdparm-missing"
run "disk sleep cannot apply without hdparm" 1 "vgs-system: refused: command=missing name=hdparm" apply disk-sleep
check "missing hdparm never asks sudo" no_sudo
disk_fixture
run_tty "disk sleep applies using stand-ins" 0 apply disk-sleep
check "disk sleep installs the shipped bytes" cmp -s -- "$disk_rule_src" "$disk_rule"
check "disk sleep reads installed bytes ready without running hdparm" test "$(step_state disk-sleep)" == "ready granted"
check "disk sleep reloads and triggers only rotational whole disks" test "$(cat "$tmp/udevadm.log")" == "$(printf '%s\n' 'control --reload' 'trigger --subsystem-match=block --property-match=DEVTYPE=disk --attr-match=queue/rotational=1 --action=change --settle')"
run_tty "disk sleep undo removes its owned rule" 0 undo disk-sleep
check "disk sleep undo removes its rule and record" test ! -e "$disk_rule" -a ! -e "$records/disk-sleep"
check "disk sleep after undo needs setup" test "$(step_state disk-sleep)" == "needed not-set-up"
printf 'foreign rule\n' >"$disk_rule"
tree_snapshot >"$tmp/before-tree"
run "disk sleep refuses a foreign rule" 1 "vgs-system: refused: destination=foreign path=$disk_rule" apply disk-sleep
tree_snapshot >"$tmp/after-tree"
check "disk sleep foreign refusal writes nothing" untouched
rm -- "$disk_rule"
ln -s /dev/null "$disk_rule"
run "disk sleep refuses a destination symlink" 1 "vgs-system: refused: destination=symlink path=$disk_rule" apply disk-sleep
fresh; disk_fixture
run_tty "disk sleep applies before an external edit" 0 apply disk-sleep
printf 'edited rule\n' >"$disk_rule"
run "disk sleep undo refuses an edited rule" 1 "vgs-system: refused: destination=foreign path=$disk_rule" undo disk-sleep
check "disk sleep keeps the edited rule and its record" test -e "$disk_rule" -a -e "$records/disk-sleep"
check "the disk rule runs only fixed hdparm arguments on whole rotational disks" test "$(awk '!/^[[:space:]]*(#|$)/' "$disk_rule_src")" == 'ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ATTR{queue/rotational}=="1", RUN+="/usr/bin/hdparm -S 241 $devnode"'
fresh; disk_fixture "$root/usr/sbin"
check "Debian's sbin hdparm package satisfies disk sleep" test "$(step_state disk-sleep)" == "needed not-set-up"
run_tty "disk sleep renders the sbin package location" 0 apply disk-sleep
check "the installed rule uses the absolute sbin path without its fake prefix" grep -qxF 'ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ATTR{queue/rotational}=="1", RUN+="/usr/sbin/hdparm -S 241 $devnode"' "$disk_rule"
check "disk sleep reads the rendered sbin bytes ready" test "$(step_state disk-sleep)" == "ready granted"
run_tty "disk sleep undo owns the rendered sbin rule" 0 undo disk-sleep
check "sbin undo removes its rule and record" test ! -e "$disk_rule" -a ! -e "$records/disk-sleep"
# A status read must distinguish an empty USB inventory from a failed read.
fresh
check "a readable bus with no USB folder has no wake device" test "$(step_state wake-sources)" == "absent no-device"
chmod 0000 "$root/sys/bus"
check "an unreadable bus cannot prove absence" test "$(step_state wake-sources)" == "unknown sysfs-unreadable"
chmod 0755 "$root/sys/bus"
mkdir "$root/sys/bus/usb"
check "a missing USB inventory cannot prove absence" test "$(step_state wake-sources)" == "unknown sysfs-unreadable"
mkdir "$root/sys/bus/usb/devices"
check "an empty readable USB inventory has no wake device" test "$(step_state wake-sources)" == "absent no-device"
chmod 0000 "$root/sys/bus/usb/devices"
check "an unreadable USB inventory cannot prove absence" test "$(step_state wake-sources)" == "unknown sysfs-unreadable"
chmod 0755 "$root/sys/bus/usb/devices"

# Wake probes read the live USB attributes, including a composite keyboard's
# second interface and a hub with no keyboard behind it, with no rule installed.
fresh
wake_fixture
check "correct live USB wake permissions read ready without a rule" test "$(step_state wake-sources)" == "ready granted"
while read -r device state; do
  if [[ $state == enabled ]]; then wrong=disabled; else wrong=enabled; fi
  printf '%s\n' "$wrong" >"$root/sys/bus/usb/devices/$device/power/wakeup"
  check "a wrong live wake permission on $device reads needed" test "$(step_state wake-sources)" == "needed wake-mismatch"
  printf '%s\n' "$state" >"$root/sys/bus/usb/devices/$device/power/wakeup"
done <"$tmp/wake-expected"
cp -- "$wake_src" "$wake_rule"
printf 'disabled\n' >"$root/sys/bus/usb/devices/1-3/power/wakeup"
check "rule presence does not make a disabled keyboard ready" test "$(step_state wake-sources)" == "needed wake-mismatch"
rm -- "$wake_rule"
printf 'enabled\n' >"$root/sys/bus/usb/devices/1-3/power/wakeup"
chmod 0000 "$root/sys/bus/usb/devices/1-3/1-3:1.1/bInterfaceProtocol"
check "an unreadable USB interface reads unknown" test "$(step_state wake-sources)" == "unknown sysfs-unreadable"
chmod 0644 "$root/sys/bus/usb/devices/1-3/1-3:1.1/bInterfaceProtocol"
printf 'broken\n' >"$root/sys/bus/usb/devices/1-3/power/wakeup"
check "a malformed wake attribute reads unknown" test "$(step_state wake-sources)" == "unknown sysfs-unreadable"
printf 'disabled\n' >"$root/sys/bus/usb/devices/1-3/power/wakeup"
run_tty "apply wake-sources installs the rule" 0 apply wake-sources
check "wake apply reports live attributes ready" last_out_is "ok system=wake-sources state=ready"
check "wake apply copies the shipped rule" cmp -s -- "$wake_src" "$wake_rule"
check "wake apply reloads and triggers USB changes only" test "$(cat "$tmp/udevadm.log")" == $'control --reload\ntrigger --subsystem-match=usb --action=change --settle'
wake_hash="$(sha256sum <"$wake_src")"; wake_hash="${wake_hash%% *}"
check "wake apply records the owned rule hash" test "$(cat "$records/wake-sources")" == "$(printf 'uid=%s\nrule=%s' "$uid" "$wake_hash")"
check "wake setup preserves PCI wake" test "$(cat "$root/sys/bus/pci/devices/0000:00:01.0/power/wakeup")" == enabled
check "wake setup preserves ACPI wake" test "$(cat "$root/proc/acpi/wakeup")" == "XHC enabled"
: >"$tmp/udevadm.log"
run_tty "undo wake-sources removes the owned rule" 0 undo wake-sources
check "wake undo removes only its rule and record" test ! -e "$wake_rule" -a ! -e "$records/wake-sources"
check "wake undo reloads and triggers USB changes" test "$(cat "$tmp/udevadm.log")" == $'control --reload\ntrigger --subsystem-match=usb --action=change --settle'
fresh
wake_fixture
printf 'disabled\n' >"$root/sys/bus/usb/devices/usb1/power/wakeup"
printf 'foreign\n' >"$wake_rule"
run "wake apply refuses a foreign rule before asking" 1 "vgs-system: refused: destination=foreign path=$wake_rule" apply wake-sources
check "a foreign wake rule stays unchanged without sudo" no_sudo
check "a foreign wake rule keeps its bytes" test "$(cat "$wake_rule")" == foreign
rm -- "$wake_rule"
run_tty "wake apply before an external edit" 0 apply wake-sources
printf '# foreign edit\n' >>"$wake_rule"
run "wake undo refuses an edited rule" 1 "vgs-system: refused: destination=foreign path=$wake_rule" undo wake-sources
check "wake undo preserves the edited rule and ownership record" test -e "$wake_rule" -a -e "$records/wake-sources"
check "the wake rule changes only USB wake attributes" python3 - "$wake_src" <<'PY_WAKE_RULE'
import re, sys
text = open(sys.argv[1]).read()
assignments = []
for line in text.splitlines():
    if not line.strip() or line.startswith('#'):
        continue
    for token in line.split(','):
        match = re.fullmatch(r'\s*([^=!]+)="[^"]*"\s*', token)
        if match:
            assignments.append(match[1])
assert set(assignments) == {'GOTO', 'LABEL', 'ATTR{power/wakeup}', 'ATTR{../power/wakeup}'}
assert 'ENV{DEVTYPE}=="usb_device", ATTR{power/wakeup}=="enabled|disabled", ATTR{power/wakeup}="disabled"' in text
assert 'ATTR{bDeviceClass}=="09|e0"' in text
assert 'ATTR{bInterfaceClass}=="03", ATTR{bInterfaceSubClass}=="01", ATTR{bInterfaceProtocol}=="01|02"' in text
assert 'SUBSYSTEM!="usb", GOTO="vgs_wake_end"' in text
PY_WAKE_RULE

# apple-displays: the rule's bytes, the record's bytes and each root command.
fresh
run_tty "apply apple-displays succeeds" 0 apply apple-displays
hash="$(sha256sum <"$rule_src")"; hash="${hash%% *}"
check "apply shows the rule's install before asking" grep -qxF -- "sudo $(p install) -m 0644 -o root -g root -T -- $rule_src $rule" < <(shown_commands)
check "apply asks one question" test "$(cat "$tmp/gum.log")" == "$(printf '%s\n' confirm "${confirm_margins[@]}" -- "$(confirm_prompt "Run these commands as administrator?")")"
check "apple-displays runs its commands in one sudo session" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.apple-displays" \
  "-- $(p mv) -fT -- $records/.apple-displays $records/apple-displays" \
  "-- $(p install) -m 0644 -o root -g root -T -- $rule_src $rule" \
  "-- $(p udevadm) control --reload" \
  "-- $(p udevadm) trigger --subsystem-match=hidraw --action=change --settle")"
check "the installed rule is the shipped file byte for byte" cmp -s -- "$rule_src" "$rule"
check "the rule is mode 0644" test "$("$stat_bin" -c %a -- "$rule")" == 644
check "the record names the caller and the rule's hash" test "$(cat "$records/apple-displays")" == "$(printf 'uid=%s\nrule=%s' "$uid" "$hash")"
check "no staged record is left" test "$(ls -A -- "$records")" == apple-displays
check "apply reports the step ready" last_out_is "ok system=apple-displays state=ready"
check "status reads the Apple step ready" test "$(step_state apple-displays)" == "ready granted"
rm -f -- "$tmp/sudo.log"
run "apply on a ready step runs nothing" 0 "" apply apple-displays
check "a ready apply says so" out_is "ok system=apple-displays state=ready"
check "a ready apply runs no sudo" no_sudo
# The shipped rule: the two hidraw lines, uaccess only.
check "the shipped rule holds only the two hidraw lines" test "$(grep -v '^#' "$repo/config/system/udev/60-vgs-apple-displays.rules" | grep -v '^$')" == 'SUBSYSTEM=="hidraw", ATTRS{idVendor}=="05ac", ATTRS{idProduct}=="1114", TAG+="uaccess"
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="05ac", ATTRS{idProduct}=="9243", TAG+="uaccess"'

# undo of the VGS rule removes it and its record, and reloads udev.
rm -f -- "$tmp/sudo.log"
run_tty "undo apple-displays succeeds" 0 undo apple-displays
check "undo removes the rule, reloads, then drops the record" test "$(sudo_calls)" == "$(session \
  "-- $(p rm) -f -- $rule" \
  "-- $(p udevadm) control --reload" \
  "-- $(p udevadm) trigger --subsystem-match=hidraw --action=change --settle" \
  "-- $(p rm) -f -- $records/apple-displays")"
check "undo leaves no rule and no record" test ! -e "$rule" -a ! -e "$records/apple-displays"
check "undo reports it" last_out_is "ok system=apple-displays state=undone"
rm -f -- "$tmp/sudo.log"
run "undo with no record changes nothing" 0 "" undo apple-displays
check "an untouched undo says so" out_is "ok system=apple-displays state=untouched"
check "an untouched undo runs no sudo" no_sudo

# A rule file VGS did not write is refused before the question, never overwritten.
fresh; printf 'someone else\n' >"$rule"
run "apply refuses a foreign rule file" 1 "vgs-system: refused: destination=foreign path=$rule" apply apple-displays
check "the foreign rule keeps its bytes" test "$(cat "$rule")" == "someone else"
check "a foreign rule asks nothing" test ! -e "$tmp/gum.log"
check "a foreign rule runs no sudo" no_sudo
fresh; ln -s /dev/null "$rule"
run "apply refuses a symbolic link at the destination" 1 "vgs-system: refused: destination=symlink path=$rule" apply apple-displays
check "a symlinked destination runs no sudo" no_sudo
fresh; chmod 0777 "$root/etc/udev/rules.d"
run "apply refuses a rules directory others can write" 1 "vgs-system: refused: untrusted=$root/etc/udev/rules.d" apply apple-displays
# A rule edited after VGS wrote it is foreign to undo, and the record stays.
fresh
run_tty "apply before an edit" 0 apply apple-displays
printf '# edited\n' >>"$rule"
run "undo refuses an edited rule" 1 "vgs-system: refused: destination=foreign path=$rule" undo apple-displays
check "the edited rule stays" grep -qxF '# edited' "$rule"
check "the record stays for the edited rule" test -e "$records/apple-displays"
# A command that fails after the record leaves the record, so undo still
# owns what was written.
fresh; touch "$tmp/udev-fail"
run_tty "a failing udevadm fails apply" 1 apply apple-displays
check "the failure names the command" out_has "vgs-system: refused: command=failed exit=1 argv="
check "the rule written before the failure is on record" test -e "$rule" -a -e "$records/apple-displays"
rm -f -- "$tmp/udev-fail"
run_tty "undo after a failed apply removes the rule" 0 undo apple-displays
check "the failed apply's rule is gone" test ! -e "$rule"
# A plan that changes while the question waits is not run.
fresh; printf '#!/bin/sh\ntouch %q\n' "$tmp/units/bluetooth.service.enabled" >"$tmp/gum-hook"; chmod +x "$tmp/gum-hook"
run_tty "a plan that changed under the question is refused" 1 apply service-bluetooth
check "the refusal names the changed plan" out_has "vgs-system: refused: plan=changed step=service-bluetooth"
check "a changed plan runs no command of the step" test "$(grep -c 'systemctl\|tee' "$tmp/sudo.log")" == 0

# i2c-dev: a record, then modprobe; undo unloads only in the boot that loaded it.
fresh; touch "$tmp/i2c-rule"
run_tty "apply i2c-dev succeeds" 0 apply i2c-dev
check "i2c-dev records, then loads the module" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.i2c-dev" \
  "-- $(p mv) -fT -- $records/.i2c-dev $records/i2c-dev" \
  "-- $(p modprobe) i2c-dev" \
  "-- $(p udevadm) settle")"
check "the i2c-dev record names the boot" test "$(cat "$records/i2c-dev")" == "$(printf 'uid=%s\nloaded=1\nboot=%s' "$uid" "$boot_a")"
check "i2c-dev reports ready" last_out_is "ok system=i2c-dev state=ready"
rm -f -- "$tmp/sudo.log"
run_tty "undo i2c-dev in the same boot" 0 undo i2c-dev
check "undo unloads the module in the boot that loaded it" grep -qxF -- "-- $(p modprobe) -r i2c-dev" "$tmp/sudo.log"
fresh; touch "$tmp/i2c-rule"
run_tty "apply i2c-dev before a reboot" 0 apply i2c-dev
printf '%s\n' "$boot_b" >"$root/proc/sys/kernel/random/boot_id"; rm -f -- "$tmp/sudo.log"
run_tty "undo i2c-dev after a reboot" 0 undo i2c-dev
check "after a reboot undo leaves the module the system loaded" test "$(sudo_calls)" == "$(session "-- $(p rm) -f -- $records/i2c-dev")"
fresh
run_tty "i2c-dev without the package's rule loads the module but fails" 1 apply i2c-dev
check "the refusal names the denied access" out_has "vgs-system: refused: state=denied reason=no-uaccess-rule step=i2c-dev"

# Services: enable --now; undo disables only a unit VGS enabled and stops
# only a unit VGS started in this boot.
fresh
run_tty "apply service-bluetooth succeeds" 0 apply service-bluetooth
check "the service description precedes its commands" description_precedes_commands apply service-bluetooth
check "service-bluetooth records, then enables the unit now" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.service-bluetooth" \
  "-- $(p mv) -fT -- $records/.service-bluetooth $records/service-bluetooth" \
  "-- $(p systemctl) enable --now bluetooth.service")"
check "the service record names what VGS changed" test "$(cat "$records/service-bluetooth")" == "$(printf 'uid=%s\nenabled=1\nstarted=1\nboot=%s' "$uid" "$boot_a")"
rm -f -- "$tmp/sudo.log"
run_tty "undo service-bluetooth" 0 undo service-bluetooth
check "undo disables and stops the unit VGS enabled" test "$(sudo_calls)" == "$(session \
  "-- $(p systemctl) disable bluetooth.service" \
  "-- $(p systemctl) stop bluetooth.service" \
  "-- $(p rm) -f -- $records/service-bluetooth")"
fresh; touch "$tmp/units/bluetooth.service.enabled"
run_tty "apply a service that was enabled but stopped" 0 apply service-bluetooth
check "the record of an enabled unit claims only the start" test "$(cat "$records/service-bluetooth")" == "$(printf 'uid=%s\nstarted=1\nboot=%s' "$uid" "$boot_a")"
rm -f -- "$tmp/sudo.log"
run_tty "undo a service VGS only started" 0 undo service-bluetooth
check "undo never disables a unit VGS did not enable" test "$(sudo_calls)" == "$(session \
  "-- $(p systemctl) stop bluetooth.service" \
  "-- $(p rm) -f -- $records/service-bluetooth")"
check "the unit stays enabled" test -e "$tmp/units/bluetooth.service.enabled"
fresh
run_tty "apply a service VGS will enable" 0 apply service-bluetooth
rm -f -- "${tmp:?}/units/bluetooth.service.active"
run_tty "apply the same service again once it stopped" 0 apply service-bluetooth
check "a second apply keeps that VGS enabled the unit" test "$(cat "$records/service-bluetooth")" == "$(printf 'uid=%s\nenabled=1\nstarted=1\nboot=%s' "$uid" "$boot_a")"
rm -f -- "${tmp:?}/sudo.log"
run_tty "undo after the second apply" 0 undo service-bluetooth
check "undo still disables the unit VGS enabled first" grep -qxF -- "-- $(p systemctl) disable bluetooth.service" "$tmp/sudo.log"
fresh
run_tty "apply before another uid's record" 0 apply service-bluetooth
sed -i "s/^uid=$uid\$/uid=4242/" "$records/service-bluetooth"; rm -f -- "${tmp:?}/units/bluetooth.service.active" "${tmp:?}/sudo.log"
run "apply refuses over another uid's record" 1 "vgs-system: refused: record=other-uid uid=4242 path=$records/service-bluetooth" apply service-bluetooth
check "the other uid's record stays" grep -qx "uid=4242" "$records/service-bluetooth"
check "a refused record asks nothing and runs no sudo" no_sudo
fresh; touch "$tmp/units/bluetooth.service.enabled"
run_tty "apply before a reboot" 0 apply service-bluetooth
printf '%s\n' "$boot_b" >"$root/proc/sys/kernel/random/boot_id"; rm -f -- "$tmp/sudo.log"
run_tty "undo after a reboot" 0 undo service-bluetooth
check "after a reboot undo stops nothing it did not start" test "$(sudo_calls)" == "$(session "-- $(p rm) -f -- $records/service-bluetooth")"
fresh
run "apply refuses a unit that is not installed" 1 "vgs-system: refused: state=absent reason=unit-missing step=service-tailscaled" apply service-tailscaled
touch "$tmp/units/bluetooth.service.masked"
run "apply refuses a masked unit" 1 "vgs-system: refused: state=denied reason=unit-masked step=service-bluetooth" apply service-bluetooth
check "a refused step runs no sudo" no_sudo
fresh
run_tty "apply service-avahi succeeds" 0 apply service-avahi
check "service-avahi starts the discovery service" grep -qxF -- "-- $(p systemctl) enable --now avahi-daemon.service" "$tmp/sudo.log"
run_tty "undo service-avahi succeeds" 0 undo service-avahi
check "undo stops the service it started" test ! -e "$tmp/units/avahi-daemon.service.active"
fresh; rm -f -- "$tmp/units/tailscaled.service.missing"
run_tty "apply service-tailscaled succeeds" 0 apply service-tailscaled
check "service-tailscaled enables its unit now" grep -qxF -- "-- $(p systemctl) enable --now tailscaled.service" "$tmp/sudo.log"
fresh
run_tty "apply service-cups succeeds" 0 apply service-cups
check "service-cups enables cups.service now" grep -qxF -- "-- $(p systemctl) enable --now cups.service" "$tmp/sudo.log"
fresh; touch "$tmp/units/cups.socket.active"
run "apply over an active cups.socket runs nothing" 0 "" apply service-cups
check "printing that the socket serves reads ready and runs no sudo" no_sudo
fresh
run_tty "apply service-sshd succeeds" 0 apply service-sshd
check "service-sshd enables sshd.service now" grep -qxF -- "-- $(p systemctl) enable --now sshd.service" "$tmp/sudo.log"
fresh; rm -f -- "${tmp:?}/units/ssh.service.missing"
run_tty "apply service-sshd where Debian's ssh.service is installed" 0 apply service-sshd
check "service-sshd enables Debian's ssh.service now" grep -qxF -- "-- $(p systemctl) enable --now ssh.service" "$tmp/sudo.log"
fresh; touch "$tmp/units/sshd.service.active"
run "apply over a running sshd runs nothing" 0 "" apply service-sshd
check "a running sshd runs no sudo" no_sudo
fresh; touch "$tmp/units/sshd.service.no-start"
run_tty "an sshd that does not start fails the step" 1 apply service-sshd
check "the refusal names sshd still stopped" out_has "vgs-system: refused: state=needed reason=inactive step=service-sshd"
fresh; touch "$tmp/units/sshd.service.missing"
run "apply refuses a missing sshd" 1 "vgs-system: refused: state=absent reason=unit-missing step=service-sshd" apply service-sshd
check "the sshd refusal adds a line for the user" test -n "$(sed -n 2p "$tmp/err")"
fresh
run_tty "apply service-ollama succeeds" 0 apply service-ollama
check "service-ollama enables ollama.service now" grep -qxF -- "-- $(p systemctl) enable --now ollama.service" "$tmp/sudo.log"
printf '%s\n' "$boot_b" >"$root/proc/sys/kernel/random/boot_id"; rm -f -- "${tmp:?}/sudo.log"
run_tty "undo of service-ollama after a reboot" 0 undo service-ollama
check "it stops the start at boot and not the running service" test "$(sudo_calls | grep systemctl)" == "-- $(p systemctl) disable ollama.service"
check "it says that the service keeps running" out_has "keeps running until the computer restarts"
ollama_world 60
run "apply over an Ollama that has its libraries runs nothing" 0 "" apply service-ollama
check "an Ollama that needs no restart runs no sudo" no_sudo
ollama_world -60
run_tty "apply restarts an Ollama older than its libraries" 0 apply service-ollama
check "the restart is the one root command" test "$(sudo_calls | grep systemctl)" == "-- $(p systemctl) restart ollama.service"
check "a restart leaves no record" test ! -e "$records/service-ollama"
run "undo after a restart alone changes nothing" 0 "" undo service-ollama
check "undo after a restart reports it untouched" out_is "ok system=service-ollama state=untouched"
ollama_world -60; printf '1\n' >"$tmp/gum-answer"
run_tty "a declined restart changes nothing" 1 apply service-ollama
check "a declined restart runs no sudo" no_sudo

tailscale_rows

# bandwhich capture: the real helper probes the resolved binary, requires
# every grant, records before setcap and uses only the isolated stand-ins.
capture_want=cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin+ep
capture_all=cap_dac_read_search,cap_net_admin,cap_net_raw,cap_sys_ptrace=ep
fresh
check "capture without bandwhich reads absent" test "$(step_state bandwhich-capture)" == "absent bandwhich-missing"
run "capture refuses apply without bandwhich" 1 "vgs-system: refused: state=absent reason=bandwhich-missing step=bandwhich-capture" apply bandwhich-capture
capture_fixture
check "capture with no capabilities reads needed" test "$(step_state bandwhich-capture)" == "needed capture-needed"
for caps in \
  cap_dac_read_search,cap_net_admin,cap_net_raw=ep \
  cap_sys_ptrace,cap_net_admin,cap_net_raw=ep \
  cap_sys_ptrace,cap_dac_read_search,cap_net_raw=ep \
  cap_sys_ptrace,cap_dac_read_search,cap_net_admin=ep \
  cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin=p \
  cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin=e \
  '=ep cap_net_admin-p' \
  '=ep cap_net_admin=' \
  'cap_dac_read_search,cap_net_admin,cap_net_raw,cap_sys_ptrace=ep [rootid=1000]'; do
  printf '%s\n' "$caps" >"$tmp/capture-caps"
  check "capture rejects incomplete or namespaced grants [$caps]" test "$(step_state bandwhich-capture)" == "needed capture-needed"
done
printf '%s\n' "$capture_all" >"$tmp/capture-caps"
check "capture with every effective and permitted grant reads ready" test "$(step_state bandwhich-capture)" == "ready granted"
for caps in '=ep' 'all=ep' 'cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin=p+e-i'; do
  printf '%s\n' "$caps" >"$tmp/capture-caps"
  check "capture reads all granted capability text forms [$caps]" test "$(step_state bandwhich-capture)" == "ready granted"
done
run "capture already granted runs nothing" 0 "" apply bandwhich-capture
check "a ready capture apply runs no sudo" no_sudo
printf 'cap_net_raw=ep cap_sys_ptrace,cap_dac_read_search,cap_net_admin=ep\n' >"$tmp/capture-caps"
check "capture reads capabilities in multiple groups" test "$(step_state bandwhich-capture)" == "ready granted"
printf '%s %s\n' "$uid" "$bin/bandwhich" >"$tmp/owners"
check "a bandwhich binary not owned by root reads denied" test "$(step_state bandwhich-capture)" == "denied install-untrusted"
run "capture refuses an untrusted binary" 1 "vgs-system: refused: state=denied reason=install-untrusted step=bandwhich-capture" apply bandwhich-capture
check "an untrusted capture apply runs no sudo" no_sudo
rm -f -- "$tmp/owners"
for mode in 0775 0777; do
  chmod "$mode" "$bin/bandwhich"
  check "a writable bandwhich binary reads denied [$mode]" test "$(step_state bandwhich-capture)" == "denied install-untrusted"
done
chmod 0755 "$bin/bandwhich"; chmod 0775 "$bin"
check "a writable parent of bandwhich reads denied" test "$(step_state bandwhich-capture)" == "denied install-untrusted"
chmod 0755 "$bin"
touch "$tmp/getcap-fail"
check "a failed getcap reads unknown" test "$(step_state bandwhich-capture)" == "unknown getcap-failed"
rm -f -- "$tmp/getcap-fail"
printf 'unrecognized\n' >"$tmp/capture-caps"
check "an unreadable capability report reads unknown" test "$(step_state bandwhich-capture)" == "unknown capabilities-unreadable"
fresh; capture_fixture
tree_snapshot >"$tmp/before-tree"
run "capture with no terminal stops at its question" 2 "*" apply bandwhich-capture
tree_snapshot >"$tmp/after-tree"
check "capture before consent writes nothing" untouched
check "capture before consent runs no sudo" no_sudo
run_tty "capture apply grants the resolved binary" 0 apply bandwhich-capture
check "capture apply shows the capability command before asking" grep -qxF -- "sudo $(p setcap) $(printf '%q' "$capture_want") $bin/bandwhich" < <(shown_commands)
check "capture records before the stand-in grants capabilities" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.bandwhich-capture" \
  "-- $(p mv) -fT -- $records/.bandwhich-capture $records/bandwhich-capture" \
  "-- $(p setcap) $capture_want $bin/bandwhich")"
check "capture reports ready after its command" last_out_is "ok system=bandwhich-capture state=ready"
check "capture records the caller and binary identity" test "$(cat "$records/bandwhich-capture")" == "$(printf 'uid=%s\nbinary=%s\nhash=%s' "$uid" "$bin/bandwhich" "$(sha256sum "$bin/bandwhich" | cut -d ' ' -f1)")"
rm -f -- "$tmp/sudo.log"
run_tty "capture undo removes its grant" 0 undo bandwhich-capture
check "capture undo runs setcap -r then drops the record" test "$(sudo_calls)" == "$(session \
  "-- $(p setcap) -r $bin/bandwhich" \
  "-- $(p rm) -f -- $records/bandwhich-capture")"
check "capture after undo needs its grant" test "$(step_state bandwhich-capture)" == "needed capture-needed"
fresh; capture_fixture; touch "$tmp/setcap-fail"
run_tty "a failed capture grant fails apply" 1 apply bandwhich-capture
check "a failed capture grant leaves its record" test -e "$records/bandwhich-capture"
check "a failed capture grant remains needed" test "$(step_state bandwhich-capture)" == "needed capture-needed"
fresh; capture_fixture
run_tty "capture apply before a package replacement" 0 apply bandwhich-capture
printf '# replacement\n' >>"$bin/bandwhich"; : >"$tmp/capture-caps"; rm -f -- "$tmp/sudo.log"
check "a package replacement drops capture readiness" test "$(step_state bandwhich-capture)" == "needed capture-needed"
run "undo preserves a replacement binary" 1 "vgs-system: refused: record=binary-changed step=bandwhich-capture" undo bandwhich-capture
check "a replacement undo runs no sudo" no_sudo
run_tty "capture applies to the package replacement" 0 apply bandwhich-capture
check "the replacement capture grant reads ready" test "$(step_state bandwhich-capture)" == "ready granted"
capture_nixos_contract() { out_has "\"bandwhich-capture\":{\"state\":\"$1\",\"reason\":\"$2\"}"; }
fresh
run_nixos "capture on NixOS without the package" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
check "NixOS without bandwhich reads absent" capture_nixos_contract absent bandwhich-missing
capture_fixture
run_nixos "capture on NixOS without a wrapper" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
check "NixOS with the package but no configured wrapper needs configuration" capture_nixos_contract nixos capture-needed
run_nixos "capture apply on NixOS prints a wrapper" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply bandwhich-capture
check "the NixOS wrapper grants every capability" out_has "  capabilities = \"$capture_want\";"
check "the NixOS wrapper uses the package binary" out_has '  source = "${pkgs.bandwhich}/bin/bandwhich";'
check "capture on NixOS writes nothing" untouched
check "capture on NixOS runs no sudo" no_sudo
check "capture on NixOS asks nothing" test ! -e "$tmp/gum.log"
capture_wrapper_fixture
# The wrapper's extra cap_setpcap is part of NixOS's actual grant.
capture_wrapper_all="cap_setpcap,${capture_all}"
printf '%s\n' "$capture_wrapper_all" >"$tmp/wrapper-caps"
run_nixos "capture on NixOS with the configured wrapper" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
check "the configured wrapper reads ready" capture_nixos_contract ready granted
check "the probe reads the resolved configured wrapper" test "$(tail -n 1 "$tmp/capture-probes")" == "$capture_wrapper"
run_nixos "the configured NixOS capture apply runs nothing" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply bandwhich-capture
check "the configured NixOS capture apply reads ready" out_is 'ok system=bandwhich-capture state=ready'
check "the configured NixOS capture apply writes nothing" untouched
check "the configured NixOS capture apply runs no sudo" no_sudo
check "the configured NixOS capture apply asks nothing" test ! -e "$tmp/gum.log"
printf '%s\n' "$capture_all" >"$tmp/capture-caps"
for caps in '' cap_setpcap,cap_dac_read_search,cap_net_admin,cap_net_raw=ep \
  cap_setpcap,cap_sys_ptrace,cap_net_admin,cap_net_raw=ep \
  cap_setpcap,cap_sys_ptrace,cap_dac_read_search,cap_net_raw=ep \
  cap_setpcap,cap_sys_ptrace,cap_dac_read_search,cap_net_admin=ep \
  cap_setpcap,cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin=p \
  cap_setpcap,cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin=e \
  "$capture_wrapper_all [rootid=1000]"; do
  printf '%s\n' "$caps" >"$tmp/wrapper-caps"
  run_nixos "capture on NixOS with an incomplete wrapper [$caps]" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
  check "the incomplete wrapper needs configuration despite a granted package binary [$caps]" capture_nixos_contract nixos capture-needed
done
printf '%s\n' "$capture_wrapper_all" >"$tmp/wrapper-caps"
printf '%s %s\n' "$uid" "$capture_wrapper" >"$tmp/owners"
run_nixos "capture on NixOS with another account's wrapper" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
check "the wrapper must belong to root" capture_nixos_contract denied install-untrusted
rm -- "$tmp/owners"
for path in "$capture_wrapper" "${capture_wrapper%/*}"; do
  chmod 0775 "$path"
  run_nixos "capture on NixOS with a writable wrapper path [$path]" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
  check "the wrapper and its parents must be trusted [$path]" capture_nixos_contract denied install-untrusted
  chmod 0755 "$path"
done

fi

# greeter: VGS's own greetd configuration, PAM service and drop-in, the
# theme, theme copy and state directories, then greetd enabled and never
# started, and graphical.target the default.
greeter_view="$vgs/shell/plugins/vgs.greeter/Greeter.qml"
greeter_command="/usr/bin/env VGS_GREETER_ROOT=$vgs VGS_GREETER_VIEW=$greeter_view XDG_CONFIG_HOME=/var/lib/vgshell/greeter/theme XDG_STATE_HOME=/var/lib/vgshell/greeter/state XDG_CACHE_HOME=/var/lib/vgshell/greeter/state/cache /usr/bin/start-hyprland -- --config $vgs/config/system/greeter/hyprland.lua"
want_toml_of() { printf '# Written by vgshell system apply greeter; vgshell system undo greeter removes it.\n[terminal]\nvt = %s\n\n[general]\nservice = "vgs-greeter"\n\n[default_session]\nuser = "%s"\ncommand = "%s"' "$1" "$2" "$greeter_command"; } # VT ACCOUNT
want_toml="$(want_toml_of 1 greeter)"
want_dropin="$(printf '# Written by vgshell system apply greeter; vgshell system undo greeter removes it.\n[Service]\nExecStart=\nExecStart=/usr/bin/python3 -I %s/bin/lib/unattended-restart.py greetd /usr/bin/greetd' "$vgs")"
file_hash() { local s; s="$(sha256sum <"$1")"; printf '%s' "${s%% *}"; }
holds_text() { cmp -s -- "$1" <(printf '%s\n' "$2"); } # FILE TEXT: the file is TEXT and one newline
greeter_never_started() { ! grep -qE -- '--now|systemctl start ' "$tmp/sudo.log" && test ! -e "$tmp/units/greetd.service.active"; }
default_target() { cat -- "$tmp/units/default-target" 2>/dev/null || echo graphical.target; }
fresh
check "a greetd VGS did not set up reads needed" test "$(step_state greeter)" == "needed not-set-up"
run_tty "apply greeter succeeds" 0 apply greeter
check "greeter writes its files, makes its directories, reloads and enables greetd in one sudo session" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.greeter" \
  "-- $(p mv) -fT -- $records/.greeter $records/greeter" \
  "-- $(p tee) -- $root/etc/greetd/.vgshell.toml" \
  "-- $(p mv) -fT -- $root/etc/greetd/.vgshell.toml $greeter_toml" \
  "-- $(p install) -m 0644 -o root -g root -T -- $greeter_src/vgs-greeter.pam $greeter_pam" \
  "-- $(p install) -d -m 0755 -o root -g root -- $dropin_dir" \
  "-- $(p mkdir) -m 0700 -- $root/run/vgs-unattended-restart-consumed" \
  "-- $(p tee) -- $dropin_dir/.vgs.conf" \
  "-- $(p mv) -fT -- $dropin_dir/.vgs.conf $greeter_dropin" \
  "-- $(p install) -d -m 0755 -o root -g root -- $greeter_dir" \
  "-- $(p install) -d -m 0755 -o root -g root -- $greeter_dir/theme" \
  "-- $(p install) -d -m 0755 -o $uid -g $gid -- $greeter_dir/theme/vgshell" \
  "-- $(p install) -d -m 0700 -o 958 -g 958 -- $greeter_dir/state" \
  "-- $(p systemctl) daemon-reload" \
  "-- $(p systemctl) enable greetd.service")"
check "apply shows the greetd configuration it writes before asking" shown_greeter_configuration
check "the greetd configuration names the VGS PAM service, the greeter account and the greeter's command" holds_text "$greeter_toml" "$want_toml"
check "the PAM service is the shipped file byte for byte" cmp -s -- "$greeter_src/vgs-greeter.pam" "$greeter_pam"
check "the drop-in runs the first-start guard before greetd" holds_text "$greeter_dropin" "$want_dropin"
check "a mid-boot install consumes this boot's login" test "$("$stat_bin" -c %a -- "$root/run/vgs-unattended-restart-consumed")" == 700
check "the theme and copy directories are mode 0755 and the state directory 0700" test "$("$stat_bin" -c %a -- "$greeter_dir/theme") $("$stat_bin" -c %a -- "$greeter_dir/theme/vgshell") $("$stat_bin" -c %a -- "$greeter_dir/state")" == "755 755 700"
check "the record names each file's hash, the enable and each directory made" test "$(cat "$records/greeter")" == "$(printf 'uid=%s\nconfig=%s\npam=%s\ndropin=%s\nenabled=1\ndropin-dir=1\ngreeter-dir=1\ntheme-dir=1\ncopy-dir=1\nstate-dir=1' \
  "$uid" "$(file_hash "$greeter_toml")" "$(file_hash "$greeter_pam")" "$(file_hash "$greeter_dropin")")"
check "apply enables greetd and never starts it" greeter_never_started
check "greetd is enabled" test -e "$tmp/units/greetd.service.enabled"
check "a graphical default target stays as it is" test ! -e "$tmp/units/default-target"
check "apply reports the greeter ready" last_out_is "ok system=greeter state=ready"
check "status reads the greeter ready" test "$(step_state greeter)" == "ready granted"
check "the packaged greetd configuration and PAM service are not written" test ! -e "$root/etc/greetd/config.toml" -a ! -e "$root/etc/pam.d/greetd"
rm -f -- "${tmp:?}/sudo.log"
run "apply on a ready greeter runs nothing" 0 "" apply greeter
check "a ready greeter's apply runs no sudo" no_sudo
# The shipped PAM service: the distribution's login stack and the keyring.
check "the shipped PAM service holds the login stack and the keyring" test "$(grep -v '^#' "$repo/config/system/greeter/vgs-greeter.pam" | grep -v '^$')" == "$(printf '%s\n' \
  'auth       include      login' \
  '-auth      optional     pam_gnome_keyring.so' \
  'account    include      login' \
  'password   include      login' \
  'session    include      login' \
  '-session   optional     pam_gnome_keyring.so auto_start')"
# The plugin copies the theme into the directory the step makes.
plugin_theme_dir() { "$node_bin" -e 'const { load } = require(process.argv[1]); process.stdout.write(load(process.argv[2]).THEME_DIR)' "$repo/bin/lib/qml-library.js" "$repo/shell/plugins/vgs.greeter/GreeterLogic.js"; }
check "the plugin's theme directory is the step's" test "$(plugin_theme_dir)" == "/var/lib/vgshell/greeter/theme"

# The disk key can authorize a login through this greeter, so
# greeter undo waits for that step's Off.
rm -f -- "${tmp:?}/sudo.log"
printf '{}\n' >"$records/unattended-restart.json"
run "greeter undo refuses while unattended restart is set up" 1 "vgs-system: refused: dependent=unattended-restart step=greeter" undo greeter
check "the refused greeter undo authorizes no sudo" no_sudo
check "the refused greeter undo keeps the greeter's configuration" test -f "$greeter_toml"
rm -f -- "${records:?}/unattended-restart.json"

# undo removes what VGS wrote and made, disables greetd it enabled, reloads.
rm -f -- "${tmp:?}/sudo.log"
run_tty "undo greeter succeeds" 0 undo greeter
check "undo removes the files, the directories it made, then disables greetd and reloads" test "$(sudo_calls)" == "$(session \
  "-- $(p rm) -f -- $greeter_toml" \
  "-- $(p rm) -f -- $greeter_pam" \
  "-- $(p rm) -f -- $greeter_dropin" \
  "-- $(p rm) -rf -- $greeter_dir/theme/vgshell" \
  "-- $(p rm) -rf -- $greeter_dir/state" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $greeter_dir/theme" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $greeter_dir" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $dropin_dir" \
  "-- $(p systemctl) disable greetd.service" \
  "-- $(p systemctl) daemon-reload" \
  "-- $(p rm) -f -- $records/greeter")"
check "undo leaves no greeter file, directory or record" test ! -e "$greeter_toml" -a ! -e "$greeter_pam" -a ! -e "$dropin_dir" -a ! -e "$greeter_dir" -a ! -e "$records/greeter"
check "undo disabled greetd" test ! -e "$tmp/units/greetd.service.enabled"
check "undo reports the greeter undone" last_out_is "ok system=greeter state=undone"

# greetd reads its configuration when it starts: while it runs, undo keeps
# the PAM service and the directories its next greeter needs, and a later
# boot's undo removes them.
fresh
run_tty "apply before an undo while greetd runs" 0 apply greeter
touch "$tmp/units/greetd.service.active"; rm -f -- "${tmp:?}/sudo.log"
run_tty "undo while greetd runs" 0 undo greeter
check "undo while greetd runs keeps the PAM service and the directories" test "$(sudo_calls)" == "$(session \
  "-- $(p rm) -f -- $greeter_toml" \
  "-- $(p rm) -f -- $greeter_dropin" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $dropin_dir" \
  "-- $(p systemctl) disable greetd.service" \
  "-- $(p systemctl) daemon-reload" \
  "-- $(p tee) -- $records/.greeter" \
  "-- $(p mv) -fT -- $records/.greeter $records/greeter")"
check "the kept record names the PAM service, the directories and the boot" test "$(cat "$records/greeter")" == "$(printf 'uid=%s\npam=%s\ngreeter-dir=1\ntheme-dir=1\ncopy-dir=1\nstate-dir=1\ndeferred=%s' "$uid" "$(file_hash "$greeter_pam")" "$boot_a")"
check "undo while greetd runs says the login screen returns after a restart" test "$(grep -c '^ok system=greeter state=deferred$' "$tmp/out") $(grep -c '^The VGS login screen stays until you restart the computer' "$tmp/out")" == "1 1"
check "a deferred greeter reads needed" test "$(step_state greeter)" == "needed not-set-up"
rm -f -- "${tmp:?}/sudo.log"
run "undo again in the same boot keeps them and runs nothing" 0 "" undo greeter
check "the second undo in the same boot reports the deferral" test "$(head -n 1 "$tmp/out")" == "ok system=greeter state=deferred"
check "the second undo in the same boot runs no sudo" no_sudo
printf '%s\n' "$boot_b" >"$root/proc/sys/kernel/random/boot_id"
run_tty "undo after a restart" 0 undo greeter
check "undo after a restart removes what was kept" test "$(sudo_calls)" == "$(session \
  "-- $(p rm) -f -- $greeter_pam" \
  "-- $(p rm) -rf -- $greeter_dir/theme/vgshell" \
  "-- $(p rm) -rf -- $greeter_dir/state" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $greeter_dir/theme" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $greeter_dir" \
  "-- $(p rm) -f -- $records/greeter")"
check "undo after a restart reports the greeter undone" last_out_is "ok system=greeter state=undone"

# A greetd setup VGS did not make, the distribution's or another: never ready,
# kept enabled, and in force again after undo.
fresh; touch "$tmp/units/greetd.service.enabled"
printf 'other config\n' >"$root/etc/greetd/config.toml"; printf 'other pam\n' >"$root/etc/pam.d/greetd"
check "a greetd another setup enabled reads needed, never ready" test "$(step_state greeter)" == "needed not-set-up"
run_tty "apply over another greetd setup" 0 apply greeter
check "apply over an enabled greetd records no enable" test "$(grep -c '^enabled=' "$records/greeter")" == 0
check "apply over an enabled greetd runs no enable" test "$(grep -c 'enable greetd.service' "$tmp/sudo.log")" == 0
rm -f -- "${tmp:?}/sudo.log"
run_tty "undo over another greetd setup" 0 undo greeter
check "undo never disables a greetd VGS did not enable" test "$(grep -c 'disable greetd.service' "$tmp/sudo.log")" == 0
check "the greetd VGS did not enable stays enabled" test -e "$tmp/units/greetd.service.enabled"
check "the other setup's configuration and PAM service keep their bytes" test "$(cat "$root/etc/greetd/config.toml") $(cat "$root/etc/pam.d/greetd")" == "other config other pam"
check "the drop-in is gone, so greetd reads the other setup again" test ! -e "$greeter_dropin"

# greetd disabled after setup reads needed, and apply enables it alone.
fresh
run_tty "apply before greetd is disabled" 0 apply greeter
rm -f -- "${tmp:?}/units/greetd.service.enabled" "${tmp:?}/sudo.log"
check "greetd disabled after setup reads needed" test "$(step_state greeter)" == "needed greetd-disabled"
run_tty "apply over a disabled greetd" 0 apply greeter
check "apply over a disabled greetd rewrites its record and enables greetd alone" test "$(sudo_calls)" == "$(session \
  "-- $(p tee) -- $records/.greeter" \
  "-- $(p mv) -fT -- $records/.greeter $records/greeter" \
  "-- $(p systemctl) enable greetd.service")"

# The greeter starts only under graphical.target: apply makes it the
# default, and undo restores the default it replaced while it is still
# graphical.target.
fresh; printf 'multi-user.target\n' >"$tmp/units/default-target"
run_tty "apply over a multi-user default" 0 apply greeter
check "apply makes graphical.target the default last" test "$(tail -n 2 "$tmp/sudo.log" | head -n 1)" == "-- $(p systemctl) set-default graphical.target"
check "the record names the default it replaced" grep -qx 'target=multi-user.target' "$records/greeter"
check "the default is graphical.target" test "$(default_target)" == graphical.target
printf 'multi-user.target\n' >"$tmp/units/default-target"
check "another default after setup reads needed" test "$(step_state greeter)" == "needed not-graphical-target"
printf 'graphical.target\n' >"$tmp/units/default-target"; rm -f -- "${tmp:?}/sudo.log"
run_tty "undo restores the default" 0 undo greeter
check "undo restores the default it replaced" grep -qxF -- "-- $(p systemctl) set-default multi-user.target" "$tmp/sudo.log"
check "the default is multi-user.target again" test "$(default_target)" == multi-user.target
fresh; printf 'multi-user.target\n' >"$tmp/units/default-target"
run_tty "apply before another default is chosen" 0 apply greeter
printf 'rescue.target\n' >"$tmp/units/default-target"; rm -f -- "${tmp:?}/sudo.log"
run_tty "undo after another default was chosen" 0 undo greeter
check "undo keeps a default chosen after apply" test "$(grep -c 'set-default' "$tmp/sudo.log") $(default_target)" == "0 rescue.target"

# The greeter account and the VT follow the distribution's greetd package.
fresh; printf '_greetd\n' >"$tmp/greeter-name"
check "Debian's _greetd account is the greeter account" test "$(step_state greeter)" == "needed not-set-up"
run_tty "apply with the _greetd account" 0 apply greeter
check "the greetd configuration runs the greeter as _greetd" holds_text "$greeter_toml" "$(want_toml_of 1 _greetd)"
fresh; printf '[terminal]\nvt = 7 # the packaged VT\n\n[default_session]\nvt = 3\n' >"$root/etc/greetd/config.toml"
run_tty "apply with the packaged VT 7" 0 apply greeter
check "the greetd configuration takes the packaged VT" holds_text "$greeter_toml" "$(want_toml_of 7 greeter)"
check "the packaged configuration keeps its bytes" test "$(cat "$root/etc/greetd/config.toml")" == "$(printf '[terminal]\nvt = 7 # the packaged VT\n\n[default_session]\nvt = 3')"
fresh; printf '[terminal]\nvt = "next"\n' >"$root/etc/greetd/config.toml"
run_tty "apply with a VT that is no number" 0 apply greeter
check "a VT that is no number reads 1" holds_text "$greeter_toml" "$want_toml"

# A directory VGS did not make stays.
fresh; mkdir -p "$greeter_dir/theme"; chmod 0755 "$greeter_dir" "$greeter_dir/theme"
run_tty "apply over a theme directory already there" 0 apply greeter
check "the record claims only the directories apply made" test "$(grep -- '-dir=' "$records/greeter")" == "$(printf 'dropin-dir=1\ncopy-dir=1\nstate-dir=1')"
rm -f -- "${tmp:?}/sudo.log"
run_tty "undo over a theme directory VGS did not make" 0 undo greeter
check "undo keeps a directory VGS did not make" test -d "$greeter_dir/theme" -a ! -e "$greeter_dir/theme/vgshell"

# VGS's own file from an older release is rewritten, and nothing else.
fresh
run_tty "apply before a newer release" 0 apply greeter
printf '# a newer release\n' >>"$greeter_src/vgs-greeter.pam"
check "a VGS file an older release wrote reads needed" test "$(step_state greeter)" == "needed not-set-up"
rm -f -- "${tmp:?}/sudo.log"
run_tty "apply rewrites VGS's own file" 0 apply greeter
check "apply rewrites only the changed file" test "$(sudo_calls)" == "$(session \
  "-- $(p tee) -- $records/.greeter" \
  "-- $(p mv) -fT -- $records/.greeter $records/greeter" \
  "-- $(p install) -m 0644 -o root -g root -T -- $greeter_src/vgs-greeter.pam $greeter_pam")"
check "a second apply keeps that VGS enabled greetd" grep -qx 'enabled=1' "$records/greeter"
cp -- "$repo/config/system/greeter/vgs-greeter.pam" "$greeter_src/vgs-greeter.pam"; chmod go-w "$greeter_src/vgs-greeter.pam"
# A file edited after VGS wrote it is foreign to undo, and the record stays.
fresh
run_tty "apply before an edit of the PAM service" 0 apply greeter
printf '# edited\n' >>"$greeter_pam"
run "undo refuses an edited PAM service" 1 "vgs-system: refused: destination=foreign path=$greeter_pam" undo greeter
check "the edited PAM service stays" grep -qxF '# edited' "$greeter_pam"
check "the record stays for the edited PAM service" test -e "$records/greeter"

# Files VGS did not write are refused before the question.
fresh; printf 'someone else\n' >"$greeter_toml"
run "apply refuses a greetd configuration VGS did not write" 1 "vgs-system: refused: destination=foreign path=$greeter_toml" apply greeter
check "the foreign greetd configuration keeps its bytes" test "$(cat "$greeter_toml")" == "someone else"
check "a foreign greetd configuration asks nothing and runs no sudo" test ! -e "$tmp/gum.log" -a ! -e "$tmp/sudo.log"
fresh; ln -s /dev/null "$greeter_pam"
run "apply refuses a symbolic link at the PAM service" 1 "vgs-system: refused: destination=symlink path=$greeter_pam" apply greeter
check "a symlinked PAM service runs no sudo" no_sudo
fresh; mkdir -p "$greeter_dir"; chmod 0755 "$greeter_dir"; ln -s /tmp "$greeter_dir/state"
run "apply refuses a symbolic link at the state directory" 1 "vgs-system: refused: destination=symlink path=$greeter_dir/state" apply greeter
fresh; mkdir -p "$greeter_dir/theme"; chmod 0755 "$greeter_dir"; chmod 0777 "$greeter_dir/theme"
run "apply refuses a theme directory others can write" 1 "vgs-system: refused: untrusted=$greeter_dir/theme" apply greeter

# Another display manager is never fought.
fresh; printf 'sddm.service\n' >"$tmp/units/display-manager"
check "another display manager reads denied" test "$(step_state greeter)" == "denied other-display-manager"
run "apply refuses while another display manager is enabled" 1 "vgs-system: refused: state=denied reason=other-display-manager step=greeter fix=disable-sddm.service" apply greeter
check "the refusal names the display manager VGS leaves alone" grep -qF "sddm.service is the enabled display manager, and VGS never disables it." "$tmp/err"
check "the other display manager's refusal runs no sudo" no_sudo
check "the other display manager is never disabled" test "$(grep -c '^disable' "$tmp/systemctl.log")" == 0

# What the greeter needs to start, and the install tree it runs.
fresh; touch "$tmp/units/greetd.service.missing"
check "no greetd unit reads absent" test "$(step_state greeter)" == "absent greetd-missing"
fresh; touch "$tmp/no-greeter"
check "no greeter account reads absent" test "$(step_state greeter)" == "absent greeter-user-missing"
fresh; touch "$tmp/getent-fail"
check "an account lookup that fails reads unknown" test "$(step_state greeter)" == "unknown getent-failed"
fresh; printf '%s %s\n' "$uid" "$vgs" >"$tmp/owners"
check "an install tree its owner can write reads denied" test "$(step_state greeter)" == "denied install-untrusted"
run "apply refuses an install tree its owner can write" 1 "vgs-system: refused: state=denied reason=install-untrusted step=greeter" apply greeter
check "the refused install tree runs no sudo" no_sudo
fresh; printf '%s %s\n' "$uid" "$vgs/config/system/greeter/hyprland.lua" >"$tmp/owners"
check "a greeter compositor configuration its owner can write reads denied" test "$(step_state greeter)" == "denied install-untrusted"
fresh; chmod 0775 "$vgs/shell"
check "a shell directory its group can write reads denied" test "$(step_state greeter)" == "denied install-untrusted"
chmod 0755 "$vgs/shell"
# An install path with a space never reaches the greeter's command line.
spaced="$tmp/v gs"
spaced_state() { rm -rf -- "${spaced:?}"; cp -R -- "$vgs" "$spaced"; "${row_env[@]}" "$spaced/bin/vgshell-system" status --json </dev/null 2>/dev/null | python3 -c 'import json,sys; s=json.load(sys.stdin)["steps"]["greeter"]; print(s["state"] + " " + s["reason"])'; }
fresh
check "an install path with a space reads denied" test "$(spaced_state)" == "denied install-path-unsupported"
fresh; mkdir -p "$greeter_dir/theme/vgshell"; printf '1234 %s\n' "$greeter_dir/theme/vgshell" >"$tmp/owners"
check "a theme copy directory another account owns reads denied" test "$(step_state greeter)" == "denied other-account"
for dependency in "$vgs/bin/lib/unattended-restart.py" "$vgs/bin/vgshell-greeter-layout" "$vgs/bin/lib/greeter-layout.js" "$vgs/bin/lib/qml-library.js" "$vgs/bin/lib/judge-files.js" "$vgs/shell/Core/MonitorLogic.js" "$vgs/bin/lib" "$vgs/config/system"; do
  fresh
  chmod 0775 "$dependency"
  check "the greeter refuses a writable display-code dependency [$dependency]" test "$(step_state greeter)" == "denied install-untrusted"
  chmod go-w "$dependency"
done
fresh; mkdir -p "$greeter_dir/theme/vgshell"; chmod 0777 "$greeter_dir/theme/vgshell"
check "a shared-write data directory reads denied" test "$(step_state greeter)" == "denied other-account"

if [[ ${1-} == --greeter ]]; then rows_done "$suite"; exit; fi

# vpn-kill-switch: the kill switch's root script and six units, the user's
# VPN state directory and root's profile cache. What the rule does is
# scripts/test-vpn-kill-switch.sh's; here nft only records.
ks_src="$vgs/config/system/kill-switch"
ks_script="$root/usr/local/bin/vgs-kill-switch"
ks_units="$root/etc/systemd/system"
vpn_dir="$root/var/lib/vgshell/vpn"
ks_cache="$root/var/lib/vgshell/kill-switch"
ks_names=(vgs-kill-switch.service vgs-kill-switch.path vgs-kill-switch-status.socket vgs-kill-switch-status@.service vgs-kill-switch-recover.timer vgs-kill-switch-recover.service)
ks_installed() { # every file holds the shipped bytes and mode
  local name
  cmp -s -- "$ks_src/vgs-kill-switch" "$ks_script" && test "$("$stat_bin" -c %a -- "$ks_script")" == 755 || return 1
  for name in "${ks_names[@]}"; do
    cmp -s -- "$ks_src/$name" "$ks_units/$name" && test "$("$stat_bin" -c %a -- "$ks_units/$name")" == 644 || return 1
  done
}
ks_record() { # LINE...: the record apply writes for the shipped files, then each LINE
  printf 'uid=%s\nscript=%s\nsync-unit=%s\npath-unit=%s\nsocket-unit=%s\nstatus-unit=%s\nrecover-timer=%s\nrecover-unit=%s' "$uid" "$(file_hash "$ks_src/vgs-kill-switch")" \
    "$(file_hash "$ks_src/vgs-kill-switch.service")" "$(file_hash "$ks_src/vgs-kill-switch.path")" \
    "$(file_hash "$ks_src/vgs-kill-switch-status.socket")" "$(file_hash "$ks_src/vgs-kill-switch-status@.service")" \
    "$(file_hash "$ks_src/vgs-kill-switch-recover.timer")" "$(file_hash "$ks_src/vgs-kill-switch-recover.service")"
  (($# == 0)) || printf '\n%s' "$@"
}
ks_enable_calls=("-- $(p systemctl) enable --now vgs-kill-switch.path" "-- $(p systemctl) enable --now vgs-kill-switch-status.socket" "-- $(p systemctl) enable --now vgs-kill-switch.service")
fresh
run_tty "recovery takes no page arguments" 2 vpn-kill-switch-off extra
check "an extra argument prevents the question" test ! -e "$tmp/gum.log"
tty_env=(VGS_TUI_UNATTENDED=1)
printf '1\n' >"$tmp/gum-answer"
run_tty "recovery requires consent even in unattended mode" 13 vpn-kill-switch-off
check "a declined recovery runs no sudo" no_sudo
tty_env=()
printf '0\n' >"$tmp/gum-answer"
printf '%s %s\n' "$uid" "$ks_src" >"$tmp/owners"
run_tty "recovery refuses an untrusted ancestor" 11 vpn-kill-switch-off
check "an untrusted helper runs no sudo" no_sudo
rm -- "$tmp/owners"
while IFS='|' read -r label code reply expected; do
  rm -f -- "$tmp/sudo.log"
  printf '%s\n' "$code" >"$tmp/release-status"
  printf '%b' "$reply" >"$tmp/release-reply"
  run_tty "recovery without setup reports $label" "$expected" vpn-kill-switch-off
  check "recovery for $label asks for exactly the fixed command" test "$(sudo_calls)" == "-k -- $ks_src/vgs-kill-switch release"
  if [[ $label == missing-python ]]; then
    check "recovery reports the missing interpreter" grep -qxF 'vgs-system: refused: command=missing name=python3' "$tmp/out"
  elif [[ $label == other-account ]]; then
    check "recovery reports a different account" grep -qxF 'vgs-system: refused: reason=other-account' "$tmp/out"
  fi
done <<'CASES'
off|0|started\nverified\n|0
still-on|10|started\n|10
unknown|11|started\n|11
unsaved|12|started\n|12
cancelled|1||13
password-interrupted|130||13
command-missing|127||13
empty-success|0||13
interrupted|1|started\n|11
interrupted-after-start|130|started\n|11
missing-python|11|started\npython3-missing\n|11
other-account|14|started\nother-account\n|14
unknown-caller|15|started\ncaller-unknown\n|15
unverified|0|started\n|11
CASES
rm -- "$tmp/release-status" "$tmp/release-reply"
fresh
check "a kill switch with no setup artifacts still offers setup" test "$(step_state vpn-kill-switch)" == "needed never-set-up"
# Each installation artifact alone rules out confirmed absence, even when
# the executable is missing. A broken link is evidence of an incomplete setup.
mkdir -p "$records"
for artifact in "$ks_script" "${ks_names[@]/#/$ks_units/}" "$records/vpn-kill-switch" "$records/.vpn-kill-switch"; do
  ln -s "$tmp/missing" "$artifact"
  check "a dangling link at ${artifact##*/} rules out absence" test "$(step_state vpn-kill-switch)" == "needed not-set-up"
  rm -- "$artifact"
done
for directory in "$vpn_dir" "$ks_cache"; do
  mkdir "$directory"
  check "a lone ${directory##*/} directory rules out absence" test "$(step_state vpn-kill-switch)" == "needed not-set-up"
  rmdir "$directory"
done
chmod 000 "$ks_units"
check "an unreadable unit directory leaves setup unknown" test "$(step_state vpn-kill-switch)" == "unknown setup-unreadable"
chmod 0755 "$ks_units"
mv -- "$bin/python3" "$tmp/away"
check "a missing inventory reader leaves setup unknown" test "$(step_state vpn-kill-switch)" == "unknown setup-unreadable"
mv -- "$tmp/away" "$bin/python3"
check "inventory never asks for root" no_sudo
fresh
run_tty "apply vpn-kill-switch succeeds" 0 apply vpn-kill-switch
check "the kill switch installs its files, makes its directories, reloads and enables its units in one sudo session" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.vpn-kill-switch" \
  "-- $(p mv) -fT -- $records/.vpn-kill-switch $records/vpn-kill-switch" \
  "-- $(p install) -m 0755 -o root -g root -T -- $ks_src/vgs-kill-switch $ks_script" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch.service $ks_units/vgs-kill-switch.service" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch.path $ks_units/vgs-kill-switch.path" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch-status.socket $ks_units/vgs-kill-switch-status.socket" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch-status@.service $ks_units/vgs-kill-switch-status@.service" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch-recover.timer $ks_units/vgs-kill-switch-recover.timer" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch-recover.service $ks_units/vgs-kill-switch-recover.service" \
  "-- $(p install) -d -m 0755 -o $uid -g $gid -- $vpn_dir" \
  "-- $(p install) -d -m 0700 -o root -g root -- $ks_cache" \
  "-- $(p systemctl) daemon-reload" \
  "${ks_enable_calls[@]}")"
check "the script and the units hold the shipped bytes, modes 0755 and 0644" ks_installed
check "the state directory is the caller's, 0755, and the cache directory 0700" test "$("$stat_bin" -c '%u %a' -- "$vpn_dir") $("$stat_bin" -c %a -- "$ks_cache")" == "$uid 755 700"
check "the record names each file's hash and each directory made" test "$(cat "$records/vpn-kill-switch")" == "$(ks_record state-dir=1 cache-dir=1)"
check "apply reports the kill switch ready" last_out_is "ok system=vpn-kill-switch state=ready"
check "status reads the kill switch ready" test "$(step_state vpn-kill-switch)" == "ready granted"
rm -f -- "${tmp:?}/sudo.log"
run "apply on a ready kill switch runs nothing" 0 "" apply vpn-kill-switch
check "a ready kill switch's apply runs no sudo" no_sudo

# Units disabled after setup are enabled again, and nothing is reinstalled.
rm -f -- "$tmp/units/vgs-kill-switch-status.socket.enabled" "$tmp/sudo.log"
check "a disabled status socket reads needed" test "$(step_state vpn-kill-switch)" == "needed units-disabled"
run_tty "apply over a disabled socket" 0 apply vpn-kill-switch
check "apply over a disabled socket only enables the units" test "$(sudo_calls)" == "$(session \
  "-- $(p tee) -- $records/.vpn-kill-switch" \
  "-- $(p mv) -fT -- $records/.vpn-kill-switch $records/vpn-kill-switch" \
  "${ks_enable_calls[@]}")"
check "the directories VGS made stay on record" test "$(cat "$records/vpn-kill-switch")" == "$(ks_record state-dir=1 cache-dir=1)"

# A new VGS ships a new script: apply replaces VGS's own copy alone.
cp -- "$ks_src/vgs-kill-switch" "$tmp/ks-shipped"
printf '# a later release\n' >>"$ks_src/vgs-kill-switch"
rm -f -- "$tmp/sudo.log"
check "a script older than the shipped one reads needed" test "$(step_state vpn-kill-switch)" == "needed not-set-up"
run_tty "apply over the older script" 0 apply vpn-kill-switch
check "apply over the older script installs the script alone" test "$(sudo_calls)" == "$(session \
  "-- $(p tee) -- $records/.vpn-kill-switch" \
  "-- $(p mv) -fT -- $records/.vpn-kill-switch $records/vpn-kill-switch" \
  "-- $(p install) -m 0755 -o root -g root -T -- $ks_src/vgs-kill-switch $ks_script" \
  "${ks_enable_calls[@]}")"
check "the newer script is in place" ks_installed
cp -- "$tmp/ks-shipped" "$ks_src/vgs-kill-switch"
run_tty "apply the shipped script again" 0 apply vpn-kill-switch

# A new VGS ships a new path unit: enable --now leaves a running unit on its
# old settings, so apply restarts the enabled unit it rewrote.
cp -- "$ks_src/vgs-kill-switch.path" "$tmp/ks-path-shipped"
printf '# a later release\n' >>"$ks_src/vgs-kill-switch.path"
rm -f -- "$tmp/sudo.log"
run_tty "apply over the older path unit" 0 apply vpn-kill-switch
check "apply over an enabled older path unit reloads and restarts it" test "$(sudo_calls)" == "$(session \
  "-- $(p tee) -- $records/.vpn-kill-switch" \
  "-- $(p mv) -fT -- $records/.vpn-kill-switch $records/vpn-kill-switch" \
  "-- $(p install) -m 0644 -o root -g root -T -- $ks_src/vgs-kill-switch.path $ks_units/vgs-kill-switch.path" \
  "-- $(p systemctl) daemon-reload" \
  "-- $(p systemctl) restart vgs-kill-switch.path" \
  "${ks_enable_calls[@]}")"
cp -- "$tmp/ks-path-shipped" "$ks_src/vgs-kill-switch.path"
run_tty "apply the shipped path unit again" 0 apply vpn-kill-switch

# A path unit its trigger limit failed watches nothing until it restarts.
touch "$tmp/units/vgs-kill-switch.path.failed"
rm -f -- "$tmp/sudo.log"
check "a failed path unit reads needed" test "$(step_state vpn-kill-switch)" == "needed units-failed"
run_tty "apply over a failed path unit" 0 apply vpn-kill-switch
check "apply over a failed path unit resets and restarts it" test "$(sudo_calls)" == "$(session \
  "-- $(p tee) -- $records/.vpn-kill-switch" \
  "-- $(p mv) -fT -- $records/.vpn-kill-switch $records/vpn-kill-switch" \
  "-- $(p systemctl) reset-failed vgs-kill-switch.path" \
  "-- $(p systemctl) restart vgs-kill-switch.path" \
  "${ks_enable_calls[@]}")"

# A path unit its trigger limit failed watches again with no apply. What
# systemd does is read from the installed units: entering failed starts
# each OnFailure= unit (systemd v262 src/core/unit.c, unit_notify); a timer
# starts its Unit=, by default the service of its own name, OnActiveSec=
# after its own start and up to AccuracySec=, 1min by default, later; an
# elapsed timer ignores the next start unless RemainAfterElapse=no
# (systemd.timer(5)); and a oneshot runs each ExecStart= in order.
# ks_systemctl stands in for the service's systemctl: a start of a failed
# path unit puts it back to watching (src/core/path.c, path_start). ks_trip
# sets ks_window to the earliest and latest second of the restart.
ks_value() { sed -n "s/^$2=//p" -- "$ks_units/$1"; } # UNIT KEY: each value of KEY in the installed UNIT
ks_seconds() { [[ $1 =~ ^([0123456789]+)s?$ ]] && printf '%s' "${BASH_REMATCH[1]}"; } # SPAN: plain seconds, as the shipped timer writes them
ks_systemctl() { # start UNIT
  printf '%s\n' "$*" >>"$tmp/ks-recover.log"
  [[ $# == 2 && $1 == start ]] || return 64
  rm -f -- "$tmp/units/$2.failed"
  touch "$tmp/units/$2.active"
}
ks_trip() {
  local timer service line delay accuracy
  ks_window=""
  rm -f -- "$tmp/units/vgs-kill-switch.path.active"
  touch "$tmp/units/vgs-kill-switch.path.failed"
  for timer in $(ks_value vgs-kill-switch.path OnFailure); do
    [[ $timer == *.timer && -f $ks_units/$timer ]] || return 1
    [[ ! -e $tmp/units/$timer.elapsed ]] || continue
    delay="$(ks_seconds "$(ks_value "$timer" OnActiveSec)")" || return 1
    accuracy="$(ks_value "$timer" AccuracySec)" || return 1
    if [[ -z $accuracy ]]; then accuracy=60; else accuracy="$(ks_seconds "$accuracy")" || return 1; fi
    service="$(ks_value "$timer" Unit)" || return 1
    service="${service:-${timer%.timer}.service}"
    ks_window="$delay $((delay + accuracy))"
    [[ $(ks_value "$timer" RemainAfterElapse) == no ]] || touch "$tmp/units/$timer.elapsed"
    [[ -f $ks_units/$service && $(ks_value "$service" Type) == oneshot ]] || return 1
    while IFS= read -r line; do
      [[ $line == "/usr/bin/systemctl "* ]] || return 1
      # shellcheck disable=SC2086 # the unit's own words, as systemd splits them
      ks_systemctl ${line#/usr/bin/systemctl } || return 1
    done < <(ks_value "$service" ExecStart)
  done
}
ks_recovers() { ks_trip && test -e "$tmp/units/vgs-kill-switch.path.active" -a ! -e "$tmp/units/vgs-kill-switch.path.failed"; }
# A burst lasts at most the path unit's 10 s trigger window, so a restart
# 50 to 70 s after the failure starts the next burst about a minute later.
ks_minute() { [[ $ks_window =~ ^([0123456789]+)\ ([0123456789]+)$ ]] && ((BASH_REMATCH[1] >= 50 && BASH_REMATCH[2] <= 70)); }
rm -f -- "$tmp/sudo.log" "$tmp/ks-recover.log"
check "a path unit its trigger limit failed watches again through the shipped units" ks_recovers
check "the recovery starts the path unit and nothing else" test "$(cat "$tmp/ks-recover.log")" == "start vgs-kill-switch.path"
check "the recovery restarts it about a minute after the failure" ks_minute
check "the recovered kill switch reads ready with no apply" test "$(step_state vpn-kill-switch)" == "ready granted"
check "a second failure recovers too" ks_recovers
check "the recovery runs no sudo" no_sudo
# Controls: an installed unit missing one rule, then the shipped units again.
ks_shipped() { # the shipped units installed, the timer never elapsed
  local name
  for name in "${ks_names[@]}"; do cp -- "$ks_src/$name" "$ks_units/$name"; done
  rm -f -- "${tmp:?}/units/vgs-kill-switch-recover.timer.elapsed"
}
ks_mutant() { # NAME UNIT NEEDLE REPLACEMENT
  ks_shipped
  check "the $1 control's text occurs once" test "$(python3 -c 'import sys; print(open(sys.argv[1]).read().count(sys.argv[2]))' "$ks_src/$2" "$3")" == 1
  python3 -c 'import sys; p, o, a, b = sys.argv[1:]; s = open(p).read(); open(o, "w").write(s.replace(a, b))' "$ks_src/$2" "$ks_units/$2" "$3" "$4"
}
ks_mutant no-on-failure vgs-kill-switch.path $'OnFailure=vgs-kill-switch-recover.timer\n' ''
check "the no-on-failure control leaves the path unit failed" test "$(ks_recovers && echo green || echo red)" == red
ks_mutant elapsed-timer vgs-kill-switch-recover.timer $'RemainAfterElapse=no\n' ''
ks_recovers || true
check "the elapsed-timer control leaves a second failure failed" test "$(ks_recovers && echo green || echo red)" == red
ks_mutant default-accuracy vgs-kill-switch-recover.timer $'AccuracySec=1s\n' ''
ks_trip || true
check "the default-accuracy control restarts it up to two minutes later" test "$(ks_minute && echo green || echo red)" == red
ks_shipped
check "the shipped units are back in place" ks_installed

# undo stops the units first, deletes the rule, then removes what VGS made.
rm -f -- "$tmp/sudo.log" "$tmp/nft.log"
run_tty "undo vpn-kill-switch succeeds" 0 undo vpn-kill-switch
check "undo stops the recovery, disables the units, deletes the table, removes the files and directories, then the record" test "$(sudo_calls)" == "$(session \
  "-- $(p systemctl) stop vgs-kill-switch-recover.timer" \
  "-- $(p systemctl) stop vgs-kill-switch-recover.service" \
  "-- $(p systemctl) disable --now vgs-kill-switch.path" \
  "-- $(p systemctl) disable --now vgs-kill-switch-status.socket" \
  "-- $(p systemctl) disable --now vgs-kill-switch.service" \
  "-- $(p nft) -f -" \
  "-- $(p rm) -f -- $ks_script" \
  "-- $(p rm) -f -- $ks_units/vgs-kill-switch.service" \
  "-- $(p rm) -f -- $ks_units/vgs-kill-switch.path" \
  "-- $(p rm) -f -- $ks_units/vgs-kill-switch-status.socket" \
  "-- $(p rm) -f -- $ks_units/vgs-kill-switch-status@.service" \
  "-- $(p rm) -f -- $ks_units/vgs-kill-switch-recover.timer" \
  "-- $(p rm) -f -- $ks_units/vgs-kill-switch-recover.service" \
  "-- $(p systemctl) daemon-reload" \
  "-- $(p rm) -rf -- $ks_cache" \
  "-- $(p rm) -rf -- $vpn_dir" \
  "-- $(p rm) -f -- $records/vpn-kill-switch")"
check "undo hands nft the delete that holds whether or not the rule is armed" test "$(cat "$tmp/nft.log")" == "$(printf -- '-f -\ntable inet vgshell_kill_switch {}\ndelete table inet vgshell_kill_switch\ntable netdev vgshell_kill_switch {}\ndelete table netdev vgshell_kill_switch')"
# The transaction undo handed nft, replayed by the real nft in a network
# namespace of its own that holds both tables armed, leaves neither: a
# netdev table left behind would drop the host's traffic after undo.
undo_clears_tables() {
  local real_nft out
  real_nft="$(PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin command -v nft)" || { echo "        nft: not installed"; return 1; }
  tail -n +2 "$tmp/nft.log" >"$tmp/undo.nft" || return 1
  out="$("$unshare_bin" -r -n "$sh_bin" -c '"$1" -f - <<EOF || exit 2
table inet vgshell_kill_switch {
  chain output { type filter hook output priority filter; policy accept; }
}
table netdev vgshell_kill_switch {
  chain egress { type filter hook egress devices = { "*" } priority filter; policy accept; }
}
EOF
"$1" -f "$2" || exit 3
"$1" list tables' sh "$real_nft" "$tmp/undo.nft" 2>&1)" || { printf '        replay: exit=%s out=[%s]\n' "$?" "$out"; return 1; }
  [[ $out != *vgshell_kill_switch* ]] && return
  printf '        tables left: [%s]\n' "$out"
  return 1
}
check "undo's transaction leaves no table of an armed kill switch" undo_clears_tables
check "undo leaves no kill switch file, directory or record" test ! -e "$ks_script" -a ! -e "$ks_units/vgs-kill-switch.path" -a ! -e "$vpn_dir" -a ! -e "$ks_cache" -a ! -e "$records/vpn-kill-switch"
check "undo reports the kill switch undone" last_out_is "ok system=vpn-kill-switch state=undone"
run "undo with no record runs nothing" 0 "" undo vpn-kill-switch
check "undo with no record reports untouched" out_is "ok system=vpn-kill-switch state=untouched"

# A state directory that was there before stays through undo.
fresh; mkdir -p "$vpn_dir"; chmod 0755 "$root/var/lib/vgshell" "$vpn_dir"
run_tty "apply over an existing state directory" 0 apply vpn-kill-switch
check "an existing state directory is not recorded as made" test "$(cat "$records/vpn-kill-switch")" == "$(ks_record cache-dir=1)"
run_tty "undo over an existing state directory" 0 undo vpn-kill-switch
check "undo keeps a state directory VGS did not make" test -d "$vpn_dir"

# Files and directories VGS did not write are refused before the question.
fresh; printf 'someone else\n' >"$ks_units/vgs-kill-switch.path"
run "apply refuses a unit VGS did not write" 1 "vgs-system: refused: destination=foreign path=$ks_units/vgs-kill-switch.path" apply vpn-kill-switch
check "the foreign unit keeps its bytes" test "$(cat "$ks_units/vgs-kill-switch.path")" == "someone else"
check "a foreign unit asks nothing and runs no sudo" test ! -e "$tmp/gum.log" -a ! -e "$tmp/sudo.log"
fresh; ln -s /dev/null "$ks_script"
run "apply refuses a symbolic link at the script" 1 "vgs-system: refused: destination=symlink path=$ks_script" apply vpn-kill-switch
check "a symlinked script runs no sudo" no_sudo
fresh; mkdir -p "$root/var/lib/vgshell"; chmod 0755 "$root/var/lib/vgshell"; ln -s /tmp "$vpn_dir"
run "apply refuses a symbolic link at the state directory" 1 "vgs-system: refused: destination=symlink path=$vpn_dir" apply vpn-kill-switch
fresh; run_tty "apply before an edit of the unit" 0 apply vpn-kill-switch
printf '# edited\n' >>"$ks_units/vgs-kill-switch.service"
run "undo refuses an edited unit" 1 "vgs-system: refused: destination=foreign path=$ks_units/vgs-kill-switch.service" undo vpn-kill-switch
check "the record stays for the edited unit" test -e "$records/vpn-kill-switch"

# Without nft the table would outlive undo, which would remove the clear.
fresh; run_tty "apply before nft is removed" 0 apply vpn-kill-switch
mv -- "$bin/nft" "$tmp/away"
rm -f -- "$tmp/sudo.log"
run "undo refuses without nft" 1 "vgs-system: refused: command=missing name=nft" undo vpn-kill-switch
mv -- "$tmp/away" "$bin/nft"
check "undo without nft runs no sudo and keeps the record" test ! -e "$tmp/sudo.log" -a -e "$records/vpn-kill-switch"

# The probe's other readings.
fresh; mkdir -p "$vpn_dir"; printf '1234 %s\n' "$vpn_dir" >"$tmp/owners"
check "a state directory another account owns reads denied" test "$(step_state vpn-kill-switch)" == "denied other-account"
run "apply refuses another account's state directory" 1 "vgs-system: refused: state=denied reason=other-account step=vpn-kill-switch" apply vpn-kill-switch
for tool in nft:nft-missing systemctl:systemd-missing; do
  fresh; mv -- "$bin/${tool%%:*}" "$tmp/away"
  check "no ${tool%%:*} and no artifacts reads denied with confirmed absence" test "$(step_state vpn-kill-switch)" == "denied ${tool##*:}-never-set-up"
  mkdir -p "$vpn_dir"
  touch "$vpn_dir/state"
  check "no ${tool%%:*} with a state file cannot prove absence" test "$(step_state vpn-kill-switch)" == "denied ${tool##*:}"
  rm -- "$vpn_dir/state"; rmdir "$vpn_dir"
  ln -s "$tmp/missing" "$ks_script"
  check "no ${tool%%:*} with a dangling link cannot prove absence" test "$(step_state vpn-kill-switch)" == "denied ${tool##*:}"
  rm -- "$ks_script"
  chmod 000 "$ks_units"
  check "no ${tool%%:*} with unreadable inventory cannot prove absence" test "$(step_state vpn-kill-switch)" == "denied ${tool##*:}"
  chmod 0755 "$ks_units"
  mv -- "$tmp/away" "$bin/${tool%%:*}"
done
fresh; run_tty "apply before an unreadable unit" 0 apply vpn-kill-switch
chmod 0000 "$ks_units/vgs-kill-switch.path" 2>/dev/null || true
check "a unit the probe cannot hash reads unknown" test "$(step_state vpn-kill-switch)" == "unknown hash-failed"
chmod 0644 "$ks_units/vgs-kill-switch.path" 2>/dev/null || true
fresh
run_nixos "the kill switch's apply on NixOS" 1 "vgs-system: refused: state=denied reason=nixos-unsupported step=vpn-kill-switch" "$nixos_path:$caller:/usr/bin:/bin" apply vpn-kill-switch
check "NixOS reads the kill switch denied and writes nothing" untouched

# reboot-notice: pacman's own override of the CachyOS reboot hook, a link
# to /dev/null in the hook directory; any other file there is the user's.
notice_hook="$root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
pacman_hooks="$root/etc/pacman.d/hooks"
notice_link="$pacman_hooks/cachyos-reboot-required.hook"
notice_fixture() {
  mkdir -p -- "${notice_hook%/*}" "$root/etc/pacman.d"
  chmod 0755 "$root/usr/share" "$root/usr/share/libalpm" "${notice_hook%/*}" "$root/etc/pacman.d"
  printf '[Trigger]\nOperation = Upgrade\nType = Package\nTarget = linux\n' >"$notice_hook"
  printf '%s\n' '[options]' >"$root/etc/pacman.conf"
  cat >"$bin/pacman-conf" <<EOF
#!/bin/sh
[ "\$1 \$2" = "--config $root/etc/pacman.conf" ] || exit 1
case "\$3" in
  RootDir) echo / ;;
  HookDir) cat "$root/etc/pacman.d/fixture-hooks" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$bin/pacman-conf"
  printf '%s\n' /etc/pacman.d/hooks/ >"$root/etc/pacman.d/fixture-hooks"
}
hooks_fixture() { mkdir -p -- "$pacman_hooks"; chmod 0755 "$pacman_hooks"; }
notice_links_null() { [[ -L $notice_link && "$(readlink -- "$notice_link")" == /dev/null ]]; }
fresh
check "the reboot notice without the CachyOS hook reads absent" test "$(step_state reboot-notice)" == "absent hook-missing"
run "apply refuses the reboot notice without the CachyOS hook" 1 "vgs-system: refused: state=absent reason=hook-missing step=reboot-notice" apply reboot-notice
check "a refused reboot notice runs no sudo" no_sudo
notice_fixture
check "the CachyOS hook with nothing over it reads needed" test "$(step_state reboot-notice)" == "needed notice-on"
run_tty "apply reboot-notice succeeds" 0 apply reboot-notice
check "reboot-notice records, makes the hook directory, then links /dev/null" test "$(sudo_calls)" == "$(session \
  "-- $(p install) -d -m 0755 -o root -g root -- $records" \
  "-- $(p tee) -- $records/.reboot-notice" \
  "-- $(p mv) -fT -- $records/.reboot-notice $records/reboot-notice" \
  "-- $(p install) -d -m 0755 -o root -g root -- $pacman_hooks" \
  "-- $(p ln) -s -- /dev/null $notice_link")"
check "the link points at /dev/null" notice_links_null
check "the record names the link and the directory VGS made" test "$(cat "$records/reboot-notice")" == "$(printf 'uid=%s\nhooks-dir=1\nlink=1' "$uid")"
check "apply reports the reboot notice ready" last_out_is "ok system=reboot-notice state=ready"
check "the link to /dev/null reads ready" test "$(step_state reboot-notice)" == "ready notice-off"
rm -f -- "$tmp/sudo.log"
run_tty "undo reboot-notice succeeds" 0 undo reboot-notice
check "undo removes the link, the directory VGS made, then the record" test "$(sudo_calls)" == "$(session \
  "-- $(p rm) -f -- $notice_link" \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $pacman_hooks" \
  "-- $(p rm) -f -- $records/reboot-notice")"
check "undo leaves no link, no hook directory and no record" test ! -e "$notice_link" -a ! -L "$notice_link" -a ! -e "$pacman_hooks" -a ! -e "$records/reboot-notice"
check "the CachyOS notice is on again" test "$(step_state reboot-notice)" == "needed notice-on"
# A hook directory that was there stays, with the user's own hooks in it.
fresh; notice_fixture; hooks_fixture; printf 'mine\n' >"$pacman_hooks/zz-mine.hook"
run_tty "apply reboot-notice beside a hook directory" 0 apply reboot-notice
check "the record of a present directory claims only the link" test "$(cat "$records/reboot-notice")" == "$(printf 'uid=%s\nlink=1' "$uid")"
rm -f -- "$tmp/sudo.log"
run_tty "undo reboot-notice beside a hook directory" 0 undo reboot-notice
check "undo never removes a hook directory VGS did not make" test "$(sudo_calls)" == "$(session \
  "-- $(p rm) -f -- $notice_link" \
  "-- $(p rm) -f -- $records/reboot-notice")"
check "the user's hook stays" test "$(cat "$pacman_hooks/zz-mine.hook")" == mine
# A file of the user's own at the link's path is never touched.
fresh; notice_fixture; hooks_fixture; printf 'mine\n' >"$notice_link"
check "a regular file at the link's path reads denied" test "$(step_state reboot-notice)" == "denied foreign-file"
run "apply refuses a regular file at the link's path" 1 "vgs-system: refused: state=denied reason=foreign-file step=reboot-notice" apply reboot-notice
check "the user's file keeps its bytes" test "$(cat "$notice_link")" == mine
check "a foreign file at the link's path runs no sudo" no_sudo
rm -f -- "$notice_link"; ln -s -- "$notice_hook" "$notice_link"
check "another link at the link's path reads denied" test "$(step_state reboot-notice)" == "denied foreign-file"
# A link to /dev/null that no record of VGS's names is the user's own:
# undo would leave it, so it reads denied and offers no undo.
fresh; notice_fixture; hooks_fixture; ln -s -- /dev/null "$notice_link"
check "a link to /dev/null VGS did not record reads denied" test "$(step_state reboot-notice)" == "denied foreign-link"
run "apply refuses a link to /dev/null VGS did not record" 1 "vgs-system: refused: state=denied reason=foreign-link step=reboot-notice" apply reboot-notice
run "undo of a link to /dev/null VGS did not record" 0 "" undo reboot-notice
check "undo of a link VGS did not record changes nothing" out_is "ok system=reboot-notice state=untouched"
check "the user's link to /dev/null stays" notice_links_null
check "a link to /dev/null VGS did not record runs no sudo" no_sudo
# A link replaced after apply is the user's: undo refuses before the
# question and keeps the record.
fresh; notice_fixture
run_tty "apply before the link is replaced" 0 apply reboot-notice
rm -f -- "$notice_link" "$tmp/sudo.log"; printf 'mine\n' >"$notice_link"
run "undo refuses a file that replaced the link" 1 "vgs-system: refused: destination=foreign path=$notice_link" undo reboot-notice
check "the file that replaced the link stays" test "$(cat "$notice_link")" == mine
check "the record stays for the replaced link" test -e "$records/reboot-notice"
check "a refused undo runs no sudo" no_sudo
# A link the user already removed leaves only the record and the directory.
rm -f -- "$notice_link"
run_tty "undo after the link was removed" 0 undo reboot-notice
check "undo after the link was removed removes the directory and the record" test "$(sudo_calls)" == "$(session \
  "-- $(p rmdir) --ignore-fail-on-non-empty -- $pacman_hooks" \
  "-- $(p rm) -f -- $records/reboot-notice")"
fresh; notice_fixture; chmod 0777 "$root/etc/pacman.d"
run "apply refuses a pacman directory others can write" 1 "vgs-system: refused: state=unknown reason=hooks-unreadable step=reboot-notice" apply reboot-notice
fresh; notice_fixture
custom_hooks="$root/etc/pacman.d/custom"
custom_link="$custom_hooks/cachyos-reboot-required.hook"
mkdir -p -- "$custom_hooks"
printf '%s\n' /etc/pacman.d/hooks/ /etc/pacman.d/custom/ >"$root/etc/pacman.d/fixture-hooks"
run_tty "apply uses the last configured hook directory" 0 apply reboot-notice
check "the last directory gets the only override" test -L "$custom_link" -a ! -L "$notice_link"
check "the selected directory is recorded" grep -Fxq 'hook-path=/etc/pacman.d/custom' "$records/reboot-notice"
printf '%s\n' /etc/pacman.d/hooks/ >"$root/etc/pacman.d/fixture-hooks"
run_tty "undo uses the recorded path after a configuration change" 0 undo reboot-notice
check "undo removes only the recorded override" test ! -L "$custom_link" -a -d "$custom_hooks"
for invalid in /home/hooks /etc/../tmp /etc/pacman.d/missing ''; do
  fresh; notice_fixture
  printf '%s\n' "$invalid" >"$root/etc/pacman.d/fixture-hooks"
  check "an unusable HookDir refuses $invalid" test "$(step_state reboot-notice)" == "unknown hooks-unreadable"
done
fresh; notice_fixture
rm -f -- "$root/etc/pacman.d/fixture-hooks"
check "a failed HookDir read refuses" test "$(step_state reboot-notice)" == "unknown hooks-unreadable"

# The record: root's, of its step's keys, and the caller's own.
fresh
run_tty "apply before the record rows" 0 apply service-bluetooth
sed -i "s/^uid=$uid\$/uid=4242/" "$records/service-bluetooth"
run "undo refuses another uid's record" 1 "vgs-system: refused: record=other-uid uid=4242 path=$records/service-bluetooth" undo service-bluetooth
printf 'uid=%s\nenabled=yes\n' "$uid" >"$records/service-bluetooth"
run "undo refuses a malformed record" 1 "vgs-system: refused: record=malformed path=$records/service-bluetooth" undo service-bluetooth
printf 'uid=%s\nrule=%s\n' "$uid" "$hash" >"$records/service-bluetooth"
run "undo refuses a key of another step" 1 "vgs-system: refused: record=malformed path=$records/service-bluetooth" undo service-bluetooth
printf 'uid=%s\nenabled=1\n' "$uid" >"$records/service-bluetooth"; printf '1234 %s\n' "$records/service-bluetooth" >"$tmp/owners"
run "undo refuses a record root does not own" 1 "vgs-system: refused: record=untrusted path=$records/service-bluetooth" undo service-bluetooth
check "a refused record runs no sudo" test "$(grep -c systemctl "$tmp/sudo.log")" == 1

# Root is refused: the steps act for the caller's own account.
fresh
caller_root() {
  local status=0 err
  err="$("${row_env[@]}" "$unshare_bin" -r "$helper" status 2>&1 >/dev/null </dev/null)" || status=$?
  test "${err%%$'\n'*} exit=$status" == "vgs-system: refused: caller=root exit=1"
}
check "root is refused" caller_root

# NixOS: a needed step reads nixos; apply prints the snippet; nothing is
# written and no sudo runs.
fresh
run_nixos "nixos status" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
check "nixos reads each needed step and the missing tailscaled.service as nixos" out_is "$(state_json nixos hidraw-denied nixos module-not-loaded nixos inactive nixos inactive nixos unit-missing nixos inactive nixos inactive nixos inactive nixos operator-unset nixos not-set-up denied nixos-unsupported-never-set-up)"
check "nixos status writes nothing" untouched
run_nixos "nixos apply prints the configuration" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply apple-displays
check "nixos apply reports the skip first" test "$(head -n 1 "$tmp/out")" == "ok system=apple-displays skipped=nixos-config"
check "nixos apply prints the hidraw lines as udev extraRules" out_has '  SUBSYSTEM=="hidraw", ATTRS{idVendor}=="05ac", ATTRS{idProduct}=="9243", TAG+="uaccess"'
check "nixos apply opens services.udev.extraRules" out_has "services.udev.extraRules = ''"
check "nixos apply writes nothing" untouched
check "nixos apply runs no sudo" no_sudo
check "nixos apply asks nothing" test ! -e "$tmp/gum.log"
run_nixos "nixos apply of the operator" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply tailscale-operator
check "nixos operator snippet names the caller" out_has "services.tailscale.extraSetFlags = [ \"--operator=$user\" ];"
run_nixos "nixos apply of the greeter" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply greeter
check "nixos greeter snippet enables greetd" out_has "services.greetd.enable = true;"
nixos_command="${greeter_command//"$vgs"/'${vgshell}'}"
check "nixos greeter snippet runs the VGS package, never this tree" out_has "  command = \"$nixos_command\";"
check "nixos greeter snippet names the package the flake exposes" out_has '  vgshell = "${inputs.vgshell.packages.${pkgs.stdenv.hostPlatform.system}.default}/share/vgshell";'
check "nixos greeter snippet makes the theme copy directory the caller's" out_has "  \"d /var/lib/vgshell/greeter/theme/vgshell 0755 $uid - -\""
check "nixos greeter snippet makes the state directory the greeter account's" out_has '  "d /var/lib/vgshell/greeter/state 0700 greeter greeter -"'
check "nixos greeter apply writes nothing" untouched
# NixOS's greetd module makes greetd the display manager: with the
# snippet's directories and their owners the greeter reads ready.
# Its verdict line goes to stderr, since the reading is the caller's stdout.
greeter_nixos_state() { run_nixos "$1" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json >&2; python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["steps"]["greeter"]; print(s["state"] + " " + s["reason"])' "$tmp/out"; }
touch "$tmp/units/greetd.service.enabled"
check "nixos greetd without the snippet's directories reads nixos" test "$(greeter_nixos_state "nixos greetd without the directories")" == "nixos not-set-up"
mkdir -p "$greeter_dir/theme/vgshell" "$greeter_dir/state"; printf '958 %s\n' "$greeter_dir/state" >"$tmp/owners"
check "nixos greetd with the snippet's directories reads ready" test "$(greeter_nixos_state "nixos greetd with the directories")" == "ready granted"
printf '958 %s\n1234 %s\n' "$greeter_dir/state" "$greeter_dir/theme/vgshell" >"$tmp/owners"
check "nixos greetd with another account's theme copy directory reads nixos" test "$(greeter_nixos_state "nixos greetd with another account's directory")" == "nixos not-set-up"
# A missing service unit is one the configuration snippet installs and
# enables, so it reads nixos and apply prints that snippet.
nixos_step_state() { python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["steps"][sys.argv[2]]; print(s["state"] + " " + s["reason"])' "$tmp/out" "$1"; }
while IFS='|' read -r step unit snippet; do
  fresh; touch "$tmp/units/$unit.missing"
  run_nixos "nixos status with $unit missing" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
  check "nixos reads a missing $unit as nixos" test "$(nixos_step_state "$step")" == "nixos unit-missing"
  run_nixos "nixos apply of $step with $unit missing" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply "$step"
  check "nixos apply of a missing $unit reports the skip first" test "$(head -n 1 "$tmp/out")" == "ok system=$step skipped=nixos-config"
  check "nixos apply of a missing $unit prints its snippet" test "$(tail -n 1 "$tmp/out")" == "$snippet"
  check "nixos apply of a missing $unit writes nothing" untouched
  check "nixos apply of a missing $unit runs no sudo" no_sudo
done <<'ROWS'
service-bluetooth|bluetooth.service|hardware.bluetooth.enable = true;
service-avahi|avahi-daemon.service|services.avahi.enable = true;
service-tailscaled|tailscaled.service|services.tailscale.enable = true;
service-cups|cups.service|services.printing.enable = true;
service-sshd|sshd.service|services.openssh.enable = true;
service-ollama|ollama.service|services.ollama.enable = true;
ROWS
fresh
run_nixos "nixos undo" 0 "" "$nixos_path:$caller:/usr/bin:/bin" undo service-bluetooth
check "nixos undo reports the skip" test "$(head -n 1 "$tmp/out")" == "ok system=service-bluetooth skipped=nixos-config"
check "nixos undo writes nothing" untouched
check "nixos undo runs no sudo" no_sudo
run_nixos "a failed detection fails apply" 1 "vgs-system: refused: system=undetected exit=127" "$nixos_path:$no_node_path" apply apple-displays
check "a failed detection writes nothing" untouched
run_nixos "a failed detection reads needed steps unknown" 0 "" "$nixos_path:$no_node_path" status --json
check "an undetected system never reads needed as ready" out_is "$(state_json unknown system-undetected unknown system-undetected unknown system-undetected unknown system-undetected absent unit-missing unknown system-undetected unknown system-undetected unknown system-undetected unknown system-undetected unknown system-undetected unknown system-undetected)"
check "an undetected system runs no sudo" no_sudo

# DNS steps: NetworkManager's profiles and devices are $tmp/nm.json behind
# the nmcli stand-in, NetworkManager and systemd-resolved run, and
# /etc/resolv.conf links to resolved's stub. The wired profile carries the
# owner's own servers and DNS-over-TLS setting, as cachy's "Wired
# connection 1" does; the Hotspot profile's IPv6 is disabled; the
# WireGuard profile is a full tunnel that routes `~.` to its own server;
# the bridge and bond ports have no IP settings and the VRF port keeps
# its own, as `nmcli --offline connection add type ethernet port-type
# bridge|vrf controller c0` prints them.
dns_wired=69c2c442-e91b-3e18-af84-6d05eddb2a7c
dns_wifi=0c4be9a1-7d52-4a33-9d3e-2f6b8c1e5a70
dns_hotspot=5d2f8e31-3b6a-4c1e-8f0a-9e7d6c5b4a32
dns_joined=7a1c3e5f-2b4d-4f6a-8c0e-1d3f5a7b9c2e
dns_vrf=5e0d3a2c-8b4f-4c7d-9e1a-3f2b4c5d6e7f
dns_dropin="$root/etc/systemd/resolved.conf.d/60-vgs-dns.conf"
cf4='1.1.1.1#cloudflare-dns.com,1.0.0.1#cloudflare-dns.com'
cf6='2606:4700:4700::1111#cloudflare-dns.com,2606:4700:4700::1001#cloudflare-dns.com'
g4='8.8.8.8#dns.google,8.8.4.4#dns.google'
g6='2001:4860:4860::8888#dns.google,2001:4860:4860::8844#dns.google'
own_servers='no 94.140.14.14,94.140.15.15 no 2a10:50c0::ad1:ff,2a10:50c0::ad2:ff'
quad9='FallbackDNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net'
dns_fixture() {
  cp -- "$tmp/nmcli-standin" "$bin/nmcli"
  python3 - "$tmp/nm.json" "$dns_wired" "$dns_wifi" "$dns_hotspot" "$dns_vrf" <<'PY'
import json, sys
path, wired, wifi, hotspot, vrf = sys.argv[1:]
def profile(uuid, kind, name, v4="", v6="", method6="auto", **extra):
    p = {"connection.uuid": uuid, "connection.type": kind, "connection.id": name, "connection.dns-over-tls": "-1",
         "ipv4.method": "auto", "ipv4.ignore-auto-dns": "no", "ipv4.dns": v4, "ipv4.dns-search": "", "ipv4.dns-priority": "0",
         "ipv6.method": method6, "ipv6.ignore-auto-dns": "no", "ipv6.dns": v6, "ipv6.dns-search": "", "ipv6.dns-priority": "0"}
    p.update(extra)
    return p
json.dump({"profiles": [
    profile(wired, "802-3-ethernet", "Wired connection 1", "94.140.14.14,94.140.15.15", "2a10:50c0::ad1:ff,2a10:50c0::ad2:ff", **{"connection.dns-over-tls": "2"}),
    profile(wifi, "802-11-wireless", "Cafe"),
    profile(hotspot, "802-11-wireless", "Hotspot", method6="disabled"),
    profile("1f0e2d3c-4b5a-4968-8776-655443322110", "wireguard", "wg-full", "10.64.0.1", **{"ipv4.method": "manual", "ipv4.dns-search": "~."}),
    profile("2e1d0c9b-8a79-4685-9443-322110ffeedd", "vpn", "office", "10.8.0.1"),
    profile("e9a30477-e943-4825-8794-a267c9cea07c", "tun", "tailscale0", **{"ipv4.method": "disabled", "ipv6.method": "disabled"}),
    {"connection.uuid": "3c8b1e0a-6f2d-4a5b-9c7e-1d0f2a3b4c5d", "connection.type": "802-3-ethernet", "connection.id": "br0 port", "connection.port-type": "bridge", "connection.controller": "br0"},
    {"connection.uuid": "4d9c2f1b-7a3e-4b6c-8d0f-2e1a3b4c5d6e", "connection.type": "802-3-ethernet", "connection.id": "bond0 port", "connection.port-type": "bond", "connection.controller": "bond0"},
    profile(vrf, "802-3-ethernet", "vrf0 port", **{"connection.port-type": "vrf", "connection.controller": "vrf0"}),
], "devices": [
    {"device": "enp10s0", "type": "ethernet", "state": "connected"},
    {"device": "wlan0", "type": "wifi", "state": "connected"},
    {"device": "wg0", "type": "wireguard", "state": "connected"},
    {"device": "tailscale0", "type": "tun", "state": "connected (externally)"},
    {"device": "enp11s0", "type": "ethernet", "state": "unavailable"},
]}, open(path, "w"), indent=1)
PY
  touch "$tmp/units/NetworkManager.service.active" "$tmp/units/systemd-resolved.service.active"
  mkdir -p "$root/run/systemd/resolve"
  : >"$root/run/systemd/resolve/stub-resolv.conf"
  ln -s ../run/systemd/resolve/stub-resolv.conf "$root/etc/resolv.conf"
  printf '[Resolve]\n#DNS=\n#DNSOverTLS=no\n' >"$root/etc/systemd/resolved.conf"
}
# dns_profile UUID: its four DNS fields as the record writes them.
dns_profile() { python3 -c 'import json,sys; p={q["connection.uuid"]: q for q in json.load(open(sys.argv[1]))["profiles"]}[sys.argv[2]]; print(" ".join(p[k] or "-" for k in ("ipv4.ignore-auto-dns", "ipv4.dns", "ipv6.ignore-auto-dns", "ipv6.dns")))' "$tmp/nm.json" "$1"; }
# Every profile but the Wi-Fi and Ethernet ones with IP settings whole,
# and every other profile's settings besides its four DNS fields.
dns_others() { python3 -c 'import json,sys; four = ("ipv4.ignore-auto-dns", "ipv4.dns", "ipv6.ignore-auto-dns", "ipv6.dns"); print(json.dumps([p if p["connection.type"] not in ("802-11-wireless", "802-3-ethernet") or "ipv4.method" not in p else {k: v for k, v in p.items() if k not in four} for p in json.load(open(sys.argv[1]))["profiles"]], sort_keys=True))' "$tmp/nm.json"; }
dns_set() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); [p.update({sys.argv[3]: sys.argv[4]}) for p in d["profiles"] if p["connection.uuid"] == sys.argv[2]]; json.dump(d, open(sys.argv[1], "w"))' "$tmp/nm.json" "$@"; } # UUID KEY VALUE
dns_join() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); p=dict(d["profiles"][1]); p.update({"connection.uuid": sys.argv[2], "connection.id": "Joined later", "ipv4.ignore-auto-dns": "no", "ipv4.dns": "", "ipv6.ignore-auto-dns": "no", "ipv6.dns": ""}); d["profiles"].append(p); json.dump(d, open(sys.argv[1], "w"))' "$tmp/nm.json" "$1"; } # UUID
dns_reloads() { grep -E -- "^-- ($(p nmcli) (general|device) |$(p systemctl) (reload|restart) systemd-resolved)" "$tmp/sudo.log"; }
dns_reload_order="$(printf '%s\n' "-- $(p nmcli) general reload conf" "-- $(p nmcli) device reapply enp10s0" "-- $(p nmcli) device reapply wlan0" "-- $(p systemctl) reload systemd-resolved.service" "-- $(p nmcli) general reload dns-full")"
# Undo restarts resolved, which alone brings back its built-in fallback
# servers once the drop-in is gone (dns_reload in bin/vgshell-system), and
# the plan it shows names that restart and nothing else for resolved.
dns_undo_order="${dns_reload_order/ reload systemd-resolved/ restart systemd-resolved}"
dns_undo_restarts() {
  test "$(dns_reloads)" == "$dns_undo_order" &&
    test "$(shown_commands | grep -F -- systemd-resolved)" == "sudo $(p systemctl) restart systemd-resolved.service"
}
dns_states() { printf '%s|%s|%s' "$(step_state dns-cloudflare)" "$(step_state dns-google)" "$(step_state dns-custom)"; }
# A full-tunnel VPN keeps the default DNS route, the half of it the steps
# hold: resolved has no global server, which systemd-resolved.service(8)
# § PROTOCOLS AND ROUTING sends every unmatched name to beside the
# default-route links; the WireGuard and VPN profiles keep their servers,
# the WireGuard's `~.` and the default priority NetworkManager reads as
# 50; and each Wi-Fi and Ethernet profile keeps the default it reads as
# 100 (nm-settings-nmcli(5) ipv4.dns-priority). NetworkManager 1.58.1's
# nm-dns-manager.c _mgr_configs_data_construct then drops the Wi-Fi and
# Ethernet links' lower-priority `~`; no NetworkManager runs here.
dns_vpn_keeps_route() {
  [[ -f $dns_dropin ]] && ! grep -qE '^[[:space:]]*DNS[[:space:]]*=' -- "$dns_dropin" "$root/etc/systemd/resolved.conf" &&
    python3 - "$tmp/nm.json" <<'PY'
import json, sys
profiles = json.load(open(sys.argv[1]))["profiles"]
kinds = {}
for p in profiles:
    kinds.setdefault(p["connection.type"], []).append(p)
(wg,), (vpn,) = kinds["wireguard"], kinds["vpn"]
assert (wg["ipv4.dns"], wg["ipv4.dns-search"], wg["ipv4.dns-priority"]) == ("10.64.0.1", "~.", "0")
assert (vpn["ipv4.dns"], vpn["ipv4.dns-priority"]) == ("10.8.0.1", "0")
for p in kinds["802-3-ethernet"] + kinds["802-11-wireless"]:
    if "ipv4.method" not in p:
        continue
    assert (p["ipv4.dns-priority"], p["ipv6.dns-priority"]) == ("0", "0")
PY
}
# The plan's text names each server it replaces before the commands.
dns_named_before_commands() { # SERVER...
  python3 - "$tmp/out" "$@" <<'PY'
import pathlib, re, sys
plain = re.sub(r"\x1b\[[0-9;:]*m", "", pathlib.Path(sys.argv[1]).read_text())
assert "│" in plain
words = {w.strip(",.;") for w in plain.split("│", 1)[0].split()}
assert all(server in words for server in sys.argv[2:])
PY
}
# dns_custom_refused TEXT: dns-custom, with TEXT typed on its terminal,
# exits 1 with its keyed refusal before anything is written or run as root.
dns_custom_refused() {
  local status=0
  printf '%s\n' "$1" >"$tmp/tty-input"
  tree_snapshot >"$tmp/before-tree"
  "${row_env[@]}" SHELL="$BASH" "$script_bin" -qec "$(printf '%q ' "$vgs/bin/vgshell" system apply dns-custom)" /dev/null <"$tmp/tty-input" >"$tmp/raw" 2>&1 || status=$?
  tr -d '\r' <"$tmp/raw" >"$tmp/out"
  tree_snapshot >"$tmp/after-tree"
  ((status == 1)) && out_has "vgs-system: refused: servers=invalid word=" && untouched && no_sudo
}

fresh
check "without nmcli every DNS step reads absent" test "$(dns_states)" == "absent networkmanager-missing|absent networkmanager-missing|absent networkmanager-missing"
dns_fixture
check "a profile with the owner's own servers reads foreign for every provider" test "$(dns_states)" == "needed foreign|needed foreign|needed foreign"
dns_others >"$tmp/dns-others-before"
cp -- "$root/etc/systemd/resolved.conf" "$tmp/resolved-before"
run_tty "apply dns-cloudflare succeeds" 0 apply dns-cloudflare
check "apply dns-cloudflare reports the step ready" last_out_is "ok system=dns-cloudflare state=ready"
check "the drop-in holds Omarchy's fallback and DNSOverTLS lines" holds_text "$dns_dropin" "$(printf '%s\n' '# Written by vgshell system apply dns-cloudflare; vgshell system undo dns-cloudflare removes it.' '[Resolve]' "$quad9" 'DNSOverTLS=opportunistic')"
check "the wired profile carries Cloudflare in both families" test "$(dns_profile "$dns_wired")" == "yes $cf4 yes $cf6"
check "the Wi-Fi profile carries Cloudflare in both families" test "$(dns_profile "$dns_wifi")" == "yes $cf4 yes $cf6"
check "a profile whose IPv6 is disabled keeps its IPv6 fields" test "$(dns_profile "$dns_hotspot")" == "yes $cf4 no -"
check "a VRF port profile carries Cloudflare in both families" test "$(dns_profile "$dns_vrf")" == "yes $cf4 yes $cf6"
check "the WireGuard, VPN, tun and port profiles and every other setting are unchanged" cmp -s -- "$tmp/dns-others-before" <(dns_others)
check "with a full-tunnel VPN up, the VPN keeps the default DNS route" dns_vpn_keeps_route
check "resolved.conf is unchanged" cmp -s -- "$tmp/resolved-before" "$root/etc/systemd/resolved.conf"
check "the reloads run in Omarchy's order, reapplying connected Wi-Fi and Ethernet alone" test "$(dns_reloads)" == "$dns_reload_order"
check "the record keeps the wired profile's own servers" grep -qxF -- "profile-$dns_wired=$own_servers" "$records/dns"
check "the record keeps a profile with no servers as none" grep -qxF -- "profile-$dns_wifi=no - no -" "$records/dns"
check "the apply names the servers it replaces before its commands" dns_named_before_commands 94.140.14.14 94.140.15.15 2a10:50c0::ad1:ff 2a10:50c0::ad2:ff
check "status reads Cloudflare in effect and the others not set" test "$(dns_states)" == "ready in-effect|needed not-set|needed not-set"
rm -f -- "$tmp/sudo.log"
run "apply of the provider in effect runs nothing" 0 "" apply dns-cloudflare
check "a ready DNS apply runs no sudo" no_sudo
run_tty "apply dns-google over Cloudflare succeeds" 0 apply dns-google
check "the wired profile carries Google" test "$(dns_profile "$dns_wired")" == "yes $g4 yes $g6"
check "the switch keeps the servers recorded before the first change" grep -qxF -- "profile-$dns_wired=$own_servers" "$records/dns"
check "status reads Google in effect" test "$(dns_states)" == "needed not-set|ready in-effect|needed not-set"
rm -f -- "$tmp/sudo.log"
run_tty "undo of any DNS step returns to the network default" 0 undo dns-cloudflare
check "undo reports it" last_out_is "ok system=dns-cloudflare state=undone"
check "the wired profile gets back its recorded fields" test "$(dns_profile "$dns_wired")" == "$own_servers"
check "the Wi-Fi profile gets back no servers" test "$(dns_profile "$dns_wifi")" == "no - no -"
check "the IPv6-disabled profile gets back its IPv4 fields" test "$(dns_profile "$dns_hotspot")" == "no - no -"
check "the VRF port profile gets back no servers" test "$(dns_profile "$dns_vrf")" == "no - no -"
check "undo removes the drop-in, the directory it made and the record" test ! -e "$dns_dropin" -a ! -e "${dns_dropin%/*}" -a ! -e "$records/dns"
check "undo leaves every other profile and setting" cmp -s -- "$tmp/dns-others-before" <(dns_others)
check "undo shows and runs Omarchy's order with resolved restarted" dns_undo_restarts
check "the owner's servers read foreign again" test "$(dns_states)" == "needed foreign|needed foreign|needed foreign"
run "undo with no DNS record changes nothing" 0 "" undo dns-google
check "an untouched DNS undo says so" out_is "ok system=dns-google state=untouched"

# A network joined after the choice keeps its own DNS until the choice is
# applied again, which keeps the first record; undo leaves a profile
# someone changed after apply.
fresh; dns_fixture
run_tty "apply dns-google before a network is joined" 0 apply dns-google
dns_join "$dns_joined"
check "a network joined after the choice reads partial" test "$(step_state dns-google)" == "needed partial"
rm -f -- "$tmp/sudo.log"
run_tty "applying the choice again covers the joined network" 0 apply dns-google
check "the joined network carries Google" test "$(dns_profile "$dns_joined")" == "yes $g4 yes $g6"
check "applying again changes only the joined network" test "$(grep -c -- ' connection modify ' "$tmp/sudo.log")" == 1
check "applying again keeps the record of the wired profile's own servers" grep -qxF -- "profile-$dns_wired=$own_servers" "$records/dns"
dns_set "$dns_wifi" ipv4.dns 192.168.1.1
run_tty "undo after someone changed a profile" 0 undo dns-google
check "the changed profile keeps its newer servers" test "$(dns_profile "$dns_wifi")" == "yes 192.168.1.1 yes $g6"
check "the unchanged wired profile gets back its own servers" test "$(dns_profile "$dns_wired")" == "$own_servers"

# A change of provider that a refused modify stops part way still reads
# the earlier provider's servers as VGS's: applying it again keeps, and
# undo puts back, what each profile held before VGS.
fresh; dns_fixture
run_tty "apply dns-cloudflare before a switch that stops" 0 apply dns-cloudflare
printf '%s\n' "$dns_wifi" >"$tmp/nm-modify-fails"
run_tty "a switch to Google stops at a refused modify" 1 apply dns-google
check "the stopped switch leaves the Wi-Fi profile on Cloudflare" test "$(dns_profile "$dns_wifi")" == "yes $cf4 yes $cf6"
check "a stopped switch reads partial, never foreign" test "$(dns_states)" == "needed not-set|needed partial|needed not-set"
run_tty "the switch to Google again completes" 0 apply dns-google
check "the completed switch keeps the Wi-Fi profile's fields from before VGS" grep -qxF -- "profile-$dns_wifi=no - no -" "$records/dns"
check "the completed switch keeps the wired profile's own servers" grep -qxF -- "profile-$dns_wired=$own_servers" "$records/dns"
check "the completed switch reads Google in effect" test "$(dns_states)" == "needed not-set|ready in-effect|needed not-set"
run_tty "undo after the completed switch" 0 undo dns-google
check "undo after the completed switch gives the Wi-Fi profile back no servers" test "$(dns_profile "$dns_wifi")" == "no - no -"
check "undo after the completed switch gives the wired profile back its own servers" test "$(dns_profile "$dns_wired")" == "$own_servers"
fresh; dns_fixture
run_tty "apply dns-cloudflare before a switch that stops and is undone" 0 apply dns-cloudflare
printf '%s\n' "$dns_wifi" >"$tmp/nm-modify-fails"
run_tty "a switch to Google stops before undo" 1 apply dns-google
run_tty "undo of a stopped switch" 0 undo dns-google
check "undo of a stopped switch gives the Wi-Fi profile back no servers" test "$(dns_profile "$dns_wifi")" == "no - no -"
check "undo of a stopped switch gives the Hotspot profile back no servers" test "$(dns_profile "$dns_hotspot")" == "no - no -"
check "undo of a stopped switch gives the wired profile back its own servers" test "$(dns_profile "$dns_wired")" == "$own_servers"
check "undo of a stopped switch removes the record" test ! -e "$records/dns"

# A device whose profile holds a change reapply cannot take refuses the
# reapply; undo still restores every profile and drops the record.
fresh; dns_fixture
run_tty "apply dns-cloudflare before a refused reapply" 0 apply dns-cloudflare
printf 'wlan0\n' >"$tmp/nm-reapply-refused"
rm -f -- "${tmp:?}/sudo.log"
run_tty "undo goes on past a refused reapply" 0 undo dns-cloudflare
check "undo past a refused reapply gives the Wi-Fi profile back no servers" test "$(dns_profile "$dns_wifi")" == "no - no -"
check "undo past a refused reapply removes the record" test ! -e "$records/dns"
check "undo past a refused reapply runs every reload in Omarchy's order" test "$(dns_reloads)" == "$dns_undo_order"

# dns-custom reads its servers on its own terminal and admits IPv4 and IPv6
# literals alone, split and printed as Omarchy and NetworkManager do.
fresh; dns_fixture
check "dns-custom refuses a hostname" dns_custom_refused 'dns.google'
check "dns-custom refuses a shell metacharacter" dns_custom_refused '1.1.1.1; reboot'
TTY_INPUT='9.9.9.9 2620:00fe:0000::0009 149.112.112.112,2620:fe::fe' run_tty "dns-custom accepts a mixed list" 0 apply dns-custom
check "dns-custom splits the IPv4 and IPv6 servers in order" test "$(dns_profile "$dns_wired")" == "yes 9.9.9.9,149.112.112.112 yes 2620:fe::9,2620:fe::fe"
check "the custom drop-in has Omarchy's fallback and no DNSOverTLS line" holds_text "$dns_dropin" "$(printf '%s\n' '# Written by vgshell system apply dns-custom; vgshell system undo dns-custom removes it.' '[Resolve]' "$quad9")"
check "status reads the custom servers in effect" test "$(dns_states)" == "needed not-set|needed not-set|ready in-effect"
rm -f -- "$tmp/sudo.log"
TTY_INPUT='9.9.9.9 149.112.112.112 2620:fe::9 2620:fe::fe' run_tty "dns-custom asks again while its servers are in effect" 0 apply dns-custom
check "the servers in effect typed again run no sudo" no_sudo
TTY_INPUT='192.0.2.53' run_tty "dns-custom replaces the servers in effect" 0 apply dns-custom
check "the new custom servers replace the old" test "$(dns_profile "$dns_wired")" == "yes 192.0.2.53 yes -"
check "the replacement keeps the record of the wired profile's own servers" grep -qxF -- "profile-$dns_wired=$own_servers" "$records/dns"
run "dns-custom with no terminal is refused at the question" 2 "*" apply dns-custom

# What the steps cannot judge reads unknown, and a drop-in VGS did not
# write reads denied; apply refuses each before any sudo.
# A stopped resolver, or a resolv.conf that bypasses it, reads unknown and
# refuses apply. On NixOS each DNS step's snippet enables resolved, which
# starts it and links resolv.conf to its stub, so both read nixos and apply
# prints the lines alone.
dns_resolver_off() { # REASON
  fresh; dns_fixture
  case "$1" in
    resolved-inactive) rm -f -- "$tmp/units/systemd-resolved.service.active" ;;
    resolv-conf-not-stub) rm -f -- "$root/etc/resolv.conf"; printf 'nameserver 192.168.1.1\n' >"$root/etc/resolv.conf" ;;
  esac
}
dns_resolver_off resolved-inactive
resolver_unit="$tmp/units/systemd-resolved.service"
rm -f -- "$root/run/systemd/resolve/stub-resolv.conf"
check "a stopped resolver with a dangling stub link can start" test "$(step_state service-resolved)" == "needed inactive"
for restriction in missing masked static unreadable; do
  touch "$resolver_unit.$restriction"
  case "$restriction" in
    missing) want="absent unit-missing" ;;
    masked) want="denied unit-masked" ;;
    static) want="denied unit-static" ;;
    unreadable) want="unknown systemctl-failed" ;;
  esac
  check "the $restriction resolver offers no start" test "$(step_state service-resolved)" == "$want"
  rm -f -- "$resolver_unit.$restriction"
done
ln -sfn -- ../run/systemd/resolve/resolv.conf "$root/etc/resolv.conf"
run "apply rechecks the link after the offer" 1 "vgs-system: refused: state=denied reason=resolv-conf-not-stub step=service-resolved" apply service-resolved
check "the bypass starts no service" no_sudo
ln -sfn -- /run/systemd/resolve/stub-resolv.conf "$root/etc/resolv.conf"
check "an absolute dangling stub link also offers a start" test "$(step_state service-resolved)" == "needed inactive"
printf '#!/bin/sh\nln -sfn -- ../run/systemd/resolve/resolv.conf %q\n' "$root/etc/resolv.conf" >"$tmp/gum-hook"
chmod +x "$tmp/gum-hook"
run_tty "a changed DNS link under the question cancels the start" 1 apply service-resolved
check "the changed link is reported" out_has "state=denied reason=resolv-conf-not-stub step=service-resolved"
check "the changed link runs no service or record command" test "$(grep -c 'systemctl\|tee' "$tmp/sudo.log")" == 0
rm -f -- "$tmp/gum-hook" "$tmp/sudo.log"
ln -sfn -- ../run/systemd/resolve/stub-resolv.conf "$root/etc/resolv.conf"
run_tty "start the resolver" 0 apply service-resolved
check "the resolver starts on the service path" grep -qxF -- "-- $(p systemctl) enable --now systemd-resolved.service" "$tmp/sudo.log"
check "the DNS provider is available after the start" test "$(step_state dns-cloudflare)" == "needed foreign"
run_tty "undo the resolver start" 0 undo service-resolved
check "undo restores the stopped service" test ! -e "$resolver_unit.active"
check "undo restores the disabled service" test ! -e "$resolver_unit.enabled"
dns_resolver_off resolved-inactive
touch "$resolver_unit.enabled"
run_tty "start an already enabled resolver" 0 apply service-resolved
run_tty "undo the start alone" 0 undo service-resolved
check "undo preserves prior enablement" test -e "$resolver_unit.enabled" -a ! -e "$resolver_unit.active"
dns_resolver_off resolved-inactive
touch "$resolver_unit.no-start"
run_tty "a failed start is reported" 1 apply service-resolved
check "a failed start leaves its undo record" test -e "$records/service-resolved"
run_tty "undo a failed resolver start" 0 undo service-resolved
check "the failed start no longer enables the unit" test ! -e "$resolver_unit.enabled"
for dns_reason in resolved-inactive resolv-conf-not-stub; do
  dns_resolver_off "$dns_reason"
  run "status with $dns_reason" 0 "" status --json
  cp -- "$tmp/out" "$tmp/dns-status"
  run_nixos "nixos status with $dns_reason" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
  cp -- "$tmp/out" "$tmp/dns-nixos-status"
  while IFS='|' read -r step want4 want6; do
    cp -- "$tmp/dns-status" "$tmp/out"
    check "$dns_reason reads $step unknown" test "$(nixos_step_state "$step")" == "unknown $dns_reason"
    run "apply of $step refuses with $dns_reason" 1 "vgs-system: refused: state=unknown reason=$dns_reason step=$step" apply "$step"
    cp -- "$tmp/dns-nixos-status" "$tmp/out"
    check "nixos reads $step with $dns_reason as nixos" test "$(nixos_step_state "$step")" == "nixos $dns_reason"
    run_nixos "nixos apply of $step with $dns_reason" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply "$step"
    check "nixos apply of $step with $dns_reason reports the skip first" test "$(head -n 1 "$tmp/out")" == "ok system=$step skipped=nixos-config"
    check "nixos apply of $step with $dns_reason enables resolved" out_has 'services.resolved.enable = true;'
    check "nixos apply of $step with $dns_reason names its servers" last_out_is "#   nmcli connection modify <profile> ipv4.ignore-auto-dns yes ipv4.dns \"$want4\" ipv6.ignore-auto-dns yes ipv6.dns \"$want6\""
    check "nixos apply of $step with $dns_reason writes nothing" untouched
  done <<DNSSTEPS
dns-cloudflare|$cf4|$cf6
dns-google|$g4|$g6
dns-custom|<your IPv4 servers>|<your IPv6 servers>
DNSSTEPS
  check "the $dns_reason rows run no sudo" no_sudo
done
# Any other DNS reading keeps it on NixOS too: unreadable profiles are no
# reading the configuration grants, and the DNS lines do not install or
# start NetworkManager.
while IFS='|' read -r dns_case want_state want_reason; do
  fresh; dns_fixture
  case "$dns_case" in
    profiles-unreadable) touch "$tmp/nm-down" ;;
    networkmanager-stopped) rm -f -- "$tmp/units/NetworkManager.service.active" ;;
  esac
  run_nixos "nixos status with $dns_case" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
  check "nixos keeps dns-cloudflare with $dns_case $want_state" test "$(nixos_step_state dns-cloudflare)" == "$want_state $want_reason"
  run_nixos "nixos apply refuses with $dns_case" 1 "vgs-system: refused: state=$want_state reason=$want_reason step=dns-cloudflare" "$nixos_path:$caller:/usr/bin:/bin" apply dns-cloudflare
  check "the nixos $dns_case rows write nothing" untouched
  check "the nixos $dns_case rows run no sudo" no_sudo
done <<'DNSKEPT'
profiles-unreadable|unknown|nmcli-failed
networkmanager-stopped|absent|networkmanager-inactive
DNSKEPT
# NixOS links /etc/resolv.conf to /etc/static/resolv.conf, /etc/static to
# the generation's etc tree, and that tree's entry to the stub
# (nixos/modules/system/etc/setup-etc.pl and etc.nix). The stand-in links
# are relative so that they stay in the tree. A chain that ends at
# resolved's other file, which bypasses its stub, is still not the stub.
dns_etc_static() { # TARGET: the NixOS chain, its last link to TARGET
  fresh; dns_fixture
  mkdir -p "$root/nix/store/0000-etc/etc"
  ln -sfn -- "../../../../$1" "$root/nix/store/0000-etc/etc/resolv.conf"
  ln -s -- ../nix/store/0000-etc/etc "$root/etc/static"
  rm -f -- "$root/etc/resolv.conf"; ln -s -- static/resolv.conf "$root/etc/resolv.conf"
}
dns_etc_static run/systemd/resolve/stub-resolv.conf
check "a chain of links that ends at resolved's stub reads past it" test "$(step_state dns-cloudflare)" == "needed foreign"
dns_etc_static run/systemd/resolve/resolv.conf
: >"$root/run/systemd/resolve/resolv.conf"
check "a chain of links that ends past resolved's stub reads unknown" test "$(step_state dns-cloudflare)" == "unknown resolv-conf-not-stub"
fresh; dns_fixture; touch "$tmp/nm-down"
check "unreadable profiles read unknown" test "$(step_state dns-cloudflare)" == "unknown nmcli-failed"
fresh; dns_fixture; rm -f -- "$tmp/units/NetworkManager.service.active"
check "a stopped NetworkManager reads absent" test "$(step_state dns-cloudflare)" == "absent networkmanager-inactive"
fresh; dns_fixture; mkdir -p "${dns_dropin%/*}"; printf 'mine\n' >"$dns_dropin"
check "a drop-in VGS did not write reads denied" test "$(step_state dns-cloudflare)" == "denied foreign-dropin"
run "apply refuses a drop-in VGS did not write" 1 "vgs-system: refused: state=denied reason=foreign-dropin step=dns-cloudflare" apply dns-cloudflare
check "the foreign drop-in keeps its bytes" holds_text "$dns_dropin" mine
check "the refused DNS rows run no sudo" no_sudo

# NixOS: the configuration snippet, and nothing written.
fresh; dns_fixture
run_nixos "nixos apply of dns-cloudflare prints the configuration" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply dns-cloudflare
check "nixos dns apply reports the skip first" test "$(head -n 1 "$tmp/out")" == "ok system=dns-cloudflare skipped=nixos-config"
check "nixos dns snippet sets Omarchy's fallback" out_has 'services.resolved.settings.Resolve.FallbackDNS = [ "9.9.9.9#dns.quad9.net" "149.112.112.112#dns.quad9.net" "2620:fe::fe#dns.quad9.net" "2620:fe::9#dns.quad9.net" ];'
check "nixos dns snippet sets no global server" test "$(grep -c 'Resolve.DNS ' "$tmp/out" || true)" == 0
check "nixos dns apply writes nothing" untouched
check "nixos dns apply runs no sudo" no_sudo

# Must-fail controls, each a copy of the helper missing one rule.
control() { # NAME NEEDLE REPLACEMENT
  local copy="$tmp/control-$1"
  check "the $1 control's text occurs once" test "$(python3 -c 'import sys; print(open(sys.argv[1]).read().count(sys.argv[2]))' "$source_file" "$2")" == 1
  python3 -c 'import sys; p, o, a, b = sys.argv[1:]; s = open(p).read(); open(o, "w").write(s.replace(a, b))' "$source_file" "$copy" "$2" "$3"
  check "the $1 mutant differs" test "$(cmp -s "$source_file" "$copy"; echo $?)" == 1
  place "$copy"
  fresh
}
control logind-value-open 'value_valid "$1" "$2" || bad_invocation' 'true || bad_invocation'
logind_fixture
run_tty "the value-open mutant reaches a root write with an unlisted action" 1 apply power-key reboot
check "control: missing value admission breaks the no-sudo assertion" test "$(no_sudo && echo green || echo red)" == red
control disk-rotational-blind '      1) found=1 ;;' '      0|1) found=1 ;;'
disk_fixture
printf '0\n' >"$root/sys/block/sda/queue/rotational"
check "the disk-rotational-blind control exposes disk sleep for a nonrotational disk" test "$(step_state disk-sleep)" == "needed not-set-up"
control disk-bytes-blind '    if [[ $sum == "$disk_rule_sum" ]]; then set_probe ready granted; return; fi' '    if true; then set_probe ready granted; return; fi'
disk_fixture
printf 'foreign rule\n' >"$disk_rule"
check "the disk-bytes-blind control reads foreign bytes ready" test "$(step_state disk-sleep)" == "ready granted"
control description-missing '[apply:tailscale-operator]=' '[apply:missing]='
check "the missing-description control fails the step coverage check" test "$(descriptions_complete "$helper" && echo green || echo red)" == red
control description-unused '  vgs_tui_step "${step_text:-${step_description[$verb:$step]}}"' '  vgs_tui_step "$step"'
run_tty "the unused-description control runs the step" 0 apply service-bluetooth
check "the unused-description control fails the popup check" test "$(description_precedes_commands apply service-bluetooth && echo green || echo red)" == red
control flattened-stdin '      line="sudo$(printf '\'' %q'\'' "$@") <<'\''VGS_SYSTEM_INPUT'\''"$'\''\n'\''"$text"$'\''\n'\'''\''VGS_SYSTEM_INPUT'\''' '      line="sudo$(printf '\'' %q'\'' "$@") <<<$(printf '\''%q'\'' "$text")"'
check "the old flattened stdin control fails the physical-row contract" test "$(stdin_preview_rows "$helper" && echo green || echo red)" == red
control empty-preview-body '      line="sudo$(printf '\'' %q'\'' "$@") <<'\''VGS_SYSTEM_INPUT'\''"$'\''\n'\''"$text"$'\''\n'\'''\''VGS_SYSTEM_INPUT'\''' '      line="sudo$(printf '\'' %q'\'' "$@") <<'\''VGS_SYSTEM_INPUT'\''"$'\''\n'\''""$'\''\n'\'''\''VGS_SYSTEM_INPUT'\'''
run_tty "the empty-preview-body control writes the greeter configuration" 0 apply greeter
check "the empty-preview-body control fails the greetd preview check" test "$(shown_greeter_configuration && echo green || echo red)" == red
control writes-before-question '  # A root command is never answered for the user, unattended or not.' '  vgs_tui_sudo_session start; mode=run; plan "$verb" "$step"; mode=show
  # A root command is never answered for the user, unattended or not.'
printf '1\n' >"$tmp/gum-answer"
run_tty "the writes-before-question mutant's declined apply" 1 apply apple-displays
check "the writes-before-question mutant runs root commands before the answer" grep -qF -- "-- $(p tee) -- $records/.apple-displays" "$tmp/sudo.log"
control undeclared-step '      known_step "$1" || bad_invocation' '      true || bad_invocation'
run "the undeclared-step mutant accepts a step outside the table" 1 "vgs-system: refused: internal=probe step=etc-shadow" apply etc-shadow
control file-presence '    opens_rw "$node" || denied=1' '    [[ -e $node ]] || denied=1'
check "the file-presence mutant reads a closed node ready" test "$(step_state apple-displays)" == "ready granted"
control wake-mismatch-blind '    [[ $wake == "$expected" ]] ||' '    true ||'
wake_fixture
printf 'disabled\n' >"$root/sys/bus/usb/devices/1-3/power/wakeup"
check "control: dropping the live wake comparison rejects the needed contract" test "$(step_state wake-sources)" == "ready granted"
control cups-socket-blind '  if systemctl is-active --quiet cups.socket; then set_probe ready socket-active; fi' '  :'
touch "$tmp/units/cups.socket.active"
check "the cups-socket-blind mutant reads printing the socket serves needed" test "$(step_state service-cups)" == "needed inactive"
control cups-masked-blind \
  $'  probe_service cups.service\n  [[ $probe_state == needed ]] || return 0' \
  $'  probe_service cups.service\n  true || return 0'
touch "$tmp/units/cups.socket.active" "$tmp/units/cups.service.masked"
check "the cups-masked-blind mutant reads a masked cups.service ready" test "$(step_state service-cups)" == "ready socket-active"
control nixos-unit-blind '    "service-"*" absent unit-missing") return 0 ;;' '    "service-"*" absent unit-missing") return 1 ;;'
touch "$tmp/units/bluetooth.service.missing"
run_nixos "the nixos-unit-blind mutant's status" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
check "the nixos-unit-blind mutant reads a missing bluetooth.service absent" test "$(nixos_step_state service-bluetooth)" == "absent unit-missing"
control verify-blind '  [[ $probe_state == ready ]] ||
    refuse 1 "state=$probe_state reason=$probe_reason step=$step"' '  true ||
    refuse 1 "state=$probe_state reason=$probe_reason step=$step"'
touch "$tmp/units/sshd.service.no-start"
run_tty "the verify-blind mutant reports success while sshd does not run" 0 apply service-sshd
control disable-blind '  [[ -z ${record[enabled]+set} ]] || cmd "$systemctl" disable "$unit"' '  cmd "$systemctl" disable "$unit"'
touch "$tmp/units/bluetooth.service.enabled"
run_tty "the disable-blind mutant applies" 0 apply service-bluetooth
run_tty "the disable-blind mutant undoes" 0 undo service-bluetooth
check "the disable-blind mutant disables a unit VGS did not enable" grep -qxF -- "-- $(p systemctl) disable bluetooth.service" "$tmp/sudo.log"
control foreign-blind '  [[ (-n $2 && $sum == "$2") || (-n ${3-} && $sum == "${3-}") ]] ||' '  true ||'
printf 'someone else\n' >"$rule"
run_tty "the foreign-blind mutant applies over a foreign rule" 0 apply apple-displays
check "the foreign-blind mutant overwrites the foreign rule" cmp -s -- "$rule_src" "$rule"
control symlink-blind 'no_symlink() { [[ ! -L $1 ]] ||' 'no_symlink() { true ||'
printf 'elsewhere\n' >"$tmp/elsewhere"; ln -s "$tmp/elsewhere" "$rule"
run "the symlink-blind mutant reaches the foreign check" 1 "vgs-system: refused: destination=foreign path=$rule" apply apple-displays
control unattended-apply "VGS_TUI_UNATTENDED='' vgs_tui_confirm \"Run these commands as administrator?\"" 'vgs_tui_confirm "Run these commands as administrator?"'
tty_env=(VGS_TUI_UNATTENDED=1); printf '1\n' >"$tmp/gum-answer"
run_tty "the unattended mutant applies unasked" 0 apply apple-displays
check "the unattended mutant asks nothing" test ! -e "$tmp/gum.log"
check "the unattended apply control breaks the no-sudo assertion" test "$(no_sudo && echo green || echo red)" == red
control unattended-recovery "VGS_TUI_UNATTENDED='' vgs_tui_confirm 'Turn off the VPN kill switch?'" "vgs_tui_confirm 'Turn off the VPN kill switch?'"
printf '1\n' >"$tmp/gum-answer"
printf '0\n' >"$tmp/release-status"
printf 'started\nverified\n' >"$tmp/release-reply"
run_tty "the unattended mutant releases unasked" 0 vpn-kill-switch-off
check "the recovery mutant asks nothing" test ! -e "$tmp/gum.log"
check "the unattended recovery control breaks the no-sudo assertion" test "$(no_sudo && echo green || echo red)" == red
rm -- "$tmp/release-status" "$tmp/release-reply"
tty_env=()
control plan-blind '  [[ $shown == "$planned" ]] ||' '  true ||'
printf '#!/bin/sh\ntouch %q\n' "$tmp/units/bluetooth.service.enabled" >"$tmp/gum-hook"; chmod +x "$tmp/gum-hook"
run_tty "the plan-blind mutant runs a plan it did not show" 0 apply service-bluetooth
control uid-blind '  if [[ ${record[uid]} != "$uid" ]]; then' '  if false; then'
mkdir -p "$records"; printf 'uid=4242\nenabled=1\n' >"$records/service-bluetooth"
run_tty "the uid-blind mutant undoes another uid's record" 0 undo service-bluetooth
control boot-blind '  [[ -z ${record[started]+set} || ${record[boot]} != "$boot" ]] ||' '  [[ -z ${record[started]+set} ]] ||'
mkdir -p "$records"; printf 'uid=%s\nstarted=1\nboot=%s\n' "$uid" "$boot_b" >"$records/service-bluetooth"
run_tty "the boot-blind mutant undoes" 0 undo service-bluetooth
check "the boot-blind mutant stops a unit an earlier boot's VGS started" grep -qxF -- "-- $(p systemctl) stop bluetooth.service" "$tmp/sudo.log"
control nixos-write "    printf 'NixOS builds the system from its configuration, so VGS changes nothing here.\\n'" "    : >\"\$rule_dest\"
    printf 'NixOS builds the system from its configuration, so VGS changes nothing here.\\n'"
run_nixos "the nixos-write mutant's apply" 0 "" "$nixos_path:$caller:/usr/bin:/bin" apply apple-displays
check "the nixos-write mutant changes the tree" test "$(untouched; echo $?)" == 1
control nixos-blind '  if [[ $detected_system == nix ]]; then
    printf '"'"'ok system=%s skipped=nixos-config\n'"'"' "$step"
    printf '"'"'NixOS builds' '  if false; then
    printf '"'"'ok system=%s skipped=nixos-config\n'"'"' "$step"
    printf '"'"'NixOS builds'
run_nixos "the nixos-blind mutant's apply" 2 "*" "$nixos_path:$caller:/usr/bin:/bin" apply apple-displays
check "the nixos-blind mutant reaches the question" grep -qxF -- "vgs-tui: refused: confirm=no-terminal" "$tmp/err"
control undetected-ready '      [[ ${state_of[$step]} != needed ]] || state_of[$step]=unknown reason_of[$step]=system-undetected' '      :'
run_nixos "the undetected-ready mutant's status" 0 "" "$nixos_path:$no_node_path" status --json
check "the undetected-ready mutant reports needed without a system" out_has '"apple-displays":{"state":"needed"'

control greeter-start '  systemctl is-enabled --quiet greetd.service || cmd "$systemctl" enable greetd.service' '  systemctl is-enabled --quiet greetd.service || cmd "$systemctl" enable --now greetd.service'
run_tty "the greeter-start mutant applies" 0 apply greeter
check "the greeter-start mutant starts greetd" test "$(greeter_never_started; echo $?)" == 1
control greeter-other-manager '  case "$manager" in' '  case greetd.service in'
printf 'sddm.service\n' >"$tmp/units/display-manager"
run_tty "the greeter-other-manager mutant applies beside another display manager" 0 apply greeter
control greeter-disable-blind '  [[ -z ${record[enabled]+set} ]] || cmd "$systemctl" disable greetd.service' '  cmd "$systemctl" disable greetd.service'
touch "$tmp/units/greetd.service.enabled"
run_tty "the greeter-disable-blind mutant applies" 0 apply greeter
run_tty "the greeter-disable-blind mutant undoes" 0 undo greeter
check "the greeter-disable-blind mutant disables a greetd VGS did not enable" grep -qxF -- "-- $(p systemctl) disable greetd.service" "$tmp/sudo.log"
control greeter-trust-blind '  install_trusted || { set_probe denied install-untrusted; return; }' '  true || { set_probe denied install-untrusted; return; }'
printf '%s %s\n' "$uid" "$vgs" >"$tmp/owners"
check "the greeter-trust-blind mutant reads an install tree its owner can write needed" test "$(step_state greeter)" == "needed not-set-up"
control greeter-path-blind '  [[ $install_root =~ $install_path_pattern ]] ||' '  true ||'
check "the greeter-path-blind mutant reads an install path with a space needed" test "$(spaced_state)" == "needed not-set-up"
control greeter-ready-blind '  greeter_in_place || status=$?' '  true || status=$?'
touch "$tmp/units/greetd.service.enabled"
check "the greeter-ready-blind mutant reads another greetd setup ready" test "$(step_state greeter)" == "ready granted"
control greeter-enabled-blind '  systemctl is-enabled --quiet greetd.service || { set_probe needed greetd-disabled; return; }' '  true || { set_probe needed greetd-disabled; return; }'
run_tty "the greeter-enabled-blind mutant applies" 0 apply greeter
rm -f -- "${tmp:?}/units/greetd.service.enabled"
check "the greeter-enabled-blind mutant reads a disabled greetd ready" test "$(step_state greeter)" == "ready granted"
control greeter-target-blind '  [[ $default_target == graphical.target ]] || { set_probe needed not-graphical-target; return; }' '  true || { set_probe needed not-graphical-target; return; }'
run_tty "the greeter-target-blind mutant applies" 0 apply greeter
printf 'multi-user.target\n' >"$tmp/units/default-target"
check "the greeter-target-blind mutant reads a multi-user default ready" test "$(step_state greeter)" == "ready granted"
control greeter-restore-blind '    [[ $default_target != graphical.target ]] || cmd "$systemctl" set-default "${record[target]}"' '    cmd "$systemctl" set-default "${record[target]}"'
printf 'multi-user.target\n' >"$tmp/units/default-target"
run_tty "the greeter-restore-blind mutant applies" 0 apply greeter
printf 'rescue.target\n' >"$tmp/units/default-target"
run_tty "the greeter-restore-blind mutant undoes" 0 undo greeter
check "the greeter-restore-blind mutant replaces a default chosen after apply" test "$(default_target)" == multi-user.target
control greeter-defer-blind '  if [[ $dest_state == own ]] && greetd_runs_vgs; then keep=1; fi' '  :'
run_tty "the greeter-defer-blind mutant applies" 0 apply greeter
touch "$tmp/units/greetd.service.active"
run_tty "the greeter-defer-blind mutant undoes while greetd runs" 0 undo greeter
check "the greeter-defer-blind mutant removes the PAM service greetd still uses" test ! -e "$greeter_pam"
control greeter-boot-blind '  [[ -z ${record[deferred]+set} || ${record[deferred]} == "$boot" ]]' '  true'
run_tty "the greeter-boot-blind mutant applies" 0 apply greeter
touch "$tmp/units/greetd.service.active"
run_tty "the greeter-boot-blind mutant undoes while greetd runs" 0 undo greeter
printf '%s\n' "$boot_b" >"$root/proc/sys/kernel/random/boot_id"
run_tty "the greeter-boot-blind mutant undoes after a restart" 0 undo greeter
check "the greeter-boot-blind mutant keeps the PAM service after a restart" test -e "$greeter_pam"
control greeter-account-list '  for name in greeter _greetd; do' '  for name in greeter; do'
printf '_greetd\n' >"$tmp/greeter-name"
check "the greeter-account-list mutant reads the _greetd account missing" test "$(step_state greeter)" == "absent greeter-user-missing"
control greeter-vt-blind '    if [[ $section == terminal &&' '    if false && [[ $section == terminal &&'
printf '[terminal]\nvt = 7\n' >"$root/etc/greetd/config.toml"
run_tty "the greeter-vt-blind mutant applies" 0 apply greeter
check "the greeter-vt-blind mutant ignores the packaged VT" holds_text "$greeter_toml" "$want_toml"
control greeter-nixos-dirs-blind '  if [[ $manager == greetd.service ]] && owned_by "$greeter_copy" "$uid" && owned_by "$greeter_state" "$greeter_uid"; then' '  if [[ $manager == greetd.service ]]; then'
touch "$tmp/units/greetd.service.enabled"
check "the greeter-nixos-dirs-blind mutant reads NixOS ready without the directories" test "$(greeter_nixos_state "the greeter-nixos-dirs-blind mutant's status")" == "ready granted"
control greeter-dirs-blind '    [[ -z ${record[${dir##*:}]+set} || ! -e ${dir%:*} ]] || cmd "$rm" -rf -- "${dir%:*}"' '    [[ ! -e ${dir%:*} ]] || cmd "$rm" -rf -- "${dir%:*}"'
mkdir -p "$greeter_dir/theme/vgshell"; chmod 0755 "$greeter_dir" "$greeter_dir/theme" "$greeter_dir/theme/vgshell"
run_tty "the greeter-dirs-blind mutant applies" 0 apply greeter
run_tty "the greeter-dirs-blind mutant undoes" 0 undo greeter
check "the greeter-dirs-blind mutant removes a directory VGS did not make" test ! -e "$greeter_dir/theme/vgshell"
control greeter-account-blind '    owned_by "$greeter_copy" "$uid" || { set_probe denied other-account; return; }' '    true || { set_probe denied other-account; return; }'
mkdir -p "$greeter_dir/theme/vgshell"; printf '1234 %s\n' "$greeter_dir/theme/vgshell" >"$tmp/owners"
check "the greeter-account-blind mutant reads another account's theme copy directory needed" test "$(step_state greeter)" == "needed not-set-up"

control notice-ready-any '    if [[ $target == /dev/null ]]; then notice_state=off; else notice_state=foreign; fi' '    notice_state=off'
notice_fixture; hooks_fixture; ln -s -- "$notice_hook" "$notice_link"
check "the notice-ready-any mutant reads another link as a link to /dev/null" test "$(step_state reboot-notice)" == "denied foreign-link"
control notice-unrecorded-ready '      if (read_record reboot-notice && [[ ${record[link]-} == 1 && ${record[hook-path]:-$default_hooks} == "${hooks_dir#"$prefix"}" ]]) 2>/dev/null; then set_probe ready notice-off' '      if true; then set_probe ready notice-off'
notice_fixture; hooks_fixture; ln -s -- /dev/null "$notice_link"
check "the notice-unrecorded-ready mutant reads a link VGS did not record ready" test "$(step_state reboot-notice)" == "ready notice-off"
control notice-file-ready '  elif [[ -e $notice_link ]]; then notice_state=foreign' '  elif [[ -e $notice_link ]]; then notice_state=off'
notice_fixture; hooks_fixture; printf 'mine\n' >"$notice_link"
check "the notice-file-ready mutant reads a regular file as a link to /dev/null" test "$(step_state reboot-notice)" == "denied foreign-link"
control notice-undo-any '  [[ $notice_state != foreign ]] || refuse 1 "destination=foreign path=$notice_link" "a file VGS did not write is never removed"
  if [[ $notice_state == off && -n ${record[link]+set} ]]; then' '  if [[ -n ${record[link]+set} ]]; then'
notice_fixture
run_tty "the notice-undo-any mutant applies" 0 apply reboot-notice
rm -f -- "$notice_link"; printf 'mine\n' >"$notice_link"
run_tty "the notice-undo-any mutant undoes over a file of the user's" 0 undo reboot-notice
check "the notice-undo-any mutant removes the user's file" test ! -e "$notice_link"
control notice-dir-blind '  if [[ -n ${record[hooks-dir]+set} && -e $hooks_dir ]]; then' '  if [[ -e $hooks_dir ]]; then'
notice_fixture; hooks_fixture
run_tty "the notice-dir-blind mutant applies beside a hook directory" 0 apply reboot-notice
run_tty "the notice-dir-blind mutant undoes" 0 undo reboot-notice
check "the notice-dir-blind mutant removes a hook directory VGS did not make" test ! -e "$pacman_hooks"
control notice-dir-claimed '  [[ -e $hooks_dir ]] || made_dir=1' '  made_dir=1'
notice_fixture; hooks_fixture
run_tty "the notice-dir-claimed mutant applies beside a hook directory" 0 apply reboot-notice
run_tty "the notice-dir-claimed mutant undoes" 0 undo reboot-notice
check "the notice-dir-claimed mutant removes a hook directory VGS did not make" test ! -e "$pacman_hooks"

# These assertions use the same state contract as the probe rows above.
# A mutant must make that contract fail, not merely produce some output.
capture_contract() { test "$(step_state bandwhich-capture)" == "$1"; }
capture_control_rejected() {
  local status=0
  capture_contract "$1" || status=$?
  printf 'control: capture=%s expected=%s exit=%s\n' "$2" "$1" "$status"
  test "$status" == 1
}
control capture-three-caps 'capture_caps=cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin' 'capture_caps=cap_dac_read_search,cap_net_raw,cap_net_admin'
capture_fixture; printf 'cap_dac_read_search,cap_net_admin,cap_net_raw=ep\n' >"$tmp/capture-caps"
check "the three-cap mutant fails the needed contract" capture_control_rejected "needed capture-needed" three-caps
control capture-flags '    [[ ${granted[$cap]-} == *e* && ${granted[$cap]-} == *p* ]] ||' '    [[ -n ${granted[$cap]+set} ]] ||'
capture_fixture; printf 'cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin=p\n' >"$tmp/capture-caps"
check "the flag-blind mutant fails the effective-grant contract" capture_control_rejected "needed capture-needed" flags
control capture-ready '  IFS=, read -r -a members <<<"$capture_caps"
  for cap in' '  set_probe needed capture-needed; return
  IFS=, read -r -a members <<<"$capture_caps"
  for cap in'
capture_fixture; printf '%s\n' "$capture_all" >"$tmp/capture-caps"
check "the ready mutant fails the ready contract" capture_control_rejected "ready granted" ready
control capture-absent 'found="$(PATH="$search_path" command -v bandwhich)" || { set_probe absent bandwhich-missing; return 1; }' 'found="$(PATH="$search_path" command -v bandwhich)" || { set_probe needed capture-needed; return 1; }'
check "the absent mutant fails the absent contract" capture_control_rejected "absent bandwhich-missing" absent
control capture-trust '    trusted "${dir:-/}" || { set_probe denied install-untrusted; return 1; }' '    true || { set_probe denied install-untrusted; return 1; }'
capture_fixture; printf '%s %s\n' "$uid" "$bin/bandwhich" >"$tmp/owners"
check "the trust mutant fails the ownership contract" capture_control_rejected "denied install-untrusted" owner
rm -f -- "$tmp/owners"; chmod 0775 "$bin/bandwhich"
check "the trust mutant fails the writable binary contract" capture_control_rejected "denied install-untrusted" mode
chmod 0755 "$bin/bandwhich"; chmod 0775 "$bin"
check "the trust mutant fails the writable parent contract" capture_control_rejected "denied install-untrusted" parent
chmod 0755 "$bin"
capture_nixos_control_rejected() {
  local status=0
  capture_nixos_contract ready granted || status=$?
  printf 'control: capture=%s expected=ready exit=%s\n' "$1" "$status"
  test "$status" == 1
}
for mutation in wrapper-path wrapper-probe; do
  case "$mutation" in
    wrapper-path) control capture-wrapper-path '  if [[ $detected_system == nix ]]; then search_path="$prefix/run/wrappers/bin:$search_path"; fi' '  if false; then search_path="$prefix/run/wrappers/bin:$search_path"; fi' ;;
    wrapper-probe) control capture-wrapper-probe '  ((system_known == 1)) ||' '  if [[ $detected_system == nix ]]; then set_probe needed capture-needed; return; fi
  ((system_known == 1)) ||' ;;
  esac
  capture_fixture; capture_wrapper_fixture
  printf '%s\n' "$capture_wrapper_all" >"$tmp/wrapper-caps"
  run_nixos "the capture NixOS $mutation mutant's status" 0 "" "$nixos_path:$caller:/usr/bin:/bin" status --json
  check "the NixOS $mutation mutant fails the ready contract" capture_nixos_control_rejected "$mutation"
done

# DNS step controls: each mutant runs as a user would, and the row's own
# assertion above must read it red.
green_red() { if "$@"; then echo green; else echo red; fi; }
control dns-global-line 'FallbackDNS=$dns_fallback"' 'DNS=1.1.1.1#cloudflare-dns.com
FallbackDNS=$dns_fallback"'
dns_fixture
run_tty "the dns-global-line mutant applies" 0 apply dns-cloudflare
check "the dns-global-line mutant fails the full-tunnel VPN check" test "$(green_red dns_vpn_keeps_route)" == red
control dns-filter-open 'case "${BASH_REMATCH[3]}" in 802-11-wireless|802-3-ethernet)' 'case "${BASH_REMATCH[3]}" in *)'
dns_fixture; dns_others >"$tmp/dns-others-before"
run_tty "the dns-filter-open mutant applies" 0 apply dns-cloudflare
check "the dns-filter-open mutant fails the untouched VPN profiles check" test "$(green_red cmp -s -- "$tmp/dns-others-before" <(dns_others))" == red
control dns-restore-blind '    dns_fields "$uuid" "$ignore4" "$(dns_unlisted "$ipv4")" "$ignore6" "$(dns_unlisted "$ipv6")"' '    dns_fields "$uuid" no "" no ""'
dns_fixture
run_tty "the dns-restore-blind mutant applies" 0 apply dns-cloudflare
run_tty "the dns-restore-blind mutant undoes" 0 undo dns-cloudflare
check "the dns-restore-blind mutant fails the recorded-fields check" test "$(green_red test "$(dns_profile "$dns_wired")" == "$own_servers")" == red
control dns-rerecord '    if [[ -n $saved ]] && dns_vgs_held "$uuid"; then' '    if false; then'
dns_fixture
run_tty "the dns-rerecord mutant applies Cloudflare" 0 apply dns-cloudflare
run_tty "the dns-rerecord mutant switches to Google" 0 apply dns-google
run_tty "the dns-rerecord mutant undoes" 0 undo dns-google
check "the dns-rerecord mutant fails the switch-then-undo check" test "$(green_red test "$(dns_profile "$dns_wired")" == "$own_servers")" == red
control dns-custom-open '  parsed="$("$python" -I -c "$dns_split_servers" "$typed")" || status=$?' '  parsed="$typed -"'
dns_fixture
check "the dns-custom-open mutant fails the hostname refusal" test "$(green_red dns_custom_refused 'dns.google')" == red
control dns-stub-blind '  resolv_stub || { set_probe unknown resolv-conf-not-stub; return; }' '  :'
dns_fixture; rm -f -- "$root/etc/resolv.conf"; printf 'nameserver 192.168.1.1\n' >"$root/etc/resolv.conf"
check "the dns-stub-blind mutant fails the unknown reading" test "$(step_state dns-google)" == "needed foreign"
control dns-foreign-blind '    if dns_foreign "$uuid"; then set_probe needed foreign; return; fi' '    :'
dns_fixture
check "the dns-foreign-blind mutant fails the foreign reading" test "$(step_state dns-cloudflare)" == "needed not-set"
control dns-prior-blind '  [[ -n $prior ]] || return 1' '  return 1'
dns_fixture
run_tty "the dns-prior-blind mutant applies Cloudflare" 0 apply dns-cloudflare
printf '%s\n' "$dns_wifi" >"$tmp/nm-modify-fails"
run_tty "the dns-prior-blind mutant's switch stops" 1 apply dns-google
run_tty "the dns-prior-blind mutant undoes" 0 undo dns-google
check "the dns-prior-blind mutant fails the stopped-switch undo check" test "$(green_red test "$(dns_profile "$dns_wifi")" == "no - no -")" == red
control dns-reapply-fatal '      run) sudo -- "$nmcli" device reapply "$device" </dev/null || vgs_tui_warn "$device keeps its earlier DNS until it connects again." ;;' '      run) cmd "$nmcli" device reapply "$device" ;;'
dns_fixture
run_tty "the dns-reapply-fatal mutant applies" 0 apply dns-cloudflare
printf 'wlan0\n' >"$tmp/nm-reapply-refused"
run_tty "the dns-reapply-fatal mutant's undo stops at the reapply" 1 undo dns-cloudflare
check "the dns-reapply-fatal mutant fails the record-dropped check" test "$(green_red test ! -e "$records/dns")" == red
control dns-undo-reload '  dns_reload restart' '  dns_reload reload'
dns_fixture
run_tty "the dns-undo-reload mutant applies" 0 apply dns-cloudflare
rm -f -- "${tmp:?}/sudo.log"
run_tty "the dns-undo-reload mutant undoes" 0 undo dns-cloudflare
check "the dns-undo-reload mutant fails the resolved restart check" test "$(green_red dns_undo_restarts)" == red
control dns-port-open '    [[ -z ${BASH_REMATCH[4]} || ${BASH_REMATCH[4]} == vrf ]] || continue' '    :'
dns_fixture
check "the dns-port-open mutant fails the foreign reading" test "$(green_red test "$(dns_states)" == "needed foreign|needed foreign|needed foreign")" == red
control dns-vrf-skipped '    [[ -z ${BASH_REMATCH[4]} || ${BASH_REMATCH[4]} == vrf ]] || continue' '    [[ -z ${BASH_REMATCH[4]} ]] || continue'
dns_fixture
run_tty "the dns-vrf-skipped mutant applies" 0 apply dns-cloudflare
check "the dns-vrf-skipped mutant fails the VRF port check" test "$(green_red test "$(dns_profile "$dns_vrf")" == "yes $cf4 yes $cf6")" == red

# wifi-hotspot: an access-point interface beside the station on its radio,
# and four UFW rules on that interface while UFW is active. The iw stand-in
# answers from $tmp/iw-phy and $tmp/iw-ap ("<phy> <ifindex> <wdev> <type>"
# of vgs-ap0) and refuses an interface add before a record names the
# radio; the ufw stand-in edits only the tree's user.rules. Neither reaches
# a radio or the kernel's rules.
cat >"$tmp/iw-standin" <<EOF
#!$(command -v python3)
import pathlib, shutil, sys
tmp, root = pathlib.Path("$tmp"), pathlib.Path("$root")
args = sys.argv[1:]
with (tmp / "iw.log").open("a") as log:
    log.write(" ".join(args) + "\n")
ap, netdev = tmp / "iw-ap", root / "sys/class/net/vgs-ap0"
fields = ap.read_text().split() if ap.exists() else None
if args == ["dev"]:
    out = "phy#0\n\tInterface wlan0\n\t\tifindex 3\n\t\twdev 0x1\n\t\ttype managed\n"
    if fields:
        out += f"\tInterface vgs-ap0\n\t\tifindex {fields[1]}\n\t\twdev {fields[2]}\n\t\ttype {fields[3]}\n"
    sys.stdout.write(out)
elif args == ["phy", "phy0", "info"]:
    sys.stdout.write((tmp / "iw-phy").read_text())
elif args == ["dev", "vgs-ap0", "info"]:
    if not fields or (tmp / "iw-info-fail").exists():
        sys.exit(237)
    print(f"Interface vgs-ap0\n\tifindex {fields[1]}\n\twdev {fields[2]}\n\ttype {fields[3]}\n\twiphy {fields[0]}")
elif args == ["dev", "wlan0", "interface", "add", "vgs-ap0", "type", "__ap"]:
    record = root / "var/lib/vgshell/system/wifi-hotspot"
    lines = record.read_text().splitlines() if record.exists() else []
    if "boot=$boot_a" not in lines or "phy=0" not in lines or fields:
        sys.exit(65)
    ap.write_text("0 7 0x2 AP\n")
    netdev.mkdir(parents=True)
elif args == ["dev", "vgs-ap0", "del"]:
    ap.unlink()
    shutil.rmtree(netdev)
else:
    sys.exit(64)
EOF
# UFW 0.36.2 keeps each user rule as a `### tuple ###` line: action, proto,
# dport, dst, sport, src, direction_interface and an optional hex comment
# (backend_iptables.py). `show added` prints each in parser.py
# get_command's form, here for the full and short IPv4 forms the rows use;
# $tmp/ufw-show-header replaces its header. Like set_rule, an add replaces
# a rule that differs only in action, log type or comment, and a delete
# with a comment removes only the rule with that comment.
cat >"$tmp/ufw-standin" <<EOF
#!$(command -v python3)
import pathlib, sys
tmp, root = pathlib.Path("$tmp"), pathlib.Path("$root")
args = sys.argv[1:]
with (tmp / "ufw.log").open("a") as log:
    log.write(" ".join(args) + "\n")
rules = root / "etc/ufw/user.rules"
lines = rules.read_text().splitlines()
def command(fields):
    action, proto, dport, dst, sport, src, direction = fields[3:10]
    note = bytes.fromhex(fields[10][8:]).decode() if len(fields) > 10 else ""
    route = action.startswith("route:")
    action, _, logtype = action.removeprefix("route:").partition("_")
    iface = direction[3:] if direction.startswith("in_") else ""
    if dst == src and dst in ("0.0.0.0/0", "::/0") and sport == "any" and not iface and dport != "any":
        out = action + (" " + logtype if logtype else "") + " " + dport + ("/" + proto if proto != "any" else "")
    else:
        out = action + (" in on " + iface if iface else "") + (" " + logtype if logtype else "")
        for word, loc, port in (("from", src, sport), ("to", dst, dport)):
            loc = "any" if loc in ("0.0.0.0/0", "::/0") else loc
            if loc != "any" or port != "any":
                out += f" {word} {loc}" + (f" port {port}" if port != "any" else "")
        out += f" proto {proto}" if proto != "any" else ""
    out += f" comment '{note}'" if note else ""
    return ("route " if route else "") + out
if args == ["status"]:
    print("Status: active" if "ENABLED=yes" in (root / "etc/ufw/ufw.conf").read_text() else "Status: inactive")
    sys.exit(0)
if args == ["show", "added"]:
    header = tmp / "ufw-show-header"
    print(header.read_text().strip() if header.exists() else "Added user rules (see 'ufw status' for running firewall):")
    shown = [command(line.split()) for line in lines if line.startswith("### tuple ### ")]
    print("\n".join("ufw " + rule for rule in shown) if shown else "(None)")
    sys.exit(0)
route = args[:1] == ["route"]
args = args[route:]
delete = args[:1] == ["delete"]
args = args[delete:]
action = args[0]
if action != "allow":
    sys.exit(64)
if args[1:3] == ["in", "on"]:
    direction = "in_" + args[3]
    words = dict(zip(args[4::2], args[5::2]))
elif args[1] == "from":
    direction = "in"
    words = dict(zip(args[1::2], args[2::2]))
    if words["to"] == "any":
        words["to"] = "0.0.0.0/0"
else:
    sys.exit(64)
key = [words.get("proto", "any"), words.get("port", "any"), words["to"], "any", words["from"], direction]
note = " comment=" + words["comment"].encode().hex() if "comment" in words else ""
tuple_ = " ".join(["### tuple ###", ("route:" if route else "") + action, *key]) + note
def same(line):
    fields = line.split()
    return line.startswith("### tuple ### ") and fields[4:10] == key and fields[3].startswith("route:") == route
if delete:
    kept = [line for line in lines if not (same(line) and (not note or line.endswith(note)))]
    if len(kept) == len(lines):
        print("Could not delete non-existent rule")
    lines = kept
elif any(line == tuple_ for line in lines):
    print("Skipping adding existing rule")
else:
    lines = [line for line in lines if not same(line)]
    lines.insert(lines.index("### END RULES ###"), tuple_)
rules.write_text("\n".join(lines) + "\n")
EOF
chmod +x "$tmp/iw-standin" "$tmp/ufw-standin"
hotspot_rules="$root/etc/ufw/user.rules"
# CAPABILITY concurrent or single-radio: the MT7925's iw 6.17 combination
# lists AP beside managed on one channel; a single-radio card counts one.
hotspot_fixture() { # CAPABILITY
  mkdir -p "$root/sys/class/ieee80211/phy0" "$root/sys/class/net/wlan0"
  printf '1\n' >"$root/sys/class/net/wlan0/carrier"
  cp -- "$tmp/iw-standin" "$bin/iw"
  local total=1
  [[ $1 != concurrent ]] || total=3
  printf 'Wiphy phy0\n\tSupported interface modes:\n\t\t * managed\n\t\t * AP\n\t\t * monitor\n\tvalid interface combinations:\n\t\t * #{ managed } <= 1, #{ AP } <= 1,\n\t\t   total <= %s, #channels <= 1\n\tDevice supports TX status socket option.\n' "$total" >"$tmp/iw-phy"
}
# ENABLED yes or no, with the user's own SSH rule already in user.rules.
ufw_fixture() { # ENABLED
  cp -- "$tmp/ufw-standin" "$bin/ufw"
  mkdir -p "$root/etc/ufw"; chmod 0755 "$root/etc/ufw"
  printf 'ENABLED=%s\nLOGLEVEL=low\n' "$1" >"$root/etc/ufw/ufw.conf"
  printf '*filter\n### RULES ###\n\n### tuple ### allow tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n\n### END RULES ###\nCOMMIT\n' >"$hotspot_rules"
  chmod 0644 "$root/etc/ufw/ufw.conf"; chmod 0640 "$hotspot_rules"
  [[ $1 != yes ]] || touch "$tmp/units/ufw.service.active"
}
owned_rules() { grep -c " comment=$(printf 'vgs-hotspot-%s' "$boot_a" | od -An -v -tx1 | tr -d ' \n')\$" "$hotspot_rules" || true; }
user_rules_kept() { grep -qx '### tuple ### allow tcp 22 0.0.0.0/0 any 0.0.0.0/0 in' "$hotspot_rules"; }
ufw_user_rule() { # TUPLE: a rule of the user's, before the rules' end
  python3 - "$hotspot_rules" "$1" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
assert text.count("### END RULES ###") == 1
path.write_text(text.replace("### END RULES ###", sys.argv[2] + "\n### END RULES ###"))
PY
}
# UFW stores a comment as hex; this one is the user's.
user_comment="comment=$(printf 'mine' | od -An -v -tx1 | tr -d ' \n')"
place "$source_file"; fresh; ufw_fixture no
check "inactive UFW needs no AirPlay rules" test "$(step_state airplay-send-ports)" == "ready firewall-off"
run "inactive UFW needs no change" 0 "" apply airplay-send-ports
check "inactive UFW runs no root command" no_sudo
fresh; ufw_fixture yes; touch "$tmp/units/firewalld.service.active"
check "firewalld blocks AirPlay setup" test "$(step_state airplay-send-ports)" == "denied firewalld-active"
fresh; ufw_fixture yes
check "active UFW needs AirPlay rules" test "$(step_state airplay-send-ports)" == "needed setup"
run_tty "apply AirPlay ports" 0 apply airplay-send-ports
check "the AirPlay record confirms the active rules" test "$(step_state airplay-send-ports)" == "ready configured"
check "only the nine private AirPlay selectors were added" test "$(grep -c '^### tuple ### allow udp ' "$hotspot_rules")" == 9
for network in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
  for port in 60000 60001 60002; do
    check "AirPlay UDP $port from $network" grep -qF "### tuple ### allow udp $port 0.0.0.0/0 any $network in comment=" "$hotspot_rules"
  done
done
run_tty "undo AirPlay ports" 0 undo airplay-send-ports
check "undo keeps the user's rule" user_rules_kept
check "undo removes only the AirPlay rules" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 1
check "undo drops the AirPlay record" test ! -e "$records/airplay-send-ports"
fresh; ufw_fixture yes
ufw_user_rule "### tuple ### deny udp 60002 0.0.0.0/0 any 192.168.0.0/16 in $user_comment"
run_tty "a foreign rule blocks AirPlay setup" 1 apply airplay-send-ports
check "the conflict leaves both user rules alone" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 2
check "a conflict leaves no ownership record" test ! -e "$records/airplay-send-ports"

# The receiver has its own grant and a single rule for each protocol,
# port and private source. The stand-in's logged argv must cover that
# exact set, including the fresh comment on every rule.
receiver_rules() {
  local network pair
  for network in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
    for pair in tcp:7000 tcp:7001 tcp:7100 udp:6000 udp:6001 udp:7011; do
      printf 'allow from %s to any port %s proto %s comment vgs-airplay-ports-%s\n' "$network" "${pair#*:}" "${pair%:*}" "$1"
    done
  done
}
fresh; ufw_fixture no
check "inactive UFW needs no receiver rules" test "$(step_state airplay-ports)" == "ready firewall-off"
run "inactive UFW needs no receiver change" 0 "" apply airplay-ports
check "inactive UFW runs no receiver commands" no_sudo
fresh; ufw_fixture yes; touch "$tmp/units/firewalld.service.active"
check "firewalld blocks receiver setup" test "$(step_state airplay-ports)" == "denied firewalld-active"
for first in airplay-ports airplay-send-ports; do
  second=airplay-ports
  if [[ $first == airplay-ports ]]; then second=airplay-send-ports; fi
  fresh; ufw_fixture yes
  check "active UFW needs receiver rules" test "$(step_state airplay-ports)" == "needed setup"
  run_tty "apply $first first" 0 apply "$first"
  run_tty "apply $second alongside $first" 0 apply "$second"
  check "both AirPlay steps stay ready after $second" test "$(step_state "$first") $(step_state "$second")" == "ready configured ready configured"
  check "receiver opens exactly the private ports" test "$(grep '^allow from .* comment vgs-airplay-ports-' "$tmp/ufw.log" | sort)" == "$(receiver_rules "$grant_a" | sort)"
  if [[ $second == airplay-ports ]]; then
    check "the receiver preview names every grant" test "$(shown_commands | grep -F "sudo $bin/ufw allow " | sort)" == "$(receiver_rules "$grant_a" | sed "s|^|sudo $bin/ufw |" | sort)"
  fi
  run_tty "undo $first alone" 0 undo "$first"
  check "undo leaves $second ready" test "$(step_state "$second")" == "ready configured"
  remaining=10
  if [[ $second == airplay-ports ]]; then remaining=19; fi
  check "undo leaves only $second and SSH" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == "$remaining"
  run_tty "undo $second alone" 0 undo "$second"
  check "both undos leave only SSH" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 1
  check "SSH survives both undos" user_rules_kept
  check "receiver deletes exactly the granted rules" test "$(grep '^delete allow from .* comment vgs-airplay-ports-' "$tmp/ufw.log" | sort)" == "$(receiver_rules "$grant_a" | sed 's/^/delete /' | sort)"
done

fresh; ufw_fixture yes
run_tty "apply the receiver before user edits" 0 apply airplay-ports
sed -i -e "s|^### tuple ### allow tcp 7000 \(.* 10.0.0.0/8 in\) comment=.*|### tuple ### deny tcp 7000 \1 $user_comment|" \
  -e "s|^\(### tuple ### allow udp 6000 .* 10.0.0.0/8 in\) comment=.*|\1 $user_comment|" "$hotspot_rules"
check "an edited rule invalidates the receiver stamp" test "$(step_state airplay-ports)" == "needed setup"
run_tty "a replacement blocks receiver reapply" 1 apply airplay-ports
run_tty "apply the sender after the replacement" 0 apply airplay-send-ports
check "the sender cannot confirm the edited receiver grant" test "$(step_state airplay-ports)" == "needed setup"
run_tty "undo the receiver after replacement" 0 undo airplay-ports
check "receiver undo preserves the replacement" grep -qxF "### tuple ### deny tcp 7000 0.0.0.0/0 any 10.0.0.0/8 in $user_comment" "$hotspot_rules"
check "receiver undo preserves a comment-only edit" grep -qxF "### tuple ### allow udp 6000 0.0.0.0/0 any 10.0.0.0/8 in $user_comment" "$hotspot_rules"
check "only the two edits, SSH and sender rules remain" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 12
check "receiver undo drops its record" test ! -e "$records/airplay-ports"

fresh; ufw_fixture yes
fail_args="$bin/ufw allow from 10.0.0.0/8 to any port 7001 proto tcp comment vgs-airplay-ports-$grant_a"
printf '%s\n' "$fail_args" 1 >"$tmp/sudo-fail-command"
run_tty "a failed second receiver rule stops apply" 1 apply airplay-ports
check "the second rule reached the fault" grep -qxF "$fail_args" "$tmp/sudo-refused"
check "only the first receiver rule and SSH remain" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 2
check "the partial grant retains its ID" grep -qxF "ufw-id=$grant_a" "$records/airplay-ports"
check "the partial grant needs setup" test "$(step_state airplay-ports)" == "needed setup"
run_tty "undo the partial receiver grant" 0 undo airplay-ports
check "the partial undo leaves only SSH" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 1
printf '%s\n' "$grant_b" >"$root/proc/sys/kernel/random/uuid"
run_tty "apply a fresh receiver grant in the same boot" 0 apply airplay-ports
check "a new grant gets a new ID" grep -qxF "ufw-id=$grant_b" "$records/airplay-ports"

fresh; ufw_fixture yes
foreign_comment="comment=$(printf 'vgs-airplay-ports-%s' "$grant_a" | od -An -v -tx1 | tr -d ' \n')"
ufw_user_rule "### tuple ### allow udp 7011 0.0.0.0/0 any 192.168.0.0/16 in $foreign_comment"
run_tty "an unrecorded rule blocks receiver setup even with a matching comment" 1 apply airplay-ports
check "no receiver rule was added" test "$(grep -c '^### tuple ### ' "$hotspot_rules")" == 2
check "no receiver record was adopted" test ! -e "$records/airplay-ports"
place "$source_file"; fresh
mkdir -p "$root/sys/class/ieee80211/phy0"
check "a radio without iw reads absent" test "$(step_state wifi-hotspot)" == "absent iw-missing"
fresh; hotspot_fixture single-radio
check "a single-radio card without UFW is ready" test "$(step_state wifi-hotspot)" == "ready single-radio"
ufw_fixture yes
check "a single-radio card with UFW active is denied" test "$(step_state wifi-hotspot)" == "denied single-radio-firewall"
run "apply refuses a single-radio card with UFW active" 1 "vgs-system: refused: state=denied reason=single-radio-firewall step=wifi-hotspot" apply wifi-hotspot
check "the refused single-radio start runs no sudo" no_sudo
fresh; hotspot_fixture concurrent
check "a concurrent card needs the hotspot interface" test "$(step_state wifi-hotspot)" == "needed setup"
printf '0 9 0x5 AP\n' >"$tmp/iw-ap"; mkdir -p "$root/sys/class/net/vgs-ap0"
check "an unrecorded vgs-ap0 reads foreign" test "$(step_state wifi-hotspot)" == "denied interface-foreign"
fresh; hotspot_fixture concurrent; ufw_fixture no
cp -- "$hotspot_rules" "$tmp/rules-before"
run_tty "apply adds the hotspot interface" 0 apply wifi-hotspot
check "the interface is added after its record names the radio" grep -qx 'dev wlan0 interface add vgs-ap0 type __ap' "$tmp/iw.log"
check "the record holds the added interface's identity" holds_text "$records/wifi-hotspot" "uid=$uid"$'\n'"boot=$boot_a"$'\n'"phy=0"$'\n'"ifindex=7"$'\n'"wdev=0x2"
check "the owned interface reads ready" test "$(step_state wifi-hotspot)" == "ready configured"
check "inactive UFW gets no rule" cmp -s -- "$tmp/rules-before" "$hotspot_rules"
check "inactive UFW is never called" test ! -e "$tmp/ufw.log"
fresh; hotspot_fixture concurrent; ufw_fixture yes
run_tty "apply with UFW active adds the hotspot rules" 0 apply wifi-hotspot
check "UFW gains the four hotspot rules" test "$(owned_rules)" == 4
check "the hotspot rules apply only on vgs-ap0" test "$(grep -c '^### tuple ###' "$hotspot_rules")" == 5
check "the user's rules stay after apply" user_rules_kept
check "the recorded UFW state reads ready" test "$(step_state wifi-hotspot)" == "ready configured"
run_tty "undo removes the hotspot" 0 undo wifi-hotspot
check "undo deletes the owned interface" test ! -e "$root/sys/class/net/vgs-ap0"
check "undo deletes every owned UFW rule" test "$(owned_rules)" == 0
check "undo leaves the user's rules" user_rules_kept
check "undo drops the record" test ! -e "$records/wifi-hotspot"
fresh; hotspot_fixture concurrent
run_tty "apply before the interface is replaced" 0 apply wifi-hotspot
printf '0 8 0x3 AP\n' >"$tmp/iw-ap"; rm -f -- "${tmp:?}/iw.log"
run "undo refuses an interface VGS did not add" 1 "vgs-system: refused: interface=foreign" undo wifi-hotspot
check "the foreign interface stays" test -e "$root/sys/class/net/vgs-ap0"
check "the refused undo never deletes an interface" test "$(grep -c ' del$' "$tmp/iw.log" || true)" == 0
check "the refused undo keeps the record" test -e "$records/wifi-hotspot"
# ENABLED is UFW's boot flag, and `ufw enable` starts the chains without
# ufw.service, so only an active unit confirms the live state.
fresh; hotspot_fixture single-radio; ufw_fixture yes; rm -f -- "${tmp:?}/units/ufw.service.active"
check "enabled UFW without an active unit reads unreadable" test "$(step_state wifi-hotspot)" == "unknown firewall-unreadable"
fresh; hotspot_fixture concurrent; touch "$tmp/units/firewalld.service.active"
check "running firewalld refuses the hotspot" test "$(step_state wifi-hotspot)" == "denied firewalld-active"
fresh; hotspot_fixture single-radio; touch "$tmp/units/firewalld.service.unreadable"
check "an unanswered firewalld query reads unreadable" test "$(step_state wifi-hotspot)" == "unknown firewall-unreadable"
# The UFW report decides before any change.
fresh; hotspot_fixture concurrent; ufw_fixture yes; printf 'Regeln:\n' >"$tmp/ufw-show-header"
run_tty "apply refuses an unreadable UFW report" 1 apply wifi-hotspot
check "the unreadable report refuses as unreadable" out_has 'vgs-system: refused: firewall=unreadable'
check "the unreadable report changes no UFW rule" test "$(grep -cv -e '^status$' -e '^show added$' "$tmp/ufw.log" || true)" == 0
check "the unreadable report adds no interface" test ! -e "$root/sys/class/net/vgs-ap0"
# A user's rule with an owned rule's selector conflicts before any change,
# whatever its action or address family: `show added` prints IPv4 and IPv6
# wildcards alike.
for user_rule in '### tuple ### deny udp 67 0.0.0.0/0 any 0.0.0.0/0 in_vgs-ap0' "### tuple ### allow udp 67 ::/0 any ::/0 in_vgs-ap0 $user_comment"; do
  fresh; hotspot_fixture concurrent; ufw_fixture yes; ufw_user_rule "$user_rule"
  run_tty "apply refuses a user's rule on the DHCP selector: ${user_rule:14:24}" 1 apply wifi-hotspot
  check "the conflict names the DHCP rule: ${user_rule:14:24}" out_has 'vgs-system: refused: firewall=conflict rule=dhcp'
  check "the conflict changes no UFW rule or interface: ${user_rule:14:24}" test "$(grep -cv -e '^status$' -e '^show added$' "$tmp/ufw.log" || true) $(test -e "$root/sys/class/net/vgs-ap0" && echo added)" == "0 "
  check "the user's rule stays: ${user_rule:14:24}" grep -qxF -- "$user_rule" "$hotspot_rules"
done
fresh; hotspot_fixture concurrent; ufw_fixture yes
run_tty "apply before an IPv6 rule shares the DHCP selector" 0 apply wifi-hotspot
ufw_user_rule "### tuple ### allow udp 67 ::/0 any ::/0 in_vgs-ap0 $user_comment"
run_tty "undo refuses an ambiguous DHCP selector" 1 undo wifi-hotspot
check "the ambiguous undo names the DHCP rule" out_has 'vgs-system: refused: firewall=conflict rule=dhcp'
check "the ambiguous undo keeps the record and every owned rule" test "$(test -e "$records/wifi-hotspot" && echo kept) $(owned_rules)" == "kept 4"
# Undo keeps the record until the owned rules are confirmed gone.
fresh; hotspot_fixture concurrent; ufw_fixture yes
run_tty "apply before UFW's report becomes unreadable" 0 apply wifi-hotspot
printf 'Regeln:\n' >"$tmp/ufw-show-header"
run_tty "undo refuses an unreadable UFW report" 1 undo wifi-hotspot
check "the unconfirmed cleanup keeps the record" test -e "$records/wifi-hotspot"
check "the unconfirmed cleanup keeps the owned rules" test "$(owned_rules)" == 4
# An unreadable identity is not a foreign interface.
fresh; hotspot_fixture concurrent
run_tty "apply before iw stops answering" 0 apply wifi-hotspot
touch "$tmp/iw-info-fail"
check "an unreadable interface identity reads unknown" test "$(step_state wifi-hotspot)" == "unknown radio-unreadable"
run "undo refuses an unreadable interface identity" 1 "vgs-system: refused: interface=unreadable" undo wifi-hotspot
check "the unreadable undo keeps the interface and the record" test -e "$root/sys/class/net/vgs-ap0" -a -e "$records/wifi-hotspot"
fresh; hotspot_fixture concurrent; ufw_fixture yes; touch "$tmp/iw-info-fail"
run_tty "apply refuses an added interface it cannot identify" 1 apply wifi-hotspot
check "the plan shown before consent holds the rollback" grep -qxF -- "sudo $(p iw) dev vgs-ap0 del" <(shown_commands)
check "the unidentified interface is removed in the same apply" test ! -e "$root/sys/class/net/vgs-ap0"
check "the rollback comes before any UFW change" test "$(grep -cv -e '^status$' -e '^show added$' "$tmp/ufw.log" || true)" == 0
check "the record claims no unidentified interface" test "$(grep -c '^ifindex=' "$records/wifi-hotspot" || true)" == 0

place "$source_file"; fresh
for verb in apply undo; do
  run "the retired engine step refuses $verb" 2 "vgs-system: refused: step=voxtype-engine" "$verb" voxtype-engine
done
check "the retired engine step grants no sudo access" no_sudo

# The fixed Fedora step changes only its VGS COPR. The third-party engine
# repository remains enabled because it supplies cpptrace.
place "$source_file"; fresh
fedora_os_release="$tmp/fedora-os-release"
printf 'ID=fedora\n' >"$fedora_os_release"
cat >"$bin/dnf" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/dnf.log"
case "\$*" in
  'repolist --enabled')
    [ ! -e "$tmp/repo-unreadable" ] || exit 42
    echo 'repo id repo name'
    echo 'copr:copr.fedorainfracloud.org:errornointernet:quickshell third-party'
    [ ! -e "$tmp/vgs-repository" ] || echo 'copr:copr.fedorainfracloud.org:vanillagreen:vgshell VGS'
    exit 0 ;;
  'copr enable vanillagreen/vgshell')
    [ -e "$records/vgs-quickshell-repository" ] || exit 64
    printf 'Enable this repository? [y/N] '
    read -r answer || exit 66
    [ "\$answer" = y ] || exit 0
    [ ! -e "$tmp/copr-fail" ] || exit 42
    touch "$tmp/vgs-repository" ;;
  'copr disable vanillagreen/vgshell') rm -f -- "${tmp:?}/vgs-repository" ;;
  *) exit 64 ;;
esac
EOF
chmod +x "$bin/dnf"
mv "$vgs/bin/vgshell" "$vgs/bin/vgshell-real"
printf '#!/bin/sh\nexec %s -rm %s -c %s sh %s %s "$@"\n' "$unshare_bin" "$sh_bin" "$(printf '%q' "$nixos_mount_script")" "$fedora_os_release" "$vgs/bin/vgshell-real" >"$vgs/bin/vgshell"
chmod +x "$vgs/bin/vgshell"
row_env=(env -i HOME="$tmp/home" PATH="$bin:$caller:/usr/bin:/bin" LANG=C.UTF-8)
check "third-party COPR alone needs the VGS repository" test "$(step_state vgs-quickshell-repository)" == 'needed repository-disabled'
touch "$tmp/repo-unreadable"
check "an unreadable repository probe is unknown" test "$(step_state vgs-quickshell-repository)" == 'unknown repositories-unreadable'
rm -- "${tmp:?}/repo-unreadable"
printf '1\n' >"$tmp/gum-answer"
run_tty "declining repository setup leaves it disabled" 1 apply vgs-quickshell-repository
check "declined repository setup writes no record" test ! -e "$records/vgs-quickshell-repository"
printf '0\n' >"$tmp/gum-answer"
TTY_INPUT=n run_tty "declining COPR confirmation leaves setup incomplete" 1 apply vgs-quickshell-repository
check "declined COPR confirmation keeps the repository disabled" test ! -e "$tmp/vgs-repository"
check "declined COPR confirmation does not read ready" test "$(step_state vgs-quickshell-repository)" == 'needed repository-disabled'
touch "$tmp/copr-fail"
TTY_INPUT=y run_tty "failed COPR setup returns its error" 1 apply vgs-quickshell-repository
check "failed COPR setup keeps its change record" holds_text "$records/vgs-quickshell-repository" "uid=$uid"$'\n''enabled=1'
rm -- "${tmp:?}/copr-fail"
TTY_INPUT=y run_tty "repository setup resumes after failure" 0 apply vgs-quickshell-repository
check "the VGS repository becomes enabled" test "$(step_state vgs-quickshell-repository)" == 'ready repository-enabled'
cp "$tmp/dnf.log" "$tmp/dnf-before"
run "already enabled repository needs no terminal" 0 '' apply vgs-quickshell-repository
check "already enabled setup runs no additional root command" test "$(grep -c '^copr enable ' "$tmp/dnf.log")" == "$(grep -c '^copr enable ' "$tmp/dnf-before")"
run_tty "undo disables the recorded VGS repository" 0 undo vgs-quickshell-repository
check "repository undo drops its record" test ! -e "$records/vgs-quickshell-repository"
touch "$tmp/vgs-repository"
run "undo preserves a pre-existing repository" 0 '' undo vgs-quickshell-repository
check "unrecorded VGS repository stays enabled" test -e "$tmp/vgs-repository"
check "no step disables the third-party repository" test "$(grep -c '^copr disable errornointernet/' "$tmp/dnf.log" || true)" == 0

control copr-terminal-input 'then input=/dev/tty; shift;' 'then input=/dev/null; shift;'
rm -f -- "${tmp:?}/vgs-repository"
TTY_INPUT=y run_tty "control: null input prevents accepted COPR setup" 1 apply vgs-quickshell-repository
check "control: the repository command reports EOF" out_has 'command=failed exit=66'
check "control: null input keeps the repository disabled" test ! -e "$tmp/vgs-repository"

rows_done "$suite"
