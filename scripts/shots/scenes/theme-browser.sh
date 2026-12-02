# Sourced by scripts/sandbox-shots.sh.

scene_theme-browser_ships() { ships_plugin vgs.themes; }

scene_theme-browser_check() {
  [[ -f $tree/themes/catalog/$theme_card/theme.json ]] || {
    printf 'sandbox-shots: refused: theme-card=%s tree=%s\n' "$theme_card" "${rev:-checkout}" >&2
    return 2
  }
}

# The browsers' readings: the theme view's shown card count, whether it
# names a problem, the card it offers wallpapers for, and the wallpaper
# view's selected card kind.
theme_view_count() { ipc smoke readDescendant overlay vgs.themes ThemeView shownCards | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }

theme_view_problem() { ipc smoke readDescendant overlay vgs.themes ThemeView problem | py_reply 'import json,sys; print(json.load(sys.stdin) != "")'; }

theme_view_offer() { ipc smoke readDescendant overlay vgs.themes ThemeView offer | py_reply 'import json,sys; o=json.load(sys.stdin); print(json.dumps(None if o is None else o["name"]))'; }

# theme_browser_box: the box around the theme browser's tabs, its selected
# card, the largest, and the name the filter shows under it, as
# `[x, y, w, h]`, or `none`.
theme_browser_box() {
  ipc smoke descendantGeometry overlay vgs.themes | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r["visible"] and r["box"][2] > 0 and r["box"][3] > 0]
tabs = [r["box"] for r in rows if r["type"] == "Tabs"]
cards = [r["box"] for r in rows if r["type"] == "AngledCard"]
names = [r["box"] for r in rows if r["type"] == "Label" and r.get("role") == "h3" and r.get("text") == sys.argv[1]]
boxes = [tabs[0], max(cards, key=lambda b: b[2] * b[3]), names[0]] if tabs and cards and names else []
left, top = (min(b[0] for b in boxes), min(b[1] for b in boxes)) if boxes else (0, 0)
print(json.dumps([left, top, max(b[0] + b[2] for b in boxes) - left, max(b[1] + b[3] for b in boxes) - top]) if boxes else "none")' "$theme_card"
}

# theme_edge_frames MODE: frames of the theme browser's rail as it steps
# one card right and then one card left from its eighth card, so a slice
# enters and one leaves at each edge in each direction. The applied
# theme's motion.scale goes to 4, its ceiling, so the rail's glide lasts
# four times its duration, and grim takes the output every 50 ms for 18
# frames from each key: theme-browser-MODE-edge-right-NN.png and
# theme-browser-MODE-edge-left-NN.png. A sequence whose first and last
# frames match caught no step and fails.
theme_edge_frames() { # MODE
  local motion direction i frame frames="$sandbox/edge-frames"
  type_keys -k Home || { fail "Home before the theme browser's edge frames failed"; return 1; }
  for _ in 1 2 3 4 5 6 7; do
    type_keys -k Right || { fail "stepping to the theme browser's edge frame card failed"; return 1; }
  done
  expect_poll "the theme browser rests on its eighth card for the edge frames" 7 ipc smoke readDescendant overlay vgs.themes CardCarousel currentIndex
  motion="$(ipc smoke themeValue motion.scale)" || { fail "the motion scale before the edge frames is unreadable"; return 1; }
  cp -- "$theme_file" "$sandbox/edge-theme.json"
  python3 - "$theme_file" <<'PYEDGE' || { fail "the theme file took no motion scale for the edge frames"; return 1; }
import json, os, sys
path = sys.argv[1]
theme = json.load(open(path))
theme.setdefault("tokens", {}).setdefault("motion", {})["scale"] = 4
with open(path + ".tmp", "w") as out:
    json.dump(theme, out)
os.replace(path + ".tmp", path)
PYEDGE
  expect_poll "the edge frames' rail glides at motion scale 4" 4 ipc smoke themeValue motion.scale
  for direction in right left; do
    rm -rf -- "${frames:?}"
    mkdir -p -- "$frames"
    type_keys -k "${direction^}" || { fail "${direction^} for the theme browser's edge frames failed"; continue; }
    for i in $(seq -w 0 17); do
      shot_grim "$SHOT_SOCKET" "$SHOT_RUNTIME_DIR" -o "$SHOT_OUTPUT" -t ppm "$frames/$i.ppm" 2>>"$sandbox/grim.log" || { fail "edge frame $direction-$i failed"; break; }
      sleep 0.05
    done
    for frame in "$frames"/*.ppm; do
      i="${frame##*/}"
      "$imagemagick" "$frame" "$SHOT_DIR/theme-browser-$1-edge-$direction-${i%.ppm}.png" || fail "edge frame $direction-${i%.ppm} was not converted"
    done
    if cmp -s -- "$frames/00.ppm" "$frames/17.ppm"; then fail "the $direction edge frames caught no step"; else ok "the $direction edge frames show the step"; fi
  done
  cp -- "$sandbox/edge-theme.json" "$theme_file.tmp"
  mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "the theme browser's motion scale returns after the edge frames" "$motion" ipc smoke themeValue motion.scale
}

