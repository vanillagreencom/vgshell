#!/usr/bin/env bash
# The vgs.google-drive `remove-pair` floating TUI: removes the folder pair
# ID names after a yes, through the runner's `pair-remove`, which deletes
# no file. A folder pair row's Remove on the Settings page opens it with
# the pair's id: one argument of 1 to 256 characters with no control
# character. An ID the runner does not list is refused. Keyed lines go to
# the Google Drive setup log; the screen shows a plain sentence.
#
#   remove-pair.sh ID
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 1 && ${#1} -ge 1 && ${#1} -le 256 && $1 != *[[:cntrl:]]* ]] ||
  vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=pair-id" "Use Remove beside a folder pair in Google Drive settings." || exit
id="$1"
vgs_tui_header "Remove a folder pair" "Your files stay here and on Google Drive."
if ! pairs="$(vgs_tui_logged "$log" "$runner" pairs --lines)"; then
  refusal="$(grep '^google-drive: refused: ' -- "$log" | tail -n 1)" || refusal=""
  case "${refusal#google-drive: refused: }" in
    "pairs=invalid pairs-file=unreadable-"*) sentence="VGS could not read the folder pair list. Check access to the list file, then try again." ;;
    "pairs=invalid "*) sentence="The folder pair list is invalid. Use Start the list again on the Google Drive page in Settings to keep the old list and make an empty one." ;;
    runtime-dir=unset) sentence="VGS could not read the folder pairs because the session folder is missing. Sign out of this computer and back in, then try again." ;;
    state-lock=timeout) sentence="VGS waited too long for access to the sync records. Wait for other Google Drive tasks to finish, then try again." ;;
    *) sentence="VGS could not read the folder pairs. The cause is unknown. Check the list in Google Drive settings before trying again." ;;
  esac
  vgs_tui_failed "$log" "$sentence"
  exit 1
fi
# Each line is `<id>\t<label>`.
label=""
while IFS=$'\t' read -r listed name; do [[ $listed != "$id" ]] || label="$name"; done <<<"$pairs"
[[ -n $label ]] || vgs_tui_refuse "$log" 1 "google-drive: refused: pair=unknown id=${id//[^abcdefghijklmnopqrstuvwxyz0123456789-]/?}" "This folder pair no longer exists. Reopen Google Drive settings to see the current list." || exit
vgs_tui_step "$label"
status=0
vgs_tui_confirm "Remove this folder pair? Its files stay." || status=$?
case "$status" in
  0) ;;
  1) exit 0 ;;
  *) exit "$status" ;;
esac
logged="$(stat -c %s -- "$log" 2>/dev/null)" || logged=0
if ! vgs_tui_logged "$log" "$runner" pair-remove "$id" >>"$log"; then
  refusal="$(tail -c "+$((logged + 1))" -- "$log" | grep '^google-drive: refused: ' | tail -n 1)" || refusal=""
  case "${refusal#google-drive: refused: }" in
    pair=unknown) sentence="This folder pair no longer exists. Reopen Google Drive settings to see the current list." ;;
    "pairs=invalid pairs-file=unreadable-"*) sentence="VGS could not remove the pair because the list became unreadable. Check access to the list file, then try again." ;;
    "pairs=invalid "*) sentence="VGS could not remove the pair because the list became invalid. Use Start the list again on the Google Drive page in Settings." ;;
    state-lock=timeout) sentence="VGS waited too long for access to the sync records. Wait for other Google Drive tasks to finish, then try again." ;;
    *) sentence="The pair may have been removed. The cause is unknown. Check the list in Google Drive settings before trying again." ;;
  esac
  vgs_tui_failed "$log" "$sentence" "Your files stay here and on Google Drive. VGS stops syncing this pair when it leaves the list."
  exit 1
fi
vgs_tui_success "VGS no longer syncs this folder pair. Its files stay."
