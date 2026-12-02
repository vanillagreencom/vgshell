# Sourced by scripts/sandbox-shots.sh.

scene_reboot-notice_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.updates; }

scene_reboot-notice_setup() {
      devices_ready reboot-notice-shot || exit 77
      devices_system_tree >/dev/null || exit 1
      mkdir -p -- "$devices_system_root/usr/share/libalpm/hooks"
      : >"$devices_system_root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
      updates_snapshot_plant
      tree_rescan "the planted reboot notice hook is scanned"
      expect "Updates enables for the reboot notice" ok ipc shell setPluginEnabled vgs.updates true
      expect_poll "Updates reports its planted snapshot" 6 updates_pending
      shots_baseline_safety expect_poll "the planted hook needs the reboot notice choice" vgsOnly shots_reboot_action
      close_notices
}

scene_reboot-notice() { # MODE
  shots_baseline_safety expect "Settings opens for the reboot notice" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.updates"}'
  shots_baseline_safety expect "the reboot notice fixture is unanswered" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
  shots_baseline_safety expect "the reboot notice panel opens for capture" ok ipc shell summon panel vgs.updates '{}'
  shots_baseline_safety expect_poll "the unanswered reboot notice opens" '""' ipc smoke readInstance panel vgs.updates problem
  take "reboot-notice-$1"
  record_item "reboot-notice-$1" "$(ipc smoke instanceGeometry panel vgs.updates)"
  settings_close
  expect_poll "the reboot notice closes with Settings" absent ipc smoke readInstance panel vgs.updates problem
}
