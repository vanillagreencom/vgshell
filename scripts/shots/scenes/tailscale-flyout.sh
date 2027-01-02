# Sourced by scripts/sandbox-shots.sh.

scene_tailscale-flyout_init() {
  # The Tailscale flyout's Exit node row is a NavigationRow, or a ListItem in an older tree.
  exit_row=ListItem
  tree_has shell/plugins/vgs.tailscale/TailscaleBody.qml "NavigationRow {" && exit_row=NavigationRow
  return 0
}

scene_tailscale-flyout_ships() { ships_plugin vgs.tailscale && [[ -f $tree/shell/plugins/vgs.tailscale/ExitNodes.qml ]]; }

# tailscale_flyout_status STATE [EXIT]: the design's tailnet with
# BackendState STATE, and with no exit node in use when EXIT is `none`, as
# the stand-in's status answer, read by a refresh.
tailscale_flyout_status() { # STATE [EXIT]
  local doc
  doc="$(python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
d["BackendState"] = sys.argv[2]
if sys.argv[3] == "none":
    for peer in d["Peer"].values(): peer["ExitNode"] = False
print(json.dumps(d))' "$(tailscale_fixture sheet.json)" "$1" "${2:-}")" || return 1
  device_reply tailscale 0 "$doc" status --json
  ipc vgs.tailscale invoke refresh ""
}

tailscale_flyout_suggestion() { tailscale_flyout_published suggestion | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(None if v is None else v["name"]))'; }

tailscale_flyout_accounts() { tailscale_flyout_published accounts | py_reply 'import json,sys; print(json.dumps([a["id"] for a in json.load(sys.stdin)]))'; }

tailscale_flyout_warning() { ipc smoke readInstance "$(bar_key)" vgs.tailscale view | py_reply 'import json,sys; print(str(json.load(sys.stdin)["warning"]).lower())'; }

tailscale_flyout_bar() { ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem "$1"; }

# `true` once the chooser's search matches more than it draws.
tailscale_flyout_search_counted() { ipc smoke readDescendant panel vgs.tailscale ExitNodes searchMatches | py_reply 'import json,sys; print(str(len(json.load(sys.stdin)) > 20).lower())'; }

# The flyout's body scrolled to its end: `moved`, else the probe's reply.
tailscale_flyout_scroll_end() { ipc smoke scrollTo panel vgs.tailscale 100000 | py_reply 'import json,sys; t=sys.stdin.read(); v=json.loads(t) if t.startswith("[") else None; print("moved" if v and v[0] > 0 else t.strip())'; }

tailscale_flyout_view() { ipc smoke readInstance panel vgs.tailscale view; }

tailscale_flyout_named() { ipc smoke readMatchingDescendant panel vgs.tailscale "$1" objectName "$2" "$3"; }

# From Network devices, go back through the inbound disclosure and its
# Install action when the sockets tool is missing. The copy icon itself
# takes no focus: Return on this device's row copies its address.
tailscale_flyout_back_to_self() {
  local install
  expect_poll "the incoming connections row is shown" true tailscale_flyout_named Disclosure tailscale-inbound visible
  install="$(ipc smoke scopedWindowGeometry panel vgs.tailscale Disclosure "Connected to this device" RowAction Install)" ||
    { fail "the incoming connections action is unreadable"; return 1; }
  if [[ $install == \[* ]]; then
    type_keys -M shift -k Tab -m shift || { fail "Shift+Tab to Install failed"; return 1; }
    expect_poll "the keys reach the incoming connections action" '["RowAction","Install"]' tailscale_flyout_focus
  elif [[ $install != absent ]]; then
    fail "the incoming connections action is unreadable: $install"
    return 1
  fi
  type_keys -M shift -k Tab -m shift || { fail "Shift+Tab to incoming connections failed"; return 1; }
  expect_poll "the keys reach who is connected" "[\"$disclosure_row\",\"Connected to this device\"]" tailscale_flyout_focus
  type_keys -M shift -k Tab -m shift || { fail "Shift+Tab to this device failed"; return 1; }
  expect_poll "the keys reach this device" '["DeviceRow","desk"]' tailscale_flyout_focus
}

# The live reading a shot's tailscale-states.tsv line records.
tailscale_flyout_reading() {
  local values view focus icon spinning
  values="$(ipc smoke statusValues vgs.tailscale)" || return 1
  view="$(tailscale_flyout_view)" || view=unread
  focus="$(tailscale_flyout_focus)" || focus=unread
  icon="$(tailscale_flyout_bar iconName)" || icon=unread
  spinning="$(tailscale_flyout_bar spinning)" || spinning=unread
  python3 -c 'import json,sys
v = json.loads(sys.argv[1]).get("tailscale") or {}
print("state=%s text=%s exit=%s suggestion=%s accounts=%d view=%s focus=%s icon=%s spinning=%s" % (
    v.get("state"), json.dumps(v.get("text")), json.dumps((v.get("exit") or {}).get("name")),
    json.dumps((v.get("suggestion") or {}).get("name")), len(v.get("accounts") or []), sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]))' \
    "$values" "$view" "$focus" "$icon" "$spinning"
}

