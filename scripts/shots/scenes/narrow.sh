# Sourced by scripts/sandbox-shots.sh.

scene_narrow_ships() { scene_ships bar && scene_ships panels && scene_ships devtools && scene_ships dialog && scene_ships launcher && scene_ships notifications && scene_ships gallery; }

scene_narrow_order() { echo 22; }

scene_narrow_plan() {
  need_setup launcher panels bar devtools dialog notifications gallery
  ! scene_ships lock || need_setup lock
}

scene_narrow_prelaunch() {
  scene_launcher_prelaunch
}

scene_narrow_start() { scene_launcher_start; }

# Every surface class again on a monitor 480 by 720 logical pixels.
scene_narrow() { # MODE
  narrow_begin
  gallery_pages=2
  scene_bar "$1-narrow"
  scene_panels "$1-narrow"
  scene_devtools "$1-narrow"
  scene_dialog "$1-narrow"
  ! scene_ships lock || scene_lock "$1-narrow"
  scene_launcher "$1-narrow"
  scene_notifications "$1-narrow"
  scene_gallery "$1-narrow"
  gallery_pages=12
  narrow_end
}
