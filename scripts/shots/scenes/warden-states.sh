# Sourced by scripts/sandbox-shots.sh.
# warden-states, taken only when named, is the Agent Warden panel opened
# from its shield over each state of vsys's status fixtures, then one
# notification card per level; the fixtures are this checkout's, so a
# --rev tree reads the same statuses. --warden-shots LIST, a comma list of
# its shot names such as warning-plus-info,notice-info, takes only those.

scene_warden-states_ships() { ships_plugin vgs.agent-warden vgs.notifications; }

scene_warden-states_setup() {
      # The warden reads each status from its runtime dir, with a vsys
      # stand-in whose summary the scene writes, panels' one memory warning
      # until a shot names another (warden_shot_vsys_put); notices go to the
      # sandbox's own notification server, which the scene turns on for its
      # cards.
      warden_shot_vsys_put memory
      cat >"$shim/vsys" <<SH
#!/usr/bin/env bash
[[ "\$*" == "--once --summary" ]] || exit 0
cat -- '$sandbox/vsys-summary.json'
SH
      chmod 755 "$shim/vsys"
      mkdir -p -- "$warden_dir"
      warden_put calm 0 >/dev/null || fail "writing the warden's calm status failed"
      tree_rescan "the warden's stand-ins are scanned"
      expect "enabling vgs.agent-warden is allowed" ok ipc shell setPluginEnabled vgs.agent-warden true
      expect_poll "vgs.agent-warden is built" True record_exists vgs.agent-warden
}

scene_warden-states_init() {
  # warden-states, taken only when named: the Agent Warden panel opened from
  # its shield over each state of vsys's status fixtures, then one
  # notification card per level, on a tree from before vsys's status items
  # (WardenLogic.js without LEVELS) and on one after. Each tree names its
  # states its own way, so each row names both.
  warden_shot_items=false
  # A tree whose service counts vsys's summary causes in its state reads a
  # calm or info status as warn under the stand-in vsys's one warning.
  warden_shot_summary=false
  return 0
}

warden_shot_vsys_put() { # memory|quiet
  local verdict='[]'
  [[ $1 == quiet ]] || verdict='[{"cause": "memory-high", "level": "warn", "subject": "/agents.slice", "title": "1 group is near the memory threshold", "processes": [{"pid": 4242, "name": "node"}, {"pid": 4243, "name": "bash"}], "open": []}]'
  printf '{"schema": "vsys.summary.v2", "time": 1, "verdict": %s, "meters": [], "errors": []}\n' "$verdict" >"$sandbox/vsys-summary.json.tmp" &&
    mv -f -- "$sandbox/vsys-summary.json.tmp" "$sandbox/vsys-summary.json" || fail "writing the stand-in vsys's $1 summary failed"
  warden_shot_vsys="$1"
}

warden_shot_want() { # AFTER BEFORE: the state the tree reads
  if "$warden_shot_summary" && [[ $warden_shot_vsys == memory && ( $1 == calm || $1 == info ) ]]; then echo warn
  elif "$warden_shot_items"; then echo "$1"; else echo "$2"; fi
}

# warden_shot_put NAME: status NAME written fresh, as warden_put writes
# it: a fixture's name, `not-json` for text no JSON reader takes, or
# `near-limit+leftover-idle`, near-limit's status with leftover-idle's
# item, orphans and leftover lanes added.
warden_shot_put() {
  if [[ $1 == not-json ]]; then
    printf 'not json\n' >"$warden_dir/status.tmp" && mv -f -- "$warden_dir/status.tmp" "$warden_dir/status.json"
    return
  fi
  [[ $1 == *+* ]] || { warden_put "$1" 0 >/dev/null; return; }
  python3 - "$warden_fixtures/status-${1%%+*}.json" "$warden_fixtures/status-${1#*+}.json" "$warden_dir" <<'PY2'
import json, os, sys, time
base, extra = (json.load(open(path)) for path in sys.argv[1:3])
orphans = [o["scope"] for o in extra["orphans"]]
base["items"] += extra["items"]
base["orphans"] += extra["orphans"]
base["lanes"] += [lane for lane in extra["lanes"] if lane["scope"] in orphans]
base["leftovers"] = extra["leftovers"]
base["time"] = int(time.time())
for event in base["events"]:
    event["time"] = base["time"]
tmp = os.path.join(sys.argv[3], "status.tmp.%d" % os.getpid())
json.dump(base, open(tmp, "w"))
os.replace(tmp, os.path.join(sys.argv[3], "status.json"))
PY2
}

# warden_shot_status NAME AFTER BEFORE: status NAME written, then read back
# as the tree's state.
warden_shot_status() {
  local want
  want="$(warden_shot_want "$2" "$3")"
  warden_shot_put "$1" || fail "writing the warden's $1 status failed"
  expect_poll "the warden reads its $1 status as $want" "$want" warden_detail_state
}

