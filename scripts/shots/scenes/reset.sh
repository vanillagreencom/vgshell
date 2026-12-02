# Sourced by scripts/sandbox-shots.sh.

scene_reset_ships() { [[ -f $tree/shell/Hosts/NoticeHost.qml ]]; }

shot_reset_ask() { "${shell_env[@]}" "$tree/bin/vgshell" reset </dev/null; }

scene_reset() { # MODE
  local marker backup
  expect "reset with no terminal asks the running shell" shell=asked shot_reset_ask
  expect_poll "the reset question maps" 1 layer_count vgs:notice
  expect_poll "the reset question title is shown" '"Reset VGS?"' notice_drawn_key title
  park_pointer
  take "reset-ask-$1"
  type_keys -k Escape || fail "sending Escape to the reset question failed"
  expect_poll "Escape closes the reset question" 0 layer_count vgs:notice

  marker="$home/.local/state/vgshell/reset-backup"
  backup="$home/.local/state/vgshell/reset-shot-backup"
  mkdir -p -- "$backup"
  printf '%s\n' "$backup" >"$marker"
  stop_shell
  start_shell "$tree" "$sandbox/shell-reset-$1.log"
  expect_poll "the reset-done notice maps" 1 layer_count vgs:notice
  expect_poll "the reset-done title is shown" '"VGS was reset"' notice_drawn_key title
  park_pointer
  take "reset-done-$1"
  type_keys -k Escape || fail "sending Escape to the reset-done notice failed"
  expect_poll "Escape hides the reset-done notice" 0 layer_count vgs:notice
  rm -f -- "$marker"
  rm -rf -- "$backup"
}
