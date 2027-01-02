#!/usr/bin/env bash
# The core presents this script from a private copy of the whole plugin. It
# sets up the AI model on this computer: setup-local's checks, one question,
# Ollama's package, its service through the core's closed step, then the
# download and the test. setup-local decides each step and words each refusal,
# and nothing is downloaded before all of them passed. Every keyed line goes to
# the setup log.
set -euo pipefail
umask 077
source "$VGS_TUI_LIB"
source "$VGS_PLUGIN_DIR/tui/setup-tools.sh"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/jarvis/setup-model.log"
# The failure notice names this run's log. A new run retires it even if
# the user declines before the first command writes a new line.
mkdir -p -- "${log%/*}"
: >"$log"
vgshell="${VGS_TUI_LIB%/bin/lib/tui.sh}/bin/vgshell"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "jarvis-setup: arguments=none" \
  "Open Set up local model from the Jarvis page in Settings." || exit
answer=()
declined() {
  vgs_tui_cancelled "Nothing was downloaded."
  exit 130
}
vgs_tui_header "Set up an AI model on this computer"
vgs_tui_text "To use a model that you added to Ollama yourself, choose Ollama under AI account in the settings of Jarvis, then the model under Model."
setup_answer model choices
choices=()
for row in "${answer[@]}"; do
  if [[ $row == *$'\t'* ]]; then
    choices+=("$row")
  else
    vgs_tui_text "$row"
  fi
done
selected="$(vgs_tui_choose --label-delimiter=$'\t' --header "Which model? Each line shows the graphics memory it needs and its test result" -- "${choices[@]}")" || declined
setup_answer model plan "$vgshell" "$selected"
policy=keep
if [[ -n ${answer[2]} ]]; then
  vgs_tui_text "If the model on this computer does not answer, Jarvis can send your instructions and your last request over the internet to these backups:"
  vgs_tui_text "${answer[2]}"
  policy="$(vgs_tui_choose --label-delimiter=$'\t' --header "Keep these backups?" -- \
    $'Keep them\tkeep' $'Use only models on this computer\tlocal')" || declined
  if [[ $policy == local ]]; then
    vgs_tui_text "When the new model has passed its test, Jarvis removes these from Backup models. Backups on this computer stay."
  fi
fi
for fact in "${answer[@]:3}"; do vgs_tui_text "$fact"; done
vgs_tui_confirm "${answer[1]}" || declined
action="${answer[0]}"
if [[ $action == install* ]]; then
  vgs_tui_step "Installing Ollama"
  install_tool ollama "jarvis-setup: model"
  # Ollama looks for its NVIDIA part once, at its start, and VGS never stops a
  # server the user started himself.
  [[ $action != install-own ]] || vgs_tui_refuse "$log" 69 "jarvis-setup: model=restart-own-ollama" \
    "Your Ollama must restart to find the graphics card. Restart it, then set up the local model again." \
    "Nothing was downloaded." || exit
  setup_answer model plan "$vgshell" "$selected"
  action="${answer[0]}"
fi
started=""
case "$action" in
  ready) ;;
  start|restart|restart-loaded)
    [[ $action != restart-loaded ]] || vgs_tui_confirm \
      "Ollama must restart to find the graphics card. An AI that runs in it now stops. Restart Ollama?" || declined
    "$vgshell" system apply service-ollama || vgs_tui_refuse "$log" 1 "jarvis-setup: model=service-failed action=$action" \
      "Ollama did not start. Restart this computer, then set up the local model again." "Nothing was downloaded." || exit
    [[ $action != start ]] || started=1 ;;
  *) vgs_tui_refuse "$log" 1 "jarvis-setup: model=action value=$action" \
    "Ollama still needs NVIDIA support. Check that ollama-cuda is installed." "Nothing was downloaded." || exit ;;
esac
vgs_tui_step "Setting up the model"
status=0
# Ctrl-C reaches setup-local, which ends the download and says how far it
# came. The window ignores it, so that line still reaches the screen.
trap '' INT
vgs_tui_split "$log" jarvis-setup python3 -I "$VGS_PLUGIN_DIR/setup-local" model install "$selected" "$policy" || status=$?
trap - INT
case "$status" in
  0) exit 0 ;;
  130) vgs_tui_cancelled "Setup stopped."; exit 130 ;;
  70)
    if [[ -n $started ]]; then
      vgs_tui_text "VGS turned on Ollama for this."
      "$vgshell" system undo service-ollama || :
    fi ;;
esac
vgs_tui_failed "$log"
exit "$status"
