#!/usr/bin/env bash
# Google consent for the stored client keys' OAuth client: the runner's `authorize`
# opens Google's page in the browser through rclone and stores the token it
# returns in the keyring. The token never reaches this script, the screen or
# the log. Keyed lines go to the Google Drive setup log; the screen shows a
# plain sentence.
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=none" "Use Sign in to Google in Google Drive settings." || exit
vgs_tui_header "Sign in to Google" "With two-way sync, files that you delete here go to the trash of Google Drive." \
  "VGS can then read and change the files in your Google Drive. It syncs only your folder pairs." \
  "The sign-in is saved in your keyring."
vgs_tui_step "Finish in your browser. Come back when it says that you can close the tab."
logged="$(stat -c %s -- "$log" 2>/dev/null)" || logged=0
if vgs_tui_logged "$log" "$runner" authorize >>"$log"; then
  vgs_tui_success "You are signed in to Google."
  exit 0
fi
refusal="$(tail -c "+$((logged + 1))" -- "$log" | grep '^google-drive: refused: ' | tail -n 1)" || refusal=""
case "${refusal#google-drive: refused: }" in
  "credential=absent account=client-id") sentence="The client ID is missing. Add it on the Google Drive page in Settings, then sign in again." ;;
  "credential=absent account=client-secret") sentence="The client secret is missing. Add it on the Google Drive page in Settings, then sign in again." ;;
  "credential=locked "*) sentence="Your keyring is locked. Unlock it, then try again." ;;
  "credential=secret-tool-timeout "*) sentence="Sign-in stopped because the keyring did not answer in time. Wait for it to open, then try again." ;;
  "credential=secret-tool-failed "*) sentence="VGS could not read the Google Drive keys. The keyring returned an error. Check that it opens, then try again." ;;
  "authorize=failed "*) sentence="The sign-in program stopped before it finished. Check that your browser opens and you can reach Google, then try again." ;;
  authorize=no-token) sentence="Google did not finish the sign-in. Try again, and allow access in the browser." ;;
  "clear=failed "*) sentence="VGS could not clear the previous sign-in from the keyring. Check that it opens, then sign in again." ;;
  "store=failed account=token") sentence="VGS could not save the new sign-in in the keyring. You are signed out. Check that the keyring opens. Sign in again." ;;
  state-lock=timeout) sentence="VGS waited too long for access to the sync records. Your sign-in may have been saved. Check Google account in Google Drive settings before trying again." ;;
  *) sentence="The cause is unknown. Check Google account in Google Drive settings to see if you are signed in. Try again if needed." ;;
esac
vgs_tui_failed "$log" "$sentence"
exit 1
