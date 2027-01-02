#!/usr/bin/env bash
# The vgs.automations `linger` floating TUI: says whether systemd keeps your
# user manager, and so your automations' timers, running while you are
# logged out, and offers to turn that on with `loginctl enable-linger`.
# systemd-logind's polkit policy lets a user in an active session set their
# own lingering without a password; where the local policy asks for one,
# loginctl asks for it in this terminal.
#
#   linger.sh
#
# Exits 0 when lingering is on, or the user declined; loginctl's status
# when it fails. Outside the presenter, `automations: refused: tui=missing`
# exits 2. In the window, an argument exits 2 and a missing or unreadable
# loginctl answer exits 1.
set -Eeuo pipefail

refuse() { # STATUS FIRST_LINE [ENGLISH...]
  local status="$1"
  if [[ -z ${VGS_TUI_LIB:-} ]]; then
    printf 'automations: refused: %s\n' "$2" >&2
  else
    case "$2" in
      loginctl=missing) printf 'Automations cannot run while you are logged out on this system.\n' >&2 ;;
      linger=unreadable*) printf 'VGS could not read whether automations run while you are logged out. Check the login service, then try again.\n' >&2 ;;
      *) printf 'This setup request is invalid. Open Automations and try again.\n' >&2 ;;
    esac
  fi
  exit "$status"
}

[[ -n ${VGS_TUI_LIB:-} ]] || refuse 2 "tui=missing" "run this through the vgs.automations floating TUI, which sets VGS_TUI_LIB"
# shellcheck source=SCRIPTDIR/../../../../bin/lib/tui.sh
source "$VGS_TUI_LIB"
[[ $# -eq 0 ]] || refuse 2 "argument=$1" "usage: linger.sh"
command -v loginctl >/dev/null || refuse 1 "loginctl=missing" "Automations cannot run while you are logged out on this system."

user="$(id -un)"
status=0
state="$(loginctl show-user "$user" --property=Linger --value)" || status=$?
[[ $status == 0 ]] || refuse 1 "linger=unreadable exit=$status" "Could not check whether automations can run while you are logged out."

vgs_tui_header "Automations while logged out"
if [[ $state == yes ]]; then
  vgs_tui_step "Automations can run while you are logged out."
  exit 0
fi
vgs_tui_step "Automations run only while you are logged in."
vgs_tui_text "Other background services of $user then also keep running after you log out."
if ! vgs_tui_confirm "Allow automations to run while $user is logged out?"; then
  vgs_tui_step "Automations still run only while you are logged in."
  exit 0
fi
loginctl enable-linger "$user" || {
  status=$?
  vgs_tui_error "VGS could not confirm that automations will run while you are logged out. Check the login service, then open this setup again."
  exit "$status"
}
vgs_tui_step "Automations can run while you are logged out."
