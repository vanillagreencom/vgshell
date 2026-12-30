# A note on the nested seat, the real router and a scripted brain.
# loads: scripts/smoke/rows/jarvis.sh scripts/smoke/rows/hyprland-consent.sh -- fixture setup and the wired compositor
# loads: scripts/fixtures/jarvis/* scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py shell/plugins/vgs.jarvis/backend/skills/*.md -- the private daemon loads the scripted brain, desktop driver and its guidance
set -euo pipefail
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_tree="" jarvis_fixture_shim="" jarvis_fixture_name="" jarvis_fixture_revision=""
local hold_fd="" hold_keyboard_pid="" jarvis_requirement_standins=()
local typing_dir="$sandbox/typing" typing_log="$sandbox/typing.log" typing_pid=""
local typing_config="$home/.config/vgshell/shell.json" typing_entry="$home/.local/share/applications/smoke.typing.desktop"
local typing_saved="$sandbox/typing-before.json"
expected_errors+=("${jarvis_provoked_errors[@]}")
mkdir -p "$typing_dir" "$home/.local/share/applications"
cp -- "$typing_config" "$typing_saved"
hypr_lua_save jarvis-typing
typing_restore() {
  if [[ -n $typing_pid ]]; then close_toplevel "$typing_pid" "the note exits" cleanup; fi
  if [[ -n $hold_fd ]]; then exec {hold_fd}>&-; fi
  if [[ -n $jarvis_fixture_tree ]]; then stop_shell; fi
  rm -f -- "$typing_entry"
  user_config_restore "$typing_saved"
  hypr_lua_restore jarvis-typing
  expect "restore the compositor's keyboard rules" ok hypr reload config-only
  if [[ -n $jarvis_fixture_tree ]]; then
    start_shell "$repo" "$smoke_log_dir/jarvis-typing-return.log"
    jarvis_fixture_tree=""
  fi
}
smoke_row_abandon=(typing_restore)
printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Typing note' 'Exec=qs' 'Terminal=false' >"$typing_entry"
cat >"$typing_dir/note.qml" <<'QML'
//@ pragma AppId smoke.typing
import QtQuick
import Quickshell
ShellRoot {
    FloatingWindow {
        visible: true
        implicitWidth: 540
        implicitHeight: 320
        title: "Typing note"
        TextEdit {
            anchors.fill: parent
            focus: true
            textFormat: TextEdit.PlainText
            onTextChanged: console.log("typing-text " + JSON.stringify(text))
        }
    }
}
QML
cat >>"$home/.config/hypr/hyprland.lua" <<'LUA'
hl.config({ input = { resolve_binds_by_sym = false, kb_layout = "us" } })
hl.__typing = { hits = 0, presses = 0, releases = 0 }
hl.bind("SUPER + code:9", function() hl.__typing.hits = hl.__typing.hits + 1 end,
    { description = "typing foreign bind" })