scene_theme-browser() { # MODE
  local selected
  selected_path() { ipc smoke readDescendant overlay vgs.themes ThemeView selected | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("previewImage") or d.get("image") or "")'; }
  selected_ready() { selected="$(selected_path)" && [[ -n $selected ]] && ipc smoke images overlay vgs.themes | python3 -c 'import json,sys; path=sys.argv[1]; print(any(i[0] == path and i[1] == "ready" for i in json.load(sys.stdin)))' "$selected"; }
  mkdir -p -- "$themes_mismatch"
  printf '%s\n' '{ "schemaVersion": 1, "name": "other", "tokens": {} }' >"$themes_mismatch/theme.json"
  expect "vgs.themes enables for the theme browser shot" ok ipc shell setPluginEnabled vgs.themes true
  expect_poll "vgs.themes is built for the theme browser shot" True record_exists vgs.themes
  expect "the theme browser opens" ok ipc shell summon overlay vgs.themes '{"view":"themes"}'
  expect_poll "the theme browser maps" 1 layer_count vgs:overlay
  expect_poll "the theme browser holds the keyboard" true ipc smoke activeFocusIn overlay vgs.themes
  expect_poll "the theme browser reads its cards" true ipc smoke readDescendant overlay vgs.themes ThemeView loaded
  park_pointer
  take "theme-browser-$1-loaded"
  hover_card "the pointer rests on the theme browser's next card" && take_posed "theme-browser-$1-hover"
  park_pointer
  theme_edge_frames "$1"
  type_keys zzqx || fail "typing the theme browser's empty filter failed"
  expect_poll "the theme browser's filter matches no card" 0 theme_view_count
  take "theme-browser-$1-empty"
  word_hover_shot "theme-browser-$1-empty-hover-action" "Clear filter"
  type_keys -k Escape || fail "clearing the theme browser's filter failed"
  type_keys mismatch || fail "typing the refused package's name failed"
  expect_poll "the theme browser selects the refused package" '"mismatch"' ipc smoke readDescendant overlay vgs.themes ThemeView selectedName
  type_keys -k Return || fail "Enter on the refused package failed"
  expect_poll "the theme browser names the refused package's problem" True theme_view_problem
  take "theme-browser-$1-failure"
  # A new open starts with no filter and no problem line.
  expect "the theme browser hides before the catalog shot" ok ipc shell hide overlay vgs.themes
  expect_poll "the theme browser is gone before the catalog shot" 0 layer_count vgs:overlay
  expect "the theme browser opens for the catalog shot" ok ipc shell summon overlay vgs.themes '{"view":"themes"}'
  expect_poll "the theme browser reads its cards for the catalog shot" true ipc smoke readDescendant overlay vgs.themes ThemeView loaded
  type_keys "$theme_card" || fail "typing the theme-browser card failed"
  expect_poll "the theme browser selects $theme_card" "\"$theme_card\"" ipc smoke readDescendant overlay vgs.themes ThemeView selectedName
  expect_poll "the selected catalog image is ready" True selected_ready
  take "theme-browser-$1-catalog-$theme_card"
  # Enter installs and applies the catalog card, whose wallpapers are not
  # downloaded, so the view offers them; Not now declines, and vgs and
  # the mode's theme are applied again before the installed shot.
  type_keys -k Return || fail "Enter on the catalog theme-browser card failed"
  expect_poll "the theme browser offers $theme_card's wallpapers" "\"$theme_card\"" theme_view_offer
  park_pointer
  take "theme-browser-$1-download"
  click_item overlay vgs.themes Button "Not now" || fail "the click on Not now failed"
  expect_poll "Not now declines the offer" null theme_view_offer
  park_pointer
  expect "the theme browser hides before the installed shot" ok ipc shell hide overlay vgs.themes
  expect_poll "the theme browser is gone before the installed shot" 0 layer_count vgs:overlay
  themes_restore "$1" "the theme browser's install"
  rm -rf -- "${home:?}/.config/vgshell/themes/${theme_card:?}"
  mkdir -p -- "$home/.config/vgshell/themes/$theme_card/backgrounds"
  cp -- "$repo/themes/catalog/$theme_card/theme.json" "$home/.config/vgshell/themes/$theme_card/theme.json"
  [[ ! -f $repo/themes/catalog/$theme_card/terminal.json ]] || cp -- "$repo/themes/catalog/$theme_card/terminal.json" "$home/.config/vgshell/themes/$theme_card/terminal.json"
  "$imagemagick" "$repo/scripts/smoke/fixtures/theme-image.jpg" -resize 2560x1440\! "$home/.config/vgshell/themes/$theme_card/backgrounds/preview.jpg"
  expect "the theme browser opens for the installed shot" ok ipc shell summon overlay vgs.themes '{"view":"themes"}'
  expect_poll "the installed theme browser reads its cards" true ipc smoke readDescendant overlay vgs.themes ThemeView loaded
  type_keys "$theme_card" || fail "typing the installed theme-browser card failed"
  expect_poll "the theme browser selects installed $theme_card" "\"$theme_card\"" ipc smoke readDescendant overlay vgs.themes ThemeView selectedName
  expect_poll "the installed theme browser image is ready" True selected_ready
  take "theme-browser-$1-installed-$theme_card"
  record_item "theme-browser-$1-installed-$theme_card" "$(theme_browser_box)"
  expect "the theme browser hides" ok ipc shell hide overlay vgs.themes
  expect_poll "the theme browser is gone" 0 layer_count vgs:overlay
  # The next mode's catalog shot must show the card as the catalog has it.
  rm -rf -- "${home:?}/.config/vgshell/themes/${theme_card:?}" "${themes_mismatch:?}"
}
