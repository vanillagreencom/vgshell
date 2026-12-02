# Sourced by scripts/sandbox-shots.sh.

scene_manager_ships() { [[ $manager_scene == manager ]]; }

scene_manager_revision_order() { if scene_manager_ships; then echo 2; fi; }

manager_mapped() { [[ $(ipc smoke instanceGeometry panel vgs.bar) != absent ]] && echo mapped || echo absent; }

manager_listed() { ipc smoke readInstance panel vgs.bar plugins | python3 -c 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and len(json.loads(t)) > 0)'; }

scene_manager() { # MODE
  local first
  click_centre "$(bar_key)" vgs.bar/right-manager || fail "the click on the manager button failed"
  expect_poll "the manager panel maps under its button" mapped manager_mapped
  expect_poll "the manager panel lists its plugins" True manager_listed
  take "manager-$1"
  first="$(ipc smoke readInstance panel vgs.bar plugins | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["name"])')" || first=""
  hover_on "the pointer rests on the manager's first row" panel vgs.bar ListItem "$first" && take_posed "manager-$1-hover"
  park_pointer
  expect "the manager panel closes" ok ipc smoke invokeInstance "$(bar_key)" vgs.bar/right-manager toggle ''
}
