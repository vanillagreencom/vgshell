# Sourced by scripts/sandbox-shots.sh.

scene_power-menu_ships() { ships_plugin vgs.power vgs.settings; }

scene_power-menu() { # MODE
  local mode="$1" name="power-menu-$1" box
  power_logind_start || return
  printf '2\n' >"$power_sleep_replies/Display"
  printf 'yes\n' >"$power_sleep_replies/CanReboot"
  printf 'yes\n' >"$power_sleep_replies/CanPowerOff"
  expect "Power enables for the menu shot" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "Log out is offered by the fake session" True power_menu_shot_offers_logout
  close_notices
  expect "the power menu opens" ok ipc shell summon overlay vgs.power '{}'
  expect_poll "the power menu has keyboard focus" true ipc smoke activeFocusIn overlay vgs.power

  box="$(ipc smoke itemValues overlay vgs.power Surface x,y,width,height,surface |
    py_reply 'import json,sys; card,=[r for r in json.load(sys.stdin) if r.get("surface") == "indicators"]; print(json.dumps([card[k] for k in ("x","y","width","height")]))')" || return
  record_item "$name" "$box"
  take "$name"
  power_menu_shot_spacing overlay vgs.power Power Log\ out "$mode"
  type_keys -k Escape || fail "Escape did not reach the power menu"
  expect_poll "Escape closes the power menu" 0 layer_count vgs:overlay

  expect "Plugins opens for the spacing comparison" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Plugins window maps" 1 settings_count
  local first
  first="$(ipc smoke itemValues "$settings_kind" vgs.settings NavigationRow text,visible |
    py_reply 'import json,sys; print(next(r["text"] for r in json.load(sys.stdin) if r["visible"]))')" || return
  record_item "$name-plugins" "$(surface_box "$settings_surface")"
  take "$name-plugins"
  power_menu_shot_spacing "$settings_kind" vgs.settings Plugins "$first" "$mode"
  settings_close
  expect "Power disables after the menu shot" ok ipc shell setPluginEnabled vgs.power false
  power_logind_stop
}

power_menu_shot_offers_logout() {
  ipc smoke statusValues vgs.power |
    py_reply 'import json,sys; actions=json.load(sys.stdin).get("actions",{}); print(actions.get("state") == "ready" and "logout" in actions["offered"])'
}

power_menu_shot_spacing() { # HOST PLUGIN TITLE FIRST_ROW MODE
  local host="$1" plugin="$2" title="$3" first="$4" mode="$5"
  local reading gaps
  reading="$(ipc smoke textInk "$host" "$plugin" DisplayedText)" || return
  gaps="$(py_reply 'import json,sys
title, first = sys.argv[1:]
ink = json.load(sys.stdin)
title_box = next(r["ink"] for r in ink if r["text"] == title)
row_box = next(r["ink"] for r in ink if r["text"] == first)
print(json.dumps({"title": title, "firstRow": first, "inkGap": row_box[1] - title_box[1] - title_box[3]}))' "$title" "$first" <<<"$reading")" || return
  printf '%s\n' "$gaps" >"$SHOT_DIR/power-menu-$mode-$plugin-spacing.json"
  ipc smoke itemValues "$host" "$plugin" Pane headerGap,titleToHeaderGap,bodyGap,visible \
    >"$SHOT_DIR/power-menu-$mode-$plugin-layout.json"
  ipc smoke themeValue stack.titleSpace >"$SHOT_DIR/power-menu-$mode-title-space.txt"
}
