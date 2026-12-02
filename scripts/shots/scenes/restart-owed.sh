# Sourced by scripts/sandbox-shots.sh.
# restart-owed, taken only when named, captures the real core restart
# notice after a source-byte change in the private tree. font-rewrite,
# Run one scene and one mode per invocation for a fresh shell.

scene_restart-owed_ships() { [[ -f $tree/shell/Hosts/NoticeHost.qml && -f $tree/shell/Core/Registry.qml ]]; }

scene_restart-owed() { # MODE
  local saved="$sandbox/restart-shot-qmldir" qmldir="$repo/shell/Ui/qmldir"
  if [[ ${#mode_list[@]} -ne 1 || ${#scenes[@]} -ne 1 ]]; then
    fail "restart-owed needs one theme and one scene per capture world"
    return 1
  fi
  close_notices
  shots_baseline_safety expect_poll "the restart capture's source watcher is armed" armed restart_shot_armed
  expect "the restart capture starts without restart debt" false restart_shot_owed
  cp -- "$qmldir" "$saved"
  printf '\n' >>"$qmldir"
  expect_poll "the production source watcher owes the restart notice" true restart_shot_owed
  expect_poll "the restart notice maps its real surface" 1 layer_count vgs:notice
  expect_poll "the restart notice holds the keyboard before capture" true ipc smoke noticeFocused
  ipc smoke noticeDrawn >"$SHOT_DIR/restart-owed-$1-state.json"
  park_pointer
  take "restart-owed-$1"
  type_keys -k Escape || fail "sending Escape to the restart notice failed"
  expect_poll "Escape dismisses the captured restart notice" 0 layer_count vgs:notice
  cp -- "$saved" "$qmldir"
  cmp -- "$saved" "$qmldir" || fail "the restart capture's source bytes were not restored"
}
