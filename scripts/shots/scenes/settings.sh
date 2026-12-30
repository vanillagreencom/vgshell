# Sourced by scripts/sandbox-shots.sh.

scene_settings_init() {
  has_agent_warden=false
  has_bar_plugin=false
  has_automations=false
  has_jarvis=false
  has_scratchpads=false
  has_webapps=false
  has_setup_steps=false
  has_voice=false
  has_ai_usage=false
  has_tray=false
  has_sudo=false
  [[ -f $tree/shell/plugins/vgs.settings/Steps.js ]] && has_setup_steps=true
  [[ -f $tree/shell/plugins/vgs.agent-warden/manifest.json ]] && has_agent_warden=true
  [[ -f $tree/shell/plugins/vgs.automations/manifest.json ]] && has_automations=true
  [[ -f $tree/shell/plugins/vgs.jarvis/manifest.json ]] && has_jarvis=true
  [[ -f $tree/shell/plugins/vgs.scratchpads/manifest.json ]] && has_scratchpads=true
  [[ -f $tree/shell/plugins/vgs.webapps/manifest.json ]] && has_webapps=true
  [[ -f $tree/shell/plugins/vgs.bar/manifest.json ]] && has_bar_plugin=true
  [[ -f $tree/shell/plugins/vgs.voice/manifest.json ]] && has_voice=true
  [[ -f $tree/shell/plugins/vgs.ai-usage/manifest.json ]] && has_ai_usage=true
  [[ -f $tree/shell/plugins/vgs.tray/manifest.json ]] && has_tray=true
  [[ -f $tree/shell/plugins/vgs.sudo/manifest.json ]] && has_sudo=true
  has_clear_search=false
  tree_has shell/plugins/vgs.settings/ListPage.qml '"Clear search"' && has_clear_search=true
  return 0
}

scene_settings_ships() { [[ $manager_scene == settings ]]; }

scene_settings_order() { echo 2; }
scene_settings_revision_order() { if scene_settings_ships; then echo 2; fi; }

scene_settings_prelaunch() {
  ! [[ -f $tree/shell/plugins/vgs.settings/Steps.js ]] || hide_setup_tools
}

scene_settings_setup() {
      lock_row_quiet
      # The Settings window lists the probe fixture, a plugin with many
      # grouped settings, and the launcher, a plugin with a key; both
      # enabled, so their pages are editable. Three more fixtures make the
      # plugin list longer than the title menu's nine rows, so the menu
      # scrolls.
      for fixture in acme.probe acme.bare acme.idle acme.locker; do
        mkdir -p "$home/.config/vgshell/plugins/$fixture"
        cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
      done
      # The notifications' page reads the synthetic Slack's workspace list
      # and a stub libsecret, whose `<account> <state>` lines answer the
      # token probe's search as libsecret's secret-tool does: acme's own
      # token stored, globex's absent. A
      # lookup finds no token, so the photo helper calls nothing.
      mkdir -p -- "$home/.config/Slack"
      cp -R -- "$checkout/scripts/smoke/fixtures/slack/." "$home/.config/Slack/"
      printf '%s\n' "slack:T0ACME present" "slack:T0GLOBEX absent" >"$shim/secret-tool.states"
      cat >"$shim/secret-tool" <<SH
#!/usr/bin/env bash
[[ \${1:-} == search && \${2:-} == service && \${3:-} == vgs-notifications && \${4:-} == account && \$# -eq 5 ]] || exit 1
account="\$5" state=absent
while read -r name answer; do [[ \$name == "\$account" ]] && state="\$answer"; done <"$shim/secret-tool.states"
case "\$state" in
  present) printf '[/1]\\nlabel = VGS notifications Slack token\\n'; printf 'attribute.service = vgs-notifications\\nattribute.account = %s\\n' "\$account" >&2 ;;
  locked) printf '[/1]\\nlabel = VGS notifications Slack token\\n'; printf 'secret-tool: Cannot get secret of a locked object\\nattribute.service = vgs-notifications\\nattribute.account = %s\\n' "\$account" >&2 ;;
esac
SH
      chmod 755 "$shim/secret-tool"
      # The Slack token rows belong to the owner-only Slack photos extra
      # (docs/decisions/D075-consumer-features-need-no-developer-setup.md),
      # off by default: the plugins row turns it on, so the page shows the
      # rows. A tree from before the extra passes the key on unread.
      python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.notifications"), None)
if row is None:
    row = {"id": "vgs.notifications"}
    rows.append(row)
row["slackPhotos"] = True
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
      tree_rescan "the fixtures are scanned"
      expect_poll "the probe fixture is listed" True plugin_known acme.probe
      for id in acme.probe vgs.launcher vgs.notifications vgs.settings; do
        expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built" True record_exists "$id"
      done
      if "$has_setup_steps"; then
        # The setup steps' pages: the status fixture, Automations over
        # the harness's loginctl sentinel, which answers lingering off, and
        # a systemctl stand-in that reaches no systemd, and Themes with the
        # chromium target shipped, so a host with a Chromium-family browser
        # and no writer offers its install.
        mkdir -p "$home/.config/vgshell/plugins/acme.status"
        cp -R -- "$fixtures/acme.status/." "$home/.config/vgshell/plugins/acme.status/"
        [[ -f $sandbox/shots-device-systemctl ]] || cp -- "$shim/systemctl" "$sandbox/shots-device-systemctl"
        printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/systemctl"
        chmod 755 "$shim/systemctl"
        cp -R -- "$fixture_targets/chromium" "$repo/themes/targets/chromium"
        tree_rescan "the status fixture is scanned"
        expect_poll "the status fixture is listed" True plugin_known acme.status
        for id in acme.status vgs.automations vgs.agent-warden vgs.devtools; do
          expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
          expect_poll "$id is built" True record_exists "$id"
        done
        # Agent Warden and Dev Tools require vsys and mise, which the shell
        # finds absent, so enabling them raises the core's requirement
        # notice for each; every one closes before any shot.
        for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
        close_notices
        expect "the themes plugin is disabled to read the shipped target" ok ipc shell setPluginEnabled vgs.themes false
        expect_poll "the themes service is gone" False record_exists vgs.themes
        expect "the themes plugin is enabled with the target shipped" ok ipc shell setPluginEnabled vgs.themes true
        expect_poll "the themes service is built" True record_exists vgs.themes
      fi
}

