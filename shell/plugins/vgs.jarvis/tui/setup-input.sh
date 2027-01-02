#!/usr/bin/env bash
# The user-started probe changes no unit, group, module or configuration.
set -euo pipefail
# shellcheck source=../../../../bin/lib/tui.sh
source "$VGS_TUI_LIB"
[[ $# == 0 ]] || { printf 'jarvis-input: arguments=none\n' >&2; exit 2; }
vgs_tui_header "Check typing and clicking" "Nothing is typed or clicked."
exec node "$VGS_PLUGIN_DIR/backend/input-check.js"
