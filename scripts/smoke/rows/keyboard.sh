# vgs.keyboard's real editor, layer options and bar click in the nested
# sandbox. The direct-hyprctl widget control changes the keymap but fails
# the widget's source contract: only the core owns the transport.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/Core/HyprlandLayer.qml shell/Hosts/SummonPopup.qml shell/Ui/layout/SurfaceHeight.qml shell/Hosts/SummonLayer.qml -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py -- loads past the mutation process the row runs
# loads: shell/Core/Compositor.qml shell/Core/HyprlandState.qml shell/plugins/vgs.keyboard/Service.qml -- loads past the mutation process the row runs
set -euo pipefail
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs[.]keyboard')
keyboard_file="$home/.config/vgshell/shell.json"
keyboard_saved="$sandbox/shell-before-keyboard.json"
keyboard_control_source=
cp -- "$keyboard_file" "$keyboard_saved"
keyboard_option() { hypr -j getoption "$1" | py_reply 'import json,sys; value=json.load(sys.stdin).get(sys.argv[1]); print(json.dumps("" if value == "[[EMPTY]]" else value))' "$2"; }
keyboard_keymaps() { hypr -j devices | py_reply 'import json,sys; print(json.dumps(sorted({k["active_keymap"] for k in json.load(sys.stdin).get("keyboards", [])})))'; }
keyboard_sources() { ipc smoke readDescendant window vgs.keyboard KeyboardControls sources | py_reply 'import json,sys; print(json.dumps([[r["code"], r["variant"]] for r in json.load(sys.stdin)]))'; }
keyboard_active_code() { ipc smoke readInstance "$(bar_key)" vgs.keyboard active | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("code", "")))'; }
keyboard_active_fields() { ipc smoke statusValues vgs.keyboard | py_reply 'import json,sys; row=json.load(sys.stdin).get("active", {}); print(json.dumps([row.get("code"),row.get("name"),row.get("count")]))'; }
keyboard_service_index() { ipc smoke readInstance service vgs.keyboard devices | py_reply 'import json,sys; value=json.load(sys.stdin); rows=[] if value is None else value.get("keyboards", []); print(next((r["activeLayoutIndex"] for r in rows if r["main"]), "absent"))'; }
keyboard_event_fields() { ipc smoke readInstance service vgs.keyboard layoutEvent | py_reply 'import json,sys; row=json.load(sys.stdin); print(json.dumps(None if row is None else [row["code"],row["name"],row["layouts"],row["variants"]]))'; }
keyboard_panels() { ipc shell built | py_reply 'import json,sys; print(sum(r["id"] == "vgs.keyboard" for r in json.load(sys.stdin).get("panel", [])))'; }
# A built pane can have item focus before its window receives the seat.
# Wait on the activated window, not on the editor's remembered focus.
keyboard_wait() {
  local held="unreadable" panel="unreadable" active="unreadable" holder="unknown"
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    if held="$(window_keyboard vgs.system)" && [[ $held == true ]]; then return 0; fi
    sleep 0.2
  done
  panel="$(ipc smoke windowFocused panel vgs.keyboard)" || panel=unreadable
  active="$(active_window)" || active=unreadable
  if [[ $panel == true ]]; then holder=panel:vgs.keyboard; else holder="active-window:$active"; fi
  fail "keyboard-input: status=timeout target=window:vgs.system holder=$holder window_keyboard=$held panel_keyboard=$panel"
  return 1
}
keyboard_editor_keys() {
  # Only the panel control binds this mode for its input attempt.
  if [[ ${keyboard_input_mode:-wait} != omit-wait ]]; then
    keyboard_wait || return 1
  fi
  type_keys "$@" || { fail "keyboard-input: status=type-failed target=window:vgs.system"; return 1; }
}
# These logs hold expected failures from subshell controls, whose
# assertions passed; the mark tells a log reader them from the row's own.
keyboard_control_log() {
  sed 's/^/  CONTROL  /'
}
keyboard_right_click() {
  local box x y
  box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.keyboard)" || return 1
  [[ $box == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$box") || return 1
  hover "$((x - 1))" "$y" && right_click "$x" "$y"
}
keyboard_controls_activate() {
  local index keyboard_index
  index="$(ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuEntries | py_reply 'import json,sys; rows=json.load(sys.stdin); print(rows.index("Layouts and key repeat") if "Layouts and key repeat" in rows else -1)')" || return 1
  [[ $index =~ ^[0-9]+$ ]] || return 1
  type_keys -k Home || return 1
  for ((keyboard_index=0; keyboard_index<index; keyboard_index++)); do type_keys -k Down || return 1; done
  type_keys -k Return
}
keyboard_panel_sources() { ipc smoke readDescendant panel vgs.keyboard KeyboardControls sources | py_reply 'import json,sys; print(json.dumps([[r["code"], r["variant"]] for r in json.load(sys.stdin)]))'; }
keyboard_catalog() { ipc smoke statusValues vgs.keyboard | py_reply 'import json,sys; print(json.load(sys.stdin).get("catalog", {}).get("state", "absent"))'; }
keyboard_saved_value() {
  cat -- "$keyboard_file" | py_reply 'import json,sys
doc=json.load(sys.stdin)
entries=[r for r in doc.get("plugins", []) if r.get("id") == "vgs.keyboard"] or [{}]
print(json.dumps([r.get(sys.argv[1], "absent") for r in entries]))' "$1"
}
keyboard_focus() {
  for _ in $(seq 1 40); do
    [[ $(ipc smoke readMatchingDescendant window vgs.keyboard "$1" "${3:-objectName}" "$2" activeFocus) == true ]] && return 0
    keyboard_editor_keys -k Tab || return 1
  done
  fail "keyboard-input: status=control-unreachable type=$1 object=$2"
  return 1
}
# Select through its real closed-list key path. The model identifies the
# requested entry; Home and Down activate its normal user handlers.
keyboard_pick() {
  local index keyboard_index
  index="$(ipc smoke readMatchingDescendant window vgs.keyboard Select "${4:-objectName}" "$1" model | py_reply 'import json,sys
rows=json.load(sys.stdin)
want=sys.argv[2]
print(next((i for i,row in enumerate(rows) if row.get(sys.argv[1]) == want), "absent"))' "$2" "$3")" || { fail "keyboard-input: status=choices-unreadable control=$1"; return 1; }
  [[ $index =~ ^[0-9]+$ ]] || { fail "keyboard-input: status=choice-absent control=$1 value=$3"; return 1; }
  keyboard_focus Select "$1" "${4:-objectName}" || return 1
  keyboard_editor_keys -k Home || return 1
  for ((keyboard_index=0; keyboard_index<index; keyboard_index++)); do keyboard_editor_keys -k Down || return 1; done
}
keyboard_system_layout="$(keyboard_option input:kb_layout str)"
keyboard_system_variant="$(keyboard_option input:kb_variant str)"
keyboard_input_options() {
  local option
  for option in kb_layout kb_variant kb_options repeat_rate repeat_delay; do
    case "$option" in repeat_*) keyboard_option "input:$option" int || return 1;;
      *) keyboard_option "input:$option" str || return 1;; esac
  done
}
keyboard_saved_options="$(keyboard_input_options)"
keyboard_release_control() {
  [[ -n $keyboard_control_source ]] || return 0
  release_plugin_control vgs.keyboard "$keyboard_control_source" || return
  keyboard_control_source=
}
# The row shares its sandbox with later rows, including after a timeout.
# Its saved file and input options belong to the same cleanup path.
keyboard_restore() {
  local status=0
  expect "Keyboard closes its System window during restore" ok ipc shell hide window vgs.system || status=1
  expect "Keyboard closes its panel during restore" ok ipc shell hide panel vgs.keyboard || status=1
  expect_poll "Keyboard leaves no System window during restore" 0 window_count 'System Settings' || status=1
  expect_poll "Keyboard leaves no panel during restore" 0 keyboard_panels || status=1
  expect_poll "Keyboard unmaps its panel during restore" 0 layer_count vgs:panel || status=1
  if [[ -n $keyboard_control_source ]]; then
    if keyboard_release_control; then
      rescan "rescan removes the abandoned Keyboard control" || status=1
    else
      fail "keyboard-restore: status=control-release-failed"
      status=1
    fi
  fi
  if ! cp -- "$keyboard_saved" "$keyboard_file.tmp" || ! mv -T -- "$keyboard_file.tmp" "$keyboard_file"; then
    fail "keyboard-restore: status=file-failed"
    return 1
  fi
  expect "Keyboard restores the row's configuration" ok ipc shell reloadConfig || status=1
  expect "Keyboard reloads its starting system options" ok hypr reload config-only || status=1
  expect_poll "Keyboard restores its starting input options" "$keyboard_saved_options" keyboard_input_options || status=1
  return "$status"
}
keyboard_transport_contract() {
  python3 -B - "$source_repo/scripts" "$1/Widget.qml" <<'PY'
import pathlib, re, sys
sys.path.insert(0, sys.argv[1])
from qml_source import blank_comments

source = blank_comments(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
capability = r"""\bshell\s*\.\s*hyprland\s*\.\s*switchKeyboardLayout\s*\(\s*["']next["']\s*\)"""
print("ok" if "hyprctl" not in source and re.search(capability, source) else "direct")
PY
}
keyboard_set_sources() {
  python3 - "$keyboard_file" "$1" "$2" <<'PY'
import json, os, sys
path, layouts, variants = sys.argv[1:]
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.keyboard"), None)
if row is None:
    row = {"id":"vgs.keyboard"}
    rows.append(row)
row.update(layouts=layouts, variants=variants)
with open(path + ".tmp", "w") as out: json.dump(doc, out)
os.replace(path + ".tmp", path)
PY
}
expect "enabling Keyboard is allowed" ok ipc shell setPluginEnabled vgs.keyboard true
expect "placing Keyboard is allowed" ok ipc shell setPluginPlaced vgs.keyboard true
expect "enabling System for Keyboard is allowed" ok ipc shell setPluginEnabled vgs.system true
expect_poll "the Keyboard catalog is complete" ready keyboard_catalog
keyboard_set_sources us ''
expect "the keyboard configuration reloads" ok ipc shell reloadConfig
expect_poll "one source reaches Hyprland" '"us"' keyboard_option input:kb_layout str
expect_poll "one source hides the widget" false ipc smoke readInstance "$(bar_key)" vgs.keyboard visible
keyboard_set_sources us,de ',nodeadkeys'
expect "the second source configuration reloads" ok ipc shell reloadConfig
expect_poll "the second source reaches Hyprland" '"us,de"' keyboard_option input:kb_layout str
expect_poll "the aligned variants reach Hyprland" '",nodeadkeys"' keyboard_option input:kb_variant str
expect_poll "two sources show the widget" true ipc smoke readInstance "$(bar_key)" vgs.keyboard visible
expect_poll "the initial keymap is English" '["English (US)"]' keyboard_keymaps
expect_poll "the initial widget code is US" '"US"' keyboard_active_code
expect "the shipped widget uses the core transport" ok keyboard_transport_contract "$repo/shell/plugins/vgs.keyboard"
# A previous row can leave Hyprland's remembered group at 1 across reload.
# Prime group 0 so this frozen-read fixture tests a received German event.
expect "the event fixture primes the initial source" ok hypr switchxkblayout all 0
expect_poll "the event fixture has no pending source" null keyboard_event_fields
printf 'keyboard-event-state before=%s\n' "$(ipc smoke readInstance service vgs.keyboard layoutEvent)"
hypr -j devices >"$sandbox/keyboard-event-devices.json"
python3 - "$shim" "$sandbox/keyboard-event-devices.json" <<'PYSTALE'
import pathlib, shlex, sys
shim = pathlib.Path(sys.argv[1])
snapshot = shlex.quote(sys.argv[2])
real = shlex.quote(str(shim / "hyprctl.real"))
(shim / "hyprctl.keyboard-stale").write_text('#!/usr/bin/env bash\nif [[ ${1-} == -j && ${2-} == devices ]]; then\n  cat -- ' + snapshot + '\nelse\n  exec ' + real + ' "$@"\nfi\n')
(shim / "hyprctl.keyboard-stale").chmod(0o755)
PYSTALE
shim_hyprctl keyboard-stale
click_item "$(bar_key)" vgs.keyboard BarItem US || fail "clicking the Keyboard widget failed"
expect_poll "the widget click switches the real keymap" '["German (no dead keys)"]' keyboard_keymaps
expect_poll "the widget follows the active code" '"DE"' keyboard_active_code
expect "the event arrives before the devices read changes" 0 keyboard_service_index
expect_poll "the event keeps the code and name together" '["DE", "German (no dead keys)", 2]' keyboard_active_fields
expect "the event identifies the configured source" '["DE", "German (no dead keys)", "us,de", ",nodeadkeys"]' keyboard_event_fields
printf 'keyboard-event-state after=%s devices=%s\n' "$(ipc smoke readInstance service vgs.keyboard layoutEvent)" "$(ipc smoke readInstance service vgs.keyboard devices)"
shim_hyprctl real
rm -- "${shim:?}/hyprctl.keyboard-stale"
keyboard_right_click || fail "right clicking Keyboard failed"
expect_poll "the Keyboard widget menu opens" true ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuOpen
expect "the widget keeps both Layouts and key repeat, System settings and Readme" '["Hide","Layouts and key repeat","Keyboard Settings","Readme","Settings"]' ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuEntries
keyboard_controls_activate || fail "activating Layouts and key repeat failed"
expect_poll "the menu action builds the typed Keyboard panel" '[["us", ""], ["de", "nodeadkeys"]]' keyboard_panel_sources
expect "the opened panel has the Keyboard title" '"Keyboard"' ipc smoke readDescendant panel vgs.keyboard Pane title
expect "the menu-opened Keyboard panel closes" ok ipc shell hide panel vgs.keyboard
expect_poll "the menu-opened panel is gone" 0 keyboard_panels
expect "the Keyboard pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
expect_poll "the Keyboard pane mounts" '["vgs.keyboard"]' window_panes
expect_poll "the editor holds both sources and variants" '[["us", ""], ["de", "nodeadkeys"]]' keyboard_sources
keyboard_variant_row() { ipc smoke readMatchingDescendant window vgs.keyboard KeyboardRow setting variants "$1"; }
keyboard_variant_hidden_check() { expect "the Variants row hides without a conflict" false keyboard_variant_row visible; }
keyboard_variant_warning() { keyboard_variant_row warning | py_reply 'import json,sys; print("shown" if json.load(sys.stdin) else "hidden")'; }
expect_poll "the variants have no config conflict" '""' keyboard_variant_row messageKind
keyboard_variant_hidden_check
# The timeout control reenters this row with its Bash-local fixture mode.
if [[ -n ${keyboard_timeout_mode:-} ]]; then
  expect "the timeout-row control opens its panel" ok ipc shell summon panel vgs.keyboard '{}'
  expect_poll "the timeout-row control maps its panel" 1 layer_count vgs:panel
  click_in vgs:panel panel vgs.keyboard ContentRow 'English (US)' || { fail "the timeout-row control focuses its panel"; keyboard_restore; return 0; }
  expect_poll "the timeout-row control gives the panel the keyboard" true ipc smoke windowFocused panel vgs.keyboard
  expect_poll "the timeout-row control reads the System keyboard leave" false window_keyboard vgs.system
fi
keyboard_wait || {
  if [[ ${keyboard_timeout_mode:-} != omitted ]]; then keyboard_restore; fi
  return 0
}
# A broken panel plant must still stop before the rest of the row.
if [[ -n ${keyboard_timeout_mode:-} ]]; then
  fail "keyboard-timeout-control: status=not-rejected"
  keyboard_restore
  return 0
fi
ok "the System window holds the keyboard before editor input"

# Hold the real panel mapped and focused. The same input driver must stop
# before sending a key; omitting its wait must turn that assertion red.
expect "the keyboard-holder control opens the panel" ok ipc shell summon panel vgs.keyboard '{}'
expect_poll "the keyboard-holder control maps the panel" 1 layer_count vgs:panel
click_in vgs:panel panel vgs.keyboard ContentRow 'English (US)' || { fail "the keyboard-holder control focuses the panel"; keyboard_restore; return 0; }
expect_poll "the keyboard-holder control gives the panel the keyboard" true ipc smoke windowFocused panel vgs.keyboard
expect_poll "the System window reads the keyboard leave before the control" false window_keyboard vgs.system
keyboard_reject_panel() {
  local keyboard_input_mode="$1" status=0 count
  (failures=0 behaviour_failures=0; keyboard_editor_keys -k End) >"$sandbox/keyboard-input-$1.log" || status=$?
  if [[ $status != 1 ]]; then echo "accepted status=$status"; return; fi
  count="$(grep -cE 'keyboard-input: status=timeout target=window:vgs.system holder=panel:vgs.keyboard window_keyboard=false panel_keyboard=true$' "$sandbox/keyboard-input-$1.log")" || return 1
  if [[ $count == 1 ]]; then echo rejected; else echo "timeouts=$count"; fi
}
expect "a mapped panel stops editor input at the keyboard-holder wait" rejected keyboard_reject_panel wait
keyboard_control_log <"$sandbox/keyboard-input-wait.log"
keyboard_rejection_control() {
  (failures=0 behaviour_failures=0
   expect "a mapped panel stops editor input at the keyboard-holder wait" rejected keyboard_reject_panel omit-wait >"$sandbox/keyboard-input-control.log"
   echo "$failures")
}
expect "control: removing the wait fails the same keyboard-holder assertion" 1 keyboard_rejection_control
keyboard_control_log <"$sandbox/keyboard-input-control.log"
expect "the keyboard-holder control hides its panel" ok ipc shell hide panel vgs.keyboard
expect_poll "the keyboard-holder control unmaps its panel" 0 layer_count vgs:panel
expect "the keyboard-holder control closes its System window" ok ipc shell hide window vgs.system
expect_poll "the keyboard-holder control unmaps its System window" 0 window_count 'System Settings'
expect "the Keyboard pane reopens after the keyboard-holder control" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
expect_poll "the reopened Keyboard pane mounts" '["vgs.keyboard"]' window_panes
keyboard_editor_keys -k Tab || { keyboard_restore; return 0; }
expect_poll "Tab goes from the first source's menu to the second's" '["IconButton","More actions for German"]' ipc smoke activeFocusItem window vgs.keyboard
keyboard_editor_keys -M ctrl -k Up -m ctrl || { keyboard_restore; return 0; }
expect_poll "keyboard move keeps the source and variant together" '[["de", "nodeadkeys"], ["us", ""]]' keyboard_sources
expect_poll "keyboard move reaches Hyprland" '"de,us"' keyboard_option input:kb_layout str
keyboard_editor_keys -k Delete || { keyboard_restore; return 0; }
expect_poll "Delete asks on a surface of its own" 1 layer_count vgs:dialog
expect "no source goes before the answer" '[["de", "nodeadkeys"], ["us", ""]]' keyboard_sources
# The question opens with Cancel in focus; Shift+Tab reaches Remove.
type_keys -M shift -k Tab -m shift || { fail "Shift+Tab in the source's question failed"; keyboard_restore; return 0; }
type_keys -k Return || { fail "Return in the source's question failed"; keyboard_restore; return 0; }
expect_poll "keyboard removal keeps the remaining source" '[["us", ""]]' keyboard_sources
expect_poll "the answered question leaves the screen" 0 layer_count vgs:dialog
# Traverse the actual controls until the first repeat slider, rather than
# assume a Tab count.
for _ in $(seq 1 12); do
  [[ $(ipc smoke activeFocusItem window vgs.keyboard) == '["Slider",null]' ]] && break
  keyboard_editor_keys -k Tab || { keyboard_restore; return 0; }
done
expect_poll "the repeat slider holds keyboard focus" '["Slider",null]' ipc smoke activeFocusItem window vgs.keyboard
keyboard_editor_keys -k End || { keyboard_restore; return 0; }
expect_poll "repeat rate reaches Hyprland" 200 keyboard_option input:repeat_rate int
keyboard_focus NavigationRow "Add layout" text || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
expect_poll "Add layout opens the layout picker" true ipc smoke readMatchingDescendant window vgs.keyboard Select objectName layoutPicker visible
keyboard_pick layoutPicker code de || { keyboard_restore; return 0; }
keyboard_pick variantPicker code nodeadkeys || { keyboard_restore; return 0; }
keyboard_focus Button addSource || { keyboard_restore; return 0; }
# A refused first write belongs to the list. Its hidden variants row must
# stay silent and the picker needs to retain the choices for the retry.
keyboard_before_error="$sandbox/keyboard-before-error.json"
cp -- "$keyboard_file" "$keyboard_before_error"
expected_errors+=('config: .*shell[.]json malformed:' 'keyboard: configure refused: user-config=malformed path=')
keyboard_file_state() { ipc shell listPlugins | py_reply 'import json,sys; print(json.load(sys.stdin)["config"]["user"])'; }
keyboard_row_warning() { ipc smoke readMatchingDescendant window vgs.keyboard KeyboardRow setting "$1" warning; }
keyboard_error="Not saved. Your settings file has an error, so VGS keeps the last working settings. Open settings file"
user_config_write python3 - "$keyboard_before_error" <<'PY_KEYBOARD_FILE'
import json, sys
with open(sys.argv[1]) as source:
    config = json.load(source)
config["plugins"] = 42
print(json.dumps(config))
PY_KEYBOARD_FILE
expect_poll "the keyboard file is malformed" malformed keyboard_file_state
expect_poll "the file notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || { fail "the file notice did not dismiss"; keyboard_restore; return 0; }
expect_poll "the file notice leaves the screen" absent ipc smoke noticeKeyboardMode
keyboard_focus Button addSource || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
expect_poll "the layout list explains the rejected edit" "\"$keyboard_error\"" keyboard_row_warning layouts
expect "the variant row repeats no error" '""' keyboard_row_warning variants
expect "the layout picker stays open" true ipc smoke readMatchingDescendant window vgs.keyboard Select objectName layoutPicker visible
expect "the saved layouts remain" '[["us", ""]]' keyboard_sources
expect "the refusal stays out of the bottom message" '""' ipc smoke readDescendant window vgs.keyboard KeyboardControls problem
user_config_restore "$keyboard_before_error"
expect_poll "the editor can save again" loaded keyboard_file_state
keyboard_focus Button addSource || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
expect_poll "retry clears the layout refusal" '""' keyboard_row_warning layouts
expect_poll "Add saves the selected layout in the plugins row" '["us,de"]' keyboard_saved_value layouts
expect_poll "Add saves the selected variant in the plugins row" '[",nodeadkeys"]' keyboard_saved_value variants
expect_poll "Add applies the selected layout" '"us,de"' keyboard_option input:kb_layout str
expect_poll "Add applies the selected variant" '",nodeadkeys"' keyboard_option input:kb_variant str
keyboard_focus IconButton "More actions for English (US)" label || { keyboard_restore; return 0; }
keyboard_editor_keys -k Return || { keyboard_restore; return 0; }
keyboard_source_menu() { ipc smoke menus window vgs.keyboard | py_reply 'import json,sys; print(next((m.get("current") for m in json.load(sys.stdin) if m["opened"]), "closed"))'; }
keyboard_source_menu_open() { ipc smoke menus window vgs.keyboard | py_reply 'import json,sys; print(any(m["opened"] for m in json.load(sys.stdin)))'; }
expect_poll "the source menu opens" True keyboard_source_menu_open
type_keys -k Home || { keyboard_restore; return 0; }
expect_poll "the first source can move down" "Move down" keyboard_source_menu
type_keys -k Down || { keyboard_restore; return 0; }
expect_poll "the menu offers Use system layout" "Use system layout" keyboard_source_menu
type_keys -k Return || { keyboard_restore; return 0; }
expect_poll "reset removes the saved layout value" '["absent"]' keyboard_saved_value layouts
expect_poll "reset removes the saved variant value" '["absent"]' keyboard_saved_value variants
expect_poll "reset restores the compositor's system layout" "$keyboard_system_layout" keyboard_option input:kb_layout str
expect_poll "reset restores the compositor's system variant" "$keyboard_system_variant" keyboard_option input:kb_variant str
keyboard_custom_check() {
keyboard_pick label value caps:escape textRole || return 1
expect_poll "the modifier preset is saved" '["caps:escape"]' keyboard_saved_value options
expect_poll "the modifier preset reaches Hyprland" '"caps:escape"' keyboard_option input:kb_options str
keyboard_focus Select label textRole || return 1
# End reaches Custom directly; stepping through presets would save each.
keyboard_editor_keys -k End || return 1
keyboard_focus DraftField true escapeReverts || return 1
keyboard_editor_keys -M ctrl -k a -m ctrl || return 1
keyboard_editor_keys 'compose:ralt,grp:alt_shift_toggle' || return 1
keyboard_editor_keys -k Tab || return 1
expect "leaving custom modifiers keeps the saved preset" '["caps:escape"]' keyboard_saved_value options
keyboard_focus DraftField true escapeReverts || return 1
keyboard_editor_keys -k Escape || return 1
expect "Escape restores the saved custom modifier text" '"caps:escape"' ipc smoke readDescendant window vgs.keyboard DraftField text
keyboard_editor_keys -M ctrl -k a -m ctrl || return 1
keyboard_editor_keys 'compose:ralt,grp:alt_shift_toggle' || return 1
keyboard_editor_keys -k Return || return 1
expect_poll "custom modifiers are saved" '["compose:ralt,grp:alt_shift_toggle"]' keyboard_saved_value options
expect_poll "custom modifiers reach Hyprland" '"compose:ralt,grp:alt_shift_toggle"' keyboard_option input:kb_options str
}
keyboard_custom_check || { keyboard_restore; return 0; }
keyboard_pointer_modifiers() {
  local host="$1" owner="$2" origin="$3" wanted="$4" before before_text label
  before="$(keyboard_saved_value options)" || return 1
  before_text="$(ipc smoke readDescendant "$host" vgs.keyboard DraftField text)" || return 1
  label="$(py_reply 'import json,sys; print(json.load(sys.stdin))' <<<"$before_text")" || return 1
  ipc smoke revealText "$host" "$owner" DraftField "$label" >/dev/null || return 1
  click_in "$origin" "$host" vgs.keyboard DraftField "$label" || return 1
  expect_poll "the $host modifier editor takes pointer focus" true ipc smoke readDescendant "$host" vgs.keyboard DraftField activeFocus
  type_keys -M ctrl -k a -m ctrl || return 1
  type_keys 'caps:escape' || return 1
  expect_poll "the $host modifier draft offers its footer" true ipc smoke readDescendant "$host" "$owner" SaveBar dirty
  click_scoped_in "$origin" "$host" "$owner" SaveBar 'Unsaved changes' Button Discard || return 1
  expect "pointer Discard keeps the $host saved modifiers" "$before" keyboard_saved_value options
  expect "pointer Discard restores the $host modifier text" "$before_text" ipc smoke readDescendant "$host" vgs.keyboard DraftField text
  click_in "$origin" "$host" vgs.keyboard DraftField "$label" || return 1
  type_keys -M ctrl -k a -m ctrl || return 1
  type_keys "$wanted" || return 1
  expect_poll "the $host second modifier draft offers its footer" true ipc smoke readDescendant "$host" "$owner" SaveBar dirty
  click_scoped_in "$origin" "$host" "$owner" SaveBar 'Unsaved changes' Button Save || return 1
  expect_poll "pointer Save writes the $host modifiers" "[\"$wanted\"]" keyboard_saved_value options
  expect_poll "pointer Save applies the $host modifiers" "\"$wanted\"" keyboard_option input:kb_options str
  expect_poll "pointer Save clears the $host modifier draft" false ipc smoke readDescendant "$host" "$owner" SaveBar dirty
}
keyboard_pointer_modifiers window vgs.system 'window:System Settings' 'compose:ralt,ctrl:swapcaps' || { fail "the Keyboard page modifier footer did not complete"; keyboard_restore; return 0; }
# The same checks must reject a row whose action leaves the VGS value saved.
keyboard_source_row() { ipc smoke readMatchingDescendant window vgs.keyboard KeyboardRow setting repeatRate "$1"; }
# The focused message of the Keyboard pane against WORDS: `at` while its
# selected link is WORDS, `other` while WORDS is another of its links, else
# `none`. A row's message is one Tab stop whose links Left and Right select.
keyboard_link_focus() { ipc smoke itemValues window vgs.keyboard LinkText activeFocus,links,currentLink | py_reply '
import json, sys
words = sys.argv[1]
for item in json.load(sys.stdin):
    if not item["activeFocus"]:
        continue
    names = [link["words"] for link in item["links"]]
    print("at" if names[item["currentLink"]:item["currentLink"] + 1] == [words] else "other" if words in names else "none")
    sys.exit(0)
print("none")' "$1"; }
# Tab to the message that links Use Hyprland value, and Right to that
# link, following the actual focus rather than a row's place.
keyboard_source_focus() {
  local words state
  words="$(keyboard_source_row hyprlandWords | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  for _ in $(seq 1 40); do
    state="$(keyboard_link_focus "$words")" || return 1
    [[ $state == at ]] && return 0
    if [[ $state == other ]]; then
      keyboard_editor_keys -k Right || return 1
    else
      keyboard_editor_keys -k Tab || return 1
    fi
  done
  fail "keyboard-input: status=source-action-unreachable"
  return 1
}
keyboard_source_warning() { keyboard_source_row warning | py_reply 'import json,sys; print("shown" if json.load(sys.stdin) else "hidden")'; }
keyboard_source_check() {
  expect "the mapped row draws its Hyprland config warning" shown keyboard_source_warning
  expect "the mapped row action clears the saved repeat rate" '["absent"]' keyboard_saved_value repeatRate
}
hypr_lua_save keyboard-source
printf '%s\n' 'hl.config({ input = { repeat_rate = 31 } })' >>"$home/.config/hypr/hyprland.lua"
expect "the Keyboard source config reloads" ok hypr reload config-only
expect_poll "the mapped row reads the configured repeat rate" 31 keyboard_source_row hyprlandConfigValue
expect "the mapped row identifies its config warning" '"config"' keyboard_source_row messageKind
expect "the mapped row offers Use Hyprland value" true keyboard_source_row offersHyprlandValue
expect "the mapped row draws its Hyprland config warning" shown keyboard_source_warning
keyboard_source_focus || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
expect_poll "the mapped row action clears the saved repeat rate" '["absent"]' keyboard_saved_value repeatRate
expect_poll "the configured repeat rate applies after the action" 31 keyboard_option input:repeat_rate int
expect_poll "the mapped slider shows Hyprland's repeat rate" 31 ipc smoke readMatchingDescendant window vgs.keyboard Slider objectName repeatRate value
expect_poll "the action returns focus to the repeat slider" true ipc smoke readMatchingDescendant window vgs.keyboard Slider objectName repeatRate activeFocus
expect_poll "the mapped row hides its Hyprland action after the edit" false keyboard_source_row offersHyprlandValue
# Even a single source has a menu for Use system layout.
keyboard_variant_focus() { ipc smoke readMatchingDescendant window vgs.keyboard IconButton label "More actions for English (US)" activeFocus; }
keyboard_variant_check() { expect "the variants action returns focus to the source editor" true keyboard_variant_focus; }
keyboard_set_sources us intl
expect "the variant focus fixture reloads" ok ipc shell reloadConfig
printf '%s\n' 'hl.config({ input = { kb_variant = "dvorak" } })' >>"$home/.config/hypr/hyprland.lua"
expect "the variant config reloads" ok hypr reload config-only
expect_poll "the mapped variant row reads the configured variant" '"dvorak"' keyboard_variant_row hyprlandConfigValue
expect "the variant conflict identifies its warning" '"config"' keyboard_variant_row messageKind
expect "the Variants row shows with a conflict" true keyboard_variant_row visible
expect "the variant conflict offers the Hyprland value action" true keyboard_variant_row offersHyprlandValue
expect "the variant conflict draws a warning" shown keyboard_variant_warning
keyboard_source_focus || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
expect_poll "the variant action clears the saved value" '["absent"]' keyboard_saved_value variants
expect_poll "the configured variant applies after the action" '"dvorak"' keyboard_option input:kb_variant str
expect_poll "the variant action hides after the edit" false keyboard_variant_row offersHyprlandValue
keyboard_variant_hidden_check
keyboard_variant_check
expect "the Keyboard source pane closes before its control" ok ipc shell hide window vgs.system
expect "Keyboard disables before its source control" ok ipc shell setPluginEnabled vgs.keyboard false
smoke_row_abandon=(keyboard_restore)
publish_plugin_control keyboard-source-unset vgs.keyboard keyboard_control_source ||
  { fail "could not publish the keyboard-source-unset control"; return 1; }
python3 - "$keyboard_file" <<'PYSOURCE'
import json, os, sys

path = sys.argv[1]
with open(path) as source:
    doc = json.load(source)
for row in doc.get("plugins", []):
    if row.get("id") == "vgs.keyboard":
        row["repeatRate"] = 200
with open(path + ".tmp", "w") as output:
    json.dump(doc, output)
os.replace(path + ".tmp", path)
PYSOURCE
rescan "rescan discovers the Keyboard source control"
expect "the source control values reload" ok ipc shell reloadConfig
expect "Keyboard enables for its source control" ok ipc shell setPluginEnabled vgs.keyboard true
expect "the source control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
expect_poll "the source control still reaches the configured row" 31 keyboard_source_row hyprlandConfigValue
expect_poll "the visibility control has no variant conflict" '""' keyboard_variant_row messageKind
keyboard_variant_hidden_control() { (failures=0 behaviour_failures=0; keyboard_variant_hidden_check >"$sandbox/keyboard-variant-visible-control.log"; echo "$failures"); }
expect "control: an always-shown Variants row fails the same visibility check" 1 keyboard_variant_hidden_control
keyboard_control_log <"$sandbox/keyboard-variant-visible-control.log"
keyboard_source_focus || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
keyboard_source_control() { (failures=0 behaviour_failures=0; keyboard_source_check >"$sandbox/keyboard-source-control.log"; echo "$failures"); }
expect "control: omitting unset fails the same source checks" 1 keyboard_source_control
keyboard_control_log <"$sandbox/keyboard-source-control.log"
expect "the source control pane closes" ok ipc shell hide window vgs.system
expect "Keyboard disables after its source control" ok ipc shell setPluginEnabled vgs.keyboard false
keyboard_release_control
rescan "rescan removes the Keyboard source control"
# A second disposable publication keeps the unset action and removes only
# the variants focus handoff, so the same focus check must fail.
publish_plugin_control keyboard-variant-focus vgs.keyboard keyboard_control_source ||
  { fail "could not publish the keyboard-variant-focus control"; return 1; }
keyboard_set_sources us intl
# Clear the source control's repeat rate so only Variants offers this link.
python3 - "$keyboard_file" <<'PYVARIANT'
import json, os, sys

path = sys.argv[1]
with open(path) as source:
    doc = json.load(source)
for row in doc.get("plugins", []):
    if row.get("id") == "vgs.keyboard":
        row.pop("repeatRate", None)
with open(path + ".tmp", "w") as output:
    json.dump(doc, output)
os.replace(path + ".tmp", path)
PYVARIANT
rescan "rescan discovers the variants focus control"
expect "the variants focus control values reload" ok ipc shell reloadConfig
expect "Keyboard enables for its variants focus control" ok ipc shell setPluginEnabled vgs.keyboard true
expect "the variants focus control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
expect_poll "the variants focus control offers the configured value" '"dvorak"' keyboard_variant_row hyprlandConfigValue
expect "the variants focus control repeat rate offers no Hyprland value" false keyboard_source_row offersHyprlandValue
keyboard_source_focus || { keyboard_restore; return 0; }
keyboard_editor_keys -k space || { keyboard_restore; return 0; }
expect_poll "the focus control still clears the saved variant" '["absent"]' keyboard_saved_value variants
keyboard_variant_control() { (failures=0 behaviour_failures=0; keyboard_variant_check >"$sandbox/keyboard-variant-focus-control.log"; echo "$failures"); }
expect "control: omitting the variants focus handoff fails the same focus check" 1 keyboard_variant_control
keyboard_control_log <"$sandbox/keyboard-variant-focus-control.log"
expect "the variants focus control pane closes" ok ipc shell hide window vgs.system
expect "Keyboard disables after its variants focus control" ok ipc shell setPluginEnabled vgs.keyboard false
keyboard_release_control
rescan "rescan removes the variants focus control"
hypr_lua_restore keyboard-source || fail "the Keyboard source config restores"
expect "the Keyboard config reloads after its source control" ok hypr reload config-only
expect "Keyboard enables after its source control" ok ipc shell setPluginEnabled vgs.keyboard true
expect "the Keyboard pane reopens after its source control" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
expect "the Keyboard pane closes before the control" ok ipc shell hide window vgs.system
expect "the Keyboard panel opens" ok ipc shell summon panel vgs.keyboard '{}'
expect_poll "the Keyboard panel is built" 1 keyboard_panels
keyboard_pointer_modifiers panel vgs.keyboard vgs:panel 'compose:ralt,grp:alt_shift_toggle' || { fail "the Keyboard panel modifier footer did not complete"; keyboard_restore; return 0; }
expect "the Keyboard panel closes" ok ipc shell hide panel vgs.keyboard
expect_poll "the Keyboard panel is gone" 0 keyboard_panels
expect "disabling Keyboard before its control is allowed" ok ipc shell setPluginEnabled vgs.keyboard false
# Control: remove only the new action. The widget still builds, switches
# layouts and offers System settings, but the same menu opener cannot run.
publish_plugin_control keyboard-absent-menu-action vgs.keyboard keyboard_control_source ||
  { fail "could not publish the keyboard-absent-menu-action control"; return 1; }
rescan "rescan discovers the absent-action Keyboard control"
keyboard_set_sources us,de ',nodeadkeys'
expect "the absent-action control layout reloads" ok ipc shell reloadConfig
expect "enabling the absent-action control is allowed" ok ipc shell setPluginEnabled vgs.keyboard true
expect_poll "the absent-action widget builds and stays visible" true ipc smoke readInstance "$(bar_key)" vgs.keyboard visible
expect_poll "the absent-action widget still reads US" '"US"' keyboard_active_code
keyboard_right_click || fail "right clicking the absent-action control failed"
expect_poll "the absent-action widget menu opens" true ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuOpen
expect "the absent-action menu, an installed copy, keeps System settings and offers no Readme" '["Hide","Keyboard Settings","Settings"]' ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuEntries
if keyboard_controls_activate; then fail "control: an absent action still activates Layouts and key repeat"
else ok "control: removing the action fails the same menu opener"; fi
expect "control: the absent action builds no typed Keyboard panel" absent ipc smoke readDescendant panel vgs.keyboard KeyboardControls sources
type_keys -k Escape || fail "closing the absent-action menu failed"
expect "disabling the absent-action control is allowed" ok ipc shell setPluginEnabled vgs.keyboard false
keyboard_release_control
publish_plugin_control keyboard-direct-hyprctl vgs.keyboard keyboard_control_source ||
  { fail "could not publish the keyboard-direct-hyprctl control"; return 1; }
rescan "rescan discovers the direct-hyprctl Keyboard control"
keyboard_set_sources us,de ',nodeadkeys'
expect "the control layout reloads" ok ipc shell reloadConfig
expect "enabling the control widget is allowed" ok ipc shell setPluginEnabled vgs.keyboard true
expect_poll "the control starts on English" '["English (US)"]' keyboard_keymaps
expect_poll "the control widget is visible before its click" true ipc smoke readInstance "$(bar_key)" vgs.keyboard visible
expect_poll "the control widget code is US" '"US"' keyboard_active_code
click_item "$(bar_key)" vgs.keyboard BarItem US || fail "clicking the control widget failed"
expect_poll "control: direct hyprctl changes the keymap" '["German (no dead keys)"]' keyboard_keymaps
expect "control: the source contract rejects the direct transport" direct keyboard_transport_contract "$keyboard_control_source"
expect "disabling the control is allowed" ok ipc shell setPluginEnabled vgs.keyboard false
keyboard_release_control
rescan "rescan restores the shipped Keyboard plugin"
keyboard_restore
smoke_row_abandon=()


# Remove the plugin's handler in fresh copies so only the post-switch core
# read can publish the new source. Removing that completion read must turn
# the same typed active-code assertion red.
keyboard_completion_setup() {
  expect "the completion fixture enables Keyboard" ok ipc shell setPluginEnabled vgs.keyboard true
  expect "the completion fixture places Keyboard" ok ipc shell setPluginPlaced vgs.keyboard true
  keyboard_set_sources us,de ',nodeadkeys'
  expect "the completion fixture reloads its sources" ok ipc shell reloadConfig
  expect_poll "the completion fixture starts on English" '["English (US)"]' keyboard_keymaps
  expect_poll "the completion fixture reads the initial source" 0 keyboard_service_index
  expect_poll "the completion fixture starts with US" '"US"' keyboard_active_code
  click_item "$(bar_key)" vgs.keyboard BarItem US || fail "clicking the completion fixture failed"
  expect_poll "the completion fixture switches the real keymap" '["German (no dead keys)"]' keyboard_keymaps
}
keyboard_completion_check() { expect_poll "the completion read publishes the switched source" '["DE", "German (no dead keys)", 2]' keyboard_active_fields; }
keyboard_completion_control() { (failures=0 behaviour_failures=0; keyboard_completion_check >"$sandbox/keyboard-completion-control.log"; echo "$failures"); }
for keyboard_fixture in keyboard-no-layout-event keyboard-no-completion; do
  if ! copy_tree "$keyboard_fixture" || ! python3 -B "$repo/scripts/smoke/mutate.py" "$keyboard_fixture" "$sandbox"; then
    fail "the $keyboard_fixture completion fixture could not prepare its copy"
    continue
  fi
  stop_shell
  start_shell "$sandbox/tree-$keyboard_fixture" "$sandbox/$keyboard_fixture.log" || fail "the completion fixture starts"
  keyboard_completion_setup
  if [[ $keyboard_fixture == keyboard-no-layout-event ]]; then
    keyboard_completion_check
    expect "the completion read updates devices without a plugin event" 1 keyboard_service_index
  else
    expect "control: the omitted completion keeps the old device source" 0 keyboard_service_index
    expect "control: removing the completion read fails the same active source check" 1 keyboard_completion_control
  fi
  expect "the completion fixture holds no plugin layout event" null ipc smoke readInstance service vgs.keyboard layoutEvent
  keyboard_restore
done
stop_shell
start_shell "$repo" "$sandbox/keyboard-completion-restored.log" || fail "the completion fixtures restore the shipped shell"
expect "the restored shell reloads the system sources" ok hypr reload config-only
expect_poll "the restored shell keeps the system layout" "$keyboard_system_layout" keyboard_option input:kb_layout str
expect_poll "the restored shell keeps the system variant" "$keyboard_system_variant" keyboard_option input:kb_variant str

# Source the actual row through its failure return, not just its input
# driver. A focused panel plants the timeout before any editor key.
keyboard_cleanup_state() {
  local configuration=changed windows panels options
  cmp -s -- "$keyboard_saved" "$keyboard_file" && configuration=restored
  windows="$(window_count 'System Settings')" && panels="$(keyboard_panels)" && options="$(keyboard_input_options)" || return 1
  if [[ $configuration == restored && $windows == 0 && $panels == 0 && $options == "$keyboard_saved_options" ]]; then
    echo restored
  else
    printf 'configuration=%s windows=%s panels=%s options_match=%s\n' "$configuration" "$windows" "$panels" "$([[ $options == "$keyboard_saved_options" ]] && echo true || echo false)"
  fi
}
keyboard_timeout_row() {
  local keyboard_timeout_mode="$1"
  (failures=0 behaviour_failures=0
   source "$repo/scripts/smoke/rows/keyboard.sh" >"$sandbox/keyboard-timeout-$1.log"
   echo "$failures")
}
keyboard_cleanup_check() { expect "a stopped Keyboard row restores its starting file, windows and options" restored keyboard_cleanup_state; }
keyboard_cleanup_control() {
  (failures=0 behaviour_failures=0
   keyboard_cleanup_check >"$sandbox/keyboard-cleanup-control.log"
   echo "$failures")
}
for keyboard_cleanup_fixture in restored omitted; do
  expect "the $keyboard_cleanup_fixture cleanup fixture stops on one keyboard timeout" 1 keyboard_timeout_row "$keyboard_cleanup_fixture"
  grep -F 'keyboard-input: status=timeout' "$sandbox/keyboard-timeout-$keyboard_cleanup_fixture.log" | keyboard_control_log
  if [[ $keyboard_cleanup_fixture == restored ]]; then
    keyboard_cleanup_check
  else
    expect "control: omitting failure cleanup fails the same restored-state assertion" 1 keyboard_cleanup_control
    keyboard_control_log <"$sandbox/keyboard-cleanup-control.log"
    keyboard_restore
    keyboard_cleanup_check
  fi
done
