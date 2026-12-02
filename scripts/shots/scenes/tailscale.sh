# Sourced by scripts/sandbox-shots.sh.

scene_tailscale_ships() { ships_plugin vgs.system vgs.tailscale; }

scene_tailscale_order() { echo 12; }

tailscale_shot_inbound() { ipc smoke readMatchingDescendant panel vgs.tailscale Disclosure objectName tailscale-inbound "$1"; }

scene_tailscale() { # MODE
  tailscale_shot_prepare || return 0
  tailscale_shot_views "$1"
  tailscale_shot_finish
}

# The pane, dropdown and widget shots of scene_tailscale. A step that
# stops the shots records its failure and returns 0, so the scene's
# teardown still runs. The scene calls this outside any condition: there
# errexit still ends the run at a failure nothing recorded, where a call
# in an || list would run this body with errexit off.
tailscale_shot_views() { # MODE
  expect "System enables for the Tailscale shot" ok ipc shell setPluginEnabled vgs.system true
  expect "the Tailscale pane summons" ok ipc shell summon window vgs.system '{"pane":"vgs.tailscale"}'
  expect_poll "the Tailscale pane reads its fixture" '["running", 2]' tailscale_shot_read
  park_pointer
  take "tailscale-$1-pane"
  expect "the last Tailscale setting scrolls into the pane" scrolled tailscale_shot_end
  park_pointer
  take "tailscale-$1-pane-end"
  # While this device waits for approval the pane keeps the account and
  # this device.
  tailscale_shot_status NeedsMachineAuth
  expect "Tailscale reads this device waiting for approval" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the Tailscale pane reads waiting for approval" '["needs-approval", 2]' tailscale_shot_read
  expect "the approval pane scrolls to its top" top tailscale_shot_top
  take "tailscale-$1-pane-approval"
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/sheet.json")" status --json
  expect "Tailscale reads its running fixture after the approval shot" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the Tailscale pane reads its running fixture again" '["running", 2]' tailscale_shot_read
  expect "the Tailscale System window closes" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.tailscale || fail "the click on the Tailscale widget failed"
  expect_poll "the Tailscale dropdown opens" shown tailscale_shot_panel
  park_pointer
  take "tailscale-$1-dropdown"
  # A tree that draws who is connected to this device opens that row.
  local inbound
  inbound="$(tailscale_shot_inbound visible)" || { fail "the Tailscale dropdown's Connected to this device row is unreadable"; return 0; }
  if [[ $inbound == true ]]; then
    tailscale_flyout_tab_to "[\"$disclosure_row\",\"Connected to this device\"]" || return 0
    type_keys -k space || fail "Space on the Connected to this device row failed"
    expect_poll "the Connected to this device row opens" true tailscale_shot_inbound expanded
    park_pointer
    take "tailscale-$1-dropdown-connected"
  fi
  expect "the Tailscale dropdown hides" ok ipc shell hide panel vgs.tailscale
  backend_widget_shots tailscale "$1" || return 0
  tailscale_starting_shot "$1"
}

# tailscale_shot_status STATE: the design's tailnet with BackendState STATE
# as the stand-in's status answer.
tailscale_shot_status() { # STATE
  local doc
  doc="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d["BackendState"]=sys.argv[2]; print(json.dumps(d))' "$repo/scripts/fixtures/tailscale/sheet.json" "$1")" || { fail "the $1 Tailscale fixture is unreadable"; return 1; }
  device_reply tailscale 0 "$doc" status --json
}

# The pane's state line revealed in the System window, which holds the
# pane's scroll area, rests the pane at its top: `top`, else the probe's
# reply.
tailscale_shot_top() { ipc smoke revealText window vgs.system Label "Waiting for approval" | py_reply 'import sys; s=sys.stdin.read().strip(); print("top" if s in ("0", "0.0") else s)'; }