settings_menu_hovered() { ipc smoke menus "$settings_kind" vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0].get("barHovered") is True)'; }

settings_menu_highlighted() { ipc smoke menus "$settings_kind" vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0]["current"] is not None)'; }

settings_menu_open() { ipc smoke menus "$settings_kind" vgs.settings | python3 -c 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0]["opened"])'; }

# Whether the pointer took the title's menu's highlight from the checked
# entry, which opening highlights.
settings_menu_pointed() { ipc smoke menus "$settings_kind" vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0]["current"] is not None and m[0]["current"] not in m[0]["checked"])'; }

# settings_scroll_set Y: the page's scroll area moved to contentY Y through
# the probe's scrollTo, held inside its content; prints where it landed.
settings_scroll_set() { # Y
  ipc smoke scrollTo "$settings_kind" vgs.settings "$1" | py_reply 'import json,sys; print(int(json.load(sys.stdin)[0]))'
}

# settings_bar_box AREA: the bar of AREA, a settings_scroll reading, on
# the output as [x, y, w, h]: its window box plus the window's place.
settings_bar_box() { # AREA
  local box
  box="$(surface_box "$settings_surface")" && [[ $box == \[* ]] || { echo "window=${box:-unread}"; return 1; }
  python3 -c 'import json,sys; o=json.loads(sys.argv[1]); b=json.loads(sys.argv[2])["bar"]; print(json.dumps([o[0] + b[0], o[1] + b[1], b[2], b[3]]))' "$box" "$1"
}

# shot_region_same A B BOX: `same` when shots A and B, PNGs under SHOT_DIR,
# hold the same pixels in BOX, [x, y, w, h] in logical pixels of the
# output, in device pixels with its edges rounded outward as record_item
# rounds them; else `differ pixels=N`.
shot_region_same() { # A B BOX
  python3 -c 'import json,math,sys
from PIL import Image
x, y, w, h = json.loads(sys.argv[3]); s = int(sys.argv[4])
left, top = math.floor(x * s), math.floor(y * s)
box = (left, top, math.ceil((x + w) * s), math.ceil((y + h) * s))
a, b = (Image.open(path).convert("RGBA").crop(box).tobytes() for path in sys.argv[1:3])
if a == b:
    print("same")
else:
    print("differ pixels=%d" % sum(a[i:i + 4] != b[i:i + 4] for i in range(0, len(a), 4)))' "$SHOT_DIR/$1.png" "$SHOT_DIR/$2.png" "$3" "$scale"
}

settings_drag_page_down() { # LABEL
  local area tx ty
  if area="$(settings_scroll)" && [[ $area == \{* ]]; then
    read -r tx ty < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])["thumb"]))' "$area")")
    drag "$tx" "$ty" "$tx" "$((ty + 120))" || { fail "the drag on $1's thumb failed"; return 1; }
    hover "$tx" "$((ty + 120))" || { fail "the hover on $1's dragged thumb failed"; return 1; }
    expect_poll "the drag on $1's thumb scrolls it down" False settings_at_top
    [[ $(settings_at_top) == False ]]
    return
  fi
  fail "$1 scroll area is unreadable: ${area:-}"
  return 1
}

# settings_page_fit: `overflows` when the page's one scroll area holds
# content taller than its view by the half pixel ScrollBar.qml's `needed`
# counts, with its bar shown, and `fits` when it does not, with its bar
# hidden; a bar that disagrees with the heights, or an unreadable area,
# answers what was read.
settings_page_fit() {
  local area
  area="$(settings_scroll)" || return
  [[ $area == \{* ]] || { echo "area=${area:-unread}"; return 0; }
  python3 -c 'import json,sys
a = json.loads(sys.argv[1])
over = a["contentHeight"] - a["height"] >= 0.5
print(("overflows" if over else "fits") if over == a["barVisible"] else "contentHeight=%s height=%s barVisible=%s" % (a["contentHeight"], a["height"], a["barVisible"]))' "$area"
}

# settings_page_settled: `settled` once settings_page_fit reads overflows or
# fits, else that reading: a card still growing toward its page holds its
# bar hidden over an overflow (Pane.cardGrowing).
settings_page_settled() {
  local fit
  fit="$(settings_page_fit)" || return
  case $fit in overflows | fits) echo settled ;; *) echo "$fit" ;; esac
}

# settings_scrolled_shot MODE NAME LABEL: the shown page dragged down its
# bar as settings-MODE-NAME-scrolled when it overflows its view; a page that
# fits takes no scrolled shot, since a drag there moves nothing.
settings_scrolled_shot() {
  local fit
  expect_poll "$3's fit settles" settled settings_page_settled
  fit="$(settings_page_fit)"
  case $fit in
    overflows) if settings_drag_page_down "$3"; then take "settings-$1-$2-scrolled"; fi ;;
    fits) ok "$3 fits its view: no settings-$1-$2-scrolled shot" ;;
    *) fail "$3's fit is unreadable: $fit" ;;
  esac
}

settings_at_top() { settings_scroll | python3 -c 'import json,sys; t=sys.stdin.read(); a=json.loads(t) if t.startswith("{") else None; print(a is not None and int(a["contentY"]) == 0)'; }

