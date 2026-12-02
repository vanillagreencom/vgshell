# Sourced by scripts/sandbox-shots.sh.

scene_greeter_ships() { ships_plugin vgs.greeter && [[ -f $tree/shell/greeter.qml ]]; }

scene_greeter_order() { echo 19; }

scene_greeter() { # MODE
  local dir="$sandbox/shots-greeter-$1" word base_path="" pid ready=false
  local primary=VGS-PRIMARY saved_output="$SHOT_OUTPUT"
  mkdir -p -- "$dir/config/vgshell" "$dir/state" "$dir/bin"
  if [[ -f $home/.config/vgshell/theme.json ]]; then cp -- "$home/.config/vgshell/theme.json" "$dir/config/vgshell/theme.json"; fi
  printf '#!/bin/sh\n[ "$1" = passwd ] || exit 2\necho "alex:x:1000:1000:Alex Doe:/home/alex:/bin/bash"\n' >"$dir/bin/getent"
  chmod 755 "$dir/bin/getent"
  expect "the greeter shot adds its saved non-first primary" ok create_output "$primary"
  printf '{"outputs":{},"primaryOutput":"%s"}\n' "$primary" >"$dir/config/vgshell/displays.json"
  for word in "${shell_env[@]}"; do [[ $word != PATH=* ]] || base_path="${word#PATH=}"; done
  spawn_display "$dir/greeter.log" "${shell_env[@]}" "${bundled_fonts[@]}" PATH="$dir/bin:$base_path" \
    XDG_DATA_DIRS="$checkout/scripts/smoke/fixtures/greeter/share-a:$checkout/scripts/smoke/fixtures/greeter/share-b" \
    XDG_CONFIG_HOME="$dir/config" XDG_STATE_HOME="$dir/state" \
    VGS_GREETER_VIEW="$repo/shell/plugins/vgs.greeter/Greeter.qml" -- qs -p "$repo/shell/greeter.qml"
  pid="$spawn_pid"
  for _ in $(seq 1 100); do
    if grep -q -F -- "greeter: sessions=" "$dir/greeter.log"; then ready=true; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.2
  done
  if [[ $ready == true ]]; then ok "the greeter host lists its sessions"; else fail "the greeter host listed no sessions: $(tail -n 5 -- "$dir/greeter.log")"; fi
  expect_poll "the greeter host maps both screens" 2 layer_count vgs:greeter
  park_pointer
  take "greeter-$1"
  SHOT_OUTPUT="$primary"
  take "greeter-primary-$1"
  SHOT_OUTPUT="$saved_output"
  kill -TERM "$pid" 2>/dev/null || fail "stopping the greeter host pid $pid failed"
  wait "$pid" 2>/dev/null || true
  expect_poll "the greeter host's surface is gone" 0 layer_count vgs:greeter
  expect "the greeter shot removes its primary fixture" ok hypr output remove "$primary"
}
