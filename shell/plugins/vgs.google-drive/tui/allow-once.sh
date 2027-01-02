#!/usr/bin/env bash
# The runner owns the pair lock throughout the review and the question.
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
unset VGS_TUI_UNATTENDED
if [[ $# == 3 && $1 == --confirm ]]; then
  [[ -t 0 && -t 1 && $2 =~ ^[0-9]+$ && $3 =~ ^[0-9]+$ && ( $2 != 0 || $3 != 0 ) ]] || exit 2
  exec 2>&1
  drive=files
  local_files=files
  if [[ $2 == 1 ]]; then drive='file'; fi
  if [[ $3 == 1 ]]; then local_files='file'; fi
  if [[ $2 == 0 ]]; then
    removals="$3 $local_files from this computer"
  elif [[ $3 == 0 ]]; then
    removals="$2 $drive from Google Drive"
  else
    removals="$2 $drive from Google Drive and $3 $local_files from this computer"
  fi
  vgs_tui_confirm "Remove $removals and sync this pair once? Keep both folders unchanged on every computer until the sync finishes. Say yes only if every removal is right." --default=false
  exit
fi

log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 2 && $1 =~ ^[a-z0-9][a-z0-9-]{0,31}$ && $2 =~ ^[0-9a-f]{64}$ ]] ||
  vgs_tui_refuse "$log" 2 "google-drive: refused: allow=arguments" "Open Allow once from the list of files in Google Drive." || exit
vgs_tui_header "Allow once" "These files would be removed from the places shown. The usual limit returns for the next sync."
if "$runner" allow-once --pair "$1" --digest "$2" 2>>"$log"; then
  exit 0
fi
refusal="$(grep '^google-drive: refused: allow=' -- "$log" | tail -n 1)" || refusal=""
case "${refusal#google-drive: refused: allow=}" in
  changed) sentence="The list changed. VGS stopped before syncing. Review the new list in Google Drive." ;;
  busy) sentence="Another sync or setup holds this folder pair. Wait for it to finish, then review the list again." ;;
  not-stopped) sentence="This pair is no longer stopped at the deletion limit. Check its current state in Google Drive." ;;
  paused) sentence="This pair is paused. Resume it in Google Drive, then review the list again." ;;
  binding) sentence="VGS could not verify the account or folders. Check the sign-in and both folders before trying again." ;;
  credentials) sentence="VGS could not read the Google Drive keys or sign-in. Check the keyring and Google account in Settings." ;;
  ambiguous) sentence="VGS could not identify every file by name. Check for duplicate or unclear names in both folders, then review the list again." ;;
  incomplete) sentence="VGS could not verify the whole list of removals. Compare both folders and review the list again." ;;
  all-files) sentence="This sync would remove every file in a folder. Restore the files you want to keep before trying again." ;;
  preview-failed) sentence="VGS could not preview the changes. Check the connection and access to both folders, then try again." ;;
  confirmation|terminal) sentence="VGS could not finish the review or get your approval. Open Allow once again from Google Drive to review the files." ;;
  *) sentence="The sync could not finish. Files may have changed. Compare both folders and check Google Drive before trying again." ;;
esac
vgs_tui_failed "$log" "$sentence"
exit 1
