# Sourced by scripts/sandbox-shots.sh.

scene_tooltip-link_ships() { scene_ships bar; }

scene_tooltip-link_setup() {
      # The fixture where the tree ships it; else a widget with the same
      # item and tooltip, which an older tree draws as it drew every line.
      mkdir -p "$home/.config/vgshell/plugins/acme.tiplink"
      if [[ -f $fixtures/acme.tiplink/Widget.qml ]]; then
        cp -R -- "$fixtures/acme.tiplink/." "$home/.config/vgshell/plugins/acme.tiplink/"
      else
        cat >"$home/.config/vgshell/plugins/acme.tiplink/manifest.json" <<'TIPLINK'
{ "schemaVersion": 1, "id": "acme.tiplink", "name": "Tip link", "version": "0.1.0", "author": "acme", "description": "a bar tooltip that names another plugin's page",
  "kinds": ["bar-widget"], "entryPoints": { "bar-widget": "Widget.qml" }, "defaultSection": "right" }
TIPLINK
        cat >"$home/.config/vgshell/plugins/acme.tiplink/Widget.qml" <<'TIPLINK'
import QtQuick
import qs.Ui
BarWidget {
    implicitWidth: item.implicitWidth
    implicitHeight: barSize
    BarItem {
        id: item
        anchors.verticalCenter: parent.verticalCenter
        iconName: "flask-conical"
        label: "Tip link"
        tooltip: "Idle is not set up"
        tooltipDetails: ["Finish on its [Details](page:acme.idle/Details)."]
    }
}
TIPLINK
      fi
      tree_rescan "the tooltip link widget is scanned"
      expect_poll "the tooltip link widget is listed" True plugin_known acme.tiplink
      expect_poll "the tooltip link widget is built in the bar" True record_exists acme.tiplink
}

# A bar item's tooltip that names another plugin's page. A tree that ships
# the acme.tiplink fixture draws the reference as a link: the pointer
# crosses from the item onto the link's words, and then, with the bar's
# window holding the keyboard as the fixture has it take it, Tab puts the
# focus ring on those words. An older tree gets a widget with the same
# item and tooltip, and its one shot is that tooltip under the pointer on
# the item, since the pointer cannot leave the item there.
tooltip_link_call() { ipc smoke invokeInstance "$(bar_key)" acme.tiplink "$1" "${2:-}"; }

scene_tooltip-link() { # MODE
  local at x y step
  hover_widget "the pointer rests on the tooltip link item" acme.tiplink || return
  expect_poll "the tooltip link item's tooltip opens" true tooltip_opened acme.tiplink
  if [[ ! -f $fixtures/acme.tiplink/Widget.qml ]]; then
    take_posed "tooltip-link-$1-pointer"
    park_pointer
    expect_poll "the tooltip link item's tooltip closes" false tooltip_opened acme.tiplink
    return
  fi
  at="$(centre_of "$(tooltip_link_call linkGeometry)")" || at=none
  if [[ $at == none ]]; then fail "the tooltip's link has no box"; return; fi
  read -r x y <<<"$at"
  hover "$x" "$y" || fail "the pointer did not reach the tooltip's link"
  expect_poll "the pointer is on the tooltip" true ipc smoke readInstance "$(bar_key)" acme.tiplink tooltipHovered
  take_posed "tooltip-link-$1-pointer"
  park_pointer
  expect_poll "the tooltip closes after the pointer leaves it" false tooltip_opened acme.tiplink
  shots_baseline_safety expect "the bar window takes the keyboard for the ring" ok tooltip_link_call holdKeyboard true
  for step in 2 3; do
    at="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+int(sys.argv[1])), int(y+h/2))' "$step")" || at=none
    read -r x y <<<"$at"
    [[ $x =~ ^[0-9]+$ ]] && hover "$x" "$y" || fail "moving the pointer onto the bar failed"
  done
  shots_baseline_safety expect_poll "the tooltip link item holds the focus a Tab gives" true tooltip_link_call focusItem
  expect_poll "keyboard focus opens the item's tooltip" true tooltip_opened acme.tiplink
  type_keys -k Tab || fail "sending Tab to the bar failed"
  expect_poll "Tab makes the tooltip's link current" 1 ipc smoke readInstance "$(bar_key)" acme.tiplink currentLine
  take_posed "tooltip-link-$1-ring"
  type_keys -k Escape || fail "sending Escape to the bar failed"
  expect_poll "Escape closes the tooltip" false tooltip_opened acme.tiplink
  shots_baseline_safety expect "the bar window gives the keyboard back" ok tooltip_link_call holdKeyboard false
  park_pointer
}
