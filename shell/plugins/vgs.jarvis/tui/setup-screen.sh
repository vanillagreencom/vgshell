#!/usr/bin/env bash
# The core presents this script from a private copy of the whole plugin. It
# installs the pinned client of the screen task through setup-local, which
# words each failure. Every keyed line goes to the setup log.
set -euo pipefail
umask 077
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/jarvis/setup-screen.log"
[[ $# == 0 ]] || vgs_tui_refuse "$log" 2 "jarvis-setup: arguments=none" \
  "Open Set up Skydive from the Jarvis page in Settings." || exit
for tool in curl python3; do
  command -v "$tool" >/dev/null || vgs_tui_refuse "$log" 77 "jarvis-setup: command=missing name=$tool" \
    "Jarvis needs $tool to set up Skydive." \
    "Select Review all missing or outdated tools on the Setup tab of the Jarvis page, then try again." || exit
done
plan="$(vgs_tui_logged "$log" python3 -I "$VGS_PLUGIN_DIR/setup-local" screen plan)" || {
  vgs_tui_refuse "$log" 1 "jarvis-setup: screen=plan-failed" \
    "Jarvis could not check Skydive on this computer." "Close this window and try again." || exit
}
{ IFS= read -r about; IFS= read -r question || question=""; } <<<"$plan"
vgs_tui_header "Set up Skydive" "$about"
if [[ -n $question ]] && ! vgs_tui_confirm "$question"; then
  printf 'Nothing was downloaded.\n'
  exit 130
fi
status=0
vgs_tui_split "$log" jarvis-setup python3 -I "$VGS_PLUGIN_DIR/setup-local" screen install || status=$?
[[ $status == 0 ]] && exit 0
vgs_tui_failed "$log"
exit "$status"
