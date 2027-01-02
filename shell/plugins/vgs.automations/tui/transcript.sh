#!/usr/bin/env bash
set -euo pipefail

if [[ ${VGS_TUI_LIB:-} == "" ]]; then
  echo "transcript: VGS_TUI_LIB is not set" >&2
  exit 1
fi
# shellcheck source=/dev/null
. "$VGS_TUI_LIB"

path="${1:-}"
if [[ $path != /* || ! -f $path ]]; then
  vgs_tui_warn "VGS could not find a saved output file for this run. Choose another run in History."
  vgs_tui_close_prompt 1
  exit 1
fi

status=0
if [[ -n ${VISUAL:-${EDITOR:-}} ]]; then
  vgs_tui_edit "$path" || status=$?
else
  ${PAGER:-less} "$path" || status=$?
fi
if (( status != 0 )); then
  vgs_tui_error "VGS could not show the saved output. Check your editor or pager and open the run again in History."
  exit "$status"
fi