# warden_shot_notify MODE: the plugin's `notify` setting written into its
# plugins row; then the service reads it.
warden_shot_notify() {
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || fail "writing the warden's notify setting failed"
import json, os, sys
path, mode = sys.argv[1], sys.argv[2]
data = json.load(open(path))
rows = data.setdefault("plugins", [])
at = [i for i, r in enumerate(rows) if r == "vgs.agent-warden" or (isinstance(r, dict) and r.get("id") == "vgs.agent-warden")]
if not at:
    rows.append({"id": "vgs.agent-warden"})
    at = [len(rows) - 1]
row = rows[at[0]] if isinstance(rows[at[0]], dict) else {"id": "vgs.agent-warden"}
row["notify"] = mode
rows[at[0]] = row
json.dump(data, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
PY2
  expect_poll "the warden reads notify: $1" "\"$1\"" ipc smoke readInstance service vgs.agent-warden mode
}

# The Agent Warden cards on screen as `<count> <boxes>`.
warden_shot_cards() { ipc smoke layerItems vgs.notifications NotificationCard app | py_reply 'import json,sys
t = sys.stdin.read().strip()
rows = json.loads(t) if t.startswith("[") else []
boxes = [r[1] for r in rows if r[2].get("app") == "Agent Warden"]
print(len(boxes), json.dumps(boxes))'; }

# warden_shot_cards_settled LABEL: the warden's cards on screen, one or
# more, the same in two readings 0.3 s apart, so every notice one status
# sent is in and none moves; a low toast lasts 5 s
# (NotificationLogic.LOW_LIFETIME), so the readings stay short.
warden_shot_cards_settled() {
  local first second
  for _ in $(seq 1 40); do
    first="$(warden_shot_cards)" || first=""
    sleep 0.3
    second="$(warden_shot_cards)" || second=""
    [[ -n $first && $first == "$second" && $first != 0\ * ]] && { ok "$1"; return 0; }
  done
  fail "$1: the cards never settled: ${second:-unread}"
  return 1
}

warden_shot_open() { # LABEL
  bar_widget_reveal vgs.agent-warden || { fail "$1: the shield could not be revealed"; return 1; }
  click_in vgs:bar "$(bar_key)" vgs.agent-warden BarItem "Agent Warden" || { fail "$1: the click on the shield failed"; return 1; }
  expect_poll "$1: the shield opens the warden's panel" True warden_panel_lines
}

warden_shot_close() { # LABEL
  expect "$1: the warden's panel hides" ok ipc shell hide panel vgs.agent-warden
  expect_poll "$1: the warden's panel is gone" absent warden_panel_texts
}

scene_warden-states() { # MODE
  local mode="$1" row name fixture after before level notify
  ! tree_has shell/plugins/vgs.agent-warden/WardenLogic.js "var LEVELS" || warden_shot_items=true
  ! tree_has shell/plugins/vgs.agent-warden/WardenLogic.js "function withCauses" || warden_shot_summary=true
  warden_shot_notify off
  # NAME FIXTURE AFTER BEFORE VSYS: the shot's name, the status written,
  # the state each tree reads it as, and the stand-in vsys's summary, which
  # the service reads again at the new status.
  for row in "calm calm calm calm quiet" "info-only leftover-idle info look quiet" "warning-near-limit near-limit warn look memory" \
    "warning-leftover-busy leftover-busy warn look memory" "warning-plus-info near-limit+leftover-idle warn look memory" \
    "critical holding-off danger problem memory" "unreadable not-json not-checking not-checking memory"; do
    read -r name fixture after before vsys <<<"$row"
    [[ -z $warden_shots || ,$warden_shots, == *,$name,* ]] || continue
    warden_shot_vsys_put "$vsys"
    warden_shot_status "$fixture" "$after" "$before"
    warden_shot_open "$name" || continue
    park_pointer
    take "warden-states-$mode-$name"
    warden_shot_close "$name"
  done
  [[ -z $warden_shots || ,$warden_shots, == *,notice-* ]] || return 0
  notes_on "Warden notice shots"
  warden_shot_vsys_put memory
  # LEVEL FIXTURE AFTER BEFORE NOTIFY: the card's level, the status
  # written, the state each tree reads it as and the `notify` setting that
  # sends it.
  for row in "info reaped info problem everything" "warning near-limit warn look problems" "critical holding-off danger problem problems"; do
    read -r level fixture after before notify <<<"$row"
    [[ -z $warden_shots || ,$warden_shots, == *,notice-$level,* ]] || continue
    # A calm status holds no episode, so the next one opens fresh.
    warden_shot_status calm calm calm
    notes_clear "warden notice $level"
    warden_shot_notify "$notify"
    warden_shot_status "$fixture" "$after" "$before"
    warden_shot_cards_settled "the $level notice is on screen" || continue
    # A card keeps drawing while it shows, so shot() never sees two equal
    # frames before a low toast's 5 s end; its place has settled above,
    # so the last frame of a 1 s window is the card at rest.
    SHOT_SETTLE_S=1 take "warden-states-$mode-notice-$level"
  done
  warden_shot_status calm calm calm
  notes_off "Warden notice shots"
  warden_shot_notify off
}
