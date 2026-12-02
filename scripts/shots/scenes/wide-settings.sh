# Sourced by scripts/sandbox-shots.sh.

scene_wide-settings_ships() { ships_plugin vgs.system vgs.displays vgs.mouse vgs.sound vgs.settings vgs.agent-warden; }

scene_wide-settings_prelaunch() {
  hide_setup_tools
}

scene_wide-settings() { # MODE
  local first_output geometry status=0
  devices_up || status=$?
  if ((status != 0)); then fail "the wide Settings device fakes failed: $devices_state"; return; fi
  devices_system_tree >/dev/null || { fail "the wide Settings system tree failed"; return; }
  devices_audio_play
  for id in vgs.system vgs.displays vgs.mouse vgs.sound vgs.settings vgs.agent-warden; do
    expect "enabling $id for wide Settings is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id is built for wide Settings" True record_exists "$id"
  done
  close_notices
  expect_poll "the wide Settings displays are listed" 3 displays_listed
  first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || return
  expect "wide Settings assigns the XDR" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
  python3 - "$theme_file" <<'PY'
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path))
doc.setdefault("tokens", {}).setdefault("size", {}).setdefault("window", {}).update({"width": 2000, "heightShare": 0.8})
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PY
  expect_poll "the wide Settings window token is published" 2000 ipc smoke themeValue size.window.width
  for id in vgs.displays vgs.mouse vgs.sound; do
    expect "wide Settings opens $id" ok ipc shell summon window vgs.system "{\"pane\":\"$id\"}"
    expect_poll "wide Settings mounts $id" "[\"$id\"]" window_panes
    if [[ $id == vgs.sound ]]; then
      expect_poll "wide Settings Sound lists the test stream" true sound_lists_player
    fi
    expect "wide Settings clears visual focus" focused ipc smoke invokeInstance window vgs.system focusInstance ""
    park_pointer
    take "wide-settings-$1-$id"
    if geometry="$(ipc smoke instanceGeometry window vgs.system)"; then
      record_item "wide-settings-$1-$id" "$geometry"
    else
      fail "the wide Settings window geometry is unreadable for $id"
    fi
    expect "wide Settings closes $id" ok ipc shell hide window vgs.system
    expect_poll "wide Settings is gone after $id" hidden system_shown
  done
  expect "the Settings window opens for wide Agent Warden" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for wide Agent Warden" 1 settings_count
  plugin_page_shots "$1" vgs.agent-warden "wide-settings-$1-vgs.agent-warden" settings
  if geometry="$(ipc smoke instanceGeometry "$settings_kind" vgs.settings)" && [[ $geometry == "["* ]]; then
    printf 'sandbox-shots: wide-settings mode=%s plugin=vgs.agent-warden phase=after-page-walk geometry=%s\n' "$1" "$geometry"
  else
    fail "the wide Agent Warden Settings geometry is unreadable"
  fi
  settings_close
  kill -- "-$devices_player_pid" 2>/dev/null || true
  set_mode "$1"
}
