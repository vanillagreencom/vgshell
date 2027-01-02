# The Glass section of System Settings: the real pane writes a surface's
# choice to shell.json `appearance.glassSurfaces` through capability
# `appearance`, its Checkbox reads the saved choice back, and the one deciding
# place hands the choice to the surface's glass. The real Style Select
# saves Clear and removes the override on Auto. The disposable copy omits
# each write. No pixel, timing or compositor glass is measured; reads use
# expect_poll's 200 ms interval.
# loads: shell/Hosts/PaneHost.qml shell/Hosts/AppWindow.qml shell/Core/Capabilities.qml shell/Core/Config.qml -- a startup file the row observes through the live pane and saved Appearance values
set -euo pipefail

glass_file="$home/.config/vgshell/shell.json"
glass_saved_copy="$sandbox/shell-before-glass.json"
glass_control="$home/.config/vgshell/plugins/vgs.glass"
glass_config_saved=false
glass_control_owned=false
glass_remove_control() {
  [[ $glass_control_owned == true ]] || return 0
  rm -rf -- "${glass_control:?}" || return
  glass_control_owned=false
}
glass_abandon() {
  local status=0
  glass_remove_control || status=1
  if [[ $glass_config_saved == true ]]; then user_config_restore "$glass_saved_copy" || status=1; fi
  return "$status"
}
smoke_row_abandon=(glass_abandon)
cp -- "$glass_file" "$glass_saved_copy"
glass_config_saved=true
glass_system_was="$(plugin_enabled vgs.system)" || fail "System Settings enablement is unreadable"
glass_pane_was="$(plugin_enabled vgs.glass)" || fail "the Glass pane's enablement is unreadable"
user_config_write python3 - "$glass_saved_copy" <<'GLASSDEFAULTS'
import json, sys
with open(sys.argv[1]) as saved:
    config = json.load(saved)
appearance = config.get("appearance", {})
for field in ("glassEnabled", "glassStyle", "glassSurfaces", "glassRememberedChoices"):
    appearance.pop(field, None)
print(json.dumps(config))
GLASSDEFAULTS
expect "the Glass defaults fixture reloads" ok ipc shell reloadConfig

glass_saved() { python3 -c 'import json,sys; print(json.dumps((json.load(open(sys.argv[1])).get("appearance") or {}).get("glassSurfaces")))' "$glass_file"; }
glass_check() { ipc smoke readMatchingDescendant window vgs.system Checkbox objectName "glass-$1" checked; }
glass_style() { ipc smoke readMatchingDescendant window vgs.system Select objectName glassStyle "${1:-currentText}"; }
glass_style_saved() {
  python3 -c 'import json,sys; a=json.load(open(sys.argv[1])).get("appearance") or {}; print(json.dumps(a["glassStyle"]) if "glassStyle" in a else "absent")' "$glass_file"
}
glass_style_readback() {
  local saved resolved
  saved="$(glass_style_saved)" && resolved="$(ipc smoke themeValue glassStyle)" || return 1
  printf '%s|%s\n' "$saved" "$resolved"
}
glass_assert_clear() {
  expect_poll "choosing Clear saves the override and sets the resolved Theme style" '"clear"|"clear"' glass_style_readback
}
glass_pick_style() { # Home for Auto, End for Clear
  ipc smoke revealScopedText window vgs.system FormRow 'Style' Select '' >/dev/null || return 1
  click_item 'scoped:System Settings' window vgs.glass FormRow 'Style' Select '' || return 1
  expect_poll "the Style Select opens" true glass_style listOpen
  [[ $(glass_style listOpen) == true ]] || return 1
  type_keys -k "$1" && type_keys -k Return || return 1
  expect_poll "the Style Select closes after the choice" false glass_style listOpen
}
glass_open() {
  expect "System Settings opens Glass" ok ipc shell summon window vgs.system '{"pane":"vgs.glass"}'
  expect_poll "Glass mounts in System Settings" '["vgs.glass"]' window_panes
  expect_poll "System Settings receives keyboard input" true window_keyboard vgs.system
  expect_poll "the surface list starts closed" false ipc smoke readMatchingDescendant window vgs.glass Disclosure text "Where glass appears" expanded
  click_in "window:System Settings" window vgs.glass NavigationRow "Where glass appears" || fail "the surface list did not open"
  expect_poll "the surface list opens" true ipc smoke readMatchingDescendant window vgs.glass Disclosure text "Where glass appears" expanded
}
glass_click_launcher() {
  ipc smoke revealScopedText window vgs.system FormRow 'Launcher' Checkbox '' >/dev/null || fail "the Launcher row is not reachable"
  click_item 'scoped:System Settings' window vgs.glass FormRow 'Launcher' Checkbox '' || fail "the Launcher checkbox does not take the click"
}

