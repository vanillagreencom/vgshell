# Sourced by scripts/sandbox-shots.sh.

scene_needs-attention_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]]; }

scene_needs-attention_init() {
  # The fixture offers two steps. Its publisher finishes Check and then
  # Token, so the list count falls and the last step leaves the page.
  attention_ready=false
  return 0
}

attention_prepare() {
  local fixture
  "$attention_ready" && return 0
  attention_ready=true
  for fixture in acme.probe acme.bare acme.needs acme.status; do
    mkdir -p "$home/.config/vgshell/plugins/$fixture"
    cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
  done
  tree_rescan "the attention fixtures are scanned"
  for fixture in acme.probe acme.bare acme.needs acme.status; do
    expect "enabling $fixture for the attention shots is allowed" ok ipc shell setPluginEnabled "$fixture" true
  done
  expect_poll "the status fixture is built for attention shots" True record_exists acme.status
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
}

attention_mark() {
  ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$list_row" "$1" "$2" "$3" | py_reply 'import sys
box = sys.stdin.read().strip()
print("drawn" if box.startswith("[") else box)'
}

attention_marks() {
  if ! "$has_setup_tab"; then
    ipc smoke readMatchingDescendant "$settings_kind" vgs.settings "$list_row" text "$1" attention
    return
  fi
  printf '%s %s\n' "$(attention_mark "$1" Badge "Setup needed")" "$(attention_mark "$1" IconButton "Open setup")"
}

attention_tip() {
  ipc smoke itemValues "$settings_kind" vgs.settings Tooltip opened,text,details | py_reply 'import json,sys
tips = [row for row in json.load(sys.stdin) if row["opened"]]
print(any(sys.argv[1] == "true" or (row["text"] == "Needs attention" and row["details"] == ["Token", "Check"]) for row in tips))' "$has_setup_tab"
}

attention_warning() {
  ipc smoke itemValues "$settings_kind" vgs.settings TabPages warningTabs | py_reply 'import json,sys; rows=json.load(sys.stdin); print("warning" if len(rows)==1 and "Setup" in rows[0].get("warningTabs",[]) else "clear" if len(rows)==1 else "unreadable")'
}

attention_token_tone() { status_row acme.status token | py_reply 'import json,sys; print(json.load(sys.stdin)["tone"])'; }

# The captured tree either keeps the Done steps or removes each one. The
# optional tool in Extras never contributes to the count.
attention_rows() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = json.load(sys.stdin)
steps = [row for row in rows if row["key"] in ("token", "check")]
if sys.argv[1] == "true":
    print(" ".join(row["key"] + "=" + row["chips"][0][0] for row in steps if len(row["chips"]) == 1))
else:
    work = [row for row in rows if row["kind"]]
    print(" ".join(row["key"] + "=" + row["kind"] + ":" + " / ".join(
        button["text"] + ("*" if button["filled"] else "") for button in row["buttons"] if button["enabled"]) for row in work))' "$has_setup_tab"
}

attention_hover_badge() { # MODE ROW TYPE TEXT
  local rect x y before="$failures"
  rect="$(ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$list_row" "$2" "$3" "$4")" || rect=""
  if [[ $rect == \[* ]] && read -r x y < <(at_centre "$settings_surface" "$rect") &&
      hover "$((x - 6))" "$y" && hover "$x" "$y"; then
    expect_poll "the $2 tooltip opens over its badge" True attention_tip
    if [[ $failures == "$before" ]]; then take_posed "needs-attention-$1-list-tooltip"; fi
  else
    fail "the $2 badge has no box: $rect"
  fi
  park_pointer
}