# slack_section: the section that draws the Slack tokens, through Globex's
# action that takes one.
slack_section() {
  local heading
  # A stored key list attached to a setting draws in that field's group.
  heading="$(status_row vgs.notifications slackTokens | py_reply 'import json,sys
row=json.load(sys.stdin)
if row.get("setting"):
    manifest=json.load(open(sys.argv[1]))
    print(manifest["schema"][row["setting"]].get("group", ""))
else:
    print("Setup" if row.get("setup") or row.get("step") else row.get("group") or "Status")' "$tree/shell/plugins/vgs.notifications/manifest.json")" || return 1
  settings_section "$heading" StatusLine "Globex" RowAction "$keys_action"
}

# The setup steps of D061 on the open Settings window: Globex's Add key with
# its masked field typed into, then opened and cancelled by the pointer, the
# status fixture's Set up token and Install
# the tool, Automations' Enable while logged out, Agent Warden's Set up, and
# Themes' Install browser theming once the chromium target ships. A tool a
# plugin requires installs from Needs attention.
# step_offered ID KEY: whether plugin ID's Settings page offers the step of
# its status entry KEY.
step_offered() { status_row "$1" "$2" | py_reply 'import json,sys; r=json.load(sys.stdin); print(str(bool(r["action"] and r["action"]["offered"])).lower())'; }

# step_shot MODE ID KEY LABEL NAME: plugin ID's page, on the tab that draws
# its entry KEY, with that entry's action LABEL scrolled into
# view, as setup-MODE-NAME. A host where the step is not offered, such as
# one whose scene stood in the command the button installs, skips the shot
# and says so.
step_shot() {
  local shown offered=false control _
  expect "the window opens the $2 page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$2"
  expect_poll "the $2 page is shown" "\"$2\"" settings_page
  page_status "$2" "$3"
  # expect_poll's own window, 5 s at 0.2 s.
  for _ in $(seq 1 25); do
    [[ $(step_offered "$2" "$3") == true ]] && { offered=true; break; }
    sleep 0.2
  done
  if ! "$offered"; then
    ok "skipped setup-$1-$5: $2 offers no $4 here"
    return 0
  fi
  # Reveal the action in Needs attention, beside a setting or on the
  # before tree's Setup tab.
  for control in Button StepButton RowAction; do
    if shown="$(ipc smoke revealText "$settings_kind" vgs.settings "$control" "$4")" &&
      [[ -n $shown && $shown != absent ]]; then
      break
    fi
    shown=""
  done
  [[ $shown == unscrolled || $shown =~ ^[0-9.]+$ ]] || { fail "the $4 button was not revealed: $shown"; return 0; }
  park_pointer
  take "setup-$1-$5"
}

scene_setup_steps() { # MODE
  local section start end height
  if section="$(slack_section)"; then
    read -r start end height <<<"$section"
    settings_scroll_to "$((start - 12))" || fail "the scroll to the Slack section failed"
  fi
  settings_press --type RowAction "$keys_action" StatusLine "Globex" || fail "the click on Globex's $keys_action failed"
  type_keys "xoxp-shot-token" || fail "typing into the masked field failed"
  park_pointer
  take_posed "setup-$1-slack-connect"
  type_keys -k Escape || fail "sending Escape to the masked field failed"
  # Opened and cancelled by the pointer, the field hands the keyboard back
  # to the action that opened it, which draws no focus ring (D154). The
  # shot is posed, which keeps a keyboard ring, so a tree that draws one
  # there shows it.
  settings_press --type RowAction "$keys_action" StatusLine "Globex" || fail "the second click on Globex's $keys_action failed"
  settings_press --type RowAction Cancel StatusLine "Globex" || fail "the click on the masked field's Cancel failed"
  park_pointer
  take_posed "setup-$1-slack-cancel"
  expect "the status fixture publishes its token absent" ok ipc acme.status invoke set 'token="absent"'
  expect "the status fixture publishes a check that offers its install" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Tool missing","action":true}'
  expect "the window opens the status fixture's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.status
  expect_poll "the status fixture's page is shown" '"acme.status"' settings_page
  page_setup
  park_pointer
  take "setup-$1-actions"
  # The harness's loginctl sentinel answers lingering off on every host, so
  # the step is always offered and step_shot never skips it.
  expect_poll "Automations offers Enable while logged out" true step_offered vgs.automations linger
  step_shot "$1" vgs.automations linger "Enable while logged out" automations
  # Set up is offered while vsys is present: a stand-in that runs nothing
  # stands for it, and goes again after the shot, so the next mode starts
  # from the same PATH.
  local vsys_stood=false
  if [[ ! -e $shim/vsys ]]; then
    printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/vsys"
    chmod 755 "$shim/vsys"
    vsys_stood=true
    tree_rescan "a rescan after the stand-in vsys arrives starts"
  fi
  step_shot "$1" vgs.agent-warden setup "Set up" warden-set-up
  if "$vsys_stood"; then
    rm -f -- "${shim:?}/vsys"
    tree_rescan "a rescan after the stand-in vsys goes starts"
  fi
  step_shot "$1" vgs.themes browserTheming "Install browser theming" browser-theming
}

