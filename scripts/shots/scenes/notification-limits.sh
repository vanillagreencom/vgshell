# Sourced by scripts/sandbox-shots.sh.

scene_notification-limits_ships() { ships_plugin vgs.notifications; }

scene_notification-limits_init() {
  # The notification-limits scene: the longest notice each of twenty-one senders
  # writes, worded and hinted as its own code sends it: a plugin's through
  # the core's shell.notify.send (PluginLogic.notifyArgv: the manifest name
  # as the app, x-vgs-plugin, x-vgs-click none without actions, tone, icon,
  # a page reference's words with the reference in x-vgs-page, transient),
  # the core's as "VGS" from plugin "core", Automations' engine
  # (AutomationsLogic.notifySendArgs), Capture's helper (capture.py's
  # Notify, resident) and the synthetic Slack of the notifications scene.
  # Angle-bracket parts of each text are filled with made-up values.
  nl_theme_title="Paper Dawn: some text may be hard to read"
  nl_count=21
  nl_batch=7
  return 0
}

# nl_plugin APP PLUGIN URGENCY TONE ICON ACTIONS EXTRA TITLE BODY: a notice
# as the core delivers a plugin's shell.notify.send; EXTRA is more hints.
nl_plugin() {
  local hints
  hints="{\"x-vgs-plugin\": <$(nl_q "$2")>, \"urgency\": <byte $3>"
  [[ $6 != '[]' ]] || hints+=', "x-vgs-click": <"none">'
  [[ -z $4 ]] || hints+=", \"x-vgs-tone\": <$(nl_q "$4")>"
  [[ -z $5 ]] || hints+=", \"x-vgs-icon\": <$(nl_q "$5")>"
  hints+="${7:+, $7}}"
  nl_send "$1" "$8" "$9" "$6" "$hints"
}

