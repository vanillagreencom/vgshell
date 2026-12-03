# Sourced by scripts/sandbox-shots.sh.

scene_ai-usage-states_ships() { ships_plugin vgs.ai-usage; }

scene_ai-usage-states_plan() {
  need_setup ai-usage
}

scene_ai-usage-states_prelaunch() {
  scene_ai-usage_prelaunch
}

usage_shot_open() { # LABEL
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage $1 failed"
  expect_poll "the widget opens its panel $1" True usage_shot_rows
  park_pointer
}

# AI Usage's dropdown over every account, then with the planted Claude
# Code accounts, one at its full weekly limit and one with no figures, as
# its only Claude Code cards.
scene_ai-usage-states() { # MODE
  local others
  usage_shot_open "over every account"
  take "ai-usage-states-$1-order"
  usage_shot_close "over every account"
  others="$(ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys
accounts=[a for a in json.load(sys.stdin)["accounts"] if a["provider"] == "claude"]
special={"full@example.invalid", "limited@example.invalid"}
full=[a for a in accounts if a["email"] == "full@example.invalid"]
limited=[a for a in accounts if a["email"] == "limited@example.invalid"]
if len(full) != 1 or full[0]["state"] != "ok" or not any(w["name"] == "seven_day" and w["usedPercent"] == 100 for w in full[0]["windows"]):
    sys.exit("the full Claude Code account did not read its weekly limit")
if len(limited) != 1 or limited[0]["state"] != "limited" or limited[0]["windows"]:
    sys.exit("the throttled Claude Code account did not read limited without figures")
print(json.dumps([a["id"] for a in accounts if a["email"] not in special]))')" \
    || { fail "the other Claude Code accounts could not be read"; return 1; }
  usage_shot_hidden "$others"
  usage_shot_open "over the planted states"
  take "ai-usage-states-$1-panel"
  usage_shot_close "over the planted states"
  usage_shot_hidden '[]'
}
