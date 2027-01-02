# Sourced by scripts/sandbox-shots.sh.

scene_system_ships() { ships_plugin vgs.system; }

scene_system_order() { echo 10; }

scene_system_init() {
  displays_output="VGS-PLANTED-VRR"
  # The rule of the Displays shot's second monitor: a 5120x2880 panel at
  # scale 2, turned to portrait, left of and above the shot's output.
  displays_output_rule="hl.monitor({ output = \"$displays_output\", mode = \"5120x2880@60\", position = \"-1440x-620\", scale = 2, transform = 1 })"
  return 0
}

# The displays service's reading of the second monitor as WxH@X,Y
# scale=S transform=T, or absent while it lists none.
displays_second_output() { ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; m=[o for o in json.load(sys.stdin) if o["name"]==sys.argv[1]]; print("%dx%d@%d,%d scale=%g transform=%d" % (m[0]["width"], m[0]["height"], m[0]["x"], m[0]["y"], m[0]["scale"], m[0]["transform"]) if m else "absent")' "$displays_output"; }

# displays_output_taken: the Displays shot's second monitor rule applied
# again, then the compositor's reading of that monitor as WxH@X,Y scale=S
# transform=T. A nested Wayland output comes up at the sink's 1920x1080
# and takes a rule's mode only once it exists, as take_mode in
# scripts/smoke/mode-hold.sh applies it, so each poll applies the rule.
displays_output_taken() {
  local reply
  reply="$(hypr eval "$displays_output_rule")" || return
  [[ $reply == ok ]] || { printf 'eval-refused: %s\n' "$reply" >&2; return 1; }
  hypr -j monitors all | py_reply 'import json,sys; m=[o for o in json.load(sys.stdin) if o["name"]==sys.argv[1]]; print("%dx%d@%d,%d scale=%g transform=%d" % (m[0]["width"], m[0]["height"], m[0]["x"], m[0]["y"], m[0]["scale"], m[0]["transform"]) if m else "absent")' "$displays_output"
}

# Adding the scaled output changes HyprlandLayer's highestMonitorScale;
# its asynchronous reload clears eval-only rules (smoke/mode-hold.sh).
# The scene's saved configuration keeps this rule through later reloads.
# Reapply through the bounded poll until Hyprland and the service agree.
# eval emits no monitor event, so a stale service needs another refresh.
displays_outputs_applied() {
  local taken listed reply
  listed="$(displays_second_output)" || return
  taken="$(displays_output_taken)" || return
  if [[ $taken != '5120x2880@-1440,-620 scale=2 transform=1' ]]; then
    printf 'hyprland=[%s] service=[%s]\n' "$taken" "$listed"
  elif [[ $listed != "$taken" ]]; then
    reply="$(hypr output create headless "$displays_output-READ")" || return
    [[ $reply == ok ]] || { printf 'refresh-create-refused: %s\n' "$reply" >&2; return 1; }
    reply="$(hypr output remove "$displays_output-READ")" || return
    [[ $reply == ok ]] || { printf 'refresh-remove-refused: %s\n' "$reply" >&2; return 1; }
    printf 'hyprland=[%s] service=[%s]\n' "$taken" "$listed"
  else
    printf '%s\n' "$taken"
  fi
}

# How many shown messages of the Mouse section link the user's own value.
mouse_offers() { ipc smoke itemValues window vgs.mouse MouseRow hyprlandWords,messageItem.visible,messageItem.links | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r["messageItem.visible"] and any(l["words"] == r["hyprlandWords"] for l in r["messageItem.links"] or [])))'; }

mouse_speed() { hypr -j getoption input:sensitivity | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v.get("float"), v["set"]]))'; }

take_mouse_overridden() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-mouse-shot.json"
  cp -- "$user" "$saved"
  hypr_lua_save mouse-shot
  python3 - "$user" <<'PY' || fail "the user file took no pointer speed"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.mouse"), None)
if row is None:
    row = {"id": "vgs.mouse"}
    rows.append(row)
row["sensitivity"] = 0.5
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
  expect "the configuration reloads with a pointer speed" ok ipc shell reloadConfig
  expect_poll "the layer's pointer speed reaches Hyprland" '[0.5, true]' mouse_speed
  printf '%s\n' 'hl.config({ input = { sensitivity = -0.5 } })' >>"$home/.config/hypr/hyprland.lua"
  expect "the nested instance reloads with the user's pointer speed" ok hypr reload config-only
  expect_poll "the Pointer speed row offers the user's value" 1 mouse_offers
  park_pointer
  take "system-$1-mouse-overridden"
  hypr_lua_restore mouse-shot || fail "hyprland.lua is put back after the overridden Mouse shot"
  expect "the nested instance reloads without the user's pointer speed" ok hypr reload config-only
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the overridden Mouse shot"
  expect "the configuration reloads as the Mouse shot found it" ok ipc shell reloadConfig
}