# tailscale_flyout_take NAME [posed]: shot NAME, at rest or posed (a focus
# ring or a tooltip shows), with its reading recorded first.
tailscale_flyout_take() { # NAME [posed]
  local reading
  reading="$(tailscale_flyout_reading)" || reading=unreadable
  printf '%s\t%s\t%s\n' tailscale-flyout "$1.png" "$reading" >>"$SHOT_DIR/tailscale-states.tsv" || { fail "shot $1 not taken: its tailscale-states.tsv line was not written"; return; }
  if [[ ${2:-} == posed ]]; then take_posed "$1"; else take "$1"; fi
}

# Only the sandbox's copy of the read helper sees these replies. The
# archived tree has no helper and takes its original pictures.
tailscale_second_fixture() {
  local helper="$repo/shell/plugins/vgs.tailscale/bin/second-network"
  [[ -f $helper ]] || return 0
  [[ $repo == "$sandbox/repo" && ! -L $repo && ! -L $helper ]] || return 1
  printf '%s\n' '{"state":"off"}' >"$1/second.json"
  {
    printf '#!/usr/bin/env bash\nreply=%q\n' "$1/second.json"
    printf '%s\n' '[[ $# == 1 && $1 == read ]] || exit 1' 'exec cat -- "$reply"'
  } >"$1/second-helper"
  chmod 755 "$1/second-helper"
  mv -T -- "$helper" "$1/original-helper"
  mv -T -- "$1/second-helper" "$helper"
}

tailscale_second_restore() {
  [[ -f $1/original-helper ]] || return 0
  mv -T -- "$1/original-helper" "$repo/shell/plugins/vgs.tailscale/bin/second-network"
}

tailscale_second_reading() {
  ipc smoke statusValues vgs.tailscale | py_reply 'import json,sys
v = json.load(sys.stdin).get("second") or {}
print(v.get("state"), *[row["text"] + ":" + str(row["connects"]) for row in v.get("rows", [])])'
}

# The section must fit the viewport that actually holds its heading.
# System Settings also has a sidebar viewport.
tailscale_second_visible() { # HOST OWNER
  local box view fade
  box="$(ipc smoke namedWindowGeometry "$1" vgs.tailscale Section tailscale-second-network)" || return 1
  view="$(ipc smoke viewHolding "$1" "$2" "Second network")" || return 1
  fade="$(ipc smoke themeValue scrollArea.fadeHeight)" || return 1
  python3 -c 'import json,sys
box, view, fade = map(json.loads, sys.argv[1:])
x,y,w,h = box
vx,vy,vw,vh = view["box"]
top = vy + (fade if view["contentY"] > 0 else 0)
bottom = vy + vh - (fade if view["contentY"] + vh < view["contentHeight"] else 0)
whole = w > 0 and h > 0 and vx <= x and x+w <= vx+vw+.5 and top <= y and y+h <= bottom+.5
print("shown" if whole else "clipped: %s in %s" % (box, view))' "$box" "$view" "$fade"
}

