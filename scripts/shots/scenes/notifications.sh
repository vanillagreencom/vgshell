# Sourced by scripts/sandbox-shots.sh.

scene_notifications_ships() { ships_plugin vgs.notifications vgs.themes; }

scene_notifications_order() { echo 5; }

scene_notifications_setup() {
      local scene=notifications
      # The notifications read the synthetic Slack's workspace list once,
      # when they start, beside a stub libsecret that holds no token: the
      # photo helper refuses any other secret-tool in the sandbox, and with
      # the stub it builds the custom emoji from the synthetic cache alone.
        mkdir -p -- "$home/.config/Slack"
        cp -R -- "$checkout/scripts/smoke/fixtures/slack/." "$home/.config/Slack/"
        printf '#!/usr/bin/env bash\nexit 1\n' >"$shim/secret-tool"
        chmod 755 "$shim/secret-tool"
        expect "enabling vgs.themes for the notification backgrounds is allowed" ok ipc shell setPluginEnabled vgs.themes true
      expect "enabling vgs.$scene is allowed" ok ipc shell setPluginEnabled "vgs.$scene" true
      expect_poll "vgs.$scene is built" True record_exists "vgs.$scene"
}

acme_emoji() { notes status | python3 -c 'import json,sys; print(json.load(sys.stdin)["slack"]["emoji"]["teams"].get("T0ACME", 0))'; }

slack_badges() { ipc smoke layerItems vgs.notifications NotificationCard showsBadge,app | python3 -c 'import json,sys; print(json.dumps([v["showsBadge"] for _, _, v in json.load(sys.stdin) if v["app"] == "Slack"][:3]))'; }

notification_refusal_actions() { # SUMMARY
  ipc smoke layerItems vgs.notifications CardSlot summary,actions | py_reply 'import json,sys
print(json.dumps(next(([a["label"] for a in v["actions"]] for _, _, v in json.load(sys.stdin) if v["summary"] == sys.argv[1]), None)))' "$1"
}

notification_refusal_shown() {
  ipc smoke layerItems vgs.notifications QQuickText objectName,text,visible,parent.opacity | py_reply 'import json,sys
print(any(v["objectName"] == "notificationCaption" and v["text"] == "The app no longer offers this action. Open the app directly."
    and v["visible"] and v["parent.opacity"] == 1 for _, _, v in json.load(sys.stdin)))'
}

# notification_header_shot NAME: one shot of the open panel, with its
# header's box on the output recorded for a crop.
notification_header_box() {
  local layer
  layer="$(surface_box "$(material_ns vgs:panel)")" || return 1
  ipc smoke descendantGeometry panel vgs.notifications | py_reply 'import json,sys
t = sys.stdin.read().strip()
rows = json.loads(t) if t.startswith("[") else []
box = next((r["box"] for r in rows if r["type"] == "InboxHeader" and r["box"][3] > 0), None)
layer = json.loads(sys.argv[1])
print("absent" if box is None else json.dumps([layer[0] + box[0], layer[1] + box[1], box[2], box[3]]))' "$layer"
}

notification_header_shot() { # NAME
  take "$1"
  record_item "$1" "$(notification_header_box)"
}

# notification_header_shots MODE: the open inbox's header in each state of
# its controls, then the History's. A tree whose header holds the Sound
# and Do Not Disturb icons takes their four pairs; an older one takes its
# Silence switch on and off. The inbox opens with Sound on and Do Not
# Disturb off, so that state comes last: each step changes the header
# and the shot's stale-frame guard holds for every one.
notification_header_shots() { # MODE
  local state sound dnd states=(:on :off)
  ! tree_has shell/plugins/vgs.notifications/InboxHeader.qml "signal soundRequested" || states=(off:off on:on off:on on:off)
  for state in "${states[@]}"; do
    sound="${state%%:*}" dnd="${state#*:}"
    if [[ -n $sound ]]; then
      expect "Sound turns $sound for the header" "$sound" notes sound "$sound"
      expect_poll "the header reads Sound $sound" "$([[ $sound == on ]] && echo true || echo false)" ipc smoke readInstance panel vgs.notifications sound
    fi
    expect "Do Not Disturb turns $dnd for the header" "$dnd" notes silence "$dnd"
    expect_poll "the header reads Do Not Disturb $dnd" "$([[ $dnd == on ]] && echo true || echo false)" ipc smoke readInstance panel vgs.notifications silenced
    notification_header_shot "notifications-$1-header${sound:+-sound-$sound}-dnd-$dnd"
  done
  [[ -z $sound ]] || expect "Sound turns on after the header shots" on notes sound on
  expect "Do Not Disturb turns off after the header shots" off notes silence off
  expect "the History opens for its header" ok notes history
  expect_poll "the panel is the History" '"history"' ipc smoke readInstance panel vgs.notifications mode
  notification_header_shot "notifications-$1-header-history"
  expect "the inbox opens again after the History's header" ok notes panel
  expect_poll "the panel is the inbox again" '"inbox"' ipc smoke readInstance panel vgs.notifications mode
}