nl_notice() { # INDEX DIR
  case $1 in
    1) nl_plugin VGS core 1 warning triangle-alert '[]' "" "$nl_theme_title" \
         $'Muted text on panel backgrounds\nFaint text on the main background\nKey hints on raised panel backgrounds\nAccent text on inset panel backgrounds\nSelected row text on selected row backgrounds\nTooltip details on tooltip backgrounds' ;;
    2) nl_plugin "Google Drive" vgs.google-drive 1 warning cloud-alert '["default", "Set up two-way sync"]' "" "Google Drive sync stopped" \
         "Documents, Photos and Projects need setup for two-way sync." ;;
    3) nl_send Automations "Back up photos failed" \
         $'Failed 4 times since 07:00\nrsync: [sender] write error: Broken pipe (32) while copying Pictures/2026/11/IMG_4821.HEIC to nas:/volume1/photos/2026' '[]' \
         "{\"urgency\": <byte 2>, \"x-vgs-avatar\": <\"calendar-clock\">, \"x-vgs-icon\": <\"circle-x\">, \"x-vgs-tone\": <\"danger\">, \"x-vgs-click\": <\"open\">, \"x-vgs-open\": <$(nl_q "$2/back-up-photos.log")>}" ;;
    4) nl_send Capture "Recording saved" \
         $'/home/alex/Videos/Recording 2026-11-12 14-03-22.mp4\nProcessing failed, so the recording is kept as recorded.' \
         '["default", "Open", "show", "Show"]' \
         "{\"x-vgs-icon\": <\"camera\">, \"x-vgs-tone\": <\"success\">, \"image-path\": <$(nl_q "$2/recording.png")>, \"resident\": <true>}" ;;
    5) nl_plugin Jarvis vgs.jarvis 1 info message-circle-plus '[]' "" "New conversation" \
         "The conversation became too long, so Jarvis started a new one. It still answers your last message. You can still read the earlier messages in History." ;;
    6) nl_plugin Jarvis vgs.jarvis 1 warning vgs-letter-j '["default", "Show problems"]' '"transient": <true>' "VGS restarted Jarvis" \
         "The reply from the AI model stopped too early. This is a new conversation, so say your request again." ;;
    7) nl_plugin "Agent Warden" vgs.agent-warden 1 "" "" '["default", "Open vsys"]' "" "An agent is near its memory limit" \
         "claude in vgs-2463 is using 7.4 GB. Agent Warden slows it at 8 GB to keep your computer responsive. Open vsys to stop work you do not need." ;;
    8) nl_plugin Scratchpads vgs.scratchpads 1 warning app-window '[]' '"x-vgs-page": <"[Plugins](page:vgs.scratchpads/Settings)">' \
         "Pad kitty cannot open" \
         "Another pad uses the window class scratch-notes. Give each pad its own window class in Plugins." ;;
    9) local name="Remote desktop" destination=Settings/tool:gliff-server
       if "$has_setup_tab"; then name="Remote desktop Setup"; destination=Setup; fi
       nl_plugin "Remote desktop" vgs.remote-desktop 1 info screen-share '[]' \
         "\"x-vgs-page\": <\"[$name](page:vgs.remote-desktop/$destination)\">" "Could not connect" \
         "px13 has no remote desktop server. On that computer, install gliff from $name." ;;
    10) local partly="Rose Pine Dawn is partly applied" apps="Some applications did not change. The Themes panel lists them."
        if tree_has shell/plugins/vgs.themes/BrowserLogic.js '"Some apps did not take "'; then
          partly="Some apps did not take Rose Pine Dawn" apps="The Themes panel lists them. Check their settings and apply the theme again."
        fi
        nl_plugin Themes vgs.themes 1 warning palette '[]' "" "$partly" "$apps" ;;
    11) nl_plugin Notifications vgs.notifications 1 danger square-terminal '[]' "" "The file did not open" \
         "VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it." ;;
    12) local unlocked="The screen was not locked before sleep" other_lock="Another lock screen may be running. Stop it, so that VGS can lock."
        if tree_has shell/plugins/vgs.lock/LockModel.js '"VGS could not confirm the lock before sleep"'; then
          unlocked="VGS could not confirm the lock before sleep" other_lock="The lock did not hold. Before sleep, use the lock key and check the lock screen."
        fi
        nl_plugin Lock vgs.lock 2 danger lock-open '[]' "" "$unlocked" "$other_lock" ;;
    13) nl_plugin "Web Apps" vgs.webapps 1 warning "" '[]' "" "Web app did not open" \
         "No browser here opens a site in its own window. Install Chromium, Google Chrome, Brave, Vivaldi or Microsoft Edge." ;;
    14) nl_plugin Clipboard vgs.clipboard 1 warning clipboard-list '[]' '"transient": <true>' "Copy failed" "Try again." ;;
    15) local ask="Find out why"
        ! tree_has shell/plugins/vgs.agent-debug/manifest.json '"title": "Diagnose"' || ask=Diagnose
        nl_plugin "Agent Debug" vgs.agent-debug 1 warning bug "[\"default\", \"$ask\"]" "" "Could not install tools" \
         "python-pyqt6, qt6-webengine and wl-clipboard." ;;
    16) nl_plugin "Passwordless Sudo" vgs.sudo 1 warning circle-question-mark '[]' "" "Passwordless sudo may be on or off" \
         "VGS could not read the status after the request. Run vgshell sudo status to check." ;;
    17) local unavailable="This action is not available on this computer now." renamed="This computer cannot do that now."
        ! tree_has shell/plugins/vgs.power/PowerLogic.js "$renamed" || unavailable="$renamed"
        nl_plugin Power vgs.power 1 danger circle-alert '[]' "" "Could not switch user" "$unavailable" ;;
    18) nl_plugin Windows vgs.windows 1 "" lock-open '[]' '"transient": <true>' "Group unlocked" "" ;;
    19) nl_plugin VGS core 1 warning terminal '[]' "" "SSH session" \
         "The session opened in your existing terminal. VGS could not confirm keyboard focus there. Select that terminal before typing." ;;
    20) nl_plugin "VGS Components" vgs.gallery 1 success check '[]' "" "Theme saved" "Paper Dawn is in your theme list." ;;
    21) nl_send Slack "[acme] from Ada Lovelace" \
         "I went through the release notes for 4.2 and left comments on the migration section. The rollback steps still mention the old config path, and the screenshots in the setup guide show the previous settings layout. Can you take the docs part? I will update the changelog and tag the release once CI is green. Also, the demo for Thursday moved to 15:00, so we have a bit more time to test the import flow." \
         '["default", "View"]' '{"desktop-entry": <"slack">}' ;;
  esac
}