scene_needs-attention() { # MODE
  local state token warning optional_icon=false list_marks=1 probe_marks=0 action=Button
  if "$has_setup_tab"; then
    action=RowAction
    list_marks="drawn absent"
    probe_marks="absent absent"
    if tree_has shell/plugins/vgs.settings/ListPage.qml '"Open setup"'; then
      optional_icon=true
      list_marks="drawn drawn"
    fi
  fi
  attention_prepare
  expect "the fixture publishes a missing token" ok ipc acme.status invoke set 'token="absent"'
  if "$has_setup_tab"; then
    expect "the fixture publishes a complete check" ok ipc acme.status invoke set 'check={"tone":"ok","text":"The check is complete"}'
  else
    expect "the fixture offers the check again" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Check failed","action":true}'
  fi
  expect "the Settings window opens for the attention shots" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the attention shots" 1 settings_count
  expect_poll "Acme Sync counts its required tool alone" "$list_marks" attention_marks "Acme Sync"
  expect "the Probe row shows no work" "$probe_marks" attention_marks Probe
  if ! "$has_setup_tab"; then
    expect "Acme Sync draws its count badge" drawn attention_mark "Acme Sync" Badge 1
    expect "Probe draws no count badge" absent attention_mark Probe Badge 1
  fi
  expect "the Settings window's root takes the focus for the list image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "needs-attention-$1-list"
  if "$optional_icon"; then
    attention_hover_badge "$1" "Acme Sync" IconButton "Open setup"
  elif ! "$has_setup_tab"; then
    expect_poll "the Status row counts both required steps" 2 attention_marks Status
    expect "the Status row draws its count badge" drawn attention_mark Status Badge 2
    local shown
    shown="$(ipc smoke revealScopedText "$settings_kind" vgs.settings "$list_row" Status Badge 2)" || shown=unreadable
    [[ $shown == unscrolled || $shown =~ ^[0-9.]+$ ]] || { fail "the Status count could not be revealed: $shown"; return 1; }
    attention_hover_badge "$1" Status Badge 2
  fi
  park_pointer
  settings_open_plugin_page acme.probe
  if ! "$has_setup_tab"; then
    expect_poll "the Probe page has no Needs attention group" absent ipc smoke sectionSpan "$settings_kind" vgs.settings "Needs attention"
  fi
  take "needs-attention-$1-no-attention"
  settings_open_plugin_page acme.status
  page_setup
  if ! "$has_setup_tab"; then
    expect_poll "only the first of the two actions is filled" "token=todo:Set up token* check=todo:Check again" attention_rows
    park_pointer
    take "needs-attention-$1-fixture-actions"
    expect "the fixture completes its check" ok ipc acme.status invoke set 'check={"tone":"ok","text":"The check is complete"}'
  fi
  for state in incomplete complete; do
    token=absent warning=warning
    [[ $state != complete ]] || { token=present; warning=clear; }
    expect "the fixture publishes its $state Token step" ok ipc acme.status invoke set "token=\"$token\""
    if [[ $state == incomplete ]]; then
      expect_poll "the fixture's Token is missing" warning attention_token_tone
    else
      expect_poll "the fixture's Token is present" success attention_token_tone
    fi
    if "$has_setup_tab"; then
      if [[ $state == incomplete ]]; then
        expect_poll "the Token step precedes the completed Check" "token=To do check=Done" attention_rows
      else
        expect_poll "the before tree keeps both completed steps" "token=Done check=Done" attention_rows
      fi
      if tree_has shell/Ui/layout/TabPages.qml warningTabs; then
        expect_poll "the Setup tab warning follows the $state required step" "$warning" attention_warning
      else
        warning=unsupported
      fi
    elif [[ $state == incomplete ]]; then
      expect_poll "only the Token step remains" "token=todo:Set up token*" attention_rows
    else
      expect_poll "the completed steps leave the page" "" attention_rows
      expect_poll "the completed page has no Needs attention group" absent ipc smoke sectionSpan "$settings_kind" vgs.settings "Needs attention"
    fi
    settings_scroll_to 0 || fail "the fixture page did not scroll to its top"
    park_pointer
    take "needs-attention-$1-fixture-$state"
    printf '%s\t%s\t%s\t%s\t%s\n' "needs-attention-$1-fixture-$state" "$1" "$capture_source" "$state" "$warning" >>"$SHOT_DIR/attention-states.tsv"
    if [[ $state == incomplete ]]; then
      hover_on "the pointer rests on Set up token" "$settings_kind" vgs.settings "$action" "Set up token" "$settings_surface" &&
        take_posed "needs-attention-$1-fixture-$state-hover"
      park_pointer
      terminal_stand_in windowless
      capture_terminal_ready
      forget_record
      settings_press --type "$action" "Set up token" || { fail "the Token action did not take a press"; return 1; }
      expect_poll "the Token action reaches the fixture's setup terminal" "$(words acme.status/setup tui/setup.sh)" recorded_tail
      expect_run_end "the Token setup run ends" acme.status/setup
    fi
  done
  if ! "$has_setup_tab"; then
    expect "the window returns to the list after completion" ok ipc shell summon "$settings_kind" vgs.settings '{}'
    expect_poll "the Status row has no attention count" 0 attention_marks Status
    expect "the Status row's count badge has gone" absent attention_mark Status Badge 1
  fi
  settings_close
}