tailscale_second_scroll() { # HOST OWNER
  local view box fade y
  if [[ $1 == panel ]]; then
    local motion
    motion="$(ipc smoke summonWindowState panel vgs.tailscale | py_reply 'import json,sys; print(json.load(sys.stdin).get("motionProgress"))')" || return 1
    [[ $motion == 1 ]] || { echo opening; return; }
    ipc smoke scrollTo panel vgs.tailscale 100000 >/dev/null || return 1
    tailscale_second_visible "$1" "$2"
    return
  fi
  ipc smoke revealText window vgs.system SectionHeader "Second network" >/dev/null || return 1
  view="$(ipc smoke viewHolding "$1" "$2" "Second network")" || return 1
  box="$(ipc smoke namedWindowGeometry "$1" vgs.tailscale Section tailscale-second-network)" || return 1
  fade="$(ipc smoke themeValue scrollArea.fadeHeight)" || return 1
  y="$(python3 -c 'import json,sys
view,box,fade = map(json.loads,sys.argv[1:])
print(max(0, view["contentY"] + box[1] - view["box"][1] - fade - 2))' "$view" "$box" "$fade")" || return 1
  ipc smoke setViewY window vgs.system "Second network" "$y" >/dev/null || return 1
  tailscale_second_visible "$1" "$2"
}

tailscale_second_shots() { # HOST MODE DIR
  local host="$1" mode="$2" dir="$3" id=vgs.tailscale state reply want views
  [[ -f $dir/original-helper ]] || return 0
  if [[ $host == window ]]; then
    id=vgs.system
    views="$(ipc smoke scrollAreas window vgs.system)" || { fail "the System Settings scroll areas are unreadable"; return; }
    printf 'System Settings scroll areas: %s\n' "$views"
  fi
  park_pointer
  for state in off waiting running unconfirmed; do
    reply="{\"state\":\"$state\"}"
    want="$state"
    if [[ $state == running ]]; then
      reply='{"state":"running","network":"studio.example","vpn":"off","peers":[
        {"ID":"nStudio1","DNSName":"build.studio.example.","OS":"linux","Online":true},
        {"ID":"nStudio2","DNSName":"phone.studio.example.","OS":"android","Online":true}]}'
      want="running build:True phone:False"
    fi
    printf '%s\n' "$reply" >"$dir/second.next"
    mv -T -- "$dir/second.next" "$dir/second.json"
    expect_poll "the second network reads $state" "$want" tailscale_second_reading
    # The first read can precede the flyout's completed entrance. Reveal
    # the heading in its own scroll area, then fit the section below it.
    expect_poll "the second network heading is laid out for $state" true \
      ipc smoke readMatchingDescendant "$host" vgs.tailscale Section objectName tailscale-second-network visible
    expect_poll "the entire second network section is visible for $state" shown tailscale_second_scroll "$host" "$id"
    if [[ $host == panel ]]; then
      tailscale_flyout_take "tailscale-flyout-$mode-second-$state"
    else
      tailscale_section_take "$mode" "second-$state" "System Settings › Tailscale · Second network · $state"
    fi
    expect "the second network still fits after the $state capture" shown tailscale_second_visible "$host" "$id"
  done
}

