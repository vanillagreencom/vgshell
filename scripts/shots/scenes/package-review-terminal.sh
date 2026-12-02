# Sourced by scripts/sandbox-shots.sh.

scene_package-review-terminal_ships() { [[ -f $tree/bin/lib/pkg-review-settings.sh ]]; }

# The first shot is the bare desktop; every later shot must differ from the
# one before it, which is what proves grim reads the frame being drawn now.
scene_package-review-terminal() { # MODE
  local mode="$1" world="$sandbox/package-review-terminal-$1"
  terminal_world_style "$world" || { fail "the review terminal colours could not be rendered"; return; }
  cat >"$world/owner" <<'REVIEWOWNER'
#!/usr/bin/env bash
case "${1:-}" in
  review-settings-read) printf '%s\n' '{"version":1,"text":null,"settings":{"agent":"","command":""}}' ;;
  review-settings-agents) printf 'claude\tClaude Code\tfound\ncodex\tCodex\tfound\n' ;;
  review-settings-account) printf 'automatic\n' ;;
  *) exit 70 ;;
esac
REVIEWOWNER
  chmod 755 "$world/owner"
  terminal_world_gum "$world" choose || return
  terminal_shot "$world" "package-review-terminal-$mode-header" org.vgs.tui.tall 'Package review choices' \
    "$repo/bin/vgshell-tui" present --presentation plain -- "$repo/bin/lib/pkg-review.sh" settings "$world/owner" || return
  printf '%s\t%s\t%s\n' "$mode" "$capture_source" 'real editor in kitty; read-only owner fixture; no desktop entrypoint or package operation' >>"$SHOT_DIR/package-review-terminal-states.tsv"
}
