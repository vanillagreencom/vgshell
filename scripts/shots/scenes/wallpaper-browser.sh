# Sourced by scripts/sandbox-shots.sh.

scene_wallpaper-browser_ships() { ships_plugin vgs.themes; }

scene_wallpaper-browser_init() {
  # The wallpaper browser over a catalog package with the mode's look,
  # flexoki-light in light and nord in every other mode, applied with two
  # images, and a second monitor, which gives the browser its monitor scope.
  # Each shot first reads the package's scheme published. The scene removes
  # the monitor and restores the mode's theme, so a later scene starts from
  # the run's own state.
  wallpaper_output="VGS-SHOT"
  return 0
}

wallpaper_selected_kind() { ipc smoke readDescendant overlay vgs.themes WallpaperView selected | py_reply 'import json,sys; s=json.load(sys.stdin); print(json.dumps(None if s is None else s["kind"]))'; }

wallpaper_failure_shown() {
  local problem
  problem="$(ipc smoke readDescendant overlay vgs.themes WallpaperView problem)" || return
  ipc smoke descendantGeometry overlay vgs.themes | py_reply 'import json,sys
problem=json.loads(sys.argv[1]); rows=json.load(sys.stdin)
print(isinstance(problem,str) and bool(problem) and isinstance(rows,list) and any(
    r["type"] == "Label" and r.get("text") == problem and r["visible"] and r["box"][2] > 0 and r["box"][3] > 0 for r in rows))' "$problem"
}

# overlays_on OUTPUT: the live vgs:overlay layers on that output.
overlays_on() { hypr -j layers | python3 -c 'import json,sys; m=json.load(sys.stdin).get(sys.argv[1]); print(0 if m is None else sum(1 for lv in m["levels"].values() for l in lv if l["namespace"]=="vgs:overlay" and l["pid"]!=-1))' "$1"; }

# wallpaper_look NAME LOOK: the published scheme is LOOK, NAME's own.
wallpaper_look() { expect_poll "the wallpaper browser shows the $2 look of $1" "\"$2\"" ipc smoke themeValue scheme.mode; }

# wallpaper_images_of NAME: the image files the themes service's retained
# list holds for package NAME, sorted, as JSON.
wallpaper_images_of() { ipc smoke readInstance service vgs.themes images | py_reply 'import json,sys; i=json.load(sys.stdin)["images"] or []; print(json.dumps(sorted(x["background"] for x in i if x["theme"] == sys.argv[1])))' "$1"; }

