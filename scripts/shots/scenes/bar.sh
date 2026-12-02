# Sourced by scripts/sandbox-shots.sh.

scene_bar_init() {
  launcher_entry_item=false
  tree_has shell/plugins/vgs.launcher/Widget.qml "BarItem {" && launcher_entry_item=true
  return 0
}

scene_bar_ships() { ships_plugin vgs.bar vgs.launcher vgs.agent-warden vgs.updates vgs.themes; }

scene_bar_order() { echo 6; }

scene_bar_plan() {
  need_setup launcher panels bar
}

scene_bar_setup() {
      expect "showing the Plugins plug in the bar is allowed" ok ipc shell setPluginPlaced vgs.settings true
}

# The pointer on each bar widget: the tooltip of each widget that declares
# one, open, and the hover of the launcher's widget, which declares none; then
# the bar at rest, which a run that starts with this scene has drawn since
# before its first shot.
scene_bar() { # MODE
  local id
  warden_status calm warn
  for id in vgs.agent-warden vgs.updates; do
    hover_widget "the pointer rests on $id" "$id" || continue
    expect_poll "the $id tooltip opens" true tooltip_opened "$id"
    take_posed "bar-$1-tip-${id#vgs.}"
    park_pointer
    expect_poll "the $id tooltip closes" false tooltip_opened "$id"
  done
  hover_widget "the pointer rests on the launcher's widget" vgs.launcher \
    && { ! "$launcher_entry_item" || expect_poll "the launcher's widget shows its hover" true ipc smoke readDescendant "$(bar_key)" vgs.launcher BarItem hovered; } \
    && take_posed "bar-$1-hover-launcher"
  park_pointer
  take "bar-$1"
}