hl.on("input.keyboard.key", function(code, ms, state)
    local t = hl.__typing
    if code == 9 then t.down = state == 1 end
    if ms == 0 then
        if state == 1 then t.presses = t.presses + 1 else t.releases = t.releases + 1 end
    end
end)
LUA
typing_counts() {
  local reply status=0
  reply="$(hypr eval 'local t = hl.__typing; error(t.hits .. ":" .. t.presses .. ":" .. t.releases, 0)')" || status=$?
  [[ $status == 7 && $reply == "error: "* ]] || return 1
  printf '%s\n' "${reply#error: }"
}
typing_note() {
  python3 - "$typing_log" <<'PY'
import json,sys
text = ""
for line in open(sys.argv[1]):
    if "typing-text " in line:
        text = json.JSONDecoder().raw_decode(line.split("typing-text ", 1)[1])[0]
print(json.dumps(text, ensure_ascii=False))
PY
}
typing_result() {
  python3 - "$typing_dir/results.jsonl" "$1" <<'PY'
import json, pathlib, sys
p=pathlib.Path(sys.argv[1])
if p.exists():
    for row in map(json.loads,p.read_text().splitlines()):
        if row["id"] == sys.argv[2] and "outcome" in row:
            print(row["outcome"])
            break
PY
}
typing_expect_delivery() {
  expect_poll "$1 reaches the note" unknown typing_result "$1"
  if [[ $(typing_result "$1") != unknown ]]; then
    cat -- "$typing_log" "$typing_dir/results.jsonl"
    hypr -j clients
    return 1
  fi
}
typing_call() {
  expect "the note has keyboard focus" '["smoke.typing", "Typing note"]' active_window
  nested_input_check wtype || return 1
  python3 - "$typing_dir" "$1" "$2" <<'PY'
import json,pathlib,sys
p=pathlib.Path(sys.argv[1])
stage=p/"pending"
stage.write_text(json.dumps({"id":sys.argv[2],"tool":"input.text","arguments":{"text":sys.argv[3]}}))
stage.replace(p/"call.json")
PY
}
typing_close() {
  expect "close the completed turn" ok ipc vgs.jarvis invoke close ''
  expect_poll "the conversation closes" ended typing_session conversation
}
typing_session() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["status"]["detail"]["state"][sys.argv[1]]["kind"])' "$1"
}
typing_console_key() {
  ipc smoke readInstance service vgs.jarvis effectiveKeys | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["console"]))'
}
typing_configure() {
  user_config_write python3 - "$typing_config" "$1" <<'PY'
import json,sys
from pathlib import Path
cfg=json.loads(Path(sys.argv[1]).read_text())
row=next((r for r in cfg["plugins"] if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}
    cfg["plugins"].append(row)
row.update(holdToTalk=True, safetyLevel="trusted")
if sys.argv[2]=="changed":
    row["keys"]={"console":"CTRL+code:9", "confirm":"ALT+code:10", "voice-mute":"SUPER+code:11", "stop":"SUPER+CTRL+code:12"}
print(json.dumps(cfg))
PY
  expect "load $1 typing shortcuts" ok ipc shell reloadConfig
  expect_poll "the service reads the $1 console shortcut" "$2" typing_console_key
}
typing_start_note() {
  spawn_display "$typing_log" "${shell_env[@]}" -- qs -p "$typing_dir/note.qml" || return 1
  typing_pid="$spawn_pid"
  acquire_toplevel "$typing_pid" "$typing_log" || return 1
  local target='["smoke.typing", "Typing note"]'
  expect_poll "the test note takes keyboard focus" "$target" active_window
  if [[ $(active_window) != "$target" ]]; then
    cat -- "$typing_log"
    ipc smoke noticeDrawn
    hypr -j clients
    return 1
  fi
}
typing_end_note() {
  close_toplevel "$typing_pid" "the note closes" cleanup
  typing_pid=""
}
typing_phase() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["status"]["detail"]["phase"])'
}
typing_prefix() {
  if grep -qF 'typing-text ' "$typing_log"; then echo yes; else echo no; fi
}
typing_stop() {
  local id="$1" before after x y
  typing_start_note
  typing_call "$id" "$(printf '%04096d' 0)"
  expect_poll "$id reaches the text field" acting typing_phase
  expect_poll "$id sends a prefix" yes typing_prefix
  before="$(typing_note)"
  if [[ $id == key ]]; then
    hold_send "down 133" "down 37" "down 53" "up 53" "up 37" "up 133"
  else
    expect_poll "the Stop button is available" 1 ipc smoke layerItemsWith vgs.jarvis RowButton label "Stop Jarvis"
    read -r x y < <(point_item vgs:layer-glass vgs.jarvis RowButton label "Stop Jarvis")
    click "$x" "$y"
  fi
  typing_expect_delivery "$id"
  after="$(typing_note)"
  python3 - "$before" "$after" <<'PY'
import json,sys
a,b=map(json.loads,sys.argv[1:])
assert 0<len(a)<=len(b)<4096 and b.startswith(a)
PY
  expect_poll "the stopped writer leaves no character held" clear typing_released
  typing_close
  typing_end_note
}
typing_released() {
  local reply status=0
  reply="$(hypr eval 'error(hl.__typing.down and "held" or "clear", 0)')" || status=$?
  [[ $status == 7 ]] || return 1
  printf '%s\n' "${reply#error: }"
}

