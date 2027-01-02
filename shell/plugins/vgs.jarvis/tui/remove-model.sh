#!/usr/bin/env bash
# The core presents this script from a private copy of the whole plugin. One
# question, then setup-local deletes the selected model VGS made, and the core's step
# service-ollama takes back what VGS changed of the service. The step asks for
# itself and does nothing where VGS changed nothing. The package stays.
set -euo pipefail
umask 077
source "$VGS_TUI_LIB"
source "$VGS_PLUGIN_DIR/tui/setup-tools.sh"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/jarvis/remove-model.log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "jarvis-setup: arguments=none" \
  "Open Remove from the Jarvis page in Settings." || exit
mkdir -p -- "${log%/*}"
: >"$log"
answer=()
vgs_tui_header "Remove the AI model" "Your own models in Ollama stay."
vgshell="${VGS_TUI_LIB%/bin/lib/tui.sh}/bin/vgshell"
setup_answer model copies
selected="$(vgs_tui_choose --label-delimiter=$'\t' --header "Which model do you want to delete?" -- "${answer[@]}")" || exit 130
setup_answer model removal "$vgshell" "$selected"
vgs_tui_confirm "${answer[0]}" || { vgs_tui_cancelled "The AI model stays."; exit 130; }
status=0
vgs_tui_split "$log" jarvis-setup python3 -I "$VGS_PLUGIN_DIR/setup-local" model remove "$selected" || status=$?
if [[ $status != 0 ]]; then
  vgs_tui_failed "$log"
  exit "$status"
fi
if ! grep -Fxq 'jarvis-setup: models=empty' "$log"; then
  vgs_tui_text "Ollama goes on running for your other models."
  exit 0
fi
"$vgshell" system undo service-ollama ||
  vgs_tui_text "Ollama goes on running."