scene_notifications() { # MODE
  local ids=() at refusal_id refusal_key refusal_box desktop
  local refusal_title="Lunch plans" refusal_body="Would noon at the usual spot work for you?"
  local refusal_hints='{"urgency": <byte 2>, "resident": <true>}'
  notes_on "Notifications shots"
  ids+=("$(notify smoke-build "Build finished" "vgs main is green in 2 min" '[]' '{}')")
  ids+=("$(notify smoke-power "Battery low" "12% left" '[]' '{"urgency": <byte 2>}')")
  ids+=("$(notify smoke-chat "New message" "Lunch at noon?" '["default", "Open", "reply", "Reply"]' '{}')")
  expect_poll "three toasts are on screen" 3 on_screen
  if [[ -n $hyprglass ]]; then
    shots_baseline_safety expect_poll "the notification toasts map their material layer" 1 layer_count "$(material_ns vgs:layer)"
  fi
  take "notifications-$1-toasts"
  at="$(card_centre "New message")" || at=""
  if [[ -n $at ]]; then
    # shellcheck disable=SC2086
    hover $at || fail "the hover over the actionable toast failed"
    expect_poll "the actionable toast reports the pointer" True card_hovered "New message"
    take_posed "notifications-$1-hover"
  else
    fail "the actionable toast has no card"
  fi
  park_pointer
  expect "the inbox opens" ok notes inbox
  expect_poll "the panel is the inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "notifications-$1-inbox"
  # A click on the newest notification runs its default action; the inbox
  # shows what is left.
  expect "a click on the newest notification is allowed" ok notes invoke-latest
  expect_poll "the clicked toast leaves the screen" 2 on_screen
  take "notifications-$1-inbox-clicked"
  notification_header_shots "$1"
  expect "the inbox closes" ok notes close
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen
  # Slack-shaped notifications, as Slack's web client titles them, from the
  # synthetic Slack under the sandbox's configuration: a direct message, a
  # group message past three people and a channel mention with the
  # workspace's custom emoji, each with the workspace's icon in place of its
  # bracketed name. An older revision draws the shortcode as text.
  [[ -n $rev ]] || expect_poll "acme's custom emoji are made" 1 acme_emoji
  ids=()
  ids+=("$(notify Slack "[acme] in eng-core" "Grace Hopper: @ada the build is green :smoke-party: ship it :smoke-party:" '["default", "View"]' '{"desktop-entry": <"slack">}')")
  ids+=("$(notify Slack "[acme] in ada, grace, alan, edsger, barbara" "alan: lunch at noon?" '["default", "View"]' '{"desktop-entry": <"slack">}')")
  ids+=("$(notify Slack "[acme] from Ada Lovelace" "Did you see the notes?" '["default", "View"]' '{"desktop-entry": <"slack">}')")
  expect_poll "three Slack toasts are on screen" 3 on_screen
  # An older revision's card has no workspace icon to read back.
  [[ -n $rev ]] || expect_poll "each Slack toast draws the workspace icon" '[true, true, true]' slack_badges
  take "notifications-$1-slack"
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen
  # Heights: a one-line card, a two-line card and one past its most lines,
  # which stops at the look's maximum height.
  ids=()
  ids+=("$(notify smoke-heights "Screenshot saved" "" '[]' '{}')")
  ids+=("$(notify smoke-heights "Download complete" "report.pdf is in Downloads" '[]' '{}')")
  ids+=("$(notify smoke-heights "Release notes" "$(printf 'A body long enough to run past every line the card may show. %.0s' $(seq 1 12))" '[]' '{}')")
  expect_poll "three height toasts are on screen" 3 on_screen
  take "notifications-$1-heights"
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen
  # Icons: a card whose icon the theme lacks, sent as notify-send --icon
  # sends it, and five VGS plugin notices with no icon of their own, with
  # the hints the core's shell.notify.send adds: no tone, info, danger,
  # success and warning, so the bell and each tone's icon show; then the
  # same cards in the inbox, over the black desktop and over a white one,
  # the lightest wallpaper the glass cards sit on.
  ids=()
  ids+=("$(notify smoke-power "Battery caution" "15% left, plug in soon" '[]' '{"image-path": <"vgs-smoke-themeless">}')")
  ids+=("$(notify Updates "Updates are ready" "" '[]' '{"x-vgs-plugin": <"vgs.updates">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Updates "Restart to finish updating" "" '[]' '{"x-vgs-plugin": <"vgs.updates">, "x-vgs-tone": <"info">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Power "Battery critical" "Suspending in 2 minutes" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-tone": <"danger">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Power "Charging resumed" "" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-tone": <"success">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Power "Battery saver is on" "Background sync pauses until you plug in" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-tone": <"warning">, "x-vgs-click": <"none">}')")
  expect_poll "six icon toasts are on screen" 6 on_screen
  take "notifications-$1-icons"
  expect "the inbox opens on the icon cards" ok notes inbox
  expect_poll "the panel is the inbox for the icon cards" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "notifications-$1-icons-inbox"
  solid_png "$home/white.png" 640 360 255 255 255 || fail "the white desktop image was not written"
  bg_state_names "$home/white.png" || fail "the white desktop's state file was not written"
  expect_poll "the white desktop image is ready" "$home/white.png ready" background_image_on "$main_name"
  # On the narrow output (100,100) is a card's shadow, not the desktop.
  expect_poll "the desktop draws white" ffffff pixel 2 "$((mon_h - 2))"
  take "notifications-$1-icons-inbox-white"
  desktop="$(ground_image)" || return 1
  bg_state_names "$desktop" || fail "the scene desktop's state file was not restored"
  expect_poll "the scene desktop image is ready again" "$desktop ready" background_image_on "$main_name"
  expect "the inbox closes after the icon cards" ok notes close
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen

  # Withdraw Edit after the card offers it. The stale choice exercises
  # the same refusal in both revisions of the screenshot pair.
  refusal_id="$(notify smoke-chat "$refusal_title" "$refusal_body" '["edit", "Edit"]' "$refusal_hints")" ||
    { fail "the refusal notification could not be sent"; return; }
  shots_baseline_safety expect_poll "the refusal fixture initially offers Edit" '["Edit", "Dismiss"]' notification_refusal_actions "$refusal_title"
  refusal_key="$(ipc smoke modelRows vgs.notifications rows key,summary | py_reply 'import json,sys
print(next((k for k, s in json.load(sys.stdin) if s == sys.argv[1]), "absent"))' "$refusal_title")"
  "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify smoke-chat "$refusal_id" "" "$refusal_title" "$refusal_body" '[]' "$refusal_hints" 30000 >/dev/null ||
    { fail "withdrawing Edit failed"; return; }
  shots_baseline_safety expect_poll "the app has withdrawn Edit" '["Dismiss"]' notification_refusal_actions "$refusal_title"
  shots_baseline_safety expect "a stale Edit press keeps the toast on screen" held notes choose "{\"key\":\"$refusal_key\",\"choice\":\"action:edit\"}"
  shots_baseline_safety expect_poll "the notification draws the action refusal" True notification_refusal_shown
  # Capture the lit tray in one frame. Its dismissal clock keeps running
  # while the capture waits for matching frames.
  SHOT_SETTLE_S=0 take_posed "notifications-$1-action-refused"
  refusal_box="$(nl_stack_box "$refusal_title")" || refusal_box=unreadable
  shots_baseline_safety expect "the action refusal is still drawn after capture" True notification_refusal_shown
  record_item "notifications-$1-action-refused" "$refusal_box"
  expect "the refusal fixture is dismissed" ok notes dismiss-latest
  expect_poll "the refusal fixture leaves" 0 on_screen
  expect "the refusal fixture is cleared from history" ok notes clear-history
}