typing_modifiers() {
  local count
  count="$(log_lines '^sync$' "$hold_keyboard_log")"
  hold_send sync
  expect_poll "the physical keyboard completes the modifier change" "$((count + 1))" log_lines '^sync$' "$hold_keyboard_log"
}
typing_foreign() {
  local counts
  counts="$(typing_counts)" || return 1
  echo "${counts%%:*}"
}

jarvis_fixture_copy jarvis-typing-input "$repo" ""
local typing_tree="$sandbox/tree-jarvis-typing-input"
local typing_standins="$typing_tree.commands/.jarvis-world-standins"
cp -R -- "$sandbox/jarvis-world/standins" "$typing_standins"
nested_input_check wtype || return 1
[[ -x $shell_host_path/wtype ]] || { fail "the filtered path has no wtype"; return 1; }
cp -- "$shell_host_path/wtype" "$typing_standins/wtype"
printf '%s' "$rt_dir/$nested_socket" >"$typing_dir/socket"
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-instrument \
  "$typing_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js" "$typing_dir" chained typing
jarvis_fixture_begin "$typing_tree" "$typing_tree.commands"
jarvis_enable
printf 'jarvis-typing: enable notice %s\n' "$(ipc smoke noticeDrawn)"
jarvis_notice_close "$jarvis_fixture_shim"
typing_configure default '"SUPER+ALT+C"'
expect "load the note's foreign bind" ok hypr reload config-only
hold_start_keyboard typing "$sandbox/keyboard" us ""
local typing_sentence=$'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789, é!\nThe morning train leaves at nine.'
local typing_expected typing_length
typing_expected="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1],ensure_ascii=False))' "$typing_sentence")"
typing_length="$(python3 -c 'import sys; print(len(sys.argv[1]))' "$typing_sentence")"
for typing_map in default changed; do
  if [[ $typing_map == changed ]]; then typing_configure changed '"CTRL+code:9"'; fi
  expect_poll "no notice covers the note" absent ipc smoke noticeDrawn
  expect_poll "the notice layer releases the keyboard" 0 layer_count vgs:notice
  if [[ $(ipc smoke noticeDrawn) != absent ]]; then
    ipc smoke noticeDrawn
    return 1
  fi
  for typing_mods in none 133 37 64 50 133-37 133-37-50 133-64; do
    typing_start_note
    local typing_id="$typing_map-$typing_mods" typing_code typing_keys=() typing_ups=()
    if [[ $typing_mods != none ]]; then
      IFS=- read -ra typing_keys <<<"$typing_mods"
      for typing_code in "${typing_keys[@]}"; do
        hold_send "down $typing_code"
        typing_ups=("up $typing_code" "${typing_ups[@]}")
      done
      typing_modifiers
    fi
    local typing_before typing_hits typing_down typing_up
    typing_before="$(typing_counts)"
    IFS=: read -r typing_hits typing_down typing_up <<<"$typing_before"
    typing_call "$typing_id" "$typing_sentence"
    typing_expect_delivery "$typing_id"
    # Shift alone can change the application's interpretation. The same
    # check as Ctrl, Alt and Super requires every edge and no shortcut.
    if [[ $typing_mods == none ]]; then
      expect_poll "$typing_id types the exact sentence" "$typing_expected" typing_note
    else
      hold_send "${typing_ups[@]}"
      typing_modifiers
    fi
    expect "$typing_id sends every key and fires no foreign shortcut" \
      "$typing_hits:$((typing_down + typing_length)):$((typing_up + typing_length))" typing_counts
    expect "$typing_id leaves the console shut" 0 window_count Jarvis
    expect "$typing_id leaves the voice unmuted" off typing_session voiceMute
    expect "$typing_id leaves no approval" none typing_session approval
    typing_close
    typing_end_note
  done
  if [[ $typing_map == default ]]; then typing_stop key; typing_stop button; fi
done
# Ordinary wtype has no device rule. A raw 9 under Super must fire the bind.
typing_start_note
hold_send "down 133"
typing_modifiers
type_keys -- a
hold_send "up 133"
expect "the unprotected keyboard fires the foreign bind" 1 typing_foreign
typing_end_note
hold_stop_keyboard
hold_fd=""
jarvis_disable
typing_restore
smoke_row_abandon=()