# The shots of scene_tailscale-flyout, over its stand-in and its DIR of
# markers. A failed step stops them as one stops tailscale_shot_views.
tailscale_flyout_shots() { # MODE DIR
  local mode="$1" dir="$2"
  # The bar icon, v2-bar-icons' Tailscale strip.
  tailscale_flyout_bar_shot "$mode" exit-node '"earth"' false || return 0
  expect "Tailscale reads the tailnet with no exit node" ok tailscale_flyout_status Running none
  expect_poll "Tailscale publishes Connected" '["running", "Connected"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" connected '"route"' false || return 0
  expect "Tailscale reads the tailnet starting" ok tailscale_flyout_status Starting
  expect_poll "Tailscale publishes Starting" '["starting", "Starting"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" starting '"route-off"' true || return 0
  expect "Tailscale reads the tailnet off" ok tailscale_flyout_status Stopped
  expect_poll "Tailscale publishes Off" '["stopped", "Off"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" off '"route-off"' false || return 0
  device_reply tailscale 0 "$(<"$(tailscale_fixture logged-out.json)")" status --json
  expect "Tailscale reads the tailnet signed out" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes Signed out" '["signed-out", "Signed out"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" signed-out '"route-off"' false || return 0
  : >"$dir/service-off"
  device_reply systemctl 3 "" is-active --quiet tailscaled.service
  tree_rescan "the Tailscale flyout shots probe the stopped service"
  expect "Tailscale reads the service off" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes the service off" '["service-off", "The Tailscale service is off."]' tailscale_flyout_published
  expect_poll "the service-off icon draws the warning tone" true tailscale_flyout_warning
  tailscale_flyout_bar_shot "$mode" service-off '"route-off"' false || return 0

  # Service off, with Enable on the locked switch (tailscale-flyout-c).
  expect_poll "a stopped service offers Enable for its flyout" enable tailscale_flyout_setup
  tailscale_flyout_open "the service-off shot" || return 0
  expect_poll "the service-off flyout offers Enable" true tailscale_flyout_named RowAction tailscale-setup visible
  tailscale_flyout_take "tailscale-flyout-$mode-service-off"
  rm -f -- "${dir:?}/service-off"
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  tree_rescan "the Tailscale flyout shots find the service running again"

  # Main, Account open with the keys on Sign out, the sign-out
  # confirmation (v2-tailscale-flyout), then account and devices open with
  # Copied (tailscale-flyout-a).
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet.json)")" status --json
  expect "Tailscale reads the design's tailnet again" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes the exit node in use again" '["running", "Connected through Stockholm, Sweden"]' tailscale_flyout_published
  expect_poll "Tailscale publishes the suggestion again" '"Stockholm, Sweden"' tailscale_flyout_suggestion
  tailscale_flyout_open "the main shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-main"
  expect_poll "the account card is visible" true tailscale_flyout_named Card tailscale-accounts-card visible
  tailscale_flyout_tab_to '["IconButton","Sign out"]' || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-account-sign-out-focus" posed
  type_keys -k Return || fail "Return on Sign out failed"
  expect_poll "Sign out's confirmation opens on Cancel" '["Button","Cancel"]' tailscale_flyout_focus
  tailscale_flyout_take "tailscale-flyout-$mode-sign-out-confirm" posed
  type_keys -k Return || fail "Return on Cancel failed"
  expect_poll "Cancel returns the keys to Sign out" '["IconButton","Sign out"]' tailscale_flyout_focus
  tailscale_flyout_tab_to "[\"$disclosure_row\",\"Network devices\"]" || return 0
  type_keys -k space || fail "Space on the network devices row failed"
  expect_poll "the network devices row opens" true tailscale_flyout_named Disclosure tailscale-network-devices expanded
  tailscale_flyout_back_to_self || return 0
  type_keys -k Return || fail "Return on this device failed"
  expect_poll "Copy reads Copied" true ipc smoke readDescendant panel vgs.tailscale CopyText confirming
  expect_poll "this device's copy reads Copied" '"Copied"' tailscale_flyout_named IconButton tailscale-self-copy label
  tailscale_flyout_take "tailscale-flyout-$mode-account-devices-copied" posed

  # The device rows (VGS-2109): this device's copy icon, Connect in
  # terminal before copy on the devices that run an ssh server, copy alone
  # on a phone; each icon's tooltip, and Copied after a click.
  tailscale_flyout_open "the device row shots" || return 0
  tailscale_flyout_tab_to "[\"$disclosure_row\",\"Network devices\"]" || return 0
  type_keys -k space || fail "Space on the network devices row failed"
  expect_poll "the network devices row opens for the row shots" true tailscale_flyout_named Disclosure tailscale-network-devices expanded
  expect_poll "attic-nas draws Connect in terminal" true tailscale_flyout_named IconButton nSHEET0003CNTRL/connect visible
  expect_poll "pixel draws copy" true tailscale_flyout_named IconButton nSHEET0004CNTRL/copy visible
  expect "pixel draws no Connect in terminal" absent tailscale_flyout_named IconButton nSHEET0004CNTRL/connect visible
  tailscale_flyout_take "tailscale-flyout-$mode-device-rows"
  # A network row's menu, from Shift+F10: it holds the row's icons and
  # hangs from them, since the row draws no overflow button.
  type_keys -k Tab || fail "Tab to the network devices' list failed"
  expect_poll "the keys reach attic-nas for its menu" '["DeviceRow","attic-nas"]' tailscale_flyout_focus
  type_keys -M shift -k F10 -m shift || fail "Shift+F10 on attic-nas failed"
  expect_poll "attic-nas's menu opens" true tailscale_flyout_menu_shown
  tailscale_flyout_take "tailscale-flyout-$mode-device-menu" posed
  type_keys -k Escape || fail "Escape from attic-nas's menu failed"
  expect_poll "the menu closes" false tailscale_flyout_menu_shown
  type_keys -M shift -k Tab -m shift || fail "Shift+Tab to the network devices row failed"
  expect_poll "the keys return to the network devices row" "[\"$disclosure_row\",\"Network devices\"]" tailscale_flyout_focus
  expect "the device rows scroll to their end" moved tailscale_flyout_scroll_end
  tailscale_flyout_take "tailscale-flyout-$mode-device-rows-end"
  ipc smoke scrollTo panel vgs.tailscale 0 >/dev/null || fail "the flyout did not scroll back to its top"
  tailscale_flyout_icon_tip "Copy" "this device's copy" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-copy-tooltip" posed
  tailscale_flyout_icon_tip "Connect in terminal" "attic-nas's Connect in terminal" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-connect-tooltip" posed
  # Copied under the pointer: the copy runs from the row's Return, since a
  # press on the icon closes its tooltip until the pointer leaves.
  tailscale_flyout_back_to_self || return 0
  tailscale_flyout_icon_tip "Copy" "this device's copy before Copied" || return 0
  type_keys -k Return || fail "Return on this device failed"
  expect_poll "this device's copy reads Copied" '"Copied"' tailscale_flyout_named IconButton tailscale-self-copy label
  expect_poll "the copy icon's tooltip reads Copied" '"Copied"' tailscale_flyout_tip
  tailscale_flyout_take "tailscale-flyout-$mode-copied-tooltip" posed
  park_pointer

  # The Exit nodes view, Sweden's view, a search and no match
  # (tailscale-flyout-a and -b).
  tailscale_flyout_open "the Exit nodes shots" || return 0
  tailscale_flyout_tab_to "[\"$exit_row\",\"Exit node\"]" || return 0
  type_keys -k Return || fail "Return on the exit node row failed"
  expect_poll "the Exit nodes view opens on its search field" '["TextField",""]' tailscale_flyout_focus
  expect_poll "the Exit nodes view lists Recommended first" '"recommended"' ipc smoke readMatchingDescendant panel vgs.tailscale DeviceList objectName tailscale-exit-top currentKey
  tailscale_flyout_take "tailscale-flyout-$mode-exit-nodes" posed
  type_keys -k Down || fail "Down from the search field failed"
  tailscale_flyout_tab_to '["DeviceRow","Germany"]' || return 0
  type_keys -k Down || fail "Down on the countries failed"
  expect_poll "the countries reach Sweden" '["DeviceRow","Sweden"]' tailscale_flyout_focus
  expect "the countries' selection is Sweden" '"SE"' tailscale_flyout_named DeviceList tailscale-exit-countries currentKey
  type_keys -k Return || fail "Return on Sweden failed"
  expect_poll "Sweden's view opens" '"country"' tailscale_flyout_view
  tailscale_flyout_take "tailscale-flyout-$mode-country" posed
  type_keys -k Escape || fail "Escape from Sweden's view failed"
  expect_poll "Escape returns to the Exit nodes view" '"exit-nodes"' tailscale_flyout_view
  type_keys -k Escape || fail "Escape from the Exit nodes view failed"
  expect_poll "Escape returns to the main view" '"main"' tailscale_flyout_view
  expect_poll "the exit node row holds the keys" "[\"$exit_row\",\"Exit node\"]" tailscale_flyout_focus
  type_keys -k Return || fail "Return on the exit node row failed"
  expect_poll "the search field takes the keys" '["TextField",""]' tailscale_flyout_focus
  type_keys zur || fail "typing the search failed"
  expect_poll "the search reads zur" '"zur"' ipc smoke readDescendant panel vgs.tailscale ExitNodes query
  tailscale_flyout_take "tailscale-flyout-$mode-search" posed
  type_keys -k BackSpace -k BackSpace -k BackSpace xyz || fail "retyping the search failed"
  expect_poll "the search matches nothing" true tailscale_flyout_named EmptyState tailscale-exit-no-match visible
  tailscale_flyout_take "tailscale-flyout-$mode-no-match" posed
  # A search past the ceiling over Mullvad's further cities, scrolled to
  # its count.
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet-cities.json)")" status --json
  expect "Tailscale reads Mullvad's further cities" ok ipc vgs.tailscale invoke refresh ""
  type_keys -k BackSpace -k BackSpace -k BackSpace united || fail "typing the long search failed"
  expect_poll "the long search draws its ceiling of rows" 20 tailscale_flyout_named DeviceList tailscale-exit-search count
  expect_poll "the long search counts its matches" true tailscale_flyout_search_counted
  expect "the long search scrolls to its count" moved tailscale_flyout_scroll_end
  tailscale_flyout_take "tailscale-flyout-$mode-search-more" posed

  # The other states (tailscale-flyout-c and -d).
  expect "Tailscale reads the tailnet off for its flyout" ok tailscale_flyout_status Stopped
  expect_poll "Tailscale publishes Off for its flyout" '["stopped", "Off"]' tailscale_flyout_published
  tailscale_flyout_open "the off shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-off"
  expect "Tailscale reads the tailnet starting for its flyout" ok tailscale_flyout_status Starting
  expect_poll "Tailscale publishes Starting for its flyout" '["starting", "Starting"]' tailscale_flyout_published
  tailscale_flyout_open "the starting shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-starting"
  device_reply tailscale 0 "$(<"$(tailscale_fixture logged-out.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts-signed-out.json)")" switch --list --json
  expect "Tailscale reads the tailnet signed out for its flyout" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes Signed out for its flyout" '["signed-out", "Signed out"]' tailscale_flyout_published
  expect_poll "Tailscale publishes the other account alone" '["c3d4"]' tailscale_flyout_accounts
  tailscale_flyout_open "the signed-out shot" || return 0
  expect_poll "the signed-out flyout retains its account list" true tailscale_flyout_named DeviceList tailscale-accounts visible
  tailscale_flyout_take "tailscale-flyout-$mode-signed-out"
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts.json)")" switch --list --json
  expect "Tailscale reads the tailnet waiting for approval" ok tailscale_flyout_status NeedsMachineAuth
  expect_poll "Tailscale publishes Waiting for approval" '["needs-approval", "Waiting for approval"]' tailscale_flyout_published
  tailscale_flyout_open "the approval shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-approval"
  device_reply tailscale 1 "" status --json
  expect "Tailscale reads a daemon that does not answer" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale reports that its status is unavailable" '["unavailable", "Tailscale status is unavailable. Open Tailscale to check again."]' tailscale_flyout_published
  tailscale_flyout_open "the not answering shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-not-answering"
  device_reply tailscale 0 "" get operator
  expect "Tailscale reads the design's tailnet for the access shot" ok tailscale_flyout_status Running
  tree_rescan "the Tailscale flyout shots probe the unset operator"
  expect_poll "an unset operator offers Allow for the access shot" allow tailscale_flyout_setup
  tailscale_flyout_open "the access-needed shot" || return 0
  expect_poll "the access-needed flyout offers its step" true tailscale_flyout_named RowAction tailscale-setup visible
  tailscale_flyout_take "tailscale-flyout-$mode-access-needed"

}

