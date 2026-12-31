#!/usr/bin/env bash
# The vgs.updates `prepared` floating TUI: install what the last Auto update
# built, or with `--anyway BASE TREE` build and install one flagged recipe.
# `vgshell pkg install-prepared` owns the arguments, the lock and the result.
set -Eeuo pipefail
bin="$(dirname -- "$(dirname -- "$(readlink -f -- "${VGS_TUI_LIB:?run this through the vgs.updates floating TUI}")")")"
exec "$bin/vgshell" pkg install-prepared "$@"
