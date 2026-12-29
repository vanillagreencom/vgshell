# The tray's arrow after a drawer icon's menu (VGS-2908). Two stand-in tray
# apps, scripts/smoke/fixtures/tray/mock-sni.py, run on the sandbox's
# private session bus with vgs.tray enabled and placed, so both icons sit
# in the drawer. A right click opens Smoke Tray A's menu, which holds the
# drawer open, and Escape closes it; a second menu closes on a click on
# the arrow, which also holds the drawer; a third is open while a second
# copy of the apps registers and rebuilds the drawer, as a second Slack
# does. After each, a click on the arrow holds the drawer, which stays
# open once the pointer leaves, and a second click releases it, which
# shuts it. Every click is a real one on the drawn item through the
# pointer helper. The row stops the apps, restores the user file and
# puts the pointer back. No latency budget: reads poll state.
# loads: scripts/smoke/fixtures/tray/* -- a fixture the row starts
set -euo pipefail
tray_file="$home/.config/vgshell/shell.json"
tray_saved="$sandbox/shell-before-tray.json"
tray_pointer="$pointer_at"
tray_record="$sandbox/tray-record"
tray_mock_pid=""
cp -- "$tray_file" "$tray_saved"

tray_read() { ipc smoke readInstance "$(bar_key)" vgs.tray "$1"; }
tray_drawer() { tray_read buckets | py_reply 'import json,sys; print(json.dumps(sorted(r["id"] for r in json.load(sys.stdin)["drawer"])))'; }
tray_popup() { ipc smoke popupItemGeometry "$(bar_key)" vgs.tray "" "" "$1" "$2" | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
tray_arrow_centre() { ipc smoke labelledGeometry "$(bar_key)" vgs.tray BarItem "Tray icons" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2), int(y+h/2))'; }
tray_hover_arrow() {
  local x y
  read -r x y < <(tray_arrow_centre) || return 1
  hover "$((x - 1))" "$y" && hover "$x" "$y"
}
tray_click_arrow() {
  local x y
  read -r x y < <(tray_arrow_centre) || return 1
  hover "$((x - 1))" "$y" && click "$x" "$y"
}
tray_right_click() { # LABEL
  local box x y
  box="$(ipc smoke labelledGeometry "$(bar_key)" vgs.tray TrayButton "$1")" || return 1
  [[ $box == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$box") || return 1
  hover "$((x - 1))" "$y" && right_click "$x" "$y"
}
# tray_menu_opens WHEN: the drawer opened under the pointer and Smoke Tray
# A's menu opened from it, which holds the drawer.
tray_menu_opens() {
  tray_hover_arrow || fail "$1: hovering the arrow failed"
  expect_poll "$1: the drawer opens under the pointer" 1 tray_read revealProgress
  tray_right_click "Smoke Tray A" || fail "$1: the right click on Smoke Tray A failed"
  expect_poll "$1: the right click opens the app's menu" drawn tray_popup MenuItem Open
  expect_poll "$1: the open menu holds the drawer" true tray_read drawerMenuOpen
}
# tray_arrow_cycle WHEN: a click on the arrow holds the drawer, which stays
# open once the pointer leaves, and a second click releases it.
tray_arrow_cycle() {
  tray_click_arrow || fail "$1: the click on the arrow failed"
  expect_poll "$1: a click on the arrow holds the drawer" true tray_read held
  rest_pointer || fail "$1: moving the pointer off the held tray failed"
  expect_poll "$1: the held drawer stays open once the pointer leaves" 1 tray_read revealProgress
  tray_click_arrow || fail "$1: the click releasing the arrow failed"
  expect_poll "$1: a second click on the arrow releases the drawer" false tray_read held
  rest_pointer || fail "$1: moving the pointer off the released tray failed"
  expect_poll "$1: the released drawer shuts" 0 tray_read revealProgress
}

expect "enabling the tray is allowed" ok ipc shell setPluginEnabled vgs.tray true
expect "placing the tray is allowed" ok ipc shell setPluginPlaced vgs.tray true
expect_poll "the tray's widget and service are built" True record_exists vgs.tray
spawn "$sandbox/tray-mock.log" env -i PATH="$PATH" HOME="$home" DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" python3 "$source_repo/scripts/smoke/fixtures/tray/mock-sni.py" "$tray_record"
tray_mock_pid="$spawn_pid"
expect_poll "both apps' icons sit in the drawer" '["vgs-smoke-tray-a", "vgs-smoke-tray-b"]' tray_drawer

tray_menu_opens "Escape"
type_keys -k Escape || fail "Escape on the menu failed"
expect_poll "Escape closes the menu" absent tray_popup MenuItem Open
expect_poll "the closed menu releases the drawer" false tray_read drawerMenuOpen
tray_arrow_cycle "after Escape"

tray_menu_opens "the arrow"
tray_click_arrow || fail "the click on the arrow over the open menu failed"
expect_poll "a click on the arrow closes the menu" absent tray_popup MenuItem Open
expect_poll "the menu closed by the arrow releases the drawer" false tray_read drawerMenuOpen
expect_poll "that click also holds the drawer" true tray_read held
tray_click_arrow || fail "the click releasing the arrow after the menu failed"
expect_poll "a second click on the arrow releases the drawer after the menu" false tray_read held
rest_pointer || fail "moving the pointer off the tray after the menu failed"
expect_poll "the drawer shuts once the menu and the pointer leave" 0 tray_read revealProgress
tray_arrow_cycle "after the arrow closed the menu"

# A second copy of the same apps registering while a menu is open, as a
# second Slack does, rebuilds the drawer under the open menu.
tray_menu_opens "the second copy"
spawn "$sandbox/tray-mock-2.log" env -i PATH="$PATH" HOME="$home" DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" python3 "$source_repo/scripts/smoke/fixtures/tray/mock-sni.py" "$tray_record"
tray_mock2_pid="$spawn_pid"
expect_poll "the second copy's icons join the drawer" '["vgs-smoke-tray-a", "vgs-smoke-tray-a", "vgs-smoke-tray-b", "vgs-smoke-tray-b"]' tray_drawer
type_keys -k Escape || fail "Escape after the second copy failed"
expect_poll "no menu stays open after the rebuild" absent tray_popup MenuItem Open
expect_poll "the rebuilt drawer is not held by a menu" false tray_read drawerMenuOpen
rest_pointer || fail "moving the pointer off the tray after the rebuild failed"
expect_poll "the rebuilt drawer shuts once the pointer leaves" 0 tray_read revealProgress
tray_arrow_cycle "after the rebuild"
kill -TERM "$tray_mock2_pid" 2>/dev/null || true
wait "$tray_mock2_pid" 2>/dev/null || true
expect_poll "the second copy's icons leave the drawer" '["vgs-smoke-tray-a", "vgs-smoke-tray-b"]' tray_drawer

if [[ -n $tray_mock_pid ]]; then
  kill -TERM "$tray_mock_pid" 2>/dev/null || true
  wait "$tray_mock_pid" 2>/dev/null || true
fi
expect_poll "the tray lists no app once the stand-ins stop" '[]' tray_drawer
cp -- "$tray_saved" "$tray_file.tmp" && mv -T -- "$tray_file.tmp" "$tray_file"
expect "the restored user file reloads" ok ipc shell reloadConfig
if [[ -n $tray_pointer ]]; then
  read -r tray_x tray_y <<<"$tray_pointer"
  hover "$tray_x" "$tray_y" || fail "putting the pointer back failed"
else
  rest_pointer || fail "resting the pointer failed"
fi
# SNI ownership outlives the disabled tray instance in this process.
stop_shell
start_shell "$repo" "$sandbox/tray-restored.log" || fail "the product starts after the tray row"
