#!/usr/bin/env bash
# The vgs.updates `log` floating TUI: the last update run's log in less,
# opened at its end. tui/pipeline.sh names the file; the log is script(1)'s
# clean transcript of the run, so less draws its SGR colours with -R.
#
#   log.sh
#   log.sh auto <run>    the exact Auto update log named by the notice
#
# Refuses, exiting 1, with `updates: refused: log=absent path=<file>` when
# no run has written a log yet and `updates: refused: pager=missing` when
# less is not on PATH; other arguments exit 2. The TUI's presentation is
# `plain`, since less owns the window, so the presenter shows no closing
# prompt: a failure holds the window on the library's own
# vgs_tui_close_prompt, so the user reads the refusal before it closes.
set -Eeuo pipefail
# shellcheck source=SCRIPTDIR/pipeline.sh
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/pipeline.sh"
[[ -n ${VGS_TUI_LIB:-} ]] || _updates_refuse 2 "tui=missing" "run this through the vgs.updates floating TUI, which sets VGS_TUI_LIB"
# shellcheck source=SCRIPTDIR/../../../../bin/lib/tui.sh
source "$VGS_TUI_LIB"
trap 'status=$?; [[ $status == 0 ]] || vgs_tui_close_prompt "$status"' EXIT
if [[ $# -eq 0 ]]; then
  log="$(updates_log_file)"
elif [[ $# -eq 2 && $1 == auto && $2 =~ ^[abcdefghijklmnopqrstuvwxyz0123456789][abcdefghijklmnopqrstuvwxyz0123456789-]*$ ]]; then
  folder="$(updates_state_dir)/auto/$2"
  log="$folder/update.log"
  if [[ ! -d $folder || -L $folder || ! -f $log || -L $log || ! -O $log ]]; then
    _updates_diagnostic "updates: refused: auto-log=absent"
    printf 'This Auto update log is no longer available. Open Updates to see the latest result.\n' >&2
    exit 1
  fi
else
  _updates_refuse 2 "argument=$1" "usage: log.sh [auto <run>]"
fi
[[ -f $log ]] || _updates_refuse 1 "log=absent path=$log" "No update has run yet, so there is no log to show."
command -v less >/dev/null || _updates_refuse 1 "pager=missing" "Install less to read the log here. The log is $log."
less -R +G -- "$log"
