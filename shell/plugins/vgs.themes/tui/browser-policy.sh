#!/usr/bin/env bash
# The vgs.themes TUI `browser-policy`, which the Settings page's Turn on
# button beside Browser theme opens: `vgshell theme browser-policy install`, which
# installs the Chromium-family colour writer and its sudoers rule once,
# sudo asking for the password in this terminal
# (docs/architecture/themes.md § Targets). The VGS tree is the one
# VGS_TUI_LIB lies in. Ends with the install's exit code. An argument or
# a run outside the presenter (`themes: refused: tui=missing`) exits 2.
set -euo pipefail

lib="${VGS_TUI_LIB:-}"
if [[ -z $lib ]]; then
  printf 'themes: refused: tui=missing\nrun this through the vgs.themes floating TUI, which sets VGS_TUI_LIB\n' >&2
  exit 2
fi
if [[ $# -gt 0 ]]; then
  printf 'This setup did not open correctly. Open it again from Themes.\n' >&2
  exit 2
fi
# shellcheck source=SCRIPTDIR/../../../../bin/lib/tui.sh
source "$lib"
tree="${lib%/bin/lib/tui.sh}"

vgs_tui_header "Themes in your browser" \
  "Gives Chromium, Chrome, Edge and Brave the colours of your theme." \
  "You need to enter your password."
vgs_tui_step "Setting up your browser"
"$tree/bin/vgshell" theme browser-policy install