nl_panel_box() {
  local layer
  layer="$(surface_box "$(material_ns vgs:panel)")" || return 1
  ipc smoke instanceGeometry panel vgs.notifications | py_reply 'import json,sys
box = json.load(sys.stdin); layer = json.loads(sys.argv[1])
print(json.dumps([layer[0] + box[0], layer[1] + box[1], box[2], box[3]]) if box[2] > 0 and box[3] > 0 else "absent")' "$layer"
}

nl_slack_badge() { ipc smoke layerItems vgs.notifications NotificationCard showsBadge,app | py_reply 'import json,sys; print(json.dumps([v["showsBadge"] for _, _, v in json.load(sys.stdin) if v["app"] == "Slack"]))'; }

nl_rows() { ipc smoke readInstance panel vgs.notifications rows | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }

nl_selected() {
  local key rows
  key="$(ipc smoke readInstance panel vgs.notifications selectedKey)" || return
  rows="$(ipc smoke readInstance panel vgs.notifications rows)" || return
  python3 -c 'import json,sys
key = json.loads(sys.argv[1]); rows = [] if sys.argv[2] == "absent" else json.loads(sys.argv[2])
print(next((row["summary"] for row in rows if row["key"] == key), "none"))' "$key" "$rows"
}

# nl_view_place: the inbox view's `contentY travel height`, whole pixels.
nl_view_place() { ipc smoke notificationViewHolding panel vgs.notifications | py_reply 'import json,sys; v=json.load(sys.stdin); print("%d %d %d" % (round(v["contentY"]), round(v["contentHeight"] - v["height"]), round(v["height"])))'; }

# nl_wheel_point: a point on the output inside the inbox view, in its side
# room for the cards' shadows (CardScroll's look.stack.pad, 40), past each
# card's hover area, which is the card's width (Panel.qml's slots), so a
# wheel there hovers no card.
nl_wheel_point() {
  local layer
  layer="$(surface_box "$(material_ns vgs:panel)")" || return 1
  ipc smoke notificationViewHolding panel vgs.notifications | py_reply 'import json,sys
box = json.load(sys.stdin)["box"]; layer = json.loads(sys.argv[1])
print("%d %d" % (layer[0] + box[0] + 12, layer[1] + box[1] + box[3] / 2))' "$layer"
}

# nl_arrow_point SUMMARY: the output centre of the open arrow on the inbox
# card titled SUMMARY, or `absent`.
nl_arrow_point() {
  local layer
  layer="$(surface_box "$(material_ns vgs:panel)")" || return 1
  ipc smoke descendantGeometry panel vgs.notifications | py_reply 'import json,sys
rows = json.load(sys.stdin); layer = json.loads(sys.argv[2])
card = next((i for i, r in enumerate(rows) if r["type"] == "NotificationCard" and r["text"] == sys.argv[1] and r["visible"]), None)
def under(i):
    while i >= 0:
        if i == card: return True
        i = rows[i]["parent"]
    return False
arrow = None if card is None else next((r for i, r in enumerate(rows) if r["name"] == "notificationOpenArrow" and r["visible"] and under(i)), None)
print("absent" if arrow is None else "%d %d" % (layer[0] + arrow["box"][0] + arrow["box"][2] / 2, layer[1] + arrow["box"][1] + arrow["box"][3] / 2))' "$1" "$layer"
}

