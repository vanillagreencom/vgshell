# Sourced by scripts/sandbox-shots.sh.

scene_workspaces_ships() { ships_plugin vgs.workspaces || { ships_plugin vgs.bar && tree_has shell/plugins/vgs.bar/Bar.qml '"left-workspaces"'; }; }

# The Bar page's Workspaces placement field type, in a tree from before
# vgs.workspaces.
workspaces_shot_bar_field() { ipc smoke invokeInstance window vgs.settings fieldBoolean '{"id":"vgs.bar/left-workspaces","key":""}' | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("type")))'; }

scene_workspaces() { # MODE
  local saved="$sandbox/workspaces-scene-$1.json" config="$home/.config/vgshell/shell.json" lua="$home/.config/hypr/hyprland.lua"
  local second=SMOKE-WS-SHOT saved_output="$SHOT_OUTPUT" id=vgs.bar/left-workspaces split=false n pid pids=() made=false
  if ships_plugin vgs.workspaces; then id=vgs.workspaces; split=true; fi
  cp -- "$config" "$saved"
  hypr_lua_save "workspaces-scene-$1"
  # The rules load before the second monitor exists, since a reload would
  # drop the mode create_output gives it.
  if ws_rules "$lua" "$main_name" "$second"; then
    expect "the workspaces shot loads its workspace rules" ok hypr reload config-only
    expect_poll "the workspaces shot starts with 1 alone on the first monitor" "{\"1\":\"$main_name\"}" ws_placed
    if create_output "$second" >/dev/null; then
      made=true
      ok "the workspaces shot adds $second"
      expect_poll "$second gets a bar" 2 layer_count vgs:bar
      for n in 2 3 1; do
        expect "the workspaces shot focuses workspace $n" ok hypr dispatch "hl.dsp.focus({ workspace = \"$n\" })"
        expect_poll "workspace $n is focused for its window" "$n" ws_focused
        if open_toplevel "$sandbox/workspaces-shot-$1-$n.log" smoke.workspaces "Workspace $n"; then pids+=("$toplevel_pid"); else fail "the workspace $n window maps"; fi
      done
      expect_poll "the first monitor holds 1 and $second holds 2 and 3" "{\"1\":\"$main_name\",\"2\":\"$second\",\"3\":\"$second\"}" ws_placed
      if [[ $split == true ]]; then
        ws_set '{"thisDisplayOnly": true}' || fail "Split by display could not be turned on"
        expect_poll "the first bar shows the 1 it holds" '[[1,true]]' ws_pills "$main_name" "$id"
        expect_poll "$second's bar shows the 2 and 3 it holds and lights the 3 it shows" '[[2,false],[3,true]]' ws_pills "$second" "$id"
      else
        expect_poll "the first bar shows 1, 2 and 3" '[[1,true],[2,false],[3,false]]' ws_pills "$main_name" "$id"
        expect_poll "$second's bar shows 1, 2 and 3" '[[1,true],[2,false],[3,false]]' ws_pills "$second" "$id"
      fi
      take "workspaces-$1-bar-first"
      SHOT_OUTPUT="$second"
      take "workspaces-$1-bar-second"
      SHOT_OUTPUT="$saved_output"
      if [[ $split == true ]]; then
        settings_page_open vgs.workspaces
        take "workspaces-$1-settings"
        settings_page_close vgs.workspaces
      else
        settings_page_open vgs.bar
        expect_poll "the Bar's page draws its Workspaces field" '"boolean"' workspaces_shot_bar_field
        take "workspaces-$1-bar-settings"
        settings_page_close vgs.bar
      fi
    else
      fail "the workspaces shot could not add $second"
    fi
  else
    fail "the workspaces shot could not write its workspace rules"
  fi
  for pid in "${pids[@]}"; do close_toplevel "$pid" "the workspaces shot closes its window"; done
  if [[ $made == true ]]; then
    expect "the workspaces shot removes $second" ok hypr output remove "$second"
    expect_poll "one bar is left after $second goes" 1 layer_count vgs:bar
  fi
  hypr_lua_restore "workspaces-scene-$1"
  expect "the harness's configuration reloads after the workspaces shot" ok hypr reload config-only
  expect_poll "the harness's workspaces return after the workspaces shot" "{\"1\":\"$main_name\",\"100\":\"$main_name\",\"2\":\"$main_name\"}" ws_placed
  cp -- "$saved" "$config.next" && mv -T -- "$config.next" "$config" || fail "the user file is put back after the workspaces shot"
  expect "the saved configuration reloads after the workspaces shot" ok ipc shell reloadConfig
}
