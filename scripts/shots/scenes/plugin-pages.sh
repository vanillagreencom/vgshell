# Sourced by scripts/sandbox-shots.sh.

scene_plugin-pages_ships() { [[ $manager_scene == settings ]]; }

scene_plugin-pages_plan() {
  scene_use settings
  need_setup plugin-pages
}

scene_plugin-pages_setup() {
  scene_settings_setup
}

plugin_pages_list() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | python3 -c 'import json,sys; print("\n".join(p["id"] for p in json.load(sys.stdin)))'
}

# Each state uses the device fixture's systemctl and CUPS world. The
# Settings setup's permissive systemctl is restored before another page.
plugin_printers_shots() { # MODE REQUESTED_TAB_SUFFIX
  local mode="$1" tab="${2#:}" shot_tab state enabled copy="$home/.config/vgshell/plugins/vgs.printers"
  [[ -n $tab ]] || tab=settings
  devices_ready printers-page-shot || return
  devices_system_tree >/dev/null || { fail "the Printers page system tree is unreadable"; return; }
  enabled="$(plugin_enabled vgs.printers)" || return
  [[ $enabled == True || $enabled == False ]] || { fail "the Printers page enablement is unreadable"; return; }
  cp -- "$shim/systemctl" "$sandbox/shots-printers-systemctl"
  cp -- "$sandbox/shots-device-systemctl" "$shim/systemctl"
  for state in ready missing off masked; do
    expect "Printers stops before $state" ok ipc shell setPluginEnabled vgs.printers false
    expect_poll "Printers service is gone before $state" False record_exists vgs.printers
    if [[ $state == missing ]]; then
      expect "the missing-CUPS page fixture is written" copy=written cups_uninstalled_copy "$copy"
    elif [[ -d $copy ]]; then
      rm -rf -- "${copy:?}"
    fi
    case $state in
      ready|missing)
        device_reply systemctl 0 "" is-active --quiet cups.service
        expect "the Printers page scheduler runs for $state" world=set cups_world '{"down": false}' ;;
      off|masked)
        device_reply systemctl 3 "" is-active --quiet cups.service
        device_reply systemctl 3 "" is-active --quiet cups.socket
        if [[ $state == masked ]]; then
          device_reply systemctl 0 masked show --property=LoadState --value cups.service
        else
          device_reply systemctl 0 loaded show --property=LoadState --value cups.service
        fi
        expect "the Printers page scheduler is down for $state" world=set cups_world '{"down": true}' ;;
    esac
    tree_rescan "the Printers $state page fixture is scanned"
    expect "Printers enables for its $state page" ok ipc shell setPluginEnabled vgs.printers true
    expect_poll "Printers service builds for its $state page" True record_exists vgs.printers
    expect "Settings opens Printers for its $state reading" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.printers
    case $state in
      ready) expect_poll "Printers reads its running scheduler" '"read"' printers_cups ;;
      missing) expect_poll "Printers reads its missing CUPS" '"missing"' printers_cups ;;
      off|masked) expect_poll "Printers reads its stopped scheduler" '"down"' printers_cups ;;
    esac
    case $state in
      off) expect_poll "the Printers service can be enabled" '"needed"' ipc smoke readInstance service vgs.printers step ;;
      masked) expect_poll "the Printers service is masked" '"denied"' ipc smoke readInstance service vgs.printers step ;;
    esac
    expect_poll "the Printers $state printing row is reported" reported plugin_printers_report
    close_notices
    shot_tab="$tab"
    if [[ $state != ready ]]; then
      shot_tab=settings
      if "$has_setup_tab"; then shot_tab=setup; fi
    fi
    plugin_page_shots "$mode" vgs.printers "plugin-pages-$mode-vgs.printers-$shot_tab-$state" "$shot_tab"
  done
  expect "Printers stops after its page states" ok ipc shell setPluginEnabled vgs.printers false
  expect_poll "Printers service is gone after its page states" False record_exists vgs.printers
  expect "the Printers page scheduler runs again" world=set cups_world '{"down": false}'
  device_reply_clear systemctl
  cp -- "$sandbox/shots-printers-systemctl" "$shim/systemctl"
  tree_rescan "the Printers page fixtures are removed"
  if [[ $enabled == True ]]; then
    expect "Printers enables as its page found it" ok ipc shell setPluginEnabled vgs.printers true
  fi
}

plugin_printers_report() { status_row vgs.printers printing | py_reply 'import json,sys; row=json.load(sys.stdin); print(row["report"])'; }

scene_plugin-pages() { # MODE
  local id ids=()
  expect "the Settings window opens for all plugin pages" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for all plugin pages" 1 settings_count
  if [[ ${#page_ids[@]} -gt 0 ]]; then
    ids=("${page_ids[@]}")
  else
    mapfile -t ids < <(plugin_pages_list)
  fi
  if [[ ${#ids[@]} -eq 0 ]]; then
    fail "the Settings window listed no plugins for plugin page screenshots"
  fi
  for id in "${ids[@]}"; do
    if [[ ${id%:*} == vgs.printers ]]; then
      plugin_printers_shots "$1" "${id#vgs.printers}"; continue
    fi
    case "$id" in
      *:settings|*:setup|*:details) plugin_page_shots "$1" "${id%:*}" "plugin-pages-$1-${id%:*}-${id##*:}" "${id##*:}" ;;
      *) plugin_page_shots "$1" "$id" ;;
    esac
  done
  settings_close
}