# The two levels beside an HDR mode, in an unsaved draft: no monitor changes.
displays_hdr_shot() { # MODE
  local level="Non-HDR brightness"
  ! tree_has shell/plugins/vgs.displays/DisplaysLogic.js 'label: "HDR brightness"' || level="HDR brightness"
  expect "the Displays pane drafts an HDR mode" "" ipc smoke invokeInstanceArgs window vgs.displays setOutputDraft '{"args":[{"cm":"hdr"}]}'
  expect_poll "the Displays pane shows the levels of the HDR mode" true ipc smoke readMatchingDescendant window vgs.displays FormRow label "$level" visible
  ipc smoke revealText window vgs.system FormRow "$level" >/dev/null || fail "the HDR levels did not scroll into view"
  take "system-$1-displays-hdr"
  click_in "window:System Settings" window vgs.system Button Discard || fail "the HDR draft's Discard could not be clicked"
  expect_poll "the HDR draft is gone" false ipc smoke readInstance window vgs.displays outputDirty
}

scene_system() { # MODE
  local status=0 tree_state first_output displays_on=false geometry_failures
  expect "enabling vgs.system for its shot is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "the System window summons" ok ipc shell summon window vgs.system '{}'
  expect_poll "the System window is shown" shown system_shown
  expect "the System window's root takes the focus" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  park_pointer
  take "system-$1"
  expect "the System window hides" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone" hidden system_shown
  if ships_plugin vgs.displays; then
    devices_up || status=$?
    if ((status != 0)); then
      fail "the device fakes for the Displays shot did not start: $devices_state"
    elif ! tree_state="$(devices_system_tree)"; then
      fail "the fakes' system tree for the Displays shot: $tree_state"
    else
      expect "enabling vgs.displays for its shot is allowed" ok ipc shell setPluginEnabled vgs.displays true
      expect_poll "the displays service lists the three fake displays" 3 displays_listed
      first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || fail "the outputs the displays service reads are unreadable"
      expect "the pane's choice puts the XDR on the output" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
      hypr_lua_save displays-shot
      printf '%s\n' "$displays_output_rule" >>"$home/.config/hypr/hyprland.lua"
      expect "the nested compositor adds the Displays shot's second monitor" ok hypr output create wayland "$displays_output"
      # The nested Wayland panel has no VRR hardware. Only the shell's
      # systeminfo read gets the planted capability; its output name labels
      # the planted panel in the arrangement canvas.
      cat >"$sandbox/displays-systeminfo" <<EOF
Monitor info:
	Panel $displays_output: 5120x2880, 60 -> backend wayland
		explicit ❌
		edid:
			hdr ❌
			chroma ❌
			bt2020 ❌
		vrr capable ✔️
		non-desktop ❌
State:
EOF
      cat >"$shim/hyprctl.displays-shot" <<EOF
#!/usr/bin/env bash
if [[ \$* == *systeminfo ]]; then cat -- "$sandbox/displays-systeminfo"; else exec "$shim/hyprctl.real" "\$@"; fi
EOF
      chmod 755 "$shim/hyprctl.displays-shot"
      shim_hyprctl displays-shot
      expect "System → Displays summons" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
      expect_poll "System → Displays is shown" '["vgs.displays"]' window_panes
      geometry_failures=$failures
      expect_poll "displays-geometry-not-applied: Hyprland and the displays service agree on the second monitor's rule" "5120x2880@-1440,-620 scale=2 transform=1" displays_outputs_applied
      expect "the displays service lists the second monitor where the rule puts it" "5120x2880@-1440,-620 scale=2 transform=1" displays_second_output
      if ((failures == geometry_failures)); then
        park_pointer
        take "system-$1-displays"
        displays_hdr_shot "$1"
      fi
      shim_hyprctl real
      expect "the System window hides after Displays" ok ipc shell hide window vgs.system
      expect_poll "the System window is gone after Displays" hidden system_shown
      expect "the Displays shot's second monitor is removed" ok hypr output remove "$displays_output"
      expect_poll "the displays service drops the second monitor" absent displays_second_output
      hypr_lua_restore displays-shot || fail "hyprland.lua is put back after the Displays shot"
      expect "the nested instance reloads without the Displays shot's rule" ok hypr reload config-only
      displays_on=true
    fi
  fi
  if ships_plugin vgs.sound; then
    status=0
    devices_up || status=$?
    if ((status != 0)); then
      fail "the device fakes the Sound shot reads did not start: $devices_state"
    else
      devices_audio_play
      expect "enabling vgs.sound for its shot is allowed" ok ipc shell setPluginEnabled vgs.sound true
      expect "the System window summons on the Sound section" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
      expect_poll "the Sound section is mounted" '["vgs.sound"]' window_panes
      expect_poll "the Sound section lists the test stream" true sound_lists_player
      park_pointer
      take "system-$1-sound"
      expect "disabling vgs.sound while its section is shown is allowed" ok ipc shell setPluginEnabled vgs.sound false
      expect_poll "the window names the Sound section that left" '"Sound is no longer enabled. Choose another page or check Plugins."' ipc smoke readInstance window vgs.system notice
      park_pointer
      take "system-$1-sound-disabled"
      expect "the System window hides after the Sound shot" ok ipc shell hide window vgs.system
      expect_poll "the System window is gone after the Sound shot" hidden system_shown
      kill -- "-$devices_player_pid" 2>/dev/null || true
    fi
  fi
  if ships_plugin vgs.mouse; then
    expect "enabling vgs.mouse for its shot is allowed" ok ipc shell setPluginEnabled vgs.mouse true
    expect "System → Mouse summons" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
    expect_poll "System → Mouse is shown" '["vgs.mouse"]' window_panes
    park_pointer
    take "system-$1-mouse"
    take_mouse_overridden "$1"
    expect "the System window hides after Mouse" ok ipc shell hide window vgs.system
    expect_poll "the System window is gone after Mouse" hidden system_shown
    expect "disabling vgs.mouse after its shot is allowed" ok ipc shell setPluginEnabled vgs.mouse false
  fi
  if ships_plugin vgs.keyboard; then
    local keyboard_saved="$sandbox/shell-before-keyboard-shot.json"
    cp -- "$home/.config/vgshell/shell.json" "$keyboard_saved"
    python3 - "$home/.config/vgshell/shell.json" <<'PYKEYBOARD'
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.keyboard"), None)
if row is None:
    row = {"id": "vgs.keyboard"}
    rows.append(row)
row.update(layouts="us,de", variants=",nodeadkeys")
with open(path + ".tmp", "w") as out: json.dump(doc, out)
os.replace(path + ".tmp", path)
PYKEYBOARD
    expect "the keyboard shot configuration reloads" ok ipc shell reloadConfig
    expect "enabling Keyboard for its shot is allowed" ok ipc shell setPluginEnabled vgs.keyboard true
    expect "placing Keyboard for its shot is allowed" ok ipc shell setPluginPlaced vgs.keyboard true
    expect_poll "the keyboard shot has two layouts" '"us,de"' keyboard_shot_layouts
    expect "System Keyboard summons" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
    expect_poll "System Keyboard is mounted" '["vgs.keyboard"]' window_panes
    expect_poll "the Keyboard layout catalog is ready" '"ready"' keyboard_shot_catalog
    park_pointer
    take "system-$1-keyboard"
    # Read the section headings of the captured tree, including the
    # capitals in the before tree.
    local repeat_section="Key repeat" modifier_section="Modifier keys"
    ! tree_has shell/plugins/vgs.keyboard/KeyboardControls.qml 'title: "Modifier options"' || modifier_section="Modifier options"
    if tree_has shell/plugins/vgs.keyboard/KeyboardControls.qml 'title: "Key Repeat"'; then
      repeat_section="Key Repeat"
      modifier_section="Modifier Options"
    fi
    keyboard_shot_reveal "$repeat_section" "system-$1-keyboard-repeat"
    keyboard_shot_reveal "$modifier_section"
    # The open Modifier keys list gives a distinct frame even when the
    # whole pane fits.
    if keyboard_shot_modifier_list; then
      expect_poll "the Modifier keys list is open for its shot" true keyboard_shot_modifier_open
      take_posed "system-$1-keyboard-modifiers"
      type_keys -k Escape || fail "closing the Modifier keys list failed"
      expect_poll "the Modifier keys list is closed after its shot" false keyboard_shot_modifier_open
    else
      fail "opening the Modifier keys list failed"
    fi
    expect "System hides after the keyboard pane shot" ok ipc shell hide window vgs.system
    expect_poll "System is gone before the keyboard widget shot" hidden system_shown
    park_pointer
    take "system-$1-keyboard-widget"
    widget_right_click vgs.keyboard || fail "opening the Keyboard widget menu failed"
    expect_poll "the Keyboard widget menu is open for its shot" true ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuOpen
    local controls="Layouts and key repeat"
    ! tree_has shell/plugins/vgs.keyboard/Widget.qml '"Keyboard Controls"' || controls="Keyboard Controls"
    expect "the widget menu includes $controls, System settings, Readme and Settings" "[\"Hide\",\"$controls\",\"Keyboard Settings\",\"Readme\",\"Settings\"]" ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuEntries
    take "system-$1-keyboard-widget-menu"
    type_keys -k Home -k Down -k Return || fail "opening $controls from its widget menu failed"
    expect_poll "the widget action opens the typed Keyboard panel" '[["us", ""], ["de", "nodeadkeys"]]' keyboard_shot_panel_sources
    # A before tree's list is a DeviceList, whose row opens its menu.
    if tree_has shell/plugins/vgs.keyboard/KeyboardControls.qml "DeviceList {"; then
      expect "the panel takes source-list focus" '["DeviceRow","English (US)"]' ipc smoke activeFocusItem panel vgs.keyboard
      type_keys -M shift -k F10 -m shift || fail "opening the Keyboard input source menu failed"
    else
      expect "the panel takes the first source's menu button" '["IconButton","More actions for English (US)"]' ipc smoke activeFocusItem panel vgs.keyboard
      type_keys -k Return || fail "opening the Keyboard input source menu failed"
    fi
    expect_poll "the source menu opens with the Remove entry" True keyboard_shot_source_menu
    take "system-$1-keyboard-panel-menu"
    type_keys -k Escape || fail "closing the Keyboard input source menu failed"
    expect "$controls hides after its shot" ok ipc shell hide panel vgs.keyboard
    expect "disabling Keyboard after its shot is allowed" ok ipc shell setPluginEnabled vgs.keyboard false
    cp -- "$keyboard_saved" "$home/.config/vgshell/shell.json.tmp" && mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json"
    expect "the keyboard shot configuration restores" ok ipc shell reloadConfig
  fi
  if [[ $displays_on == true ]]; then
    expect "disabling vgs.displays after the System shots is allowed" ok ipc shell setPluginEnabled vgs.displays false
    rm -f -- "${home:?}/.local/state/vgshell/plugins/vgs.displays/assignments.json"
  fi
}