# The Settings window: the list opened from the gear, then with the
# pointer on a row the selection is not on, the pointer on the
# gear; a search nothing matches; a plugin page with many grouped settings at its top, with a typed
# value over its save bar, under the prompt the back button then raises, dragged down
# its scroll bar, scrolled a third and two thirds down, which match on the
# settled bar's region, and with its Label select open, then with the
# pointer on an entry that is not the choice; a shortcut at rest and under
# the pointer; the automations' page at its Status section; the Jarvis page with its
# daemon ready; the Scratchpads page at its Pads section, holding one pad; the
# title's menu open with the pointer on its first entry, and scrolled half
# an entry; the notifications' page scrolled to its
# Slack token rows, over two shots when they are taller than the page; and
# the list and a page on a monitor narrower than the window's width token.
settings_empty() {
  local box
  box="$(ipc smoke itemGeometry "$settings_kind" vgs.settings Label 'No plugin matches "zzqxv"')" || return
  [[ $box == \[* ]] && echo shown || echo hidden
}

page_keys() { page_status vgs.notifications slackTokens; }

# The newer row shows its tools under the pointer anywhere on the row.
# The before tree only builds the controls while their slot is hovered.
settings_shortcut_hover() { # MODE
  local x y type=KeyField text="Open or close the launcher"
  local failures_before="$failures"
  local reader=(ToolSlot label "Type the keys" inUse)
  if "$has_setup_tab"; then
    type=ToolSlot
    text="Type the keys"
  else
    reader=(ShortcutField shortcut toggle pointed)
  fi
  if ! read -r x y < <(window_point "$settings_surface" "$settings_kind" vgs.settings "$type" "$text") ||
      [[ ! $x =~ ^[0-9]+$ || ! $y =~ ^[0-9]+$ ]]; then
    fail "the launcher's shortcut hover target is unreadable"
    return 1
  fi
  shots_baseline_safety expect "the shortcut is at rest" false ipc smoke readMatchingDescendant "$settings_kind" vgs.settings "${reader[@]}"
  hover "$((x - 1))" "$y" && hover "$x" "$y" || { fail "the pointer did not reach the shortcut"; return 1; }
  shots_baseline_safety expect_poll "the shortcut reports the pointer" true ipc smoke readMatchingDescendant "$settings_kind" vgs.settings "${reader[@]}"
  if [[ $failures == "$failures_before" ]]; then take_posed "settings-$1-keys-hover"; fi
  park_pointer
}

scene_settings() { # MODE
  # A section shot keeps its heading margin px below the area's top edge.
  local area at bar title x y row section start end height half margin=12
  click_centre "$(bar_key)" vgs.settings || fail "the click on the gear failed"
  expect_poll "the gear opens the Settings window" 1 settings_count
  expect_poll "the Settings window holds the keyboard" true ipc smoke activeFocusIn "$settings_kind" vgs.settings
  expect "the Settings window's root takes the focus for the list image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "settings-$1-list"
  # The pointer resting on a row the selection is not on: the list's one
  # hover (docs/architecture/design-system.md § Motion). The row is the
  # list's first one the keyboard has not highlighted, so it is on the
  # list's first screen: the rows sort by id, and the world's fixtures
  # can push a row chosen by name below it.
  if row="$(ipc smoke itemValues "$settings_kind" vgs.settings "$list_row" text,highlighted,index,visible | py_reply 'import json,sys
rows=sorted((r for r in json.load(sys.stdin) if r["visible"] is True and r["highlighted"] is False), key=lambda r: r["index"])
print(rows[0]["text"] if rows else "none")')" && [[ $row != none ]]; then
    hover_on "the pointer rests on the Plugins list's $row row" "$settings_kind" vgs.settings "$list_row" "$row" "$settings_surface" && take_posed "settings-$1-list-hover"
  else
    fail "the Plugins list has no row the selection is not on: $row"
  fi
  park_pointer
  ipc smoke invokeInstance "$settings_kind" vgs.settings open '{}' >/dev/null || fail "the Settings search did not regain focus"
  # A search nothing matches: the empty state and its way back.
  type_keys "zzqxv" || fail "typing a search nothing matches failed"
  expect_poll "the list shows its empty state" shown settings_empty
  expect "the Settings window's root takes the focus for the empty image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "settings-$1-empty"
  ipc smoke invokeInstance "$settings_kind" vgs.settings open '{}' >/dev/null || fail "the Settings search did not regain focus after the empty image"
  if "$has_clear_search"; then
    if read -r x y < <(window_point "$settings_surface" "$settings_kind" vgs.settings Button "Clear search") && hover "$((x - 1))" "$y" && click "$x" "$y"; then :; else fail "the click on Clear search failed"; fi
  else
    type_keys -k BackSpace -k BackSpace -k BackSpace -k BackSpace -k BackSpace || fail "erasing the search failed"
  fi
  expect_poll "the search is empty again" '""' ipc smoke readShownDescendant "$settings_kind" vgs.settings TextField text
  park_pointer
  # The gear draws no text, so it is found by its label.
  if at="$(centre_of "$(ipc smoke labelledGeometry "$(bar_key)" vgs.settings "$gear_type" "$settings_name")")" && [[ $at != none ]]; then
    read -r x y <<<"$at"
    if hover "$((x - 6))" "$y" && hover "$x" "$y" \
      && expect_poll "the gear shows its hover" true ipc smoke readDescendant "$(bar_key)" vgs.settings "$gear_type" hovered; then take_posed "settings-$1-gear"; else fail "the hover on the gear failed"; fi
  else
    fail "the gear has no box"
  fi
  park_pointer
  expect "the window opens the probe's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
  expect_poll "the probe's page is shown" '"acme.probe"' settings_page
  take "settings-$1-page"
  park_pointer
  # An unsaved edit: the save bar under the page, then the prompt the back
  # button raises, answered Discard through the window, as its button
  # answers, whatever holds the keyboard; the page is then opened again.
  if "$has_save_bar"; then
    settings_unsaved() { ipc smoke readDescendant "$settings_kind" vgs.settings SaveBar dirty; }
    settings_prompt() { ipc smoke dialogCard "$settings_kind" vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin)["shown"])'; }
    if [[ $(ipc smoke invokeInstance "$settings_kind" vgs.settings holdField '{"id":"acme.probe","key":"gap","text":"12"}') == \[* ]]; then
      expect_poll "the typed Gap shows the save bar" true settings_unsaved
      take_posed "settings-$1-unsaved"
      expect "the back button is held by the unsaved edit" "refused: unsaved=acme.probe" ipc smoke invokeInstance "$settings_kind" vgs.settings back ''
      expect_poll "the back button raises the prompt" True settings_prompt
      take "settings-$1-leave-prompt"
      ipc smoke invokeInstance "$settings_kind" vgs.settings answer discard >/dev/null || fail "answering the prompt Discard failed"
      expect_poll "Discard closes the prompt" False settings_prompt
      expect_poll "Discard leaves the page for the list" '""' settings_page
      expect "the window opens the probe's page again" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
      expect_poll "the probe's page is shown again" '"acme.probe"' settings_page
    else
      fail "the probe's Gap field took no edit"
    fi
  fi
  # The page opened again grows its card toward its content, and the card
  # holds its bar hidden until it lands (Pane.cardGrowing), so the thumb is
  # dragged once the page reads as overflowing with its bar shown.
  expect_poll "the probe's page fit settles" settled settings_page_settled
  if [[ $(settings_page_fit) == overflows ]] && settings_drag_page_down "the probe's page"; then
    take "settings-$1-page-scrolled"
    # Two captures of the page, each taken right after a scroll restarts
    # the bar's fade delay, a third and two thirds down its content: take
    # waits for the bar to settle, so both match on its region.
    if area="$(settings_scroll)" && [[ $area == \{* ]] && [[ $(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["barVisible"])' "$area") == True ]] \
      && at="$(python3 -c 'import json,sys; a=json.loads(sys.argv[1]); print(int(a["contentHeight"] - a["height"]))' "$area")" \
      && bar="$(settings_bar_box "$area")"; then
      expect "the page scrolls a third down" "$((at / 3))" settings_scroll_set "$((at / 3))"
      take "settings-$1-page-third"
      expect "the page scrolls two thirds down" "$((2 * at / 3))" settings_scroll_set "$((2 * at / 3))"
      take "settings-$1-page-two-thirds"
      expect "the two scrolled captures match on the scroll bar's region" same shot_region_same "settings-$1-page-third" "settings-$1-page-two-thirds" "$bar"
    else
      fail "the scrolled probe's page bar is unreadable: ${area:-} ${bar:-}"
    fi
  elif [[ $(settings_page_fit) == fits ]]; then
    ok "the probe's page fits its view: no scrolled probe shots"
  fi
  park_pointer
  # The probe's Label preset select, scrolled into view and opened by clicking
  # the chevron end of the dropdown box.
  local field
  if field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"acme.probe","key":"label"}')" && [[ $field == \[* ]] \
    && area="$(settings_scroll)" && [[ $area == \{* ]] \
    && settings_scroll_to "$(python3 -c 'import json,sys; f, a = json.loads(sys.argv[1]), json.loads(sys.argv[2]); print(int(f[1] - a["bar"][1] + a["contentY"]) - 60)' "$field" "$area")" \
    && field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"acme.probe","key":"label"}')" && [[ $field == \[* ]] \
    && read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); h=json.loads(sys.argv[2]); print(json.dumps([r[0] + r[2] - 40, r[1], 40, h]))' "$field" "$(ipc smoke themeValue row.height)")") \
    && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the Label select opens its list" true ipc smoke readShownDescendant "$settings_kind" vgs.settings Select listOpen
    take_posed "settings-$1-select"
    # The pointer on Beta, the second entry, which is not the choice. A
    # window's popup knows no place on the output, so the entry is found
    # from the field the list opens `select.gap` under: the click point is
    # the field's centre. A tree whose Select builds its entries on
    # MenuItem names them so; an older one draws an inline ItemDelegate.
    local select_entry=QQuickItemDelegate tf_height select_gap entry_height bx by
    ! tree_has shell/Ui/controls/Select.qml "delegate: MenuItem" || select_entry=MenuItem
    if tf_height="$(ipc smoke themeValue textField.height)" && select_gap="$(ipc smoke themeValue select.gap)" && entry_height="$(ipc smoke themeValue menu.item.height)" \
      && read -r bx by < <(python3 -c 'import sys; x, y, f, g, e = map(float, sys.argv[1:]); print(int(x - 120), int(y + f / 2 + g + 1.5 * e))' "$x" "$y" "$tf_height" "$select_gap" "$entry_height") \
      && hover "$((bx - 6))" "$by" && hover "$bx" "$by" \
      && expect_poll "the pointer rests on the Label select's Beta entry" true ipc smoke popupItemHovered "$settings_kind" vgs.settings "" "" "$select_entry" Beta; then
      take_posed "settings-$1-select-hover"
    else
      fail "the pointer did not rest on the Label select's Beta entry"
    fi
    type_keys -k Escape || fail "sending Escape to the Label select failed"
    expect_poll "the Label select closes its list" false ipc smoke readShownDescendant "$settings_kind" vgs.settings Select listOpen
  else
    fail "the probe's Label field is unreadable: ${field:-}"
  fi
  park_pointer
  expect "the window opens the launcher's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.launcher
  expect_poll "the launcher's page is shown" '"vgs.launcher"' settings_page
  if section="$(settings_section Keys KeyField 'Open or close the launcher')"; then
    read -r start _ _ <<<"$section"
    settings_scroll_to "$((start - margin))" || fail "the scroll to the Keys section failed"
  else
    fail "the launcher's Keys section is unreadable: $section"
  fi
  park_pointer
  take "settings-$1-keys"
  settings_shortcut_hover "$1"
  ipc smoke scrollTo "$settings_kind" vgs.settings 0 >/dev/null || fail "the Keys screenshot did not restore its page's scroll"
  expect_poll "the Keys screenshot leaves the page at its top" True settings_at_top
  if "$has_agent_warden"; then
    expect "the window opens the Agent Warden page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.agent-warden
    expect_poll "the Agent Warden page is shown" '"vgs.agent-warden"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Agent Warden page did not scroll to the top"
    expect_poll "the Agent Warden page is at its top" True settings_at_top
    take "settings-$1-agent-warden"
    settings_scrolled_shot "$1" agent-warden "the Agent Warden page"
  fi
  if "$has_voice"; then
    if voice_dictates; then
      voice_stand_ins
    else
      cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'status --follow --extended --format json') printf '{"state":"idle","backend":"ONNX CPU","device":"default","model":"parakeet-tdt-0.6b-v3"}\n' ;;
  'config get engine --json') printf '{"value":"parakeet"}\n' ;;
  'config get parakeet.model --json') printf '{"value":"parakeet-tdt-0.6b-v3"}\n' ;;
  'info models --json') printf '{"engines":{"parakeet":{"models":[{"name":"parakeet-tdt-0.6b-v3","installed":false,"downloadable":true,"download_arg":"parakeet-tdt-0.6b-v3"}],"default":"parakeet-tdt-0.6b-v3"}},"verified":true}\n' ;;
  'info engines --json') printf '[{"name":"whisper","compiled":true,"active":false},{"name":"parakeet","compiled":true,"active":true}]\n' ;;
