# Sourced by scripts/sandbox-shots.sh.

scene_screensaver-lock_ships() { ships_plugin vgs.screensaver vgs.lock; }

scene_screensaver-lock() { # MODE
  local probe saver locker config="$home/.config/vgshell/shell.json"
  if ! command -v ttfx >/dev/null 2>&1; then
    printf 'sandbox-shots: scene=screensaver-lock mode=%s status=not-measured missing=ttfx\n' "$1"
    unmeasured=$((unmeasured + 1))
    return 0
  fi
  probe="$(plugin_enabled acme.probe)" || probe=unreadable
  saver="$(plugin_enabled vgs.screensaver)" || saver=unreadable
  locker="$(plugin_enabled vgs.lock)" || locker=unreadable
  [[ $probe != True ]] || expect "disabling the probe fixture, which holds lock, is allowed" ok ipc shell setPluginEnabled acme.probe false
  screensaver_lock_settings() { # SCREENSAVER_JSON LOCK_JSON
    python3 - "$config" "$1" "$2" <<'PY'
import json, os, sys
path, saver, lock = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3])
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
for plugin, patch in (("vgs.screensaver", saver), ("vgs.lock", lock)):
    row = next((r for r in rows if r.get("id") == plugin), None)
    if row is None:
        row = {"id": plugin}
        rows.append(row)
    for key, value in patch.items():
        if value is None:
            row.pop(key, None)
        else:
            row[key] = value
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PY
  }
  screensaver_lock_settings '{"idleEnabled": true, "idleSeconds": 2, "effect": "colorshift", "frameRate": 30}' '{"idleLockSeconds": 20, "lockBeforeSleep": false}'
  expect "reload config for the screensaver-lock shots" ok ipc shell reloadConfig
  expect "enabling vgs.screensaver is allowed" ok ipc shell setPluginEnabled vgs.screensaver true
  expect "enabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock true
  expect_poll "vgs.screensaver is built" True record_exists vgs.screensaver
  expect_poll "vgs.lock is built" True record_exists vgs.lock
  park_pointer
  expect_poll "the idle screensaver maps its cover" 1 layer_count vgs:cover
  # colorshift keeps the art on the canvas and only moves its colours, so
  # every shot shows the art; an animated shot ends within SHOT_SETTLE_S,
  # 5 s, well before the 20 s lock.
  sleep 6
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-lock-$1-running"
  expect_poll "the idle lock is confirmed" '[true, true, true]' lock_core
  sleep 2
  # The tree's cover record, absent on a tree before the secure cover.
  printf 'sandbox-shots: screensaver-lock mode=%s state=locked cover=%s\n' "$1" "$(ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("cover")))')"
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-lock-$1-locked"
  hover "$((mon_w / 2))" "$((mon_h / 3))" || fail "the first pointer move under the lock failed"
  sleep 2
  park_pointer
  sleep 1
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-lock-$1-revealed"
  expect "the probe releases the lock" ok ipc smoke sessionUnlock
  expect_poll "the core holds no lock" '[false, false, true]' lock_core
  screensaver_lock_settings '{"idleEnabled": null, "idleSeconds": null, "effect": null, "frameRate": null}' '{"idleLockSeconds": null, "lockBeforeSleep": null}'
  expect "reload config after the screensaver-lock shots" ok ipc shell reloadConfig
  [[ $saver == True ]] || expect "disabling vgs.screensaver after the shots is allowed" ok ipc shell setPluginEnabled vgs.screensaver false
  [[ $locker == True ]] || expect "disabling vgs.lock after the shots is allowed" ok ipc shell setPluginEnabled vgs.lock false
  [[ $probe != True ]] || expect "re-enabling the probe fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
}