expect "System Settings enables" ok ipc shell setPluginEnabled vgs.system true
expect "Glass enables" ok ipc shell setPluginEnabled vgs.glass true
expect_poll "System Settings is enabled before opening it" True plugin_enabled vgs.system
expect_poll "the Glass pane is enabled before mounting it" True plugin_enabled vgs.glass
glass_open
expect_poll "the Style select shows Auto while no style is saved" '"Auto"' glass_style
glass_auto="$(ipc smoke themeValue scheme.mode)"
[[ $glass_auto == '"light"' || $glass_auto == '"dark"' ]] || fail "the Auto theme mode is unreadable: $glass_auto"
expect "Auto starts with no style override" "absent|$glass_auto" glass_style_readback
glass_before_error="$sandbox/glass-before-error.json"
cp -- "$glass_file" "$glass_before_error"
expected_errors+=('config: .*shell[.]json malformed:' 'glass: appearance refused: user-config=malformed path=')
user_config_write python3 - "$glass_before_error" <<'PY_GLASS_FILE'
import json, sys
with open(sys.argv[1]) as source:
    config = json.load(source)
config["plugins"] = 42
print(json.dumps(config))
PY_GLASS_FILE
expect_poll "the malformed file takes the notice keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "the settings notice did not dismiss"
expect_poll "the notice releases the keyboard" absent ipc smoke noticeKeyboardMode
glass_warning() { ipc smoke readMatchingDescendant window vgs.glass FormRow label "$1" warning; }
glass_error='"Not saved. Your settings file has an error, so VGS keeps the last working settings. Open settings file"'
glass_click_launcher
expect_poll "the Launcher row explains the failed choice" "$glass_error" glass_warning Launcher
glass_pick_style End || fail "the Style Select did not try the change"
expect_poll "the Style row explains the refused change" "$glass_error" glass_warning Style
expect "the earlier refusal leaves the Launcher row" '""' glass_warning Launcher
user_config_restore "$glass_before_error"
glass_file_state() { ipc shell listPlugins | py_reply 'import json,sys; print(json.load(sys.stdin)["config"]["user"])'; }
expect_poll "the settings file is readable again" loaded glass_file_state
glass_pick_style End || fail "the Style Select could not choose Clear"
glass_assert_clear
expect_poll "the retry clears the Style refusal" '""' glass_warning Style
expect_poll "the Style Select shows the saved Clear choice" '"Clear"' glass_style
glass_pick_style Home || fail "the Style Select could not choose Auto"
expect_poll "choosing Auto removes the override and restores the theme mode" "absent|$glass_auto" glass_style_readback
expect_poll "the Style Select shows Auto again" '"Auto"' glass_style
expect_poll "the Launcher row reads glass on by default" true glass_check launcher
expect "nothing is saved before a choice" null glass_saved
glass_click_launcher
expect_poll "the Launcher row writes its choice" '{"launcher": "off"}' glass_saved
expect_poll "the Launcher row reads the saved choice back" false glass_check launcher
glass_click_launcher
expect_poll "turning the Launcher row on again removes the default from the file" null glass_saved
expect "System Settings closes after the Glass rows" ok ipc shell hide window vgs.system

# Keep both controls intact but omit the settings writes from their handlers.
mkdir -- "$glass_control"
glass_control_owned=true
cp -R -- "$repo/shell/plugins/vgs.glass/." "$glass_control/"
python3 - "$glass_control/Pane.qml" <<'GLASSCONTROL'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
assert not path.is_symlink(), path
text = path.read_text()
for needle in ("root.choose(modelData, wanted);",
               'root.answer("glassStyle", root.write("glassStyle", wanted === "auto" ? undefined : wanted));'):
    assert text.count(needle) == 1, needle
    text = text.replace(needle, "void wanted;")
path.write_text(text)
GLASSCONTROL
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.glass')
rescan "the write-less Glass control is scanned"
glass_open
glass_click_launcher
expect "control: the write-less row leaves the file without the choice" null glass_saved
glass_pick_style End || fail "the control Style Select could not choose Clear"
glass_style_control() {
  (failures=0; behaviour_failures=0; glass_assert_clear >"$smoke_log_dir/glass-style-control.log"; echo "$failures")
}
expect "control: the write-less Style handler fails the same Clear assertion" 1 glass_style_control
expect "control: the file and resolved Theme still show Auto" "absent|$glass_auto" glass_style_readback
expect "System Settings closes after the Glass control" ok ipc shell hide window vgs.system
glass_remove_control
user_config_restore "$glass_saved_copy"
expect "the original configuration reloads" ok ipc shell reloadConfig
rescan "the production Glass page returns"
expect_poll "System Settings is in its original enabled state" "$glass_system_was" plugin_enabled vgs.system
expect_poll "the Glass pane is in its original enabled state" "$glass_pane_was" plugin_enabled vgs.glass
smoke_row_abandon=()