keyboard_shot_modifier_list() {
  local box x y row="Modifier keys"
  ! tree_has shell/plugins/vgs.keyboard/KeyboardControls.qml 'label: "Key changes"' || row="Key changes"
  box="$(ipc smoke scopedWindowGeometry window vgs.keyboard KeyboardRow "$row" Select Default)" || return 1
  read -r x y < <(at_centre "window:System Settings" "$box") || return 1
  hover "$((x - 1))" "$y" && click "$x" "$y"
}

keyboard_shot_modifier_open() { ipc smoke readMatchingDescendant window vgs.keyboard Select textRole label listOpen; }

keyboard_shot_panel_sources() { ipc smoke readDescendant panel vgs.keyboard KeyboardControls sources | py_reply 'import json,sys; print(json.dumps([[r["code"], r["variant"]] for r in json.load(sys.stdin)]))'; }

keyboard_shot_source_menu() { ipc smoke menus panel vgs.keyboard | py_reply 'import json,sys; menus=json.load(sys.stdin); print(any(m["opened"] and m["entries"] in (["Move down", "Remove"], ["Move down", "Use system layout", "Remove"]) for m in menus))'; }

keyboard_shot_reveal() { # SECTION [SCROLLED_SHOT]
  local at
  at="$(ipc smoke revealText window vgs.system SectionHeader "$1")" || { fail "the Keyboard section cannot be revealed"; return 1; }
  [[ $at == unscrolled || $at =~ ^[0-9]+([.][0-9]+)?$ ]] || { fail "the Keyboard section has no scroll position: $at"; return 1; }
  # An unscrolled pane or a zero position repeats the opening frame.
  if [[ $# -eq 2 && $at =~ [1-9] ]]; then take "$2"; fi
}

keyboard_shot_layouts() { hypr -j getoption input:kb_layout | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("str")))'; }

keyboard_shot_catalog() { ipc smoke statusValues vgs.keyboard | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("catalog", {}).get("state", "absent")))'; }
