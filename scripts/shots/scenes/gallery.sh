# Sourced by scripts/sandbox-shots.sh.

scene_gallery_ships() { ships_plugin vgs.gallery; }

scene_gallery_order() { echo 1; }
scene_gallery_revision_order() { echo 1; }

scene_gallery_init() {
  # The gallery's Folder field, a PathField, with its picker open and the
  # keyboard on its first folder. The picker opens on the home StandardPaths
  # names; where that reads as a file URL the folder model does not find, it
  # lists the shell's working directory, the tree root, so its rows are read
  # by the tree's own shell folder, or else by a folder planted in the
  # sandbox home, which holds hidden ones only. Rows are found by their
  # names' Text, whatever row type the tree draws them with.
  gallery_picker_folder=Projects
  return 0
}

gallery_error_focus() { # MODE
  local box y x
  ipc smoke scrollTo "$gallery_kind" vgs.gallery 0 >/dev/null || { fail "the gallery did not scroll to its top"; return; }
  box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery TextField taken)"
  [[ $box == \[* ]] || { fail "the gallery's field in error has no box: $box"; return; }
  y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 200))' "$box")"
  ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y" >/dev/null || { fail "the gallery did not scroll to its field in error"; return; }
  read -r x y < <(window_point "$gallery_surface" "$gallery_kind" vgs.gallery TextField taken) || { fail "the gallery's field in error has no box on the output"; return; }
  if hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the field in error holds the keyboard" true ipc smoke activeFocusIn "$gallery_kind" vgs.gallery
    take_posed "gallery-$1-error-focus"
  else
    fail "the click on the gallery's field in error failed"
  fi
  park_pointer
}

# The gallery's menu opened from its button, the pointer on its first
# entry, 20 px under the button, which highlights it.
gallery_menu_current() { ipc smoke menus "$gallery_kind" vgs.gallery | py_reply 'import json,sys; m=[x for x in json.load(sys.stdin) if x["opened"]]; print(json.dumps(m[0]["current"]) if len(m) == 1 else "open=%d" % len(m))'; }

gallery_menu_first() { # MODE
  local box y x
  ipc smoke scrollTo "$gallery_kind" vgs.gallery 0 >/dev/null || { fail "the gallery did not scroll to its top"; return; }
  if ! box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery Button "Open a menu")" || [[ $box != \[* ]]; then fail "the gallery's menu button has no box: ${box:-}"; return; fi
  y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 200))' "$box")"
  ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y" >/dev/null || { fail "the gallery did not scroll to its menu button"; return; }
  read -r x y < <(window_point "$gallery_surface" "$gallery_kind" vgs.gallery Button "Open a menu") || { fail "the gallery's menu button has no box on the output"; return; }
  if hover "$((x - 1))" "$y" && click "$x" "$y" && box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery Button "Open a menu")"; then
    read -r x y < <(at_centre "$gallery_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(json.dumps([r[0], r[1] + r[3], 80, 40]))' "$box")")
    # Opening disarms the pointer, which takes the highlight once it moves
    # over the menu: two motions onto the entry.
    hover "$((x - 6))" "$y" && hover "$x" "$y" || fail "the hover on the gallery menu's first entry failed"
    expect_poll "the pointer highlights the gallery menu's first entry" '"Rescan plugins"' gallery_menu_current
    take_posed "gallery-$1-menu"
    type_keys -k Escape || fail "sending Escape to the gallery's menu failed"
  else
    fail "the click on the gallery's menu button failed"
  fi
  park_pointer
}

gallery_picker_shown() {
  local name
  for name in shell "$gallery_picker_folder"; do
    [[ $(ipc smoke popupItemGeometry "$gallery_kind" vgs.gallery "" "" QQuickText "$name") == \[* ]] && { echo shown; return; }
  done
  echo closed
}

gallery_folder_picker() { # MODE
  local box y planted=""
  if [[ ! -e $home/$gallery_picker_folder ]]; then
    mkdir -- "$home/$gallery_picker_folder" && planted="$home/$gallery_picker_folder" || fail "the picker's folder was not planted"
  fi
  ipc smoke scrollTo "$gallery_kind" vgs.gallery 0 >/dev/null || fail "the gallery did not scroll to its top"
  if box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery Button Browse)" && [[ $box == \[* ]]; then
    y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 200))' "$box")"
    ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y" >/dev/null || fail "the gallery did not scroll to its Browse button"
    if click_in "$gallery_surface" "$gallery_kind" vgs.gallery Button Browse; then
      expect_poll "the folder picker lists its folders" shown gallery_picker_shown
      park_pointer
      take_posed "gallery-$1-folder-picker"
      type_keys -k Escape || fail "sending Escape to the folder picker failed"
      expect_poll "the folder picker closes" closed gallery_picker_shown
    else
      fail "the click on the gallery's Browse button failed"
    fi
  else
    fail "the gallery's Browse button has no box: ${box:-}"
  fi
  park_pointer
  [[ -z $planted ]] || rmdir -- "$planted" || fail "the picker's folder was not removed"
}

# The gallery's Lists section, which lies past gallery_pages, one shot per
# page as the pages above take them, then its KeyNav list focus example
# holding the keyboard. Both preview focus, so the pointer is parked and
# the chrome posed.
gallery_lists() { # MODE
  local span top bottom at cy ch h y page=1
  span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery Lists)"
  [[ $span == \[* ]] || { fail "the gallery Lists section could not be read: $span"; return; }
  read -r top bottom _ _ < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$span")
  y=$top
  park_pointer
  while :; do
    at="$(ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y")" || at=""
    [[ $at == \[* ]] || { fail "the gallery did not scroll to its Lists section: ${at:-no reply}"; return; }
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    take_posed "gallery-$1-lists-p$page"
    (( cy + h < bottom && cy + h < ch )) || break
    y=$(( cy + h - 40 )); page=$(( page + 1 ))
  done
  expect "the gallery's KeyNav list takes focus" focused ipc smoke focusExample "$gallery_kind" vgs.gallery "KeyNav list"
  take_posed "gallery-$1-keynav-list"
}

