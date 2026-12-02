# Sourced by scripts/sandbox-shots.sh.

scene_tailscale-locked_ships() { ships_plugin vgs.tailscale; }

scene_tailscale-locked() { backend_locked_shots "$1" vgs.tailscale TailscaleBody tailscale; }
