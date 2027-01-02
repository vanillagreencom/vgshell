#!/usr/bin/env bash
# The vgs.google-drive `reset-pairs` floating TUI: after a yes, keeps a
# damaged folder pair list beside a new empty list through the runner's
# `pairs-reset`. Keyed lines go to the Google Drive setup log; the screen
# shows a plain sentence.
#
#   reset-pairs.sh
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=none" "Open Start the folder pair list again from the Google Drive page in Settings." || exit

vgs_tui_header "Start the folder pair list again" "VGS makes an empty list and keeps the damaged one beside it." \
  "None of your files are deleted. Add your folder pairs again afterwards."
status=0
vgs_tui_confirm "Start the folder pair list again?" || status=$?
case "$status" in
  0) ;;
  1) exit 0 ;;
  *) exit "$status" ;;
esac

logged="$(stat -c %s -- "$log" 2>/dev/null)" || logged=0
answer=""
if answer="$(vgs_tui_logged "$log" "$runner" pairs-reset)"; then
  printf '%s\n' "$answer" >>"$log"
  kept="${answer#reset=}"
  [[ $kept != "$answer" && -n $kept ]] || kept="the damaged file"
  vgs_tui_success "VGS kept $kept and started an empty folder pair list."
  exit 0
fi
refusal="$(tail -c "+$((logged + 1))" -- "$log" | grep '^google-drive: refused: ' | tail -n 1)" || refusal=""
case "$refusal" in
  "google-drive: refused: pairs=valid") vgs_tui_success "The list is fine. Nothing was changed." ;;
  "google-drive: refused: kept=exists") vgs_tui_failed "$log" "The backup name already exists. VGS kept the current list. Wait a moment, then try again."; exit 1 ;;
  "google-drive: refused: state-lock=timeout") vgs_tui_failed "$log" "VGS waited too long for access to the sync records. Wait for other Google Drive tasks to finish, then try again."; exit 1 ;;
  *) vgs_tui_failed "$log" "VGS could not confirm the new list. The cause is unknown." \
    "VGS may have moved the old list or started a new one. Your files stay here and on Google Drive." \
    "Check the list in Google Drive settings before trying again."; exit 1 ;;
esac
