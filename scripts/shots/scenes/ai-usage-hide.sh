# Sourced by scripts/sandbox-shots.sh.

scene_ai-usage-hide_ships() { ships_plugin vgs.ai-usage; }

scene_ai-usage-hide_plan() {
  need_setup ai-usage
}

scene_ai-usage-hide_prelaunch() {
  scene_ai-usage_prelaunch
}

# AI Usage's View setting set to VIEW, or left to its default when VIEW
# is empty.
usage_shot_view() { # VIEW
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || return 1
import json, os, sys
path, view = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.ai-usage"), None)
if row is None:
    row = {"id": "vgs.ai-usage"}
    rows.append(row)
if view:
    row["view"] = view
else:
    row.pop("view", None)
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY2
  expect "AI Usage's view reloads" ok ipc shell reloadConfig
}

# AI Usage's dropdown over the Claude Code account whose sign-in file the
# helper cannot read and the Codex account, the others hidden; then with
# its reset calendar open. Where the tree draws a card's More actions, Tab
# then takes the keys to the first card's, Enter opens its menu, typing h
# highlights Hide wherever the menu lists it, and Enter hides that account,
# which moves the keys to the Codex card's. A
# tree without More actions has its dropdown and calendar shots alone.
# Last, the dropdown in Compact view over the cards left.
usage_shot_menu_open() { if [[ $(ipc smoke popupItemGeometry panel vgs.ai-usage "" "" MenuItem Hide) == \[* ]]; then echo open; else echo closed; fi; }

# Whether the open menu's window holds the keys, which can follow its open.
usage_shot_menu_keys() { ipc smoke popupFocus panel vgs.ai-usage | py_reply 'import sys; print(sys.stdin.read().strip().startswith("["))'; }

# usage_shot_tab_to_more: Tab until the keys are on a More actions, up to
# 20 presses, each waiting up to 1 s for the focused item's reading to move.
usage_shot_tab_to_more() {
  local want='["IconButton","More actions"]' at before
  at="$(ipc smoke activeFocusItem panel vgs.ai-usage)" || at=unreadable
  for _ in $(seq 1 20); do
    [[ $at == "$want" ]] && return 0
    before="$at"
    type_keys -k Tab || return 1
    for _ in $(seq 1 10); do
      at="$(ipc smoke activeFocusItem panel vgs.ai-usage)" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
  [[ $at == "$want" ]]
}

scene_ai-usage-hide() { # MODE
  local others
  others="$(ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys; print(json.dumps([a["id"] for a in json.load(sys.stdin)["accounts"] if a["state"] != "failed" and not (a["provider"] == "codex" and a["state"] == "ok")]))')" \
    || fail "the accounts to hide could not be read"
  usage_shot_hidden "$others"
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage over the unreadable sign-in failed"
  expect_poll "the dropdown draws the unreadable sign-in's card and the Codex card" '[["claude", "failed"], ["codex", "ok"]]' usage_shot_cards
  park_pointer
  take "ai-usage-hide-$1-panel"
  usage_shot_calendar_click || fail "the click that opens the reset calendar failed"
  expect_poll "the reset calendar opens" true ipc smoke readInstance panel vgs.ai-usage calendarOpen
  expect_poll "the reset calendar lists its days" True usage_shot_calendar
  park_pointer
  take "ai-usage-hide-$1-calendar"
  # The size each mark, on the cards and in the calendar, loaded at
  # beside its box, so the shots' sharpness reads against it.
  ipc smoke images panel vgs.ai-usage >"$SHOT_DIR/ai-usage-hide-$1-images.json" || fail "the dropdown's images are unreadable"
  usage_shot_calendar_click || fail "the click that closes the reset calendar failed"
  expect_poll "the reset calendar closes" false ipc smoke readInstance panel vgs.ai-usage calendarOpen
  park_pointer
  if [[ $(ipc smoke labelledGeometry panel vgs.ai-usage IconButton "More actions") == \[* ]]; then
    usage_shot_tab_to_more || fail "Tab never reached More actions"
    expect_poll "More actions shows its focus ring" '["IconButton","More actions",true,true,true]' ipc smoke focused panel vgs.ai-usage
    # A posed shot: a plain one clears the ring it shows.
    take_posed "ai-usage-hide-$1-focus"
    type_keys -k Return || fail "Enter on More actions failed"
    expect_poll "Enter on More actions opens the card's menu" open usage_shot_menu_open
    take_posed "ai-usage-hide-$1-menu"
    expect_poll "the card's menu holds the keys" True usage_shot_menu_keys
    type_keys h || fail "typing h to highlight Hide failed"
    type_keys -k Return || fail "Enter on Hide failed"
    expect_poll "Hide takes the unreadable sign-in's card away" '[["codex", "ok"]]' usage_shot_cards
    expect_poll "Hide moves the keys to the Codex card's More actions" '["IconButton","More actions",true,true,true]' ipc smoke focused panel vgs.ai-usage
    take_posed "ai-usage-hide-$1-hidden"
  fi
  usage_shot_close "over the unreadable sign-in"
  usage_shot_view compact
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage in Compact view failed"
  expect_poll "the dropdown draws Compact view" false ipc smoke readInstance panel vgs.ai-usage fullView
  park_pointer
  take "ai-usage-hide-$1-compact"
  usage_shot_close "in Compact view"
  usage_shot_view ""
  usage_shot_hidden '[]'
}

usage_shot_cards() { ipc smoke readInstance panel vgs.ai-usage rows | py_reply 'import json,sys; print(json.dumps([[r["provider"], r["state"]] for r in json.load(sys.stdin)]))'; }