nl_toasts_shot() { # NAME
  local box
  expect_poll "$1: the cards on screen hold still" same nl_settled nl_stack_box
  box="$(nl_stack_box)" || box=unreadable
  take "$1"
  record_item "$1" "$box"
}

nl_panel_shot() { # NAME TAKE
  local box
  expect_poll "$1: the inbox holds still" same nl_settled nl_view_place
  box="$(nl_panel_box)" || box=unreadable
  "$2" "$1"
  record_item "$1" "$box"
}

# nl_list_shots MODE: the inbox from its top, then a page at a time by the
# wheel, each page the view less its two fades (look.stack.fadeHeight 96
# and look.stack.headerFadeHeight 48) past the one before, to its end.
nl_list_shots() {
  local page=1 place point y travel h start x0 y0
  nl_panel_shot "notification-limits-$1-list-1" take
  point="$(nl_wheel_point)" || point=""
  [[ $point =~ ^[0-9]+\ [0-9]+$ ]] || { fail "the inbox view has no wheel point: $point"; return; }
  read -r x0 y0 <<<"$point"
  while (( page < 8 )); do
    place="$(nl_view_place)" || place=""
    [[ $place =~ ^-?[0-9]+\ -?[0-9]+\ [0-9]+$ ]] || { fail "the inbox view is unreadable: $place"; return; }
    read -r y travel h <<<"$place"
    (( y < travel )) || return 0
    start=$y
    for _ in $(seq 1 60); do
      wheel "$x0" "$y0" 1 || { fail "the wheel over the inbox failed"; return; }
      expect_poll "the inbox settles after a wheel notch" same nl_settled nl_view_place
      place="$(nl_view_place)" || place=""
      [[ $place =~ ^-?[0-9]+\ -?[0-9]+\ [0-9]+$ ]] || { fail "the inbox view is unreadable: $place"; return; }
      read -r y travel h <<<"$place"
      (( y < travel && y - start < h - 144 )) || break
    done
    park_pointer
    page=$((page + 1))
    nl_panel_shot "notification-limits-$1-list-$page" take
  done
  fail "the inbox did not reach its end in 8 pages"
}

# nl_open_shot MODE: the theme check card, the oldest, selected by the
# arrow keys and open: by its selection on a tree whose card opens so, or
# by a press on its open arrow. A tree with neither takes no shot.
nl_open_shot() {
  local how at
  if tree_has shell/plugins/vgs.notifications/NotificationCard.qml '"notificationOpenArrow"'; then how=arrow
  elif tree_has shell/plugins/vgs.notifications/NotificationCard.qml 'property bool open:'; then how=selection
  else how=closed
  fi
  for _ in $(seq 1 30); do
    [[ $(nl_selected) != "$nl_theme_title" ]] || break
    type_keys -k Down || { fail "the Down key in the inbox failed"; return; }
  done
  expect_poll "the theme check card is selected" "$nl_theme_title" nl_selected
  if [[ $how == arrow ]]; then
    expect_poll "the theme check card stays closed while selected" false ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$nl_theme_title" open
    at="$(nl_arrow_point "$nl_theme_title")" || at=""
    [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "the theme check card has no open arrow: $at"; return; }
    # shellcheck disable=SC2086
    hover $at && click $at || { fail "the press on the open arrow failed"; return; }
    park_pointer
  fi
  if [[ $how != closed ]]; then
    expect_poll "the theme check card is open" true ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$nl_theme_title" open
  fi
  expect_poll "the open card holds still" same nl_settled ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$nl_theme_title" height
  nl_panel_shot "notification-limits-$1-list-open" take_posed
}

