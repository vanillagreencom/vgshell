#!/usr/bin/env bash
# initialize.sh [PAIR-ID]: the declared two-way initialization TUI.
# The runner owns comparison, preview, confirmation and the inherited pair
# lock. This script only selects a listed pair and opens that operation.
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# -le 1 ]] || vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=pair-id" "Open Set up two-way sync from the Google Drive page." || exit
vgs_tui_header "Set up two-way sync" \
  "VGS compares both folders and shows you what it will change before you confirm." \
  "Do not change these folders meanwhile, also not on other computers. A paused pair stays paused."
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
ids=()
labels=()
while IFS=$'\t' read -r id label; do
  [[ -n $id ]] || continue
  ids+=("$id")
  labels+=("$label ($id)")
done <<<"$pairs"
[[ ${#ids[@]} -gt 0 ]] ||
  vgs_tui_refuse "$log" 1 "google-drive: refused: pairs=empty" "There are no folder pairs to set up. Select Add a folder pair on the Google Drive page in Settings." || exit
selected="${1:-}"
if [[ -z $selected ]]; then
  chosen="$(vgs_tui_choose -- "${labels[@]}")" || exit 130
  for index in "${!labels[@]}"; do [[ ${labels[index]} != "$chosen" ]] || selected="${ids[index]}"; done
fi
found=false
for id in "${ids[@]}"; do [[ $id != "$selected" ]] || found=true; done
[[ $found == true ]] ||
  vgs_tui_refuse "$log" 1 "google-drive: refused: pair=unknown" "This folder pair no longer exists. Reopen Google Drive settings to see the current list." || exit
# Keep stdout on the terminal: the runner shows roots and old evidence;
# rclone's preview goes to the visible terminal.
if "$runner" initialize --pair "$selected" 2>>"$log"; then
  vgs_tui_success "The setup is over. If you canceled, no file was changed."
  exit 0
else
  status=$?
fi
refusal="$(grep '^google-drive: refused: ' -- "$log" | tail -n 1)" || refusal=""
case "${refusal#google-drive: refused: }" in
  "initialize="*) sentence="Two-way setup stopped. Files may have changed. Follow the explanation above and compare both folders before trying again." ;;
  pair=unknown) sentence="This folder pair no longer exists. Reopen Google Drive settings to see the current list." ;;
  pairs-file=unreadable-*) sentence="The folder pair list became unreadable during setup. Check access to the list file, then try again." ;;
  pairs-file=not-json|pairs-file=shape|"pair="*" rule="*) sentence="The folder pair list became invalid during setup. Use Start the list again on the Google Drive page in Settings." ;;
  runtime-dir=unset) sentence="Setup stopped because the session folder is missing. Sign out of this computer and back in, then try again." ;;
  state-lock=timeout) sentence="VGS waited too long for access to the sync records. Check both folders and the setup state before trying again." ;;
  "flock=failed "*) sentence="VGS could not lock the sync records. Check access to the session folder, then review both folders before trying again." ;;
  *)
    if [[ $status == 75 ]]; then
      sentence="This folder pair is busy. Wait for the other sync or setup to finish, then try again."
    else
      sentence="Two-way setup stopped. The cause is unknown. Files may have changed. Compare both folders before trying again."
    fi ;;
esac
vgs_tui_failed "$log" "$sentence"
exit 1
