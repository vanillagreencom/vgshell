# Sourced by scripts/sandbox-shots.sh.

scene_info-dialog_ships() { [[ $manager_scene == settings ]]; }

scene_info-dialog_check() {
  [[ ${#info_entries[@]} -gt 0 ]] || {
    printf 'sandbox-shots: refused: info=empty\n' >&2; return 2
  }
}

scene_info-dialog_setup() {
      # Use the existing popup readers and pointer helpers from their row.
      eval "$(sed -n '/^info_link_click() {/,/^}/p' "$checkout/scripts/smoke/rows/settings.sh")"
      for pair in "${info_entries[@]}"; do
        if [[ $pair == vgs.updates:rebootNotice ]]; then
          devices_ready info-dialog-shot || exit 77
          devices_system_tree >/dev/null || exit 1
          mkdir -p -- "$devices_system_root/usr/share/libalpm/hooks"
          : >"$devices_system_root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
          updates_snapshot_plant
          tree_rescan "the Info popup's reboot notice hook is scanned"
          expect "Updates enables for its Reboot notice info" ok ipc shell setPluginEnabled vgs.updates true
          expect_poll "Updates reports its planted snapshot" 6 updates_pending
          shots_baseline_safety expect_poll "the Info popup's hook needs a choice" vgsOnly shots_reboot_action
          close_notices
        fi
      done
      if [[ -n $click_pane ]]; then
        expect "System enables for the info dialog link" ok ipc shell setPluginEnabled vgs.system true
      fi
}

# The owning semantic label reports its own modal, including explainers
# whose body contains no page link.
info_dialog_shown() {
  ipc smoke helpLabelRead window vgs.settings "$1" infoOpen | py_reply '
import sys
value = sys.stdin.read().strip()
print({"true": "shown", "false": "absent", "absent": "absent"}.get(value, value))
'
}

scene_info-dialog() { # MODE
  local pair id key section tab scope label entry
  expect "Settings opens for info dialogs" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for info dialogs" 1 settings_count
  for pair in "${info_entries[@]}"; do
    id="${pair%:*}" key="${pair##*:}"
    entry="$(info_entry "$id" "$key")" || { fail "the $pair info entry is unreadable"; continue; }
    IFS=$'\t' read -r section label _ <<<"$entry"
    expect "Settings opens $pair" ok ipc shell summon "$settings_kind" vgs.settings "{\"plugin\":\"$id\"}"
    expect_poll "Settings shows $pair" "\"$id\"" settings_page
    if [[ $pair == vgs.updates:rebootNotice ]]; then
      shots_baseline_safety expect "the reboot notice Info fixture is unanswered" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
      shots_baseline_safety expect "the choice panel hides before its Info popup" ok ipc shell hide panel vgs.updates
    fi
    scope=SettingField
    if [[ $section == status ]]; then
      page_status "$id" "$key"
      scope=Field
    fi
    tab="$(settings_tab_text)" || { fail "the $pair tab is unreadable"; continue; }
    expect_poll "Settings shows $pair on $tab" "\"$id/$tab\"" ipc smoke readInstance "$settings_kind" vgs.settings shownPage
    settings_press --type SemanticLabel "$label" "$scope" "$label" || { fail "the click on $pair info failed"; continue; }
    shots_baseline_safety expect_poll "$pair info opens" shown info_dialog_shown "$label"
    park_pointer
    take "info-$1-$id-$key"
    info_close_click "$label" || fail "the $pair info Close failed"
    shots_baseline_safety expect_poll "$pair info closes" absent info_dialog_shown "$label"
    [[ -n $click_pane && $1 == light ]] || continue
    settings_press --type SemanticLabel "$label" "$scope" "$label" || { fail "the second click on $pair info failed"; continue; }
    shots_baseline_safety expect_poll "$pair info opens for its link" shown info_dialog_shown "$label"
    info_link_click "$label" "$click_pane" || fail "the click on $pair info link failed"
    expect_poll "$pair info link opens its pane" "[\"$click_pane\"]" window_panes
    expect "System hides after the info link" ok ipc shell hide window vgs.system
    expect_poll "the info link leaves no pane" '[]' window_panes
  done
  settings_close
}
