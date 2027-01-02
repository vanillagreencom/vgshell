#!/usr/bin/env bash
# Signs out of Google Drive. The runner's `sign-out` clears the token from
# the keyring after a yes. The client ID, client secret and every file stay.
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=none" "Use Sign out in Google Drive settings." || exit
vgs_tui_header "Sign out of Google Drive" "Nothing is synced until you sign in again." \
  "Your files stay on this computer and on Google Drive."
status=0
vgs_tui_confirm "Sign out of Google Drive?" || status=$?
case "$status" in
  0) ;;
  1) exit 0 ;;
  *) exit "$status" ;;
esac
logged="$(stat -c %s -- "$log" 2>/dev/null)" || logged=0
if vgs_tui_logged "$log" "$runner" sign-out >>"$log"; then
  vgs_tui_success "Google Drive is signed out."
  exit 0
fi
refusal="$(tail -c "+$((logged + 1))" -- "$log" | grep '^google-drive: refused: ' | tail -n 1)" || refusal=""
case "${refusal#google-drive: refused: }" in
  "credential=locked account=token") sentence="Your keyring is locked. VGS could not remove the sign-in. Sync may continue. Unlock the keyring, then try again." ;;
  "clear=failed "*) sentence="The keyring could not clear the Google sign-in. VGS may still sync your folders. Check that the keyring opens, then try Sign out again." ;;
  "sign-out=incomplete presence=present account=token") sentence="The Google sign-in is still in the keyring. VGS may still sync your folders. Unlock the keyring, then try Sign out again." ;;
  "sign-out=incomplete presence=unavailable account=token") sentence="VGS could not check whether the sign-in was removed. Sync may continue. Check the sign-in on the Google Drive page in Settings before trying again." ;;
  state-lock=timeout) sentence="VGS waited too long for access to the sync records. The sign-in may already be gone. Check Google account in Google Drive settings before trying again." ;;
  *) sentence="VGS could not confirm sign-out. The cause is unknown. VGS may still sync your folders. Check Google account in Google Drive settings before trying again." ;;
esac
vgs_tui_failed "$log" "$sentence" "Sign out removes the saved sign-in. Your Google Cloud keys, folder pairs and files stay."
exit 1
