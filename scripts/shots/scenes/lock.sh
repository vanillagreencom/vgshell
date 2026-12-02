# Sourced by scripts/sandbox-shots.sh.

scene_lock_ships() { ships_plugin vgs.lock; }

scene_lock_order() { echo 17; }

scene_lock_setup() {
  lock_row_quiet
}

lock_failures() { ipc vgs.lock invoke status '' | py_reply 'import json,sys; print(json.load(sys.stdin)["failures"])'; }

# lock_fail N: N wrong attempts through the service's own failure step,
# with no PAM.
lock_fail() {
  local i
  for ((i = 0; i < $1; i++)); do
    [[ $(ipc smoke invokeInstance service vgs.lock fail '') != no-function ]] || { fail "vgs.lock has no fail()"; return; }
  done
}

scene_lock() { # MODE
  local probe
  probe="$(plugin_enabled acme.probe)" || probe=unreadable
  [[ $probe != True ]] || expect "disabling the probe fixture, which holds lock, is allowed" ok ipc shell setPluginEnabled acme.probe false
  expect "enabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock true
  expect_poll "vgs.lock is built" True record_exists vgs.lock
  expect "the lock answers ok" ok ipc vgs.lock invoke lock ''
  expect_poll "the lock is confirmed with the lock screen" '[true, true, true]' lock_core
  take "lock-$1"
  lock_fail 1
  expect_poll "one wrong attempt is shown" 1 lock_failures
  take "lock-$1-wrong"
  lock_fail 9
  expect_poll "ten wrong attempts are shown" 10 lock_failures
  take "lock-$1-pause"
  expect "the probe releases the lock" ok ipc smoke sessionUnlock
  expect_poll "the core holds no lock" '[false, false, true]' lock_core
  expect "disabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock false
  expect_poll "vgs.lock is gone" False record_exists vgs.lock
  [[ $probe != True ]] || expect "re-enabling the probe fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
}
