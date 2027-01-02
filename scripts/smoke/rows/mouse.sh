# vgs.mouse maps pointer and touchpad settings through the Hyprland options
# layer. The row runs in the nested sandbox only. It enables the plugin,
# drives the pane's real pointer-speed slider through the probe geometry and
# a click, reads the nested Hyprland option, checks an untouched option, adds
# a user table of two keys after the VGS loading line, reads that the pane's
# value holds over it, that the pane holds the user's value, that the row
# alone shows a message under it, that the slider keeps its width and that
# the action is the link that ends the message in the pane and in the
# narrower flyout, clicks
# the row's one action and reads the setting gone, the user's value back, the
# pointer-speed label at the user's value and the keys on the row's slider,
# waits
# for Hyprland devices before checking the no-touchpad view and published
# status, reads the Click target and the scroll strip in Try it,
# clicks the bar widget to open the flyout through surfaces, changes
# the same slider from the keyboard, and installs a disposable vgs.mouse copy
# whose pane writes sensitivity with hyprctl instead of configure.set and
# sizes its Try it area from the Flickable's implicitHeight, which is 0.
#
# Control run on 2026-10-05, host cachy, through this row with
# hyprland-consent: the disposable vgs.mouse copy removed hyprland.options for
# sensitivity and made MouseControls.setValue run hyprctl eval for the slider.
# The same slider drove getoption to the requested value, but the generated
# layer held no vgs.mouse option section, so the row's real option contract
# check went red on that copy. The control expects that red result.
#
# Control runs on 2026-10-05, host cachy, through this row after the consent
# row, each on a source_tree copy of the shell. A copy whose
# MouseControls.useHyprlandValue calls no configure.unset failed the check
# that the action removes the saved sensitivity, reading it still saved,
# and getoption kept 0.55. A copy whose row line logic
# gives every row a line, whose FormRow never moves its action under the
# message and whose action hands the keys to no control failed "no row
# shows a message before the user table", read the flyout's message -10.95
# px wide beside an action 186.95 px wide, and read the keys on the action.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: bin/vgshell -- a load past a process the row runs, or a copy
# loads: shell/Core/HyprlandLayer.qml shell/Hosts/PaneHost.qml -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- loads past the mutation process the row runs
set -euo pipefail
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs[.]mouse')

mouse_file="$home/.config/vgshell/shell.json"
mouse_saved="$sandbox/shell-before-mouse.json"
mouse_hypr="$home/.config/hypr/hyprland.lua"
mouse_layer="$home/.local/state/vgshell/hypr/vgs.lua"
mouse_copy="$home/.config/vgshell/plugins/vgs.mouse"
cp -- "$mouse_file" "$mouse_saved"
hypr_lua_save mouse
mouse_system_was="$(plugin_enabled vgs.system)" || fail "vgs.system's enabled state is unreadable"
mouse_was="$(plugin_enabled vgs.mouse)" || fail "vgs.mouse's enabled state is unreadable"