# Whether a menu of the flyout is open.
tailscale_flyout_menu_shown() { ipc smoke menus panel vgs.tailscale | py_reply 'import json,sys; print(str(any(m["opened"] for m in json.load(sys.stdin))).lower())'; }

# The open tooltip's text in the flyout, as JSON, else `closed`.
tailscale_flyout_tip() { ipc smoke itemValues panel vgs.tailscale Tooltip text,opened | py_reply 'import json,sys; print(next((json.dumps(v["text"]) for v in json.load(sys.stdin) if v["opened"]), "closed"))'; }

# tailscale_flyout_icon_tip LABEL WHAT: the pointer on the first shown
# IconButton labelled LABEL, held until its tooltip opens with LABEL. An
# icon button draws no text, so it is found by its label.
tailscale_flyout_icon_tip() { # LABEL WHAT
  local at x y
  park_pointer
  expect_poll "the tooltips close before $2" closed tailscale_flyout_tip
  at="$(centre_of "$(ipc smoke labelledGeometry panel vgs.tailscale IconButton "$1")")" && [[ $at != none ]] || { fail "$2 is not drawn"; return 1; }
  read -r x y <<<"$at"
  hover "$((x + 1))" "$y" && hover "$x" "$y" || { fail "the pointer did not reach $2"; return 1; }
  expect_poll "the pointer on $2 opens its tooltip" "\"$1\"" tailscale_flyout_tip
}

