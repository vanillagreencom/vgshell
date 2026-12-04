# Sourced by scripts/sandbox-shots.sh.

scene_launcher-loading_ships() {
  scene_ships launcher && tree_has shell/plugins/vgs.launcher/Launcher.qml 'objectName: "launcher-loading"'
}

scene_launcher-loading_plan() { need_setup launcher; }
scene_launcher-loading_prelaunch() { scene_launcher_prelaunch; }
scene_launcher-loading_start() { scene_launcher_start; }
scene_launcher-loading_init() { source "$checkout/scripts/smoke/fixtures/launcher-menu-hold.sh"; }

launcher_loading_visible() {
  ipc smoke readMatchingDescendant overlay vgs.launcher Spinner objectName launcher-loading visible
}

launcher_loading_capture() { # SHOT
  local failures_before="$failures" box
  shots_baseline_safety expect "the cold Launcher opens" ok ipc vgs.launcher invoke summon '{}' || return
  shots_baseline_safety expect_poll "the user menu command reached the hold" held launcher_menu_hold_state || return
  shots_baseline_safety expect_poll "the Launcher shows its loading spinner" true launcher_loading_visible || return
  shots_baseline_safety expect_poll "the loading card has reached its resting position" 0 \
    ipc smoke readMatchingDescendant overlay vgs.launcher GlassSurface surface launcher lift || return
  [[ $failures == "$failures_before" ]] || return 1
  take "$1" || return
  box="$(launcher_card_box)" || return 1
  record_item "$1" "$box"
  shots_baseline_safety expect "the menu is still loading after capture" false \
    ipc smoke readInstance overlay vgs.launcher menusReady
  [[ $failures == "$failures_before" ]]
}

scene_launcher-loading() { # MODE
  local status=0
  launcher_menu_hold || { fail "the Launcher user menu could not be held"; return 1; }
  launcher_loading_capture "launcher-$1-loading" || status=$?
  launcher_menu_release || { fail "the Launcher user menu hold could not be released"; return 1; }
  [[ $status == 0 ]] || { fail "the Launcher loading capture did not complete"; return 1; }
  shots_baseline_safety expect_poll "the Launcher reads its menu after release" true \
    ipc smoke readInstance overlay vgs.launcher menusReady
  shots_baseline_safety expect "the loading spinner leaves when the menu is ready" false launcher_loading_visible
  expect "the Launcher closes after capture" ok ipc shell hide overlay vgs.launcher
  expect_poll "the Launcher overlay is gone" 0 layer_count "$(material_ns vgs:overlay)"
}
