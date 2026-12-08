#!/usr/bin/env bash
# Attach by the engine's name for a task UUID. The engine owns detachment.
set -Eeuo pipefail
[[ $# == 1 && $1 =~ ^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$ ]] || exit 2
# The daemon reaches the default endpoint; attach there too.
unset HC_SOCKET HC_SESSION HC_TERMINAL_ID HC_TERMINAL_SOCKET
exec hc attach "${1//-/}"