# The focused switch and the Markdown summary each preview a ring outside
# the Focus and Message rows sections. The More.. link follows the Feedback
# section, so its own box must intersect the scroll area's window box.
gallery_preview_shown() { # TYPE TEXT
  local box view
  box="$(ipc smoke shownWindowGeometry "$gallery_kind" vgs.gallery "$1" "$2")" || return 1
  view="$(ipc smoke viewHolding "$gallery_kind" vgs.gallery "$2")" || return 1
  [[ $box == \[* && $view == \{* ]] || return 1
  python3 -c 'import json,sys
x,y,w,h = json.loads(sys.argv[1])
vx,vy,vw,vh = json.loads(sys.argv[2])["box"]
print(w > 0 and h > 0 and x < vx + vw and x + w > vx and y < vy + vh and y + h > vy)' "$box" "$view"
}

scene_gallery() { # MODE
  local page=1 y=0 at cy ch h span focus_shown message_focus_shown switch_shown link_shown
  expect "the gallery summons" ok ipc shell summon "$gallery_kind" vgs.gallery '{}'
  expect_poll "the gallery maps its surface" 1 surface_count "$gallery_surface"
  expect_poll "the gallery draws every component" '[]' ipc smoke galleryMissing "$gallery_kind" vgs.gallery
  while (( page <= gallery_pages )); do
    at="$(ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y")" || at=""
    if [[ $at != "["* ]]; then fail "the gallery did not scroll: ${at:-no reply}"; break; fi
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery Focus)" &&
      focus_shown="$(python3 -c 'import json,sys; s=json.loads(sys.argv[1]) if sys.argv[1].startswith("[") else []; print(len(s) == 4 and s[0] < s[2] + s[3] and s[1] > s[2])' "$span")" || {
        fail "the gallery Focus section could not be read"; break;
      }
    message_focus_shown=False
    if tree_has shell/plugins/vgs.gallery/Gallery.qml 'title: "Message rows"'; then
      span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery "Message rows")" &&
        message_focus_shown="$(python3 -c 'import json,sys; s=json.loads(sys.argv[1]) if sys.argv[1].startswith("[") else []; print(len(s) == 4 and s[0] < s[2] + s[3] and s[1] > s[2])' "$span")" || {
          fail "the gallery Message rows section could not be read"; break;
        }
    fi
    switch_shown="$(gallery_preview_shown FormRow "Keyboard-focused row")" &&
      link_shown="$(gallery_preview_shown LinkText "Choose how the **briefing** reads.")" || {
        fail "the gallery focus previews could not be measured"; break;
      }
    if [[ $title_inventory == true || $focus_shown == True || $message_focus_shown == True ||
          $switch_shown == True || $link_shown == True ]]; then
      [[ $title_inventory == true ]] || park_pointer
      take_posed "gallery-$1-p$page"
    else
      take "gallery-$1-p$page"
    fi
    (( cy + h < ch )) || break
    y=$(( cy + h - 40 )); page=$(( page + 1 ))
  done
  if [[ $title_inventory == true ]]; then
    ipc smoke titledPaneScrollEnd "$gallery_kind" vgs.gallery >/dev/null || fail "the Gallery's final row was not reached"
    take_posed "gallery-$1-last-row"
  fi
  gallery_lists "$1"
  gallery_error_focus "$1"
  gallery_menu_first "$1"
  gallery_folder_picker "$1"
  if [[ $title_inventory == true ]]; then
    ipc smoke revealText "$gallery_kind" vgs.gallery Button "Open a popover" >/dev/null || fail "the Gallery popover launcher was not revealed"
    click_in "$gallery_surface" "$gallery_kind" vgs.gallery Button "Open a popover" || fail "the Gallery title popover did not open"
    gallery_title_popover() { ipc smoke titleInventory | py_reply 'import json,sys; print(any(row["opened"]["title"]=="A popover" for row in json.load(sys.stdin)))'; }
    expect_poll "the Gallery popover title is visible" True gallery_title_popover
    take_posed "gallery-$1-titled-popover-opened"
    type_keys -k Escape || fail "the Gallery title popover did not close"
    expect_poll "the Gallery title popover closes" False gallery_title_popover
    ipc smoke revealText "$gallery_kind" vgs.gallery Button "Open modal dialog" >/dev/null || fail "the Gallery modal launcher was not revealed"
    click_in "$gallery_surface" "$gallery_kind" vgs.gallery Button "Open modal dialog" || fail "the Gallery modal did not open"
    gallery_title_modal() { layer_count vgs:dialog; }
    expect_poll "the Gallery titled modal maps" 1 gallery_title_modal
    take_posed "gallery-$1-titled-modal-opened"
    type_keys -k Tab || fail "native Tab in the Gallery modal failed"
    take_posed "gallery-$1-titled-modal-tab"
    type_keys -k Escape || fail "the Gallery titled modal did not close"
    expect_poll "the Gallery titled modal closes" 0 gallery_title_modal
  fi
  expect "the gallery hides" ok ipc shell hide "$gallery_kind" vgs.gallery
  expect_poll "the gallery's surface is gone" 0 surface_count "$gallery_surface"
}
