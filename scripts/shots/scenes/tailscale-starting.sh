# Sourced by scripts/sandbox-shots.sh.

scene_tailscale-starting_ships() { ships_plugin vgs.tailscale; }

scene_tailscale-starting() { # MODE
  tailscale_shot_prepare || return 0
  tailscale_starting_shot "$1"
  tailscale_shot_finish
}
