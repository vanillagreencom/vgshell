#!/usr/bin/env bash
# The Jarvis session row's Stop on Jarvis main: asks first, then asks the
# service, which asks the Jarvis package in the home folder for a plain
# stop. The stop records no Off, so Start or the next boot starts Jarvis
# again.
set -Eeuo pipefail
source "$VGS_TUI_LIB"
trap 'status=$?; [[ $status == 0 || $status == 130 ]] || vgs_tui_close_prompt "$status"' EXIT
vgs_tui_header "Stop Jarvis" "Jarvis saves its state and stops. Start on the Jarvis session row brings it back."
vgs_tui_confirm "Stop Jarvis?" --affirmative "Stop" --negative "Cancel" || exit 130
answer="$(vgshell ipc call vgs.jarvis invoke stop-session '')" ||
  { vgs_tui_error "The Jarvis plugin is off. Turn on Enabled on the Jarvis page."; exit 1; }
[[ $answer == ok ]] || { vgs_tui_error "No Jarvis session runs: choose a Home folder first."; exit 1; }
