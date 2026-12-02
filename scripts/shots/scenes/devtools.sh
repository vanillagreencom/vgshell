# Sourced by scripts/sandbox-shots.sh.

scene_devtools_ships() { ships_plugin vgs.devtools; }

scene_devtools_order() { echo 9; }

scene_devtools_setup() {
      devtools_stand_ins
      tree_rescan "the Dev Tools stand-ins are scanned"
      expect "enabling vgs.devtools is allowed" ok ipc shell setPluginEnabled vgs.devtools true
      expect_poll "vgs.devtools is built" True record_exists vgs.devtools
}

# The Dev Tools window: its top, the pointer on an Install button, and one
# shot per page down its list, at most four.
devtools_shown() {
  local box
  box="$(ipc smoke instanceGeometry window vgs.devtools)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}

devtools_sections() { ipc smoke itemTexts window vgs.devtools SectionHeader | py_reply 'import json,sys; print(len(json.load(sys.stdin)) > 1)'; }

scene_devtools() { # MODE
  local page=1 y=0 at cy ch h hover=Install
  expect "the Dev Tools window summons" ok ipc vgs.devtools invoke open ''
  expect_poll "the Dev Tools window is shown" shown devtools_shown
  expect_poll "the Dev Tools window draws its sections" True devtools_sections
  expect "the Dev Tools window's root takes the focus for the top image" focused ipc smoke invokeInstance window vgs.devtools focusInstance ""
  take "devtools-$1-top"
  # The VGS row draws Details only where its problem line clips
  # (ToolRow.qml), as in the narrow pass: the sandbox's install method is
  # always unknown, so the line is there whatever the other scenes set up.
  # Where the line fits, the first row's Install takes the hover.
  [[ $(ipc smoke windowGeometry window vgs.devtools RowAction Details) != \[* ]] || hover=Details
  local hover_offset
  hover_offset="$(ipc smoke revealText window vgs.devtools RowAction "$hover")" || hover_offset=unread
  [[ $hover_offset =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "the Dev Tools $hover button was not revealed: $hover_offset"
  hover_on "the pointer rests on the Dev Tools $hover button" window vgs.devtools RowAction "$hover" "window:Dev Tools" && take_posed "devtools-$1-hover"
  park_pointer
  while (( page <= 4 )); do
    at="$(ipc smoke scrollTo window vgs.devtools "$y")" || at=""
    if [[ $at != "["* ]]; then fail "the Dev Tools window did not scroll: ${at:-no reply}"; break; fi
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    (( page == 1 )) || take "devtools-$1-p$page"
    (( cy + h < ch )) || break
    y=$(( cy + h - 40 )); page=$(( page + 1 ))
  done
  expect "the Dev Tools window hides" ok ipc shell hide window vgs.devtools
  expect_poll "the Dev Tools window is gone" hidden devtools_shown
}