# The selected Capture card exposes a real action tooltip in both trees.
# Keep the old wording in the baseline and the final keys in the after
# image; native shortcut controls separately prove the anchor and delivery.
nl_action_hint_shot() { # MODE
  local rect x y
  for _ in $(seq 1 30); do
    [[ $(nl_selected) != "Recording saved" ]] || break
    type_keys -k Up || { fail "the Up key before the action hint failed"; return; }
  done
  expect_poll "the Capture card is selected for its action hint" "Recording saved" nl_selected
  expect_poll "the Capture card holds still for its action hint" same nl_settled ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "Recording saved" height
  rect="$(ipc smoke scopedWindowGeometry panel vgs.notifications NotificationCard "Recording saved" PillButton Open)" || return
  [[ $rect == \[* ]] || { fail "the Capture Open action has no box: $rect"; return; }
  read -r x y < <(at_centre "$(material_ns vgs:panel)" "$rect") || return
  hover "$x" "$y" || { fail "the Capture Open action hover failed"; return; }
  expect_poll "the Capture Open action tooltip is shown" True nl_action_hint_opened
  nl_panel_shot "notification-limits-$1-action-hint" take_posed
  park_pointer
}

nl_action_hint_opened() {
  ipc smoke itemValues panel vgs.notifications Tooltip text,opened,anchorItem.text | py_reply 'import json,sys;print(any(t.get("opened") is True and t.get("text") and t.get("anchorItem.text")=="Open" for t in json.load(sys.stdin)))'
}

# The title, title plus one message line, and title plus two message lines
# share the ordinary pill. The inbox's explicit three-, four- and
# twelve-line messages bracket the tall-card boundary and show the same
# icon top before and after expansion. On a tree without expansion the
# matching selected frame records its actual closed card.
nl_boundary_shots() { # MODE
  local mode="$1" lines body title box at layer
  for lines in 3 4 12; do
    body="$(python3 -c 'import sys; print("\n".join("Line %d" % n for n in range(1, int(sys.argv[1]) + 1)))' "$lines")" || return
    title="Message with $lines lines"
    if (( lines == 12 )); then
      title="A notification title long enough to be cut on a closed card and shown in full when the list card opens"
    fi
    nl_send smoke-boundary "$title" "$body" '[]' '{"x-vgs-icon": <"bell">}'
    nl_send smoke-boundary "Download complete" "report.pdf is in Downloads" '[]' '{"x-vgs-icon": <"cloud-download">}'
    expect "the boundary inbox opens" ok notes inbox
    expect_poll "the boundary inbox holds focus" true ipc smoke activeFocusWithin panel vgs.notifications QQuickColumn
    expect_poll "the boundary inbox lists both cards" 2 nl_rows
    nl_panel_shot "notification-limits-$mode-boundary-$lines-closed" take
    if (( lines == 12 )); then
      box="$(ipc smoke descendantGeometry panel vgs.notifications)" || return
      layer="$(surface_box "$(material_ns vgs:panel)")" || return
      at="$(python3 -c 'import json,sys
rows=json.loads(sys.argv[1]); layer=json.loads(sys.argv[2]); title=sys.argv[3]
card=next((r for r in rows if r["type"] == "NotificationCard" and r["text"] == title and r["visible"]), None)
print("absent" if card is None else "%d %d" % (layer[0]+card["box"][0]+card["box"][2]/2, layer[1]+card["box"][1]+card["box"][3]/2))' "$box" "$layer" "$title")" || return
      [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "the boundary card has no hover point: $at"; return; }
      # shellcheck disable=SC2086
      hover $at || { fail "the boundary card hover failed"; return; }
      expect_poll "the boundary card reports the hover" true ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$title" hovered
      nl_panel_shot "notification-limits-$mode-boundary-$lines-hover" take_posed
      park_pointer
    fi
    type_keys -k Down || { fail "the boundary inbox Down key failed"; return; }
    expect_poll "the boundary card is selected" "$title" nl_selected
    nl_panel_shot "notification-limits-$mode-boundary-$lines-selected" take
    expect "the boundary inbox closes" ok notes close
    notes_clear "Notification limits boundary"
    expect "the boundary history clears" ok notes clear-history
  done
}

scene_notification-limits() { # MODE
  local mode="$1" dir="$home/notification-limits" found slack_made=false tool_made=false i
  found="$(plugin_enabled vgs.notifications)" || found=unreadable
  [[ $found == True || $found == False ]] || { fail "the notifications' enablement is unreadable: $found"; return; }
  if [[ $found == True ]]; then
    expect "the notifications stop to read the synthetic Slack" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "the notifications service is gone" False record_exists vgs.notifications
  fi
  mkdir -p -- "$dir"
  solid_png "$dir/recording.png" 320 180 46 84 122 || fail "the recording thumbnail was not written"
  # The synthetic Slack and a libsecret that holds no token, as the
  # notifications scene sets them up; the service reads them at its start.
  if [[ ! -e $home/.config/Slack ]]; then
    mkdir -p -- "$home/.config/Slack"
    cp -R -- "$checkout/scripts/smoke/fixtures/slack/." "$home/.config/Slack/"
    slack_made=true
  fi
  if [[ ! -e $shim/secret-tool ]]; then
    printf '#!/usr/bin/env bash\nexit 1\n' >"$shim/secret-tool"
    chmod 755 "$shim/secret-tool"
    tool_made=true
  fi
  notes_on "Notification limits"
  for (( i = 1; i <= nl_count; i++ )); do
    nl_notice "$i" "$dir"
    (( i % nl_batch == 0 || i == nl_count )) || continue
    expect_poll "batch $(( (i + nl_batch - 1) / nl_batch )) is on screen" "$(( i - (i - 1) / nl_batch * nl_batch ))" on_screen
    (( i != nl_count )) || expect_poll "the Slack card draws the workspace icon" '[true]' nl_slack_badge
    nl_toasts_shot "notification-limits-$mode-toasts-$(( (i + nl_batch - 1) / nl_batch ))"
    if (( i == nl_batch )); then
      nl_hover_shot "notification-limits-$mode-hover-short" "An agent is near its memory limit"
      nl_hover_shot "notification-limits-$mode-hover-wide" "Google Drive sync stopped"
    fi
    notes_clear "Notification limits batch"
    expect "the batch leaves the history" ok notes clear-history
  done
  # A card of a title alone, as the notifications scene sends Power's, one
  # of a title and one message line, and Remote desktop's two-line card, so
  # a card's corner shows at each height.
  nl_send Power "Charging resumed" "" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-icon": <"plug-zap">, "x-vgs-tone": <"success">, "x-vgs-click": <"none">}'
  nl_send smoke-heights "Download complete" "report.pdf is in Downloads" '[]' '{"x-vgs-icon": <"cloud-download">}'
  nl_send smoke-heights "Files uploaded" $'report.pdf is in Documents\nphoto.jpg is in Pictures' '[]' '{"x-vgs-icon": <"cloud-upload">}'
  expect_poll "the three short toasts are on screen" 3 on_screen
  nl_toasts_shot "notification-limits-$mode-toasts-short"
  notes_clear "Notification limits short toasts"
  expect "the short toasts leave the history" ok notes clear-history
  nl_boundary_shots "$mode"
  for (( i = 1; i <= nl_count; i++ )); do nl_notice "$i" "$dir"; done
  expect "the inbox opens on every notice" ok notes inbox
  expect_poll "the panel is the inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  expect_poll "the inbox holds its list focus" true ipc smoke activeFocusWithin panel vgs.notifications QQuickColumn
  expect_poll "the inbox lists every notice" "$nl_count" nl_rows
  nl_list_shots "$mode"
  nl_open_shot "$mode"
  nl_action_hint_shot "$mode"
  park_pointer
  expect "the inbox closes" ok notes close
  expect "the history clears after the inbox" ok notes clear-history
  notes_off "Notification limits"
  if [[ $found == True ]]; then
    expect "the notifications return to on" ok ipc shell setPluginEnabled vgs.notifications true
    expect_poll "the notifications service is built again" True record_exists vgs.notifications
  fi
  [[ $tool_made == false ]] || rm -f -- "${shim:?}/secret-tool"
  [[ $slack_made == false ]] || rm -rf -- "${home:?}/.config/Slack"
  rm -rf -- "${dir:?}"
}
