#!/usr/bin/env bash
# The core opens this script from the plugin's published snapshot.
# Every refusal and the missing-driver notice add one keyed line,
# `jarvis: browser-setup=<key> ...`, to the Jarvis setup log, with the
# helpers' keyed and vendor lines; the screen shows a plain sentence.
set -euo pipefail
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/jarvis/setup.log"
[[ $# == 0 ]] ||
  vgs_tui_refuse "$log" 2 "jarvis: browser-setup=arguments" \
    "Open Set up browser from the Jarvis page in Settings." || exit
command -v node >/dev/null || vgs_tui_refuse "$log" 77 "jarvis: browser-setup=missing command=node" \
  "Install the requirements on the Jarvis page in Plugins first." || exit
vgs_tui_lock jarvis-browser-setup
vgs_tui_header "Set up Jarvis browser" "Jarvis uses a separate browser and tests it on a blank page." \
  "Jarvis does not use your own browser or its sign-ins."

source "$VGS_PLUGIN_DIR/tui/setup-tools.sh"
install_driver() {
  vgs_tui_note "$log" "jarvis: browser-setup=missing command=agent-browser" || :
  vgs_tui_warn "Jarvis needs agent-browser to drive its private browser. It is not installed."
  vgs_tui_confirm "Install agent-browser now?" || exit 130
  install_tool agent-browser "jarvis: browser-setup"
}
command -v agent-browser >/dev/null || install_driver

program="$VGS_PLUGIN_DIR/backend/browser-setup.js"
browser() { vgs_tui_logged "$log" node "$program" "$@"; }
not_ready=("Jarvis could not open its private browser." "Update agent-browser on the Jarvis page in Plugins, then try again.")
result=0
browser verify || result=$?
case "$result" in
  0) vgs_tui_step "Private browser ready" ;;
  69)
    vgs_tui_confirm "Download a private Chrome browser for Jarvis?" || exit 130
    browser download ||
      { vgs_tui_failed "$log" "Jarvis could not download the private browser." "Check your internet connection, then try again."; exit 1; }
    browser verify || { result=$?; vgs_tui_failed "$log" "${not_ready[@]}"; exit "$result"; }
    vgs_tui_step "Private browser ready" ;;
  *) vgs_tui_failed "$log" "${not_ready[@]}"; exit "$result" ;;
esac
