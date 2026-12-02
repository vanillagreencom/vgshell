# Sourced by scripts/sandbox-shots.sh.

scene_vpn-locked_ships() { ships_plugin vgs.vpn && ! ships_plugin vgs.tailscale; }

# The VPN flyout while Tailscale's access step is offered: no operator, so
# the core's tailscale-operator step reads needed through the stand-in
# linked into the fakes' system tree, as rows/vpn.sh links it. A tree whose
# flyout hands its header switch the unlock step (Panel.qml's
# switchUnlock) is held to the reason's tooltip and the mark's focus; an
# older tree, whose switch and Sign in are plainly disabled, takes the
# same shots in the same poses and logs what it reads instead.
scene_vpn-locked() { backend_locked_shots "$1" vgs.vpn VpnBody vpn; }
