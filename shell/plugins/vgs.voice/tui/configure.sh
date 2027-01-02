#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"

config_file="${XDG_CONFIG_HOME:-$HOME/.config}/voxtype/config.toml"
vgs_tui_header "Dictation settings" "These are the settings of voxtype, the dictation program."
# shellcheck source=/dev/null
source "${VGS_TUI_LIB%/*}/voxtype.sh"
vgs_voxtype_require
if [[ -L $config_file ]]; then
  vgs_tui_warn "Your voxtype settings file is a link. Changes can affect the file it points to."
  status=0
  vgs_tui_confirm "Continue?" || status=$?
  case "$status" in
    0) ;;
    1) exit 0 ;;
    *) exit "$status" ;;
  esac
fi
vgs_tui_step "Opening the settings"
voxtype configure
