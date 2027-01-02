#!/usr/bin/env bash
# NetworkManager reads the selected file directly. Even a successful reply
# can contain a private path or key in the profile name. Show only fixed
# results and let the VPN service refresh its saved profiles on completion.
set -euo pipefail
# shellcheck source=/dev/null
source "${VGS_TUI_LIB:?}"
[[ $# == 0 ]] || { vgs_tui_error "VGS received an invalid import request. Open Import a VPN file again from VPN."; exit 2; }
vgs_tui_header "Import a VPN file" "Use a WireGuard (.conf) or OpenVPN (.ovpn) file." 2>/dev/null || {
  vgs_tui_error "VGS could not show the import instructions. The cause is unknown. Open Import a VPN file again from VPN."
  exit 69
}
status=0
file="$(gum file --file)" || status=$?
case "$status" in
  0) [[ -n $file ]] || exit 0 ;;
  1|130) exit 0 ;;
  *) vgs_tui_error "The file picker did not open. VGS could not tell why. Open Import a VPN file again from VPN."; exit "$status" ;;
esac

# Case-sensitive: libnm refuses a WireGuard file whose name does not end in
# ".conf" ("must be a valid interface name followed by .conf").
case "$file" in
  *.conf) type=wireguard ;;
  *.ovpn)
    type=openvpn
    # The core's requirement reader owns plugin presence, as it does in
    # VPN Details. VGS_TUI_LIB locates the same installed tree as this TUI.
    plugin_state="$("${VGS_TUI_LIB%/lib/tui.sh}/vgshell" plugin requirements --json vgs.vpn 2>/dev/null | node -e '
      try {
        const rows = JSON.parse(require("fs").readFileSync(0, "utf8"));
        const row = rows.find(r => r.name === "org.freedesktop.NetworkManager.openvpn");
        if (!row || !["present", "missing"].includes(row.state)) process.exit(1);
        process.stdout.write(row.state);
      } catch (_) { process.exit(1); }
    ' 2>/dev/null)" || {
      vgs_tui_error "VGS could not check the OpenVPN plugin. The cause is unknown. Check OpenVPN plugin under Extras on the VPN plugin's Settings tab."
      exit 69
    }
    [[ $plugin_state == present ]] || {
      vgs_tui_warn "This file needs the OpenVPN plugin. Choose Install beside OpenVPN plugin under Extras on the VPN plugin's Settings tab."
      exit 69
    }
    ;;
  *) vgs_tui_warn "Choose a WireGuard (.conf) or OpenVPN (.ovpn) file to import."; exit 69 ;;
esac

status=0
LC_ALL=C nmcli connection import type "$type" file "$file" >/dev/null 2>&1 || status=$?
# nmcli's exit status identifies invalid input, timeout and a stopped
# NetworkManager. Other failures do not identify the cause of this import.
# https://networkmanager.dev/docs/api/latest/nmcli.html#exit_status
case "$status" in
  0) vgs_tui_success "VPN imported. Open VPN to see your saved profiles." ;;
  2) vgs_tui_error "NetworkManager rejected the import request. Open Import a VPN file again from VPN." ;;
  3) vgs_tui_error "The import timed out. Check VPN for the profile before trying again." ;;
  8) vgs_tui_error "NetworkManager is not running. Ask your administrator to start it, then import the file again." ;;
  *) vgs_tui_error "VGS could not tell why the import failed. Check VPN for the profile before trying again." ;;
esac
exit "$status"
