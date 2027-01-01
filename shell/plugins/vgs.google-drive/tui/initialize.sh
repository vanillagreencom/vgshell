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
pairs="$(vgs_tui_logged "$log" "$runner" pairs --lines)" ||
  { vgs_tui_failed "$log" "VGS could not read the folder pairs."; exit 1; }
ids=()
labels=()
while IFS=$'\t' read -r id label; do
  [[ -n $id ]] || continue
  ids+=("$id")
  labels+=("$label ($id)")
done <<<"$pairs"
[[ ${#ids[@]} -gt 0 ]] ||
  vgs_tui_refuse "$log" 1 "google-drive: refused: pairs=empty" "Add a folder pair first." || exit
selected="${1:-}"
if [[ -z $selected ]]; then
  chosen="$(vgs_tui_choose -- "${labels[@]}")" || exit 130
  for index in "${!labels[@]}"; do [[ ${labels[index]} != "$chosen" ]] || selected="${ids[index]}"; done
fi
found=false
for id in "${ids[@]}"; do [[ $id != "$selected" ]] || found=true; done
[[ $found == true ]] ||
  vgs_tui_refuse "$log" 1 "google-drive: refused: pair=unknown" "This folder pair no longer exists." || exit
# Keep stdout on the terminal: the runner shows roots and old evidence;
# rclone's preview goes to the visible terminal.
if "$runner" initialize --pair "$selected" 2>>"$log"; then
  vgs_tui_success "The setup is over. If you canceled, no file was changed."
  exit 0
fi
vgs_tui_failed "$log" "Sync is still stopped for this folder. Follow the explanation above, then try setup again."
exit 1
