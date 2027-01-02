#!/usr/bin/env bash
# Private confirmation phase of initialize, invoked by the snapshot runner
# while it owns the pair lock. Never an unattended initialization.
set -euo pipefail
[[ $# == 0 && -n ${VGS_TUI_LIB:-} ]] || exit 2
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
unset VGS_TUI_UNATTENDED
# The outer TUI logs runner diagnostics. Its visible stdout remains the
# terminal; give gum that terminal for its prompt on stderr as well.
if [[ -t 1 ]]; then exec 2>&1; fi
vgs_tui_confirm "Start two-way sync? VGS makes the folders and files in the list above and moves the copies of Google documents. From then on, a file that you delete in one place is deleted in the other too. Say yes only if the list is right and nobody changes these folders now." --default=false
