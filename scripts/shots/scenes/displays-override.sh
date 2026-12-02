# Sourced by scripts/sandbox-shots.sh.

scene_displays-override_ships() { ships_plugin vgs.system vgs.displays; }

# displays-override, taken only when named: System → Displays after Keep
# saved a rule at scale 2 that a monitor line the user's hyprland.lua loads
# after the layer replaces, holding the output at the mode it read, so the
# pane says the Hyprland file sets the display, with its link.
displays_layer_rule() {
  local status=0
  grep -q -E 'hl\.monitor[[:space:]]*\(' "$home/.local/state/vgshell/hypr/vgs.lua" || status=$?
  case "$status" in 0) echo yes ;; 1) echo no ;; *) return "$status" ;; esac
}

displays_trial() { ipc smoke readInstance service vgs.displays trialState | py_reply 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1], ""))' "$1"; }

scene_displays-override() { # MODE
  local id output held rules
  local -A was=()
  for id in vgs.displays vgs.system; do
    was[$id]="$(plugin_enabled "$id")" || { fail "the override shot cannot read whether $id is enabled"; return; }
    expect "enabling $id for the override shot is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id is built for the override shot" True record_exists "$id"
  done
  output="$(first_name)" && held="$(mode_scale_of "$output")" || { fail "the override shot's output is unreadable"; return; }
  rules="$(python3 - "$output" "$(hidpi_mode_of "$output")" <<'PY'
import json, sys
w, h = map(int, sys.argv[2].split("x"))
print(json.dumps({sys.argv[1]: {"mode": {"width": w, "height": h, "refresh": 60}, "position": {"x": 0, "y": 0}, "scale": 2, "transform": 0}}))
PY
)" || { fail "the override shot's rule is not built"; return; }
  hypr_lua_save displays-override
  monitor_rule "$output" "${held% scale=*}" "${held##*scale=}" >>"$home/.config/hypr/hyprland.lua"
  expect "hyprland.lua loads the override shot's monitor line" ok hypr reload config-only
  expect "the override shot's trial starts" ok ipc smoke invokeInstance service vgs.displays trialRules "$rules"
  expect_poll "the override shot's trial holds" holding displays_trial phase
  expect "Keep saves the override shot's rule" ok ipc smoke invokeInstance service vgs.displays keepTrial "{\"token\":\"$(displays_trial token)\",\"rules\":$rules}"
  expect_poll "the user's line holds $output at $held after Keep" "$held" mode_scale_of "$output"
  expect "System → Displays summons for the override shot" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
  expect_poll "System → Displays is shown for the override shot" '["vgs.displays"]' window_panes
  park_pointer
  take "displays-override-$1"
  expect "the System window hides after the override shot" ok ipc shell hide window vgs.system
  # The layer drops the kept rule before the user's line goes, or the
  # reload would load that rule with no later line to replace it.
  expect "clearing the override shot's rule is allowed" ok ipc smoke invokeInstance service vgs.displays clearRules ""
  expect_poll "the layer drops the override shot's rule" no displays_layer_rule
  hypr_lua_restore displays-override || fail "hyprland.lua is put back after the override shot"
  expect "the nested instance reloads without the override shot's line" ok hypr reload config-only
  expect_poll "$output is back at $held after the override shot" "$held" mode_scale_of "$output"
  for id in vgs.system vgs.displays; do
    [[ ${was[$id]} == True ]] || expect "disabling $id after the override shot is allowed" ok ipc shell setPluginEnabled "$id" false
  done
}