tailscale_flyout_open() { # LABEL
  ipc shell hide panel vgs.tailscale >/dev/null || true
  expect_poll "the Tailscale flyout is closed before $1" hidden tailscale_shot_panel
  click_centre "$(bar_key)" vgs.tailscale || { fail "the click on the Tailscale widget failed for $1"; return 1; }
  expect_poll "the Tailscale flyout opens for $1" shown tailscale_shot_panel
  park_pointer
}

# tailscale_flyout_bar_shot MODE NAME ICON SPINNING: the bar icon's
# tooltip under the pointer.
tailscale_flyout_bar_shot() { # MODE NAME ICON SPINNING
  expect_poll "the Tailscale icon reads $2" "$3" tailscale_flyout_bar iconName
  expect_poll "the Tailscale icon's spinner reads $2" "$4" tailscale_flyout_bar spinning
  hover_widget "the pointer rests on the Tailscale icon, $2" vgs.tailscale || return
  expect_poll "the Tailscale tooltip opens, $2" true tooltip_opened vgs.tailscale
  tailscale_flyout_take "tailscale-flyout-$1-bar-$2" posed
  park_pointer
  expect_poll "the Tailscale tooltip closes, $2" false tooltip_opened vgs.tailscale
}

scene_tailscale-flyout() { # MODE
  local mode="$1" dir="$sandbox/tailscale-flyout-shot" link="$devices_system_root/usr/bin/tailscale"
  devices_ready tailscale-flyout-shot || return 0
  device_reply tailscale 0 '1.104.1' --version
  mkdir -p -- "$dir"
  rm -f -- "${dir:?}/service-off"
  {
    printf '#!/usr/bin/env bash\nsaved=%q text=%q marker=%q\n' "$(sentinel_saved "$shim/tailscale")" "$(tailscale_fixture service-off.txt)" "$dir/service-off"
    cat <<'EOF'
if [[ "$*" == "status --json" && -e $marker ]]; then
  "$saved" "$@" >/dev/null 2>&1 || true
  cat -- "$text" >&2
  exit 1
fi
exec "$saved" "$@"
EOF
  } | sentinel_stand_over "$shim/tailscale"
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts.json)")" switch --list --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture suggest.txt)")" exit-node suggest
  device_reply tailscale 0 "$(id -un)" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  device_reply systemctl 0 loaded show --property=LoadState --value tailscaled.service
  device_reply systemctl 0 $'LoadState=not-found\nActiveState=inactive' --user show \
    --property=LoadState,ActiveState,InvocationID,ControlGroup,ExecStart,PartOf,Transient,Triggers vgs-tailscale-second.service
  if [[ $repo == "$sandbox/repo" && -f $repo/shell/plugins/vgs.tailscale/bin/second-network ]]; then
    tailscale_second_fixture "$dir" || { fail "the second network fixture could not be installed"; return; }
  fi
  shots_baseline_safety expect "the core's system steps resolve in the fakes' tree for the Tailscale flyout shots" prefixed devices_system_tree
  ln -sfn -- "$shim/tailscale" "$link"
  expect "Tailscale enables for its flyout shots" ok ipc shell setPluginEnabled vgs.tailscale true
  expect_poll "Tailscale's service is built for its flyout shots" True record_exists vgs.tailscale
  tree_rescan "the Tailscale flyout shots read the design's tailnet"
  expect_poll "Tailscale publishes the design's tailnet" '["running", "Connected through Stockholm, Sweden"]' tailscale_flyout_published
  expect_poll "Tailscale publishes the suggested exit node" '"Stockholm, Sweden"' tailscale_flyout_suggestion
  park_pointer

  tailscale_flyout_shots "$mode" "$dir"
  if [[ -f $dir/original-helper ]]; then
    tailscale_flyout_open "the second network shots" && tailscale_second_shots panel "$mode" "$dir"
  fi
  expect "the Tailscale flyout hides after its shots" ok ipc shell hide panel vgs.tailscale
  expect "Tailscale disables after its flyout shots" ok ipc shell setPluginEnabled vgs.tailscale false
  rm -f -- "${link:?}" "${dir:?}/service-off"
  sentinel_restore "$shim/tailscale"
  device_reply_clear tailscale
  if [[ -f $dir/original-helper ]]; then tailscale_second_restore "$dir"; fi
  device_reply_clear systemctl
  tree_rescan "a scan finds no Tailscale after its flyout shots"
}
