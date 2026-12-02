# Sourced by scripts/sandbox-shots.sh.

scene_setup-tab_ships() { [[ $manager_scene == settings && $has_setup_tab == true ]]; }

scene_setup-tab_init() {
  # The same required Token step before and after completion. The fixture's
  # publisher changes its status; the page's shared judge chooses the warning.
  setup_tab_ready=false
  return 0
}

setup_tab_prepare() {
  local fixture
  "$setup_tab_ready" && return 0
  setup_tab_ready=true
  for fixture in acme.probe acme.bare acme.needs acme.status; do
    mkdir -p "$home/.config/vgshell/plugins/$fixture"
    cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
  done
  tree_rescan "the setup tab fixtures are scanned"
  for fixture in acme.probe acme.bare acme.needs acme.status; do
    expect "enabling $fixture for the setup tab shots is allowed" ok ipc shell setPluginEnabled "$fixture" true
  done
  expect_poll "the status fixture is built for setup warning shots" True record_exists acme.status
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
}

setup_tab_mark() { ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$list_row" "$1" "$2" "$3" | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }

setup_tab_marks() { printf '%s %s\n' "$(setup_tab_mark "$1" Badge "Setup needed")" "$(setup_tab_mark "$1" IconButton "Open setup")"; }

setup_tab_tip() { ipc smoke itemValues "$settings_kind" vgs.settings Tooltip opened | py_reply 'import json,sys; print(any(v["opened"] is True for v in json.load(sys.stdin)))'; }

setup_tab_warning() {
  ipc smoke itemValues "$settings_kind" vgs.settings TabPages warningTabs | py_reply 'import json,sys; rows=json.load(sys.stdin); print("warning" if len(rows)==1 and "Setup" in rows[0].get("warningTabs",[]) else "clear" if len(rows)==1 else "unreadable")'
}

setup_tab_token_tone() { status_row acme.status token | py_reply 'import json,sys; print(json.load(sys.stdin)["tone"])'; }

scene_setup-tab() { # MODE
  local rect x y state token warning optional_icon=false list_marks="drawn absent"
  if tree_has shell/plugins/vgs.settings/ListPage.qml '"Open setup"'; then
    optional_icon=true
    list_marks="drawn drawn"
  fi
  setup_tab_prepare
  expect "the fixture publishes a complete check" ok ipc acme.status invoke set 'check={"tone":"ok","text":"The check is complete"}'
  expect "the fixture publishes a missing token" ok ipc acme.status invoke set 'token="absent"'
  expect "the Settings window opens for the setup tab shots" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the setup tab shots" 1 settings_count
  expect_poll "the Acme Sync row draws its required badge and the captured tree's optional-icon state" "$list_marks" setup_tab_marks "Acme Sync"
  expect "the Probe row draws neither mark" "absent absent" setup_tab_marks Probe
  expect "the Settings window's root takes the focus for the list image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "setup-tab-$1-list"
  if "$optional_icon"; then
    rect="$(ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$list_row" 'Acme Sync' IconButton 'Open setup')" || rect=""
    if [[ $rect == \[* ]] && read -r x y < <(at_centre "$settings_surface" "$rect") && hover "$((x - 6))" "$y" && hover "$x" "$y"; then
      expect_poll "the optional-tool icon's tooltip opens" True setup_tab_tip
      take_posed "setup-tab-$1-list-tooltip"
    else
      fail "the Acme Sync row's optional-tool icon has no box: $rect"
    fi
  fi
  park_pointer
  setup_tab_page acme.probe
  take "setup-tab-$1-no-setup"
  for state in incomplete complete; do
    token=absent warning=warning
    [[ $state != complete ]] || { token=present; warning=clear; }
    expect "the fixture publishes its $state Token step" ok ipc acme.status invoke set "token=\"$token\""
    setup_tab_page acme.status
    settings_setup
    if [[ $state == incomplete ]]; then
      expect_poll "the fixture's Token is missing" warning setup_tab_token_tone
    else
      expect_poll "the fixture's Token is present" success setup_tab_token_tone
    fi
    if tree_has shell/Ui/layout/TabPages.qml warningTabs; then
      expect_poll "the Setup tab warning follows the $state required step" "$warning" setup_tab_warning
    else
      warning=unsupported
    fi
    settings_scroll_to 0 || fail "the fixture Setup tab did not scroll to its top"
    park_pointer
    take "setup-tab-$1-fixture-$state"
    printf '%s\t%s\t%s\t%s\t%s\n' "setup-tab-$1-fixture-$state" "$1" "$capture_source" "$state" "$warning" >>"$SHOT_DIR/setup-states.tsv"
    [[ $state != incomplete ]] || link_hover_shot "setup-tab-$1-fixture-$state-hover" "Set up token"
  done
  settings_close
}
