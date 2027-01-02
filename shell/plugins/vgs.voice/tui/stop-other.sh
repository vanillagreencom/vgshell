#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
# shellcheck source=/dev/null
source "${VGS_TUI_LIB%/*}/voxtype.sh"
vgs_voxtype_require

# Another voxtype holds the place the core's own voxtype daemon needs. When
# the voxtype user unit runs, this screen turns it off and, when it is the
# user's own file, the one `voxtype setup systemd` writes, removes it; a
# unit a package installed is turned off and kept. voxtype-bin ships such a
# unit, so a loaded unit that does not run says nothing about the voxtype
# that does: then no unit or file changes, and the screen only reads
# whether a daemon still answers. The service has the core start its
# daemon again once the run ends with code 0. Refusals and failures, one
# keyed line on stderr first, exit 1:
#   vgs-voice: refused: unit=unread    systemctl cannot answer
#   vgs-voice: refused: unit=not-running load=<LoadState> active=<ActiveState> daemon=<elsewhere|unread>
#                                      no unit runs it, and a daemon still
#                                      answers or cannot be read
#   vgs-voice: failed: disable=<unit>, remove=<path> or reload
unit="voxtype.service"
user_units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
vgs_tui_header "Stop the other dictation program" "VGS can then start its own."

shown=""
if ! shown="$(systemctl --user show "$unit" --property=LoadState,ActiveState,FragmentPath)"; then
  printf 'vgs-voice: refused: unit=unread\n' >&2
  vgs_tui_error "VGS could not read your voxtype service. Press Stop it again."
  exit 1
fi
load=""
active=""
fragment=""
while IFS='=' read -r key value; do
  case "$key" in
    LoadState) load="$value" ;;
    ActiveState) active="$value" ;;
    FragmentPath) fragment="$value" ;;
  esac
done <<<"$shown"
service_runs=false
if [[ $load == loaded && -n $fragment ]]; then
  case "$active" in
    active | activating | reloading) service_runs=true ;;
  esac
fi

# Status can say stopped while a daemon still holds the lock. Use the
# same public PID reading as the core (voxtype 2.0.0 src/setup/binary.rs).
if [[ $service_runs != true ]]; then
  daemon="$(voxtype info variants --json 2>/dev/null | vgs_voxtype_judge "${VGS_TUI_LIB%/bin/lib/tui.sh}" ownership 2>/dev/null)" || daemon=unread
  if [[ $daemon == absent ]]; then
    vgs_tui_success "The other program is stopped. VGS starts its own now."
    exit 0
  fi
  printf 'vgs-voice: refused: unit=not-running load=%s active=%s daemon=%s\n' "${load:-none}" "${active:-none}" "$daemon" >&2
  if [[ $daemon == unread ]]; then
    vgs_tui_error "VGS could not tell whether the other dictation program is running. Press Stop it again."
  else
    vgs_tui_error "The other dictation program was not started by its service, so VGS cannot stop it. Close it, then press Stop it again."
  fi
  exit 1
fi

# Only the file directly in the user's own unit directory is the user's to
# remove; any other path is a package's or an administrator's.
own=false
[[ ${fragment%/*} == "$user_units" ]] && own=true
question="Stop the other dictation program?"
if [[ $own == true ]]; then
  question="Stop the other dictation program and delete its file?"
  vgs_tui_step "Found in $fragment"
  printf '%s\n' "You added this service yourself. VGS stops it, turns it off and deletes this file. You cannot undo this."
else
  vgs_tui_step "Found in $fragment"
  printf '%s\n' "It came with a package. VGS stops it, and it does not start again when you log in. The file stays."
fi

status=0
vgs_tui_confirm "$question" || status=$?
case "$status" in
  0) ;;
  1) exit 0 ;;
  *) exit "$status" ;;
esac

if ! systemctl --user disable --now "$unit"; then
  printf 'vgs-voice: failed: disable=%s\n' "$unit" >&2
  vgs_tui_error "VGS could not stop the other dictation program. Press Stop it again."
  exit 1
fi
if [[ $own == true ]]; then
  if ! rm -f -- "$fragment"; then
    printf 'vgs-voice: failed: remove=%s\n' "$fragment" >&2
    vgs_tui_error "VGS stopped the other dictation program but could not remove its service file. Check the file permissions before removing it yourself."
    exit 1
  fi
  if ! systemctl --user daemon-reload; then
    printf 'vgs-voice: failed: reload\n' >&2
    vgs_tui_error "VGS stopped the other dictation program but could not reload your services. Log out and back in to reload them."
    exit 1
  fi
fi
vgs_tui_success "The other program is stopped. VGS starts its own now."
