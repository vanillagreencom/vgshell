# Sourced by scripts/sandbox-shots.sh.

scene_updates-tooltip_ships() { scene_ships bar && ships_plugin vgs.settings; }

scene_updates-tooltip_plan() {
  need_setup launcher panels bar
}

updates_tooltip_snapshot() {
  python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" <<'PY'
import json
import sys
import time

with open(sys.argv[1]) as source:
    snapshot = json.load(source)
checked = int(time.time() * 1000) - 60 * 1000
snapshot["checkedAt"] = checked
for row in snapshot["sources"]:
    row["checkedAt"] = checked
    if row["source"] == "vgs":
        row.update(count=None, error="compare=timeout", packages=[])
print(json.dumps({"args": [json.dumps(snapshot)]}))
PY
}

scene_updates-tooltip() { # MODE
  local fixture id
  fixture="$(updates_tooltip_snapshot)" || { fail "the Updates timeout fixture is unreadable"; return 1; }
  expect "Updates reads the timeout fixture" true ipc smoke invokeInstanceArgs service vgs.updates acceptCache "$fixture"
  expect_poll "Updates keeps the other counts after the timeout" 5 updates_pending
  expect "Updates runs no check for the tooltip" False updates_checking
  warden_status calm warn
  for id in vgs.updates vgs.agent-warden vgs.settings; do
    hover_widget "the pointer rests on $id" "$id" || return 1
    expect_poll "the $id tooltip opens" true tooltip_opened "$id"
    take_posed "updates-tooltip-$1-${id#vgs.}"
    park_pointer
    expect_poll "the $id tooltip closes" false tooltip_opened "$id"
  done
}
