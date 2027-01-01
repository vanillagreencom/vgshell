#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
vgs_tui_header "Get AI Gateway key" "With it, VGS can show your credits."
xdg-open https://vercel.com/dashboard
printf '%s\n' \
  'In Vercel, open AI Gateway, then API keys, then Create key.' \
  'Return to AI Usage in Settings. Turn on AI Gateway credits.' \
  'Press Add key under AI Gateway key.' \
  'Paste the key there. VGS keeps it in your keyring.'