scene_wallpaper-browser() { # MODE
  local name=nord look
  [[ $1 != light ]] || name=flexoki-light
  local theme_dir="$home/.config/vgshell/themes/$name"
  look="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tokens"]["scheme"]["mode"])' "$repo/themes/catalog/$name/theme.json")" || fail "the $name catalog package names no scheme for the wallpaper browser shot"
  # The runner's install writes the catalog marker, with no wallpapers, so
  # the Theme source ends on the download card.
  rm -rf -- "${theme_dir:?}"
  sandbox_vgshell theme install "$name" >/dev/null || fail "$name installs for the wallpaper browser shot"
  # The name shows under the rail while a.jpg is selected, for the sheets.
  python3 -c 'import json,sys; p=sys.argv[1]; t=json.load(open(p)); t["backgrounds"]={"a.jpg": "Ember Forest"}; json.dump(t, open(p, "w"), indent=2)' "$theme_dir/theme.json" \
    || fail "$name's theme.json takes a.jpg's name for the wallpaper browser shot"
  mkdir -p -- "$theme_dir/backgrounds"
  cp -- "$checkout/scripts/smoke/fixtures/theme-image.jpg" "$theme_dir/backgrounds/a.jpg"
  cp -- "$checkout/scripts/smoke/fixtures/theme-image.jpg" "$theme_dir/backgrounds/b.jpg"
  sandbox_vgshell theme apply "$name" >/dev/null || fail "$name applies for the wallpaper browser shot"
  expect_poll "$name is published for the wallpaper browser shot" "$name" ipc smoke themeName
  expect "the nested compositor adds a monitor for the wallpaper browser shot" ok hypr output create headless "$wallpaper_output"
  expect "vgs.themes enables for the wallpaper browser shot" ok ipc shell setPluginEnabled vgs.themes true
  expect_poll "vgs.themes is built for the wallpaper browser shot" True record_exists vgs.themes
  # In light set_mode published flexoki-light already, so the name proves
  # no apply; the service's images, which the browser opens on, must hold
  # the two the apply chose from. The service reads its sources for a
  # change only while a browser view is open, so the scene asks it to read.
  expect "the themes service reads its sources for the wallpaper browser shot" ok ipc vgs.themes invoke refresh-browser-data ''
  expect_poll "the themes service lists $name's two images for the wallpaper browser shot" '["a.jpg", "b.jpg"]' wallpaper_images_of "$name"
  expect "the wallpaper browser opens" ok ipc shell summon overlay vgs.themes '{"view":"wallpapers"}'
  expect_poll "the wallpaper browser maps" 1 layer_count vgs:overlay
  expect_poll "the wallpaper browser holds the keyboard" true ipc smoke activeFocusIn overlay vgs.themes
  expect_poll "the wallpaper browser reads its cards" true ipc smoke readDescendant overlay vgs.themes WallpaperView loaded
  expect_poll "the wallpaper browser is on $SHOT_OUTPUT" 1 overlays_on "$SHOT_OUTPUT"
  expect_poll "the wallpaper browser shows its monitor scope" true ipc smoke readDescendant overlay vgs.themes WallpaperView scoped
  park_pointer
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1"
  local this_scope="This display"
  ! tree_has shell/plugins/vgs.themes/BrowserLogic.js 'label: "This monitor"' || this_scope="This monitor"
  word_hover_shot "wallpaper-browser-$1-hover-scope" "$this_scope"
  word_hover_shot "wallpaper-browser-$1-hover-source" "Show all"
  wallpaper_look "$name" "$look"
  hover_card "the pointer rests on the wallpaper browser's next card" && take_posed "wallpaper-browser-$1-hover"
  park_pointer
  type_keys a. || fail "typing the wallpaper browser's filter failed"
  expect_poll "the wallpaper browser's filter reaches the view" '"a."' ipc smoke readDescendant overlay vgs.themes WallpaperView filterText
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1-filter"
  type_keys -k Escape || fail "clearing the wallpaper browser's filter failed"
  expect_poll "Escape clears the wallpaper browser's filter" '""' ipc smoke readDescendant overlay vgs.themes WallpaperView filterText
  type_keys -k End || fail "End in the wallpaper browser failed"
  expect_poll "End selects the wallpaper download card" '"download"' wallpaper_selected_kind
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1-download"
  type_keys -M alt -k s -m alt || fail "Alt+S in the wallpaper browser failed"
  expect_poll "Alt+S shows every source's images" '"all"' ipc smoke readDescendant overlay vgs.themes WallpaperView source
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1-all"
  type_keys -M alt -k s -m alt || fail "Alt+S back to the wallpaper theme source failed"
  expect_poll "the wallpaper browser returns to the theme source" '"theme"' ipc smoke readDescendant overlay vgs.themes WallpaperView source
  type_keys -k Home || fail "Home in the wallpaper browser failed"
  expect_poll "Home selects the first wallpaper image card" '"image"' wallpaper_selected_kind
  # Keep the loaded card while its file disappears, so Enter reaches the
  # real runner's missing-image refusal without changing the view's state.
  mv -- "$theme_dir/backgrounds" "$theme_dir/backgrounds-missing" || { fail "wallpaper-browser-$1-failure: backgrounds move failed"; return; }
  type_keys -k Return || fail "Enter on the missing wallpaper image failed"
  expect_poll "wallpaper-browser-$1-failure: the failure line is visible" True wallpaper_failure_shown
  if [[ $(wallpaper_failure_shown) == True ]]; then
    wallpaper_look "$name" "$look"
    take "wallpaper-browser-$1-failure"
  fi
  mv -- "$theme_dir/backgrounds-missing" "$theme_dir/backgrounds" || { fail "wallpaper-browser-$1-failure: backgrounds restore failed"; return; }
  expect "the wallpaper browser hides" ok ipc shell hide overlay vgs.themes
  expect_poll "the wallpaper browser is gone" 0 layer_count vgs:overlay
  expect "the wallpaper browser shot's monitor is removed" ok hypr output remove "$wallpaper_output"
  # Applying vgs restores its shipped Black wallpaper after the package's image.
  sandbox_vgshell theme apply vgs >/dev/null || fail "vgs applies after the wallpaper browser shot"
  expect_poll "Black is drawn after the wallpaper browser shot" 1 layer_count vgs:background
  rm -rf -- "${theme_dir:?}"
  set_mode "$1"
}
