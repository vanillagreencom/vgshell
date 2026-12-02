# Sourced by scripts/sandbox-shots.sh.

scene_gallery-callouts_ships() { ships_plugin vgs.gallery; }

# The Feedback section's first five pages, from its top.
scene_gallery-callouts() { # MODE
  local page y span at cy ch h
  expect "the gallery summons for its notices" ok ipc shell summon "$gallery_kind" vgs.gallery '{}'
  expect_poll "the gallery maps its surface for its notices" 1 surface_count "$gallery_surface"
  span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery Feedback)" || span=unread
  if [[ $span != "["* ]]; then fail "the gallery Feedback section could not be read: $span"; return; fi
  y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[0]) - 12))' "$span")"
  for page in 1 2 3 4 5; do
    at="$(ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y")" || at=""
    if [[ $at != "["* ]]; then fail "the gallery did not scroll: ${at:-no reply}"; return; fi
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    take "gallery-callouts-$1-p$page"
    y=$(( cy + h - 40 ))
  done
  expect "the gallery hides after its notices" ok ipc shell hide "$gallery_kind" vgs.gallery
}