mouse_option() { hypr -j getoption "$1" | py_reply 'import json,sys
v=json.load(sys.stdin)
value=v.get(sys.argv[1])
print(json.dumps([round(value, 6) if type(value) is float else value, v["set"]]))' "$2"; }
mouse_placed() { bar_widget_ids | py_reply 'import json,sys; print(any("vgs.mouse" in ids for ids in json.load(sys.stdin)))'; }
mouse_text_count() { ipc smoke itemTextCount window vgs.mouse "$1" "$2"; }
# Each visible, non-empty FormRow message is a hint directly under the
# row. List the types of controls in each such row as a JSON list.
mouse_messages() { ipc smoke descendantGeometry window vgs.mouse | py_reply '
import json, sys
items = json.load(sys.stdin)
def under(index, row):
    while index >= 0:
        if index == row:
            return True
        index = items[index]["parent"]
    return False
rows = [i["parent"] for i in items
        if i["displayedOwner"] and i.get("role") == "hint" and i["visible"] and i["words"]
        and i["parent"] >= 0 and items[i["parent"]].get("name") == "fieldRow"]
print(json.dumps([sorted({c["type"] for n, c in enumerate(items) if c["type"] in ("Slider", "Switch", "Select") and under(n, row)}) for row in rows]))'; }
# The user's own Hyprland value the Pointer speed row reads from the
# `hyprland` capability, `undefined` for none.
mouse_user_values() { ipc smoke readMatchingDescendant window vgs.mouse MouseRow label "Pointer speed" hyprlandConfigValue; }
# The text of the label beside the first drawn slider, the pointer speed's.
mouse_speed_label() { ipc smoke descendantGeometry window vgs.mouse | py_reply '
import json, sys
items = json.load(sys.stdin)
slider = next(i for i in items if i["type"] == "Slider" and i["visible"])
print(next(i["words"] for i in items if i["displayedOwner"] and not i["semanticLabel"] and i["parent"] == slider["parent"]))'; }
mouse_slider_width() { ipc smoke descendantGeometry window vgs.mouse | py_reply 'import json,sys; r=[i["box"][2] for i in json.load(sys.stdin) if i["type"] == "Slider" and i["visible"]]; print(r[0] if r else "absent")'; }
# The rows of the Mouse instance under HOST_KEY whose shown message draws
# the row's Use Hyprland value link, each as `ends` when the link ends
# the message's text, else that text, as a JSON list.
mouse_action_links() { ipc smoke itemValues "$1" vgs.mouse MouseRow hyprlandWords,messageItem.visible,messageItem.plain,messageItem.links | py_reply '
import json, sys
rows = []
for row in json.load(sys.stdin):
    links = [link for link in row["messageItem.links"] or [] if link["words"] == row["hyprlandWords"]]
    if row["messageItem.visible"] and links:
        rows.append("ends" if links[-1]["end"] == len(row["messageItem.plain"]) else row["messageItem.plain"])
print(json.dumps(rows))'; }
mouse_action_count() { mouse_action_links window | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
# Where the first drawn link of the Mouse instance under HOST_KEY stands in
# its row's message: `ends` when it ends the message, else the message.
mouse_action_place() { mouse_action_links "$1" | py_reply 'import json,sys; r=json.load(sys.stdin); print(r[0] if r else "absent")'; }
# One click on the Pointer speed row's Use Hyprland value link.
mouse_click_action() {
  local message words
  message="$(ipc smoke readMatchingDescendant window vgs.mouse MouseRow label "Pointer speed" warning | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  words="$(ipc smoke readMatchingDescendant window vgs.mouse MouseRow label "Pointer speed" hyprlandWords | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  click_link "System Settings" vgs.mouse "$message" "$words"
}
# The sensitivity the user file holds for Mouse in its plugins row,
# `absent` when the row gives none.
mouse_saved_sensitivity() {
  python3 -c 'import json,sys
config = json.load(open(sys.argv[1]))
rows = [r for r in config.get("plugins", []) if r.get("id") == "vgs.mouse"] or [{}]
# The slider adds 0.05 steps in binary floating point. Ignore only the
# rounding residue, retaining the actual setting and any missing value.
values = [r.get("sensitivity", "absent") for r in rows]
print(json.dumps([round(v, 6) if type(v) is float else v for v in values]))' "$mouse_file"
}
mouse_layer_mentions() { if grep -qF -- "$1" "$mouse_layer"; then echo yes; else echo no; fi; }
mouse_status_published() { ipc smoke statusValues vgs.mouse | py_reply 'import json,sys; d=json.load(sys.stdin).get("devices"); print("ok" if isinstance(d, dict) and d.get("hasTouchpad") is False and isinstance(d.get("devices"), list) else "bad")'; }
mouse_slider_point() {
  local window rail
  if ! window="$(surface_box "window:System Settings")" || [[ $window != \[* ]]; then
    printf 'mouse_slider_point: System Settings window: %s\n' "$window" >&2
    return 1
  fi
  if ! rail="$(ipc smoke itemValues window vgs.mouse Slider visible,leftPadding,availableWidth,handle.width)" || [[ $rail != \[* ]]; then
    printf 'mouse_slider_point: slider readings: %s\n' "$rail" >&2
    return 1
  fi
  # Slider.qml moves the handle centre over the available width less the handle.
  ipc smoke descendantGeometry window vgs.mouse | py_reply '
import json, sys
window, rails = map(json.loads, sys.argv[1:3])
rail = next(i for i in rails if i["visible"])
x, y, _, height = next(i["box"] for i in json.load(sys.stdin) if i["type"] == "Slider" and i["visible"])
handle = rail["handle.width"]
travel = rail["availableWidth"] - handle
assert travel > 0 and height > 0
centre = x + rail["leftPadding"] + handle / 2 + travel * float(sys.argv[3])
print(round(window[0] + centre), round(window[1] + y + height / 2))' "$window" "$rail" "$1"
}
mouse_widget_point() { local rect; rect="$(ipc smoke instanceGeometry "$(bar_key)" vgs.mouse)" && at_centre vgs:bar "$rect"; }
mouse_focus() { ipc smoke activeFocusItem window vgs.mouse; }
mouse_contract() {
  local want="$1" got layer
  got="$(mouse_option input:sensitivity float)" || return
  layer="$(mouse_layer_mentions 'vgs.mouse 0.1.0: input options its settings set')" || return
  [[ $got == "$want" && $layer == yes ]] && echo ok || printf 'option=%s layer=%s\n' "$got" "$layer"
}
mouse_panel_built() { ipc shell built | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin).get("panel", []) if r["id"] == "vgs.mouse"))'; }
# The Click target and its scroll strip must share a row. The bad copy
# sets the strip height from the Flickable's empty implicit height.
mouse_try_it() { ipc smoke descendantGeometry window vgs.mouse | py_reply '
import json, sys
items = json.load(sys.stdin)
target = next((i for i in items if i["type"] == "Button" and str(i.get("text") or "").startswith("Click ")), None)
if not target:
    print("absent"); sys.exit(0)
strip = next((i for i in items if i["type"] == "ScrollArea" and i["parent"] == target["parent"]), None)
if not strip:
    print("absent"); sys.exit(0)
a, t = strip["box"], target["box"]
# A zero-height child has no position in the Row. Check the surviving
# target independently, and require alignment when the strip has height.
drawn = target["visible"] and t[2] > 0 and t[3] > 0
beside = t[0] + t[2] <= a[0] and abs((t[1] + t[3] / 2) - (a[1] + a[3] / 2)) <= 1
print(json.dumps([a[3] > 0, drawn and (a[3] == 0 or beside)]))'; }

expect "enabling the System window is allowed" ok ipc shell setPluginEnabled vgs.system true
expect "enabling Mouse is allowed" ok ipc shell setPluginEnabled vgs.mouse true
expect_poll "the Mouse widget is placed in the bar" True mouse_placed
expect_poll "the Mouse pane can be summoned" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
expect_poll "the Mouse pane is mounted" '["vgs.mouse"]' window_panes
expect_poll "Acceleration draws its Select" 0 ipc smoke readMatchingDescendant window vgs.mouse Select model Adaptive,Flat currentIndex
expect_poll "Hyprland devices are read before Mouse checks touchpads" true ipc smoke readInstance service vgs.mouse devicesRead
expect_poll "the sandbox has no touchpad section" 0 mouse_text_count SectionHeader Touchpad
expect_poll "the Mouse service publishes its status value" ok mouse_status_published
expect_poll "Try it draws the Click target beside its scroll strip" '[true, true]' mouse_try_it

# System Settings supplies the real parent-width bindings. The same reader
# must reject a visible slider whose width the probe sets past its token.
mouse_input_widths() {
  ipc smoke descendantGeometry window vgs.mouse | py_reply '
import json, math, sys
rows = json.load(sys.stdin)
field_min, field_max = map(float, sys.argv[1:])
def maximum(row):
    if row.get("minimumWidth", 0) >= field_min:
        at = row["parent"]
        while at >= 0:
            if rows[at].get("name") == "fieldRow":
                if rows[at].get("labelColumn"): return field_max
                break
            at = rows[at]["parent"]
    return row["maximumWidth"]
inputs = [(row, maximum(row)) for row in rows if row["visible"] and "maximumWidth" in row and row["box"][2] > 0]
if not any(row["type"] == "Slider" for row, _ in inputs):
    print("missing")
elif any(not math.isfinite(limit) or limit <= 0 for _, limit in inputs):
    print("unbounded")
elif any(row["box"][2] > limit for row, limit in inputs):
    print("oversized")
else:
    print("bounded")' "$mouse_input_min" "$mouse_input_max"
}
mouse_wide_window() {
  ipc smoke instanceGeometry window vgs.system | py_reply 'import json,sys; r=json.load(sys.stdin); print(r[2] > 2 * float(sys.argv[1]))' "$mouse_input_max"
}
mouse_theme="$home/.config/vgshell/theme.json"
mouse_theme_was="$(ipc smoke themeValue size.window.width)" || fail "the window width token is unreadable"
mouse_theme_present=false
if [[ -f $mouse_theme ]]; then
  mouse_theme_present=true
  cp -- "$mouse_theme" "$sandbox/mouse-theme.json"
fi
expect "the Mouse pane closes before the wide window" ok ipc shell hide window vgs.system
python3 - "$mouse_theme" <<'PYWIDTH'
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path)) if os.path.exists(path) else {"schemaVersion": 1, "name": "wide-inputs", "tokens": {}}
doc.setdefault("tokens", {}).setdefault("size", {}).setdefault("window", {})["width"] = 2000
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PYWIDTH
expect_poll "the wide window token is published" 2000 ipc smoke themeValue size.window.width
mouse_input_min="$(ipc smoke themeValue field.minWidth)" || fail "the input minimum is unreadable"
mouse_input_max="$(ipc smoke themeValue field.maxWidth)" || fail "the input maximum is unreadable"
mouse_input_oversize="$(python3 -c 'import sys; print(int(float(sys.argv[1])) + 4)' "$mouse_input_max")" || fail "the oversized width is unreadable"
expect "the Mouse page opens in wide Settings" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
expect_poll "wide Settings mounts Mouse" '["vgs.mouse"]' window_panes
geometry expect_poll "Settings is wider than twice the input maximum" True mouse_wide_window
expect_poll "every visible Mouse input in wide Settings respects its maximum" bounded mouse_input_widths
expect "control: the probe renders an oversized slider" "$mouse_input_oversize" ipc smoke forceInputWidth window vgs.system Slider "$mouse_input_oversize"
expect "control: the wide Settings check rejects an oversized rendered slider" oversized mouse_input_widths
expect "the oversized control window closes" ok ipc shell hide window vgs.system
if "$mouse_theme_present"; then
  cp -- "$sandbox/mouse-theme.json" "$mouse_theme.tmp" && mv -T -- "$mouse_theme.tmp" "$mouse_theme"
else
  rm -f -- "${mouse_theme:?}"
fi
expect_poll "the window width token returns to its row start" "$mouse_theme_was" ipc smoke themeValue size.window.width
expect "the Mouse pane reopens after the width control" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
expect_poll "the Mouse pane is mounted after the width control" '["vgs.mouse"]' window_panes
expect_poll "one System Settings window is mapped after the width control" 1 window_count "System Settings"

# Three quarters of the pointer-speed range [-1, 1] is +0.5.
mouse_click_option='[0.5, true]'
read -r sx sy < <(mouse_slider_point 0.75) || fail "the Mouse pointer-speed slider has no box"
hover "$sx" "$sy" || fail "hovering the Mouse pointer-speed slider failed"
click "$sx" "$sy" || fail "clicking the Mouse pointer-speed slider failed"
expect_poll "a pane write reaches nested Hyprland sensitivity" "$mouse_click_option" mouse_option input:sensitivity float
expect "an untouched natural-scroll option keeps Hyprland's default" '[false, false]' mouse_option input:natural_scroll bool
expect "the layer writes no untouched natural-scroll option" no mouse_layer_mentions natural_scroll
expect_poll "the Mouse layer records the sensitivity option" ok mouse_contract "$mouse_click_option"

expect "the user file holds the pane's sensitivity in the plugins row" '[0.5]' mouse_saved_sensitivity
expect "no row offers the user's Hyprland value while the user's config sets none" 0 mouse_action_count
mouse_width="$(mouse_slider_width)" || fail "the Mouse pointer-speed slider's width is unreadable"
expect "no row shows a message before the user table" '[]' mouse_messages
expect "the pane holds no user value before the user table" undefined mouse_user_values
printf '%s\n' 'hl.config({ input = { accel_profile = "flat", sensitivity = -0.5 } })' >>"$mouse_hypr"
expect "the nested instance reloads with the user Mouse table" ok hypr reload config-only
expect_poll "the pane's sensitivity holds over the user Mouse table" "$mouse_click_option" mouse_option input:sensitivity float
expect_poll "the user's other key of that table keeps the user's value" '["flat", true]' mouse_option input:accel_profile str
expect_poll "the pane holds the user's value of the pointer speed" -0.5 mouse_user_values
expect_poll "the pointer speed row alone shows a message under it" '[["Slider"]]' mouse_messages
expect "the message leaves the pointer-speed slider its width" "$mouse_width" mouse_slider_width
expect_poll "the pointer speed row alone offers the user's Hyprland value" 1 mouse_action_count
expect "the pane draws the action as the link that ends its message" ends mouse_action_place window
expect "the Mouse pane closes before the flyout's action is read" ok ipc shell hide window vgs.system
read -r fx fy < <(mouse_widget_point) || fail "the Mouse widget has no box before the action's flyout reading"
hover "$fx" "$fy" || fail "hovering the Mouse widget before the action's flyout reading failed"
click "$fx" "$fy" || fail "clicking the Mouse widget before the action's flyout reading failed"
expect_poll "the widget opens its flyout while the user's value stands" 1 mouse_panel_built
expect_poll "the narrower flyout draws the action as the link that ends its message" ends mouse_action_place panel
expect "hiding the flyout after the action's reading is allowed" ok ipc shell hide panel vgs.mouse
expect_poll "the flyout is gone after the action's reading" 0 mouse_panel_built
expect_poll "the Mouse pane opens again for the action" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
expect_poll "the Mouse pane is mounted again for the action" '["vgs.mouse"]' window_panes
expect_poll "the reopened pane offers the user's Hyprland value" 1 mouse_action_count
mouse_click_action || fail "clicking the Mouse action's link failed"
expect_poll "the action removes the setting from the plugins row" '["absent"]' mouse_saved_sensitivity
expect_poll "the action leaves the keys on the row's slider" '["Slider",null]' mouse_focus
expect_poll "with the setting gone getoption reads the user's value again" '[-0.5, true]' mouse_option input:sensitivity float
expect_poll "with the setting gone the pointer speed row reads the user's value" '-0.5' mouse_speed_label
expect_poll "the layer writes no Mouse option once the setting is gone" no mouse_layer_mentions 'vgs.mouse 0.1.0: input options its settings set'
expect_poll "no row offers the user's Hyprland value once VGS sets none" 0 mouse_action_count
expect_poll "no row shows a message once VGS sets none" '[]' mouse_messages
expect_poll "the pane holds no user value once VGS sets none" undefined mouse_user_values
hypr_lua_restore mouse || fail "hyprland.lua is put back after the Mouse override read"
expect "the nested instance reloads without the Mouse override line" ok hypr reload config-only

expect "the Mouse pane closes before the widget flyout" ok ipc shell hide window vgs.system
read -r wx wy < <(mouse_widget_point) || fail "the Mouse widget has no box"
hover "$wx" "$wy" || fail "hovering the Mouse widget failed"
click "$wx" "$wy" || fail "clicking the Mouse widget failed"
expect_poll "the widget opens its flyout through surfaces" 1 mouse_panel_built
expect "hiding the Mouse flyout is allowed" ok ipc shell hide panel vgs.mouse
expect_poll "the Mouse flyout is gone after hide" 0 mouse_panel_built

expect "the Mouse pane opens for keyboard control" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
expect_poll "the Mouse pane is mounted for keyboard control" '["vgs.mouse"]' window_panes
expect_poll "the keyboard starts on the pointer speed slider" '["Slider",null]' mouse_focus
type_keys -k Home || fail "Home on the Mouse pointer-speed slider failed"
expect_poll "Home on the slider writes -1" '[-1.0, true]' mouse_option input:sensitivity float
type_keys -k End || fail "End on the Mouse pointer-speed slider failed"
expect_poll "End on the slider writes 1" '[1.0, true]' mouse_option input:sensitivity float

# Keep the pane open while the malformed file takes the keyboard. Dismiss
# its notice before changing the slider, then follow the row's own link.
mouse_before_error="$sandbox/mouse-before-error.json"
cp -- "$mouse_file" "$mouse_before_error"
expected_errors+=('config: .*shell[.]json malformed:' 'mouse: configure refused: user-config=malformed path=')
mouse_file_state() { ipc shell listPlugins | py_reply 'import json,sys; print(json.load(sys.stdin)["config"]["user"])'; }
mouse_refusal() { ipc smoke readMatchingDescendant window vgs.mouse MouseRow label "Pointer speed" warning; }
mouse_error_words="Not saved. Your settings file has an error, so VGS keeps the last working settings. Open settings file"
user_config_write python3 - "$mouse_before_error" <<'PY_MOUSE_FILE'
import json, sys
with open(sys.argv[1]) as source:
    config = json.load(source)
config["plugins"] = 42
print(json.dumps(config))
PY_MOUSE_FILE
expect_poll "the malformed file takes the notice keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "the settings notice did not dismiss"
expect_poll "the notice releases the keyboard" absent ipc smoke noticeKeyboardMode
expect_poll "the pointer speed slider has the keys again" '["Slider",null]' mouse_focus
type_keys -k Home || fail "the slider did not try the refused change"
expect_poll "the pointer speed row explains the refusal" "\"$mouse_error_words\"" mouse_refusal
expect_poll "only the pointer speed row shows a refusal" '[["Slider"]]' mouse_messages
expect "the refused change keeps the slider width" "$mouse_width" mouse_slider_width
expect "the refused write leaves sensitivity in place" '[1.0, true]' mouse_option input:sensitivity float
terminal_stand_in
terminal_ready "the Mouse settings file editor"
forget_record
click_link "System Settings" vgs.mouse "$mouse_error_words" "Open settings file" || fail "the Mouse settings link did not take the click"
expect_poll "the Mouse link opens the user's settings file" "$(words core/edit "$core_vgshell" edit vgshell/shell.json)" recorded_tail
expect_run_end "the Mouse settings editor ends" core/edit
user_config_restore "$mouse_before_error"
expect_poll "the settings file is readable again" loaded mouse_file_state
read -r sx sy < <(mouse_slider_point 0.75) || fail "the pointer speed slider has no box after the editor"
hover "$sx" "$sy" && click "$sx" "$sy" || fail "the slider could not retry"
expect_poll "the retry saves the new speed" "$mouse_click_option" mouse_option input:sensitivity float
expect_poll "the retry clears the refusal" '""' mouse_refusal
expect_poll "the normal row has no added message" '[]' mouse_messages
expect "the normal row keeps its width" "$mouse_width" mouse_slider_width

# Start the control at a different speed from its own three-quarter click.
expect_poll "the retry leaves the keys on the pointer speed slider" '["Slider",null]' mouse_focus
type_keys -k End || fail "End on the pointer speed slider after the retry failed"
expect_poll "End restores sensitivity before the direct-hyprctl control" '[1.0, true]' mouse_option input:sensitivity float

expect "disabling Mouse before the direct-hyprctl control is allowed" ok ipc shell setPluginEnabled vgs.mouse false
expect_poll "the Mouse layer option leaves before the direct-hyprctl control" no mouse_layer_mentions 'vgs.mouse 0.1.0: input options its settings set'

if ! copy_tree mouse-direct-transport ||
  ! python3 -B "$repo/scripts/smoke/mutate.py" mouse-direct-transport "$sandbox"; then
  fail "the direct-transport Mouse control could not prepare its copy"
  return 1
fi
mouse_control_module="$sandbox/tree-mouse-direct-transport/shell/plugins/vgs.mouse"
if ! python3 - "$mouse_control_module/manifest.json" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
assert not path.is_symlink(), path
document = json.loads(path.read_text())
document["hyprland"]["options"].pop("sensitivity")
path.write_text(json.dumps(document))
PY
then
  fail "the direct-transport Mouse control could not prepare its manifest"
  return 1
fi
ln -sT -- "$mouse_control_module" "$mouse_copy" ||
  { fail "the direct-transport Mouse control could not be published"; return 1; }
smoke_row_abandon=(release_plugin_control vgs.mouse "$mouse_control_module")
rescan "rescan discovers the bad Mouse control copy"
expect "enabling the bad Mouse control copy is allowed" ok ipc shell setPluginEnabled vgs.mouse true
expect_poll "the bad Mouse control copy is enabled" True plugin_enabled vgs.mouse
expect "the bad Mouse pane opens for the control" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
expect_poll "the bad Mouse pane is mounted for the control" '["vgs.mouse"]' window_panes
expect_poll "one System Settings window is mapped for the Mouse control" 1 window_count "System Settings"
expect_poll "control: the bad copy keeps the target but its scroll strip has zero height" '[false, true]' mouse_try_it
read -r cx cy < <(mouse_slider_point 0.75) || fail "the bad Mouse pointer-speed slider has no box"
hover "$cx" "$cy" || fail "hovering the bad Mouse pointer-speed slider failed"
click "$cx" "$cy" || fail "clicking the bad Mouse pointer-speed slider failed"
# The transport control keeps the slider layout and uses the same click
# fraction as the shipped pane, so Hyprland should receive the same value.
expect_poll "control: the bad copy's direct hyprctl write reaches Hyprland" "$mouse_click_option" mouse_option input:sensitivity float
if [[ $(mouse_contract "$mouse_click_option") == ok ]]; then
  fail "control: direct hyprctl copy satisfied the layer-backed Mouse contract"
else
  ok "control: direct hyprctl copy turns the layer-backed Mouse contract red"
fi
expect "hiding the bad Mouse pane is allowed" ok ipc shell hide window vgs.system
release_plugin_control vgs.mouse "$mouse_control_module"
smoke_row_abandon=()
rescan "rescan removes the bad Mouse control copy"

cp -- "$mouse_saved" "$mouse_file.next" && mv -T -- "$mouse_file.next" "$mouse_file"
expect "the configuration reloads as the row found it" ok ipc shell reloadConfig
expect_poll "vgs.system's enablement is as the row found it" "$mouse_system_was" plugin_enabled vgs.system
expect_poll "vgs.mouse's enablement is as the row found it" "$mouse_was" plugin_enabled vgs.mouse
expect_poll "the Mouse option leaves Hyprland" '[0.0, false]' mouse_option input:sensitivity float
