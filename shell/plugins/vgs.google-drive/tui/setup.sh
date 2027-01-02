#!/usr/bin/env bash
# The vgs.google-drive `setup` floating TUI: installs the hourly user timer
# and the service that the plugin's Sync now and the command line start,
# through the runner's `install`. The first folder pair installs them;
# this is Set up again, for units that are out of date or that an install
# could not finish. Keyed lines go to the Google Drive setup log; the
# screen shows a plain sentence.
#
#   setup.sh
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=none" "Use Set up again beside Hourly sync in Google Drive settings." || exit
vgs_tui_header "Set up hourly sync again" "It runs while you are logged in, also while VGS is closed."
if ! vgs_tui_logged "$log" "$runner" install >>"$log"; then
  refusal="$(grep '^google-drive: refused: ' -- "$log" | tail -n 1)" || refusal=""
  case "${refusal#google-drive: refused: }" in
    systemctl=missing) vgs_tui_failed "$log" "VGS could not set up the hourly sync."; exit 1 ;;
    "systemctl=failed args=daemon-reload "*) sentence="The system could not reload the hourly sync settings." ;;
    "systemctl=failed args=enable,--now,vgs-google-drive.timer "*) sentence="The system could not turn on the hourly sync." ;;
    runtime-dir=unset) sentence="The session folder is missing. Sign out of this computer and back in first." ;;
    unit-argument=control-character) sentence="A folder path contains a control character. Check the paths for your session and VGS settings." ;;
    *) sentence="VGS could not confirm hourly sync. The cause is unknown. Check access to your settings and available disk space." ;;
  esac
  vgs_tui_failed "$log" "$sentence" "Select Set up again beside Hourly sync on the Google Drive page in Settings."
  exit 1
fi
vgs_tui_success "Google Drive syncs every hour while you are logged in."