esac
EOF
      chmod 755 "$shim/voxtype"
    fi
    voice_bridge_stand_in
    rescan "the Voice voxtype stand-in is scanned"
    expect "enabling vgs.voice is allowed" ok ipc shell setPluginEnabled vgs.voice true
    expect_poll "vgs.voice is built" True record_exists vgs.voice
    expect "the window opens the Voice page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.voice
    expect_poll "the Voice page is shown" '"vgs.voice"' settings_page
    if "$has_setup_tab"; then page_details; else page_setup; fi
    expect_poll "the Voice setup row is reported" True page_reported vgs.voice
    settings_scroll_to 0 >/dev/null || fail "the Voice page did not scroll to the top"
    expect_poll "the Voice page is at its top" True settings_at_top
    park_pointer
    take "settings-$1-voice"
    expect "disabling vgs.voice is allowed" ok ipc shell setPluginEnabled vgs.voice false
    expect_poll "vgs.voice is gone" False record_exists vgs.voice
    voice_stand_ins_removed
    rm -f -- "${shim:?}/voxtype-audio-bridge"
    rescan "the Voice voxtype stand-in is removed"
  fi
  # The AI Usage page with its Sign in offered: the sandbox HOME holds no
  # account folder, so its helper runs no tool and sends no request.
  if "$has_ai_usage"; then
    expect "enabling vgs.ai-usage is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
    expect_poll "vgs.ai-usage is built" True record_exists vgs.ai-usage
    expect "the window opens the AI Usage page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.ai-usage
    expect_poll "the AI Usage page is shown" '"vgs.ai-usage"' settings_page
    # The sign-in steps sit beside their providers on Settings.
    page_status vgs.ai-usage claude
    expect_poll "the AI Usage sign-in rows are reported" True page_reported vgs.ai-usage
    local group=Providers row_type=StatusLine row_label="Codex sign-in"
    if "$has_setup_tab"; then group=Setup; row_type=EntryRow; row_label=Codex; fi
    if section="$(settings_section "$group" "$row_type" "$row_label")"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - margin))" || fail "the scroll to AI Usage's $group section failed"
    else
      fail "AI Usage's $group section is unreadable: $section"
    fi
    park_pointer
    take "settings-$1-ai-usage"
    expect "disabling vgs.ai-usage is allowed" ok ipc shell setPluginEnabled vgs.ai-usage false
    expect_poll "vgs.ai-usage is gone" False record_exists vgs.ai-usage
  fi
  # The Tray page at its top, its pinned and hidden lists empty: the sandbox
  # runs no tray app. The enablement is put back after the shot.
  local tray_found=unread
  if "$has_tray"; then
    tray_found="$(plugin_enabled vgs.tray)" || tray_found=unread
    [[ $tray_found == True || $tray_found == False ]] || fail "vgs.tray's enablement is unreadable: $tray_found"
  fi
  if [[ $tray_found != unread ]]; then
    if [[ $tray_found == False ]]; then
      expect "enabling vgs.tray is allowed" ok ipc shell setPluginEnabled vgs.tray true
      expect_poll "vgs.tray is built" True record_exists vgs.tray
    fi
    expect "the window opens the Tray page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.tray
    expect_poll "the Tray page is shown" '"vgs.tray"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Tray page did not scroll to the top"
    expect_poll "the Tray page is at its top" True settings_at_top
    park_pointer
    expect "the Settings window's root takes the focus for the Tray page" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    take "settings-$1-tray"
    if [[ $tray_found == False ]]; then
      expect "disabling vgs.tray is allowed" ok ipc shell setPluginEnabled vgs.tray false
      expect_poll "vgs.tray is gone" False record_exists vgs.tray
    fi
  fi
  # The Passwordless Sudo page at its top, its default duration field
  # shown. Its status read reaches the harness's tree, whose sudo is the
  # sentinel and which holds no root half. The enablement is put back after
  # the shot.
  local sudo_found=unread
  if "$has_sudo"; then
    sudo_found="$(plugin_enabled vgs.sudo)" || sudo_found=unread
    [[ $sudo_found == True || $sudo_found == False ]] || fail "vgs.sudo's enablement is unreadable: $sudo_found"
  fi
  if [[ $sudo_found != unread ]]; then
    if [[ $sudo_found == False ]]; then
      expect "enabling vgs.sudo is allowed" ok ipc shell setPluginEnabled vgs.sudo true
      expect_poll "vgs.sudo is built" True record_exists vgs.sudo
    fi
    expect "the window opens the Passwordless Sudo page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.sudo
    expect_poll "the Passwordless Sudo page is shown" '"vgs.sudo"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Passwordless Sudo page did not scroll to the top"
    expect_poll "the Passwordless Sudo page is at its top" True settings_at_top
    park_pointer
    expect "the Settings window's root takes the focus for the Passwordless Sudo page" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    take "settings-$1-sudo"
    if [[ $sudo_found == False ]]; then
      expect "disabling vgs.sudo is allowed" ok ipc shell setPluginEnabled vgs.sudo false
      expect_poll "vgs.sudo is gone" False record_exists vgs.sudo
    fi
  fi
  if "$has_bar_plugin"; then
    expect "the window opens the Bar page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.bar
    expect_poll "the Bar page is shown" '"vgs.bar"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Bar page did not scroll to the top"
    expect_poll "the Bar page is at its top" True settings_at_top
    take "settings-$1-bar"
    settings_scrolled_shot "$1" bar "the Bar page"
  fi
  # The automations' page at its top, the plugin enabled over the stand-ins
  # of automations_stand_ins in scripts/smoke/harness.sh, so no call
  # reaches the host's systemd user manager; the stand-ins removed after the shot, and the plugin disabled
  # again only when this scene enabled it, since the setup steps' shot below
  # reads the page of the plugin their setup enabled.
  local auto_found=unread
  if "$has_automations"; then
    auto_found="$(plugin_enabled vgs.automations)" || auto_found=unread
    [[ $auto_found == True || $auto_found == False ]] || fail "vgs.automations' enablement is unreadable: $auto_found"
  fi
  if [[ $auto_found != unread ]]; then
    automations_stand_ins "$sandbox/shots-automations-$1"
    tree_rescan "the automations' stand-ins are scanned"
    if [[ $auto_found == False ]]; then
      expect "enabling vgs.automations is allowed" ok ipc shell setPluginEnabled vgs.automations true
      expect_poll "vgs.automations is built" True record_exists vgs.automations
    fi
    expect "the window opens the automations' page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.automations
    expect_poll "the automations' page is shown" '"vgs.automations"' settings_page
    page_details
    expect_poll "the automations' status rows are reported" True page_reported vgs.automations
    # The Status section's heading at the top.
    if section="$(settings_section Status SectionHeader Status)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - margin))" || fail "the scroll to the automations' status failed"
    else
      fail "the automations' Status section is unreadable: $section"
    fi
    park_pointer
    take "settings-$1-automations"
    if [[ $auto_found == False ]]; then
      expect "disabling vgs.automations is allowed" ok ipc shell setPluginEnabled vgs.automations false
      expect_poll "vgs.automations is gone" False record_exists vgs.automations
    fi
    automations_stand_ins_restore "$sandbox/shots-automations-$1"
  fi
  # The Jarvis page at its top, the daemon's status reported: the plugin
  # enabled over the J09 world the harness prepares for every sandbox, as
  # rows/jarvis.sh enables it, so the child reaches no audio, account,
  # network or desktop; disabled again after the shot.
  if "$has_jarvis"; then
    expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
    expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
    # Jarvis requires wlrctl, which the shell finds absent, so enabling it
    # raises its requirement notice, which closes before the shot.
    for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
    close_notices
    expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
    expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
    page_details
    expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
    settings_scroll_to 0 >/dev/null || fail "the Jarvis page did not scroll to the top"
    expect_poll "the Jarvis page is at its top" True settings_at_top
    park_pointer
    take "settings-$1-jarvis"
    expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
    expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  fi
  # The Scratchpads page at its Pads section, opened as a click opens it so
  # no focus ring or tooltip covers it, one pad of the item defaults
  # written through the window, so the shot shows the list field; the pad
  # starts no app, since it is never pressed. The pads and the enablement
  # are put back after the shot.
  local pads_found=unread
  if "$has_scratchpads"; then
    pads_found="$(plugin_enabled vgs.scratchpads)" || pads_found=unread
    [[ $pads_found == True || $pads_found == False ]] || fail "vgs.scratchpads' enablement is unreadable: $pads_found"
  fi
  if [[ $pads_found != unread ]]; then
    if [[ $pads_found == False ]]; then
      expect "enabling vgs.scratchpads is allowed" ok ipc shell setPluginEnabled vgs.scratchpads true
      expect_poll "vgs.scratchpads is built" True record_exists vgs.scratchpads
    fi
    expect "the window opens the Scratchpads page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.scratchpads
    expect_poll "the Scratchpads page is shown" '"vgs.scratchpads"' settings_page
    expect "the Pads field's Add is clicked" clicked ipc smoke invokeInstance "$settings_kind" vgs.settings listAdd '{"id":"vgs.scratchpads","key":"pads"}'
    # The section's heading three margins under the top, clear of the
    # header, with the Add button its last line.
    if section="$(settings_section Pads RowAction Add)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - 3 * margin))" || fail "the scroll to the Pads section failed"
    else
      fail "the Pads section is unreadable: $section"
    fi
    park_pointer
    expect "the Settings window's root takes the focus" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    take "settings-$1-scratchpads"
    expect "the pad is removed after the shot" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.scratchpads","key":"pads","value":[]}'
    if [[ $pads_found == False ]]; then
      expect "disabling vgs.scratchpads is allowed" ok ipc shell setPluginEnabled vgs.scratchpads false
      expect_poll "vgs.scratchpads is gone" False record_exists vgs.scratchpads
    fi
  fi
  # The Web Apps page at its Web apps section, opened as a click opens it,
  # one web app written through the window. Its address is the loopback
  # discard port, where nothing listens, so the service's read of the site
  # reaches no network and fails at once; the shot shows the list field.
  # Each host browser entry hides behind a shadow while Web Apps runs,
  # though the scene opens no web app.
  # The web apps, their entry, the shadows and the enablement are put back
  # after the shot.
  local webapps_found=unread
  if "$has_webapps"; then
    webapps_found="$(plugin_enabled vgs.webapps)" || webapps_found=unread
    [[ $webapps_found == True || $webapps_found == False ]] || fail "vgs.webapps' enablement is unreadable: $webapps_found"
  fi
  if [[ $webapps_found != unread ]] && ! webapps_shadows_plant; then
    fail "the host browser entries could not be shadowed, so Web Apps is not started"
    webapps_shadows_remove
    webapps_found=unread
  fi
  if [[ $webapps_found != unread ]]; then
    if [[ $webapps_found == False ]]; then
      expect "enabling vgs.webapps is allowed" ok ipc shell setPluginEnabled vgs.webapps true
      expect_poll "vgs.webapps is built" True record_exists vgs.webapps
    fi
    expect "the window opens the Web Apps page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.webapps
    expect_poll "the Web Apps page is shown" '"vgs.webapps"' settings_page
    expect "the Web apps field's Add is clicked" clicked ipc smoke invokeInstance "$settings_kind" vgs.settings listAdd '{"id":"vgs.webapps","key":"apps"}'
    expect "the web app's address and name are written" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.webapps","key":"apps","value":[{"name":"1","url":"http://127.0.0.1:9/","title":"Mail","icon":""}]}'
    if section="$(settings_section "Web apps" RowAction Add)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - 3 * margin))" || fail "the scroll to the Web apps section failed"
    else
      fail "the Web apps section is unreadable: $section"
    fi
    park_pointer
    expect "the Settings window's root takes the focus" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    expect "no notice covers the Web Apps page" null notice_shown
    take "settings-$1-webapps"
    expect "the web app is removed after the shot" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.webapps","key":"apps","value":[]}'
    expect_poll "the removed web app's entry is gone" absent bash -c '[[ -e $1 ]] && echo present || echo absent' _ "$home/.local/share/applications/vgs-webapp-1.desktop"
    if [[ $webapps_found == False ]]; then
      expect "disabling vgs.webapps is allowed" ok ipc shell setPluginEnabled vgs.webapps false
      expect_poll "vgs.webapps is gone" False record_exists vgs.webapps
    fi
    webapps_shadows_remove
  fi
  expect "the window opens the launcher's page again" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.launcher
  expect_poll "the launcher's page is shown again" '"vgs.launcher"' settings_page
  click_in "$settings_surface" "$settings_kind" vgs.settings TitleButton Launcher || fail "the click on the title failed"
  expect_poll "the title's menu opens" True settings_menu_open
  # The menu opens under the title; the pointer rests on its first entry,
  # 20 px under the title, which highlights it and shows the scroll bar.
  if title="$(ipc smoke windowGeometry "$settings_kind" vgs.settings TitleButton Launcher)" && [[ $title == \[* ]]; then
    read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(json.dumps([r[0], r[1] + r[3], 80, 40]))' "$title")")
    hover "$((x - 6))" "$y" && hover "$x" "$y" || fail "the hover inside the title's menu failed"
    expect_poll "the title's menu reports the pointer inside it" True settings_menu_hovered
    expect_poll "the pointer takes the menu's highlight" True settings_menu_pointed
  fi
  take_posed "settings-$1-menu"
  # The same menu, the pointer off it, scrolled so the highlighted entry is
  # half past the list's top edge: its fill cut there, inside a rounded
  # corner's curve. The pointer leaving the entries clears a highlight no
  # key chose (Menu.qml), so Down highlights the first entry first.
  park_pointer
  type_keys -k Down || fail "sending Down to the title's menu failed"
  expect_poll "Down highlights an entry of the title's menu" True settings_menu_highlighted
  if half="$(ipc smoke themeValue menu.item.height)" && [[ $half =~ ^[0-9]+$ ]]; then
    expect "the title's menu scrolls its highlight half past the top" "$((half / 2))" ipc smoke scrollMenu "$settings_kind" vgs.settings "$((half / 2))"
    take_posed "settings-$1-menu-scrolled"
  else
    fail "the title's menu entry height is unreadable: ${half:-}"
  fi
  type_keys -k Escape || fail "sending Escape to the title's menu failed"
  expect_poll "the title's menu closes" False settings_menu_open
  expect "the window opens the Bar plugin page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.bar
  expect_poll "the Bar plugin page is shown" '"vgs.bar"' settings_page
  take "settings-$1-bar-page"
  park_pointer
  expect "the window opens the notifications' page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.notifications
  expect_poll "the notifications' page is shown" '"vgs.notifications"' settings_page
  page_keys
  expect_poll "the notifications' status rows are reported" True page_reported vgs.notifications
  # The Slack tokens' section in view: its heading at the top, and, when the
  # section is taller than the area, a second shot with its last line at
  # the bottom, so every line and command shows across the two.
  if section="$(slack_section)"; then
    read -r start end height <<<"$section"
    settings_scroll_to "$((start - margin))" || fail "the scroll to the Slack section failed"
    park_pointer
    take "settings-$1-slack"
    if (( end - start + 2 * margin > height )); then
      settings_scroll_to "$((end + margin - height))" || fail "the scroll to the Slack section's end failed"
      park_pointer
      take "settings-$1-slack-end"
    fi
  else
    fail "the notifications' Slack section is unreadable: $section"
  fi
  if "$has_setup_steps"; then scene_setup_steps "$1"; fi
  settings_close
  # The monitor made narrower than the window (narrow_begin): the gear
  # opens the window on its bar's monitor, the list first and then a page.
  narrow_begin
  expect "the gear opens the window on the narrow monitor" ok ipc smoke invokeInstance "$(bar_key)" vgs.settings toggle ''
  expect_poll "the narrow window maps" 1 settings_count
  expect "the narrow Settings window's root takes the focus" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "settings-$1-narrow-list"
  expect "the narrow window opens the probe's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
  expect_poll "the probe's page is shown on the narrow monitor" '"acme.probe"' settings_page
  take "settings-$1-narrow-page"
  settings_close
  narrow_end
}
