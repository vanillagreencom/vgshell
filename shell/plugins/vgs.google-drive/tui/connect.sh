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
case "$refusal" in
  *"credential=absent account=client-"*) vgs_tui_failed "$log" "Add the client ID and the client secret on the Google Drive page in Settings first." ;;
  *credential=locked*) vgs_tui_failed "$log" "Your keyring is locked. Unlock it, then try again." ;;
  *authorize=no-token*) vgs_tui_failed "$log" "Google did not finish the sign-in. Try again, and allow access in the browser." ;;
  *) vgs_tui_failed "$log" "VGS could not sign you in to Google." ;;
esac
exit 1
