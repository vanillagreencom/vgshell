#!/usr/bin/env bash
# The vgs.google-drive `add-pair` floating TUI: asks for a folder pair's
# name, Google Drive folder and folder on this computer, and
# hands it to the runner's `pair-add`, which judges it and, for the first
# pair, installs the hourly sync. Keyed lines go to the Google Drive setup
# log; the screen shows a plain sentence.
#
#   add-pair.sh
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/google-drive/setup.log"
runner="$VGS_PLUGIN_DIR/bin/google-drive"
mkdir -p -- "${log%/*}"
: >"$log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "google-drive: refused: arguments=none" "Open Add a folder pair from the Google Drive page in Settings." || exit

# A JSON string of $1: a backslash and a quote escaped. A control
# character stays, and the runner refuses the definition.
json_string() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '"%s"' "$s"; }
# The pair's id from its name: lower case letters and digits, each other
# run as one dash, at most 32 characters (the runner's id rule).
pair_id() {
  local s="${1,,}"
  s="${s//[^abcdefghijklmnopqrstuvwxyz0123456789]/-}"
  while [[ $s == *--* ]]; do s="${s//--/-}"; done
  s="${s#-}"
  s="${s:0:32}"
  s="${s%-}"
  printf '%s' "${s:-pair}"
}

vgs_tui_header "Add a folder pair" "VGS keeps one folder on Google Drive and one on this computer the same." \
  "With two-way sync, VGS first shows you what it will change."
label="$(vgs_tui_input --header "A name for this folder pair. The bar shows it." --placeholder "for example Documents")" || exit 130
[[ -n $label ]] || exit 130
remote="$(vgs_tui_input --header "The folder on Google Drive, from the top of My Drive." --placeholder "for example Documents/Taxes")" || exit 130
[[ -n $remote ]] || exit 130
local_dir="$(vgs_tui_input --header "The folder on this computer, as a full path." --value "$HOME/")" || exit 130
[[ -n $local_dir ]] || exit 130
remote="${remote#/}"
remote="${remote%/}"
local_dir="${local_dir%/}"
definition="{\"id\":$(json_string "$(pair_id "$label")"),\"label\":$(json_string "$label"),\"remote\":$(json_string "$remote"),\"local\":$(json_string "$local_dir")}"
logged="$(stat -c %s -- "$log" 2>/dev/null)" || logged=0
answer=""
if answer="$(vgs_tui_logged "$log" "$runner" pair-add --definition "$definition")"; then
  printf '%s\n' "$answer" >>"$log"
  # The pair stands; the runner could not install the hourly sync.
  if [[ $'\n'"$answer" == *$'\n'install=failed* ]]; then
    vgs_tui_success "VGS added $label."
    case "$answer" in
      *$'\n'"install=failed systemctl=failed args=daemon-reload "*) cause="The system could not reload the hourly sync settings." ;;
      *$'\n'"install=failed systemctl=failed args=enable,--now,vgs-google-drive.timer "*) cause="The system could not turn on the hourly sync." ;;
      *$'\n'"install=failed systemctl=missing"*) cause="VGS could not set up the hourly sync." ;;
      *) cause="VGS could not set up the hourly sync. The cause is unknown." ;;
    esac
    vgs_tui_failed "$log" "$cause" "Select Set up again beside Hourly sync on the Google Drive page in Settings."
    exit 1
  fi
  vgs_tui_success "Added $label. With Two-way sync on, choose Set up two-way sync on the Google Drive page. Otherwise the next sync copies files both ways. If a file is in both folders, the newer one replaces the older one."
  exit 0
fi
# The refusal this run logged, not an earlier run's.
refusal="$(tail -c "+$((logged + 1))" -- "$log" | grep '^google-drive: refused: ' | tail -n 1)" || refusal=""
case "$refusal" in
  *"pairs=invalid pairs-file=unreadable-"*) sentence="VGS could not add the pair because it could not read the list. Check access to the folder pair list in Google Drive settings, then try again." ;;
  *pairs=invalid*) sentence="The folder pair list is not valid. Select Start the folder pair list again on the Google Drive page in Settings." ;;
  *rule=home-or-above*) sentence="Choose a folder inside your home folder, not your home folder itself." ;;
  *rule=repository-root*) sentence="Choose a folder that is not a Git repository." ;;
  *rule=repository-inside*) sentence="Choose a folder that holds no Git repository." ;;
  *rule=vgs-overlap* | *rule=unit-overlap*) sentence="Choose a folder outside the folders that hold VGS and your system services." ;;
  *rule=drive-root*) sentence="Choose a Google Drive folder, not the whole Drive." ;;
  *rule=drive-shortcut*) sentence="This folder belongs to another person, and your Google Drive holds only a shortcut to it. VGS cannot sync a shortcut. Choose a folder in your own My Drive." ;;
  *rule=local-overlap* | *rule=remote-overlap*) sentence="This folder overlaps a folder of another folder pair. Choose a different folder outside that pair." ;;
  *rule=state-overlap*) sentence="Choose a folder outside the folder where VGS keeps its Google Drive records." ;;
  *rule=remote) sentence="Enter the Google Drive folder as a path, such as Documents/Taxes." ;;
  *rule=local) sentence="Enter the folder on this computer as a full path, such as $HOME/Documents." ;;
  *rule=duplicate-id*) sentence="A folder pair with this name exists. Choose another name." ;;
  *rule=label*) sentence="Enter a name of 1 to 64 characters." ;;
  *state-lock=timeout*) sentence="VGS waited too long for access to the sync records. Wait for other Google Drive tasks to finish, then try again." ;;
  *runtime-dir=unset*) sentence="VGS could not save the pair because the session folder is missing. Sign out of this computer and back in, then try again." ;;
  *unit-argument=control-character*) sentence="VGS could not set up hourly sync for the first pair. A folder path contains a control character. Check the paths for your session and VGS settings." ;;
  *) sentence="VGS could not confirm the new folder pair. The cause is unknown. Check the list in Google Drive settings before adding the pair again." ;;
esac
vgs_tui_failed "$log" "$sentence"
exit 1
