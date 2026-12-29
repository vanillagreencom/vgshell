# The row and scene use the same private receiver and discovery process.
sm_id=vgs.screen-mirroring
sm_dir="$shim/mirroring"
sm_acquired=false
sm_tools=(cast-helper avahi-browse doubletake)
sm_read() { ipc smoke readInstance "$1" "$sm_id" "$2"; }
sm_action() { ipc smoke invokeInstance panel "$sm_id" "$1" "${2:-}"; }
sm_file() { [[ -s $sm_dir/$1 ]] && echo ready || echo waiting; }

sm_setup() {
  local tool
  for tool in "${sm_tools[@]}"; do
    if [[ $(shell_resolves "$tool") != none || -e $shim/$tool || -L $shim/$tool ]]; then
      fail "Mirror: a host command would be reachable for $tool"
      return 1
    fi
  done
  mkdir -m 700 -- "$sm_dir" || return
  sm_acquired=true
  install -m 700 -- "$1/scripts/smoke/fixtures/mirroring.py" "$sm_dir/mirroring.py" || return
  spawn "$sm_dir/receiver.log" "${shell_env[@]}" "$sm_dir/mirroring.py" || return
  sm_pid="$spawn_pid"
  expect_poll "The private TV accepts loopback connections" ready sm_file port
  [[ -s $sm_dir/port ]] || return 1
  for tool in "${sm_tools[@]}"; do
    if [[ $(shell_resolves "$tool") != "$shim/$tool" || ! $shim/$tool -ef $sm_dir/mirroring.py ]]; then
      fail "Mirror: $tool does not resolve to the stand-in"
      return 1
    fi
  done
  device_reply systemctl 0 "" is-active --quiet avahi-daemon.service || return
  device_reply systemctl 3 inactive is-active -- firewalld.service || return
  rescan "The shell reads the three stand-ins" --allow-plain-ok
  expect "Screen mirroring is enabled" ok ipc shell setPluginEnabled "$sm_id" true
  expect_poll "The mirroring service is built" True record_exists "$sm_id"
  expect "The mirroring widget is placed" ok ipc shell setPluginPlaced "$sm_id" true
  expect_poll "The bar draws the widget" true sm_read service barPresented
  expect_poll "The service has no idle helper" false sm_read service helperRunning
}

sm_open() {
  click_centre "$(bar_key)" "$sm_id" || { fail "The mirroring widget did not open"; return 1; }
  expect_poll "The panel has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  expect_poll "The panel lists the dual TV and the Roku" '["chromecast:abc", "airplay:aa:bb:cc:dd:ee:ff"]' \
    sm_read_devices
}
sm_read_devices() {
  sm_read panel devices | py_reply 'import json,sys; print(json.dumps([x["id"] for x in json.load(sys.stdin)]))'
}
sm_cleanup() {
  local tool
  [[ $sm_acquired == true ]] || return 0
  if [[ -n ${sm_pid:-} ]]; then
    display_record_call stop-process "$sm_pid" "$BASHPID" "$stop_lock_wait_s" >/dev/null || return
    wait "$sm_pid" 2>/dev/null || :
    sm_pid=""
  fi
  for tool in "${sm_tools[@]}"; do
    if [[ $shim/$tool -ef $sm_dir/mirroring.py ]]; then
      rm -- "$shim/$tool" || return
    fi
    if [[ $(shell_resolves "$tool") != none ]]; then
      fail "Mirror: $tool leaked through the private search path"
      return 1
    fi
  done
  device_reply_clear systemctl || return
  rm -rf -- "${sm_dir:?}"
  sm_acquired=false
}
