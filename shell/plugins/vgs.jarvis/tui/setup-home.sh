#!/usr/bin/env bash
# The Home folder step's setup choices and the Other agents step's repair,
# opened from the plugin's published snapshot:
#
#   setup-home.sh new    asks whether Jarvis already runs on another
#                        computer. If not, it makes the folder the Home
#                        folder setting names a new Jarvis home: kendex
#                        installs the Jarvis package in a folder of its own,
#                        then the package writes its starting files (D126).
#                        If so, it takes the clone below.
#   setup-home.sh clone  makes that folder a private clone of the main
#                        computer's home. The user types the main computer
#                        and its home's path, which the Jarvis package keeps
#                        as this computer's main (main-host --set), then
#                        installs the background watch.
#   setup-home.sh watch  reinstalls and starts the selected satellite
#                        home's background watch.
#
# backend/fleet-setup.js prints the steps (its plan verb), which the screen
# shows before the user confirms, then runs each in this terminal: git and
# kendex write here and git uses the user's SSH agent or asks here for an
# SSH passphrase, while kendex add runs with --yes and init's report is
# read, not shown. It reads the result back from the home. Every refusal
# prints its keyed line, `jarvis: fleet-setup=<key> ...`, and adds one to
# the Jarvis setup log; the screen ends with a plain sentence.
set -euo pipefail
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/jarvis/setup.log"
mode="${1:-}"
[[ $# == 1 && ( $mode == new || $mode == clone || $mode == watch ) ]] ||
  vgs_tui_refuse "$log" 2 "jarvis: fleet-setup=arguments" \
    "Open Set up from the Home folder step on the Jarvis page in Settings." || exit
lib="$VGS_TUI_LIB"
tree="${lib%/bin/lib/tui.sh}"
[[ $tree != "$lib" && -n ${VGS_PLUGIN_ID:-} && -n ${VGS_PLUGIN_DIR:-} ]] ||
  vgs_tui_refuse "$log" 2 "jarvis: fleet-setup=tui=missing" \
    "Open Set up from the Home folder step on the Jarvis page in Settings." || exit
settings="$(vgs_tui_logged "$log" "$tree/bin/vgshell" plugin settings "$VGS_PLUGIN_ID")" ||
  vgs_tui_refuse "$log" 1 "jarvis: fleet-setup=settings-unreadable" \
    "VGS could not read the Jarvis settings." "Close this window and try again." || exit
# KEY of the settings, which must be text.
setting() {
  vgs_tui_logged "$log" node -e '
const value = JSON.parse(process.argv[1])[process.argv[2]];
if (typeof value !== "string") { process.stderr.write("jarvis: fleet-setup=setting key=" + process.argv[2] + "\n"); process.exit(1); }
process.stdout.write(value);
' "$settings" "$1"
}
home="$(setting home)" ||
  vgs_tui_refuse "$log" 1 "jarvis: fleet-setup=settings-unreadable" \
    "VGS could not read the Jarvis settings." "Close this window and try again." || exit
backend="$VGS_PLUGIN_DIR/backend/fleet-setup.js"
# Home.js judges the setting and the home, as Jarvis does.
folder="$(vgs_tui_logged "$log" node "$backend" --tree "$tree" folder "$home")" ||
  vgs_tui_refuse "$log" 1 "jarvis: fleet-setup=home-unchosen" \
    "Choose a new folder in Settings > Jarvis > Home folder, then try again." || exit
shown="${folder/#"$HOME"/\~}"

# Run VERB in this terminal; a failure keeps the worker's own line above.
run() { # VERB [ARG...]
  local status=0
  node "$backend" --tree "$tree" "$@" || status=$?
  (( status == 0 )) && return 0
  vgs_tui_note "$log" "jarvis: fleet-setup=$1-failed code=$status" || :
  return "$status"
}

# The steps fleet-setup.js runs, one command a line, shown as they run.
show_plan() { # ARG...
  local text steps=()
  text="$(vgs_tui_logged "$log" node "$backend" --tree "$tree" plan "$home" "$@")" ||
    vgs_tui_refuse "$log" 1 "jarvis: fleet-setup=plan-unreadable" \
      "VGS could not read the setup steps." "Close this window and try again." || return
  mapfile -t steps <<<"$text"
  vgs_tui_commands "${steps[@]}"
}

watch_help="The connection retries requests and collects replies from the main computer. It starts when this computer boots and keeps running after you sign out."
if [[ $mode == watch ]]; then
  vgs_tui_header "Repair the connection to your agents" "$watch_help"
  show_plan watch || exit
  vgs_tui_confirm "Connect $shown to your agents?" || exit 130
  run repair-watch "$home" || {
    vgs_tui_failed "$log" "The repair of the connection did not finish. The reason is above." \
      "Fix the reason and try Repair again."
    exit 1
  }
  vgs_tui_success "Your agents are connected."
  exit 0
fi

new_home="Set up a new home folder on this computer"
copy_home="Copy the home folder from the computer where Jarvis runs"
if [[ $mode == new ]]; then
  vgs_tui_header "Set up the home folder of Jarvis" "It keeps your instructions, notes and skills."
  if vgs_tui_logged "$log" node "$backend" --tree "$tree" ready "$home"; then
    vgs_tui_step "This folder is set up already"
    exit 0
  fi
  # Jarvis runs on one computer; every other computer uses a copy of that
  # computer's home, so the route is chosen before anything is written.
  route="$(vgs_tui_choose --header "Does Jarvis already run on another computer?" "$new_home" "$copy_home")" || exit 130
  [[ $route == "$copy_home" ]] && mode=clone
fi

if [[ $mode == new ]]; then
  vgs_tui_text "Jarvis uses $shown. It must be new or empty, and not inside a project."
  show_plan new || exit
  vgs_tui_confirm "Set up $shown for Jarvis?" || exit 130
  run setup "$home" || {
    vgs_tui_failed "$log" "VGS did not set up this folder. The reason is above." \
      "Fix the problem above or set a different Home folder in Jarvis settings. Then try again."
    exit 1
  }
  vgs_tui_step "The folder is ready"
  vgs_tui_success "kendex keeps the Jarvis package in this folder up to date."
  exit 0
fi

vgs_tui_header "Use the home folder of another computer" \
  "Jarvis copies it here. Only the main computer writes new notes, and this copy gets them from there." \
  "$watch_help"
main="$(vgs_tui_input --header "The name of the computer, a colon, and the path of the home folder there" \
  --placeholder "for example jarvis:$folder")" || exit 130
[[ -n $main ]] || exit 130
source_place="$(vgs_tui_input --header "The address to copy it from. Change it only if the folder is on a Git server." --value "$main")" || exit 130
[[ -n $source_place ]] || exit 130
vgs_tui_text "$source_place is copied to $shown, which must be new or empty."
show_plan clone "$source_place" "$main" || exit
vgs_tui_confirm "Copy it to $shown and connect it to your agents?" || exit 130
status=0
run clone "$home" "$source_place" "$main" || status=$?
# The backend distinguishes a removed copy from a ready home whose watch
# failed so the user can retry the step that still needs work.
if (( status == 3 )); then
  vgs_tui_failed "$log" "The Git history of your main computer's home folder holds its private env file, .env.local, with your keys and passwords." \
    "VGS kept nothing of it on this computer. Remove the file from that folder's history, then try again."
  exit 1
elif (( status == 4 )); then
  vgs_tui_failed "$log" "Your home folder is ready. The setup of the connection to your agents did not finish." \
    "Use Repair under Other agents on the Jarvis page."
  exit 1
elif (( status != 0 )); then
  vgs_tui_failed "$log" "VGS did not copy your home folder. The reason is above." \
    "Fix the problem above or set a different Home folder in Jarvis settings. Then try again."
  exit 1
fi
vgs_tui_step "The folder is ready"
vgs_tui_success "Your keys and passwords stay on the main computer. To use one here, ask Jarvis there to send it."
