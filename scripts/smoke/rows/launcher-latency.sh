# Real launcher: twelve separate 50 ms o presses, cold then warm providers,
# on sixty harmless desktop fixtures and the shipped menu. The capture
# controller rejects preceding queued blank frames through glyph pixels.
# Values are capture-return upper bounds from the FIFO request, including
# helper dispatch and capture cost; no presentation timestamp is claimed.
# The row prints them with the world and host CPU pressure and load, and
# judges none of them: it judges that each press inserts one character
# and reads one press and one release. All raw samples stay retained.
# The plain TextInput's box starts at the query, after the separate
# SearchGlyph. Character rectangles bound the discriminator to the first
# character's columns, excluding the adjacent caret.
# loads: scripts/smoke/mutation_core.py scripts/qml_controls.py scripts/qml_source.py -- a load past a process the row runs: the instrument's shared writer
set -euo pipefail

launcher_latency_saved="$sandbox/launcher-latency-saved"
mkdir -p -- "$launcher_latency_saved/launcher"
stop_shell
for launcher_latency_file in shell.json theme.json launcher/menu.json; do
  if [[ -e $home/.config/vgshell/$launcher_latency_file ]]; then
    cp -p -- "$home/.config/vgshell/$launcher_latency_file" "$launcher_latency_saved/$launcher_latency_file"
  fi
done
# The private fixture selects default dark Theme and default Appearance.
# Keeping the rest of the harness seed preserves its owned registrations.
user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, pathlib, sys
value = json.loads(pathlib.Path(sys.argv[1]).read_text())
value.pop("appearance", None)
value["plugins"] = [p for p in value.get("plugins", []) if p["id"] != "vgs.launcher"]
print(json.dumps(value))
PY
rm -f -- "$home/.config/vgshell/theme.json" "$home/.config/vgshell/launcher/menu.json"
mkdir -p -- "$home/.local/share/applications"
for launcher_latency_index in {000..059}; do
  printf '[Desktop Entry]\nType=Application\nName=Latency o %s\nExec=/usr/bin/false\nIcon=application-x-executable\n' \
    "$launcher_latency_index" >"$home/.local/share/applications/vgs-latency-o-$launcher_latency_index.desktop"
done
expect "latency fixture sets nested repeat" ok hypr eval 'hl.config({input={repeat_delay=250,repeat_rate=40}})'
hypr -j getoption input:repeat_delay
hypr -j getoption input:repeat_rate

launcher_latency_measure() {
  local socket rect surface output
  copy_tree launcher-latency || return 1
  python3 -B "$repo/scripts/smoke/launcher-latency.py" prepare "$sandbox/tree-launcher-latency" || return 1
  start_shell "$sandbox/tree-launcher-latency" "$sandbox/launcher-latency.log" || return 1
  expect "latency enables launcher" ok ipc shell setPluginEnabled vgs.launcher true
  expect_poll "latency service exists" True record_exists vgs.launcher
  expect "latency summons launcher" ok ipc shell summon overlay vgs.launcher '{}'
  expect_poll "latency holds keyboard focus" true ipc smoke activeFocusIn overlay vgs.launcher
  expect_poll "latency reads its menu" true ipc smoke readInstance overlay vgs.launcher menusReady
  expect_poll "latency card has finished opening" true ipc smoke readInstance overlay vgs.launcher latencyOpeningFinished
  expect_poll "latency window has queued its initial frame" drawn ipc smoke windowDrawn overlay vgs.launcher
  nested_input_check "$sandbox/keyboard" || return 1
  socket="$(shot_socket "$rt_dir" "$nested_socket")" || return 1
  rect="$(ipc smoke windowGeometry overlay vgs.launcher QQuickTextInput "")" || return 1
  surface="$(surface_box vgs:overlay)" || return 1
  output="$smoke_log_dir/launcher-latency"
  "${shell_env[@]}" python3 "$repo/scripts/smoke/launcher-latency.py" measure \
    "$sandbox/keyboard" "$shell_qs_pid" "$socket" "$rect" "$surface" "$world_pressure_file" "$output" || return 1
  cp -- "$instance_log" "$output/shell.log" || return 1
  cp -- "$sandbox/tree-launcher-latency/shell/plugins/vgs.launcher/Launcher.qml" "$output/Launcher.qml" || return 1
  stop_shell || return 1
}

launcher_latency_complete=true
if ! launcher_latency_measure; then
  fail "launcher-latency: observation incomplete"
  launcher_latency_complete=false
fi
launcher_latency_judge() {
  local launcher_latency_summary launcher_latency_values
  local launcher_latency_min launcher_latency_max launcher_latency_pressure launcher_latency_host launcher_latency_load launcher_latency_single launcher_latency_pair
  launcher_latency_summary="$smoke_log_dir/launcher-latency/summary.json"
  launcher_latency_values="$(python3 - "$launcher_latency_summary" <<'PY'
import json, math, sys
v = json.load(open(sys.argv[1]))
print(math.floor(v["minUpperMs"]), math.ceil(v["maxUpperMs"]),
      "%.1f" % v["maxCpuSomePct"], "%.1f" % v["maxHostCpuSomePct"], "%.2f" % v["maxLoad"],
      v["singleCharacter"], v["onePressRelease"])
PY
)" || return 1
  read -r launcher_latency_min launcher_latency_max launcher_latency_pressure launcher_latency_host launcher_latency_load launcher_latency_single launcher_latency_pair \
    <<<"$launcher_latency_values"
  printf 'launcher-latency: min_ms=%s max_ms=%s cpu_some_pct=%s host_cpu_some_pct=%s load_per_core=%s proof=%s\n' \
    "$launcher_latency_min" "$launcher_latency_max" "$launcher_latency_pressure" "$launcher_latency_host" \
    "$(load_per_core "$launcher_latency_load")" "$launcher_latency_summary"
  if [[ $launcher_latency_single == True && $launcher_latency_pair == True ]]; then
    ok "one press inserts one character from one press and one release"
  else
    fail "launcher-latency: single=$launcher_latency_single pair=$launcher_latency_pair"
  fi
}
if [[ $launcher_latency_complete == true ]]; then
  launcher_latency_judge || fail "launcher-latency: summary unreadable"
fi

# Give later rows the literal input files and uninstrumented harness shell.
stop_shell
for launcher_latency_file in shell.json theme.json launcher/menu.json; do
  if [[ -e $launcher_latency_saved/$launcher_latency_file ]]; then
    cp -p -- "$launcher_latency_saved/$launcher_latency_file" "$home/.config/vgshell/$launcher_latency_file"
  else
    rm -f -- "$home/.config/vgshell/$launcher_latency_file"
  fi
done
for launcher_latency_index in {000..059}; do
  rm -- "$home/.local/share/applications/vgs-latency-o-$launcher_latency_index.desktop"
done
expect "latency fixture restores nested repeat" ok hypr reload config-only
start_shell "$repo" "$sandbox/launcher-latency-restored.log"
