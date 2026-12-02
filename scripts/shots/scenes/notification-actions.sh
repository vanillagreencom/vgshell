# Sourced by scripts/sandbox-shots.sh.

scene_notification-actions_ships() { ships_plugin vgs.notifications; }

# The notification-actions scene: one toast with five actions, four of the
# sender's and the shell's Dismiss, over a title and a two-line message,
# with the pointer on it, so its first two labels and the overflow show
# over the faded text.
scene_notification-actions() { # MODE
  local summary="Recording saved"
  notes_on "Notification actions"
  nl_send Capture "$summary" $'/home/alex/Videos/Recordings/2026/Recording 2026-11-12 14-03-22.mp4\nProcessing failed, so the recording is kept as recorded.' \
    '["sync", "Set up two-way sync", "open", "Open recording", "folder", "Show in folder", "copy", "Copy link"]' \
    '{"x-vgs-icon": <"camera">, "x-vgs-tone": <"success">, "resident": <true>}'
  expect_poll "the five-action toast is on screen" 1 on_screen
  nl_hover_shot "notification-actions-$1-hover" "$summary"
  notes_off "Notification actions"
}
