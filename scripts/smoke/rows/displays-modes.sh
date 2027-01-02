# System -> Displays monitor-mode writes: the plugin's monitor trial applies
# a nested output rule, the detached guard reverts it when it is not kept,
# Keep saves it into the generated layer, a position trial reverts, and the
# guard still reverts while the shell is stopped. A kept rule that turns
# the main output off holds while the second output stays on. When the
# second output goes, the layer's guard sends the scoped rule that turns
# the main output back on. The row reads the relit output, waits for its
# bar to bind, and reads that Hyprland keeps answering and lists no
# configuration error. When the second output returns, the guard
# turns the main output off again. A reload with the main output alone
# leaves it on, and an off rule sent with no check while it is the only
# output leaves it off, with Hyprland still answering. A reload while
# Hyprland lists FALLBACK aborts Hyprland 0.57, so the row waits for
# FALLBACK to go before its next step, and hypr ends the run before any
# reload while it is listed (scripts/smoke/hypr-call.sh). An sRGB colour
# rule goes through
# trial, Keep and reload with no configuration error, and the judge refuses
# an HDR trial, since the nested panel has no EDID. WAYLAND-1 advertises
# 1920x1080@60 on cachy with Hyprland 0.57.1 and aquamarine 0.16.0
# (VGS-2383-validate-20261108, display-record, 2026-11-08). The production
# mode judge requires that advertised mode even when the fixture currently
# runs another size, so trials use it at integer scales. The unit rows hold Mirror;
# this row exercises independent outputs. Around each
# rule that turns the main output off the row waits for the shell's bar on
# it to go and to come back, so no rule turns off an output the shell has
# not bound. Each poll reads every 0.2 s for up to 5 s. The row takes the
# run's held rule out of the configuration while it tests monitor rules
# and puts it back at its end (suspend_run_base in mode-hold.sh): that rule
# loads after the generated layer, so each reload would give the output
# the held mode again and replace the rule Keep saved. A trial over a saved
# rule, and one under a monitor line the row adds to the end of the
# sandbox's hyprland.lua, each hold past the layer's reload point: the
# trial's scale change renders the layer again, and a reload then would
# load that rule or line in the trial's place within about 0.1 s
# (VGS-1712's display records). After Keep the user's line wins at the
# layer's reload, and the pane shows that the Hyprland file sets the
# display.
# Control run on 2026-10-10, host cachy, through this row after the setup
# rows: a guard copy that exits before restore leaves the trial's token
# held and writes no log, and the control reports the defect; with the
# shipped guard left in place the same check reads `token=claimed
# log=written` and fails.
# loads: bin/vgshell-greeter-layout -- a load past a process the row runs, or a copy
# loads: shell/Core/HyprlandLayer.qml -- a startup file the row observes
set -euo pipefail

user_config="$home/.config/vgshell/shell.json"
display_modes_config_saved=false
display_modes_greeter_identity=""
display_modes_greeter_probe_owned=false
display_modes_greeter_needs_refresh=false
display_modes_layer_dirty=false
display_modes_restore_config() {
  cp -- "$sandbox/shell-before-displays-modes.json" "$user_config.next" && mv -T -- "$user_config.next" "$user_config"
}
display_modes_greeter_probe_count() {
  ipc shell lent | py_reply 'import json,sys; print(json.load(sys.stdin)["system"]["probes"])'
}
# display_modes_greeter_probe AFTER: the greeter step of a completed report
# newer than probe AFTER, as sorted JSON; fails while none is.
display_modes_greeter_probe() { # AFTER
  ipc shell lent | py_reply 'import json,sys
system=json.load(sys.stdin)["system"]
step=system["steps"].get("greeter") if system["steps"] is not None else None
if system["probing"] is not False or type(system["probes"]) is not int or system["probes"] <= int(sys.argv[1]) or step is None: sys.exit(1)
if step["reason"] in ("probe-failed", "probe-timeout"): sys.exit(1)
print(json.dumps(step, sort_keys=True, separators=(",", ":")))' "$1"
}
display_modes_greeter_settled() {
  display_modes_greeter_probe 0 >/dev/null && echo true
}
display_modes_greeter_inactive() {
  [[ $(read_displays greeterReady) == false && $(read_displays layoutActive) == '""' &&
     $(read_displays layoutPending) == '""' ]] && echo true
}
# The greeter directory leaves the shared state directory by a rename into
# the row's own quarantine there: a copier that had already opened it can
# finish only in that detached tree, which the world removes.
display_modes_greeter_detach() {
  [[ -n $display_modes_greeter_identity ]] || return 0
  local live="$devices_system_root/var/lib/vgshell/greeter" detached="$display_modes_greeter_quarantine/greeter"
  [[ -d $live && ! -L $live && -O $live && $(stat -c '%d:%i' -- "$live") == "$display_modes_greeter_identity" &&
     -d $display_modes_greeter_quarantine && ! -L $display_modes_greeter_quarantine && -O $display_modes_greeter_quarantine &&
     $(stat -c '%d:%i' -- "$display_modes_greeter_quarantine") == "$display_modes_greeter_quarantine_identity" &&
     ! -e $detached && ! -L $detached ]] || return 1
  mv -T -- "$live" "$detached" || return
  display_modes_greeter_identity=""
}
display_modes_restore_greeter() { # [abandon]
  local status=0 before failures_before="$failures"
  if [[ $display_modes_greeter_probe_owned == true ]]; then
    system_status_fixture_restore || return
    display_modes_greeter_probe_owned=false
    display_modes_greeter_needs_refresh=true
  fi
  if [[ $display_modes_greeter_needs_refresh == true ]]; then
    if before="$(display_modes_greeter_probe_count)" && [[ $before =~ ^[0-9]+$ ]] &&
       rescan "the production greeter setup input is restored" &&
       expect_poll "a fresh probe restores the original greeter reading" "$display_modes_greeter_original" display_modes_greeter_probe "$before" &&
       expect_poll "the restored service has no waiting greeter layout copy" true display_modes_greeter_inactive &&
       [[ $failures -eq $failures_before ]]; then
      display_modes_greeter_needs_refresh=false
    else
      fail "displays-modes: the restored greeter reading or copy shutdown was not confirmed"
      [[ ${1:-} == abandon ]] || return 1
      status=1
    fi
  fi
  display_modes_greeter_detach || { fail "displays-modes: the owned greeter directory could not be detached"; status=1; }
  return "$status"
}
display_modes_restore_layer() {
  [[ $display_modes_layer_dirty == true ]] || return 0
  cp -- "$sandbox/layer-before-colour-control.lua" "$hypr_layer.next" && mv -T -- "$hypr_layer.next" "$hypr_layer" || return
  display_modes_layer_dirty=false
}
display_modes_restore_early() {
  local status=0
  display_modes_restore_greeter abandon || status=1
  display_modes_restore_layer || status=1
  if [[ $display_modes_config_saved == true ]]; then display_modes_restore_config || status=1; fi
  return "$status"
}
smoke_row_abandon=(display_modes_restore_early)
cp -- "$user_config" "$sandbox/shell-before-displays-modes.json"
display_modes_config_saved=true

read_displays() { ipc smoke readInstance service vgs.displays "$1"; }
invoke_displays() {
  local reply status=0
  display_record_call mark display-request "$1" "$2" >/dev/null || true
  ipc smoke displayEventBoundary "before:$1" >/dev/null || true
  reply="$(ipc smoke invokeInstance service vgs.displays "$1" "$2")" || status=$?
  display_record_call mark display-reply "$1" "$status" "$reply" >/dev/null || true
  ipc smoke displayEventBoundary "after:$1" >/dev/null || true
  printf '%s\n' "$reply"
  return "$status"
}
outputs_state() { read_displays outputs | py_reply 'import json,sys; value=json.load(sys.stdin); print("present" if isinstance(value, list) and value else "absent")'; }
output_present() { read_displays outputs | py_reply 'import json,sys; value=json.load(sys.stdin); print("present" if any(row.get("name") == sys.argv[1] and row.get("width", 0) > 0 and row.get("height", 0) > 0 for row in value) else "absent")' "$1"; }
scale_of() { hypr -j monitors all | py_reply 'import json,sys; rows=[m for m in json.load(sys.stdin) if m["name"]==sys.argv[1]]; print(rows[0]["scale"] if rows else "absent")' "$1"; }
position_of() { hypr -j monitors all | py_reply 'import json,sys; rows=[m for m in json.load(sys.stdin) if m["name"]==sys.argv[1]]; print("%sx%s" % (rows[0]["x"], rows[0]["y"]) if rows else "absent")' "$1"; }
not_trial_scale() { [[ "$(scale_of "$1")" == "$trial_scale" ]] && echo no || echo yes; }
mode_of() { hypr -j monitors all | py_reply 'import json,sys; rows=[m for m in json.load(sys.stdin) if m["name"]==sys.argv[1]]; print("%dx%d" % (rows[0]["width"], rows[0]["height"]) if rows else "absent")' "$1"; }
token_of() { read_displays trialState | py_reply 'import json,sys; print(json.load(sys.stdin).get("token",""))'; }
trial_phase() { read_displays trialState | py_reply 'import json,sys; print(json.load(sys.stdin).get("phase",""))'; }
guard_pid_for() { python3 - "$1" <<'PY'
import pathlib, sys
token = sys.argv[1]
for path in pathlib.Path("/proc").glob("[0-9]*/cmdline"):
    try:
        parts = path.read_bytes().decode(errors="ignore").split("\0")
    except OSError:
        continue
    if token in parts:
        print(path.parent.name)
        raise SystemExit
print("absent")
PY
}
guard_running() { [[ "$(guard_pid_for "$1")" == absent ]] && echo no || echo yes; }
# guard_left TOKEN: what a guard left of a trial. A guard that restores
# first renames the token file, and every guard that reaches its deadline
# writes TOKEN.log. A configuration reload also puts the scale back, so the
# scale does not say whether a guard restored.
guard_left() { echo "token=$([[ -e $1 ]] && echo held || echo claimed) log=$([[ -e $1.log ]] && echo written || echo none)"; }
rule_json() {
  python3 - "$1" "$2" "$3" "${4:-}" <<'PY'
import json, sys
name, mode, scale, peer = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]
w, h = map(int, mode.split("x"))
rules = {name: {"mode": {"width": w, "height": h, "refresh": 60}, "position": {"x": 0, "y": 0}, "scale": scale, "transform": 0}}
if peer:
    rules[peer] = {"mode": {"width": w, "height": h, "refresh": 60}, "position": {"x": -w, "y": 0}, "scale": 1, "transform": 0}
print(json.dumps(rules))
PY
}
position_rule_json() {
  python3 - "$1" "$2" "$3" <<'PY'
import json, sys
name, x, y = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
print(json.dumps({name: {"position": {"x": x, "y": y}}}))
PY
}
layer_scale_of() { grep -o -E "hl\.monitor\(\{ output = \"$1\"[^}]*scale = [0-9.]+" "$hypr_layer" | grep -o -E '[0-9.]+$' | tail -n 1 || echo none; }
scale_and_phase() { echo "$(scale_of "$1") $(trial_phase)"; }
# Probe owns displayed words, including link markup and no-break spaces.
pane_says_file() { ipc smoke itemTexts window vgs.displays DisplayedText | py_reply '
import json, sys
texts = [t for item in json.load(sys.stdin) for t in item]
print("yes" if "This display does not use the settings that you saved here. If your Hyprland config sets this display, that file wins." in texts else "no: " + json.dumps(texts)[:300])'; }
layer_has_rule() { grep -q -E 'hl\.monitor[[:space:]]*\(' "$hypr_layer" && echo yes || echo no; }
hold_file_state() { [[ -e $mode_hold_file ]] && echo present || echo absent; }
disabled_of() { hypr -j monitors all | py_reply 'import json,sys; rows=[m for m in json.load(sys.stdin) if m["name"]==sys.argv[1]]; print(str(rows[0]["disabled"]).lower() if rows else "absent")' "$1"; }
# The outputs Hyprland lists as on, FALLBACK left out, or none.
lit_outputs() { hypr -j monitors all | py_reply 'import json,sys; print(" ".join(m["name"] for m in json.load(sys.stdin) if not m["disabled"] and m["name"] != "FALLBACK") or "none")'; }
fallback_listed() { hypr -j monitors all | py_reply 'import json,sys; print("yes" if any(m["name"] == "FALLBACK" for m in json.load(sys.stdin)) else "no")'; }
# A Lua eval that changes nothing: Hyprland answers ok while it runs.
hypr_answers() { hypr eval "local vgs_smoke_answer = true"; }
# The configuration errors as a JSON list, read with no reload. A `hyprctl
# eval` empties the list (hypr_reload_errors), so it is read before the
# row's next eval.
config_errors() { hypr -j configerrors | py_reply 'import json,sys; print(json.dumps([e for e in json.load(sys.stdin) if e]))'; }
layer_turns_off() { grep -q -F -x -- "    local vgs_monitors_off = { \"$1\" }" "$hypr_layer" && echo yes || echo no; }
off_rule_json() {
  python3 - "$1" "$2" <<'PY'
import json, sys
name, mode = sys.argv[1], sys.argv[2]
w, h = map(int, mode.split("x"))
print(json.dumps({name: {"mode": {"width": w, "height": h, "refresh": 60}, "position": {"x": 0, "y": 0}, "scale": 1, "transform": 0, "disabled": True}}))
PY
}
preset_of() { hypr -j monitors all | py_reply 'import json,sys; rows=[m for m in json.load(sys.stdin) if m["name"]==sys.argv[1]]; print(rows[0]["colorManagementPreset"] if rows else "absent")' "$1"; }
service_scale_of() { read_displays outputs | py_reply 'import json,sys; rows=[m for m in json.load(sys.stdin) if m["name"]==sys.argv[1]]; print(rows[0]["scale"] if rows else "absent")' "$1"; }
trial_failure() { read_displays trialState | py_reply 'import json,sys; print(json.load(sys.stdin).get("failure") or "none")'; }
reload_names_cm() { hypr_reload_errors | py_reply 'import json,sys; print("yes" if any("cm" in e for e in json.load(sys.stdin)) else "no")'; }
layer_sets_colour() { grep -q -F -- "cm = \"$1\"" "$hypr_layer" && echo yes || echo no; }
colour_rule_json() {
  python3 - "$1" "$2" "$3" "$4" <<'PY'
import json, sys
name, mode, scale, cm = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]
w, h = map(int, mode.split("x"))
print(json.dumps({name: {"mode": {"width": w, "height": h, "refresh": 60}, "position": {"x": 0, "y": 0}, "scale": scale, "transform": 0, "cm": cm}}))
PY
}

expect "enabling vgs.displays for display modes is allowed" ok ipc shell setPluginEnabled vgs.displays true
expect_poll "vgs.displays is built for display modes" True record_exists vgs.displays
expect_poll "vgs.displays has outputs" present outputs_state
# The system status fixture reports the greeter step set up, and the
# directory set-up leaves is made in the world's state directory, which the
# shell reads at its fixed /var/lib/vgshell (gpu-fence.sh --vpn-state). The
# capability, the service and the unprivileged copier keep their own paths.
source "$repo/scripts/smoke/network-dns.sh"
expect_poll "the original greeter setup probe settles" true display_modes_greeter_settled
display_modes_greeter_original="$(display_modes_greeter_probe 0)" || return 1
if [[ $display_modes_greeter_original == *'"state":"ready"'* ]]; then
  fail "displays-modes: greeter setup was already ready before the fixture"
  return 1
fi
display_modes_greeter_count="$(display_modes_greeter_probe_count)" || return 1
[[ $display_modes_greeter_count =~ ^[0-9]+$ ]] || return 1
display_modes_greeter_backing="$devices_system_root/var/lib/vgshell"
display_modes_greeter_quarantine="$(mktemp -d -- "$display_modes_greeter_backing/.displays-modes.XXXXXX")"
display_modes_greeter_quarantine_identity="$(stat -c '%d:%i' -- "$display_modes_greeter_quarantine")"
mkdir -m 0755 -- "$display_modes_greeter_backing/greeter"
display_modes_greeter_identity="$(stat -c '%d:%i' -- "$display_modes_greeter_backing/greeter")"
mkdir -m 0755 -- "$display_modes_greeter_backing/greeter/theme" "$display_modes_greeter_backing/greeter/theme/vgshell"
layout_fixture=/var/lib/vgshell/greeter/theme/vgshell
[[ -d $layout_fixture && -O $layout_fixture && $(stat -c '%a' -- "$layout_fixture") == 755 &&
   $(realpath -e -- "$layout_fixture") == "$layout_fixture" &&
   $layout_fixture -ef $display_modes_greeter_backing/greeter/theme/vgshell ]] || return 1
display_modes_greeter_failures="$failures"
system_status_fixture_setup '{"greeter":{"state":"ready","reason":"granted"}}' || return 1
display_modes_greeter_probe_owned=true
rescan "the saved-layout fixture supplies a ready greeter destination"
expect_poll "a fresh system probe reports the greeter setup" '{"reason":"granted","state":"ready"}' display_modes_greeter_probe "$display_modes_greeter_count"
expect_poll "the saved-layout service observes its ready setup input" true read_displays greeterReady
[[ $failures -eq $display_modes_greeter_failures ]] || return 1
# Both readers print sorted JSON with whole numbers as integers, since
# Hyprland prints 60.00000 where the copy holds 60.
layout_copy_value() {
  python3 - "$layout_fixture/displays.json" <<'PY'
import json, sys
def whole(v):
    if isinstance(v, float) and v.is_integer(): return int(v)
    if isinstance(v, dict): return {k: whole(x) for k, x in v.items()}
    return v
try:
    with open(sys.argv[1]) as source:
        value = json.load(source)
    print(json.dumps(whole(value), sort_keys=True, separators=(",", ":")))
except (OSError, ValueError):
    print("unreadable")
PY
}
# greeter_copy_json SAVED PRIMARY: the copy the login screen should hold,
# built from Hyprland's own reading: SAVED, plus each listed output SAVED
# names no rule for as Hyprland applied it, keyed by its identifier, or by
# its connector where a tiled group shares one, and one that is off as off
# alone.
greeter_copy_json() {
  hypr -j monitors all | py_reply '
import json, sys
def whole(v):
    if isinstance(v, float) and v.is_integer(): return int(v)
    if isinstance(v, dict): return {k: whole(x) for k, x in v.items()}
    return v
saved, primary = json.loads(sys.argv[1]), sys.argv[2]
rows = json.load(sys.stdin)
def ident(m):
    return m["name"] if m["serial"] == "" else "desc:" + (m["make"] + " " + m["model"] + " " + m["serial"]).strip().replace(",", "")
def key(m):
    return m["name"] if sum(1 for o in rows if ident(o) == ident(m)) > 1 else ident(m)
outputs = dict(saved)
for m in rows:
    if m["name"] in saved or ident(m) in saved:
        continue
    if m["disabled"]:
        outputs[key(m)] = {"disabled": True}
        continue
    rule = {"position": {"x": m["x"], "y": m["y"]}, "scale": m["scale"], "transform": m["transform"]}
    if m["width"] > 0 and m["height"] > 0:
        rule["mode"] = {"width": m["width"], "height": m["height"], "refresh": m["refreshRate"]}
    if m["mirrorOf"] != "none":
        rule["mirror"] = key(next(o for o in rows if str(o["id"]) == m["mirrorOf"]))
    outputs[key(m)] = rule
print(json.dumps(whole({"outputs": outputs, "primaryOutput": primary}), sort_keys=True, separators=(",", ":")))
' "$1" "$2"
}
expect_poll "ready setup copies the running layout while nothing is saved" "$(greeter_copy_json '{}' '')" layout_copy_value
display_record_call mark displays-row-start >/dev/null || true
display_record_call require-display "$shell_pid" "$shell_qs_pid" >/dev/null || true
display_observer_arm="$(ipc smoke displayEventArm displays-modes)" || display_observer_arm=unavailable
display_record_call mark display-observer-arm "$display_observer_arm" >/dev/null || true

output="$(first_name)"
base="$(unscaled_mode_of "$output")"
trial_mode=1920x1080
trial_scale=2
position_x="${base%x*}"
position_y=128
extra_output=SMOKE-DISPLAYS-MODES
display_modes_output_owned=false
shell_bar_on() { local screens; screens="$(bar_screens)" || return; [[ " $screens " == *" $1 "* ]] && echo yes || echo no; }
display_modes_remove_output() {
  [[ $display_modes_output_owned == true ]] || return 0
  if ! create_output_remove "$extra_output"; then
    fail "the nested compositor removes the second output"
    return 1
  fi
  display_modes_output_owned=false
  ok "the nested compositor removes the second output"
  expect_poll "the shell drops its bar on the removed second output" no shell_bar_on "$extra_output"
}
# display_modes_redock LABEL: the second output back, owned by the row,
# while only FALLBACK is lit. $output is off, so the output copies the
# row's base mode. A failure ends the row through its abandon, since every
# later step needs an output other than FALLBACK lit.
display_modes_redock() {
  local created
  if created="$(create_output "$extra_output" "$base")"; then
    display_modes_output_owned=true
    ok "$1"
    return 0
  fi
  fail "$1: $created"
  return 1
}
display_modes_abandon() {
  local main_off main_on status=0
  main_off="$(disabled_of "$output")" || main_off=unreadable
  # With $output off and no second output, only FALLBACK is lit, and the
  # next reload would abort Hyprland: the second output comes back first.
  if [[ $display_modes_output_owned != true && $main_off != false ]]; then
    if display_modes_created="$(create_output "$extra_output" "$base")"; then
      display_modes_output_owned=true
      ok "abandon adds the second output back while $output is off"
    else
      fail "abandon adds the second output back while $output is off: $display_modes_created"
    fi
  fi
  if [[ $display_modes_output_owned == true ]]; then
    expect "abandon restores $output before removing the second output" ok hypr eval "hl.monitor({ output = \"$output\", disabled = false })"
    expect_poll "abandon reads $output on before removing the second output" false disabled_of "$output"
    # Removing the second output while $output is off would leave only
    # FALLBACK lit.
    main_on="$(disabled_of "$output")" || main_on=unreadable
    if [[ $main_on == false ]]; then
      display_modes_remove_output || :
    else
      fail "abandon keeps the second output: $output-disabled=$main_on"
    fi
  fi
  # resume_run_base reloads; hypr ends the run before a reload while
  # Hyprland lists FALLBACK (scripts/smoke/hypr-call.sh).
  expect_poll "abandon waits for FALLBACK to go before the run base is held again" no fallback_listed
  display_modes_restore_early || status=1
  resume_run_base "display modes" || status=1
  return "$status"
}
suspend_run_base "display modes"
smoke_row_abandon=(display_modes_abandon)

expect "the display starts at scale 1" 1 scale_of "$output"
if display_modes_created="$(create_output "$extra_output")"; then
  display_modes_output_owned=true
  expect "the nested compositor adds a monitor for display positions" ok printf '%s\n' "$display_modes_created"
else
  fail "the nested compositor adds a monitor for display positions: $display_modes_created"
fi
expect_poll "vgs.displays still has outputs after the second monitor appears" present outputs_state
expect_poll "vgs.displays reads the second monitor with a sized mode" present output_present "$extra_output"
extra_base_position="$(position_of "$extra_output")"
extra_position_rules="$(position_rule_json "$extra_output" "$position_x" "$position_y")"
# A trial starts once no guard may still restore: until then it is refused
# with monitors-trial=settling.
expect_poll "the second output's position trial starts" ok invoke_displays trialRules "$extra_position_rules"
expect_poll "the second output's position trial reads back ${position_x}x${position_y}" "${position_x}x${position_y}" position_of "$extra_output"
sleep 16
expect_poll "the guard reverts the second output's position trial" "$extra_base_position" position_of "$extra_output"
greeter_before_trial="$(greeter_copy_json '{}' '')"
expect_poll "the greeter copy follows the running layout after the guard" "$greeter_before_trial" layout_copy_value
# Give the judge and compositor the connected layout together. The peer's
# right edge stays at x=0 across primary scales and fixture restoration;
# a raw fixture eval would not refresh MonitorState before the next trial.
rules="$(rule_json "$output" "$trial_mode" "$trial_scale" "$extra_output")"
expect_poll "the display trial starts" ok invoke_displays trialRules "$rules"
expect_poll "the trial applies scale $trial_scale" "$trial_scale" scale_of "$output"
expect "a trial is never copied to the greeter" "$greeter_before_trial" layout_copy_value
token="$(token_of)"
sleep 16
expect_poll "the guard reverts the unkept trial" 1 scale_of "$output"

expect_poll "the second display trial starts" ok invoke_displays trialRules "$rules"
expect_poll "the second trial applies scale $trial_scale" "$trial_scale" scale_of "$output"
token="$(token_of)"
expect "Keep saves the rule" ok invoke_displays keepTrial "{\"token\":\"$token\",\"rules\":$rules}"
expect_poll "the layer holds the saved monitor rule" yes layer_has_rule
expect_poll "Keep automatically hands the confirmed saved rule to the greeter" "$(greeter_copy_json "$rules" '')" layout_copy_value
save_primary_output() {
  python3 - "$user_config" "$output" <<'PY'
import json, os, sys
path, primary = sys.argv[1:]
with open(path) as source:
    config = json.load(source)
rows = [row for row in config["plugins"] if row["id"] == "vgs.displays"]
if len(rows) != 1:
    raise SystemExit("primary-output: displays-plugin=absent-or-ambiguous")
rows[0]["primaryOutput"] = primary
with open(path + ".tmp", "w") as target:
    json.dump(config, target)
os.replace(path + ".tmp", path)
print("ok")
PY
}
expect "the primary output is saved after Keep" ok save_primary_output
expect_poll "a primary-only saved change automatically updates the greeter" "$(greeter_copy_json "$rules" "$output")" layout_copy_value
if [[ ${#mode_hold_suspended[@]} -gt 0 ]]; then
  expect "the run's held rule is out of the configuration when the kept rule reloads" absent hold_file_state
fi
expect "reload keeps the saved rule" ok hypr reload config-only
expect_poll "the kept rule survives reload" "$trial_scale" scale_of "$output"
expect "clearing saved display rules is allowed" ok invoke_displays clearRules ""
expect_poll "the layer drops the saved monitor rule" no layer_has_rule
expect_poll "clear hands the greeter the running layout and keeps the primary" "$(greeter_copy_json '{}' "$output")" layout_copy_value
display_modes_restore_greeter
expect "reload drops the saved rule" ok hypr reload config-only
release_mode "display modes restores $output" "$output" "$base" 1

expect_poll "the stopped-shell trial starts" ok invoke_displays trialRules "$rules"
expect_poll "the stopped-shell trial applies scale $trial_scale" "$trial_scale" scale_of "$output"
token="$(token_of)"
expect_poll "the detached guard is running before the shell stops" yes guard_running "$token"
kill -STOP "$shell_qs_pid"
expect "the guard path can restore while the shell is stopped" ok output_mode "$output" "$base" 1
expect_poll "the guard reverts while the shell is stopped" yes not_trial_scale "$output"
kill -CONT "$shell_qs_pid"
expect_poll "the shell resumes after the guard control" ok ipc shell ping
expect "the shell clears the stopped-shell trial" ok invoke_displays revertTrial "$token"
expect_poll "the stopped-shell trial state is idle" idle trial_phase

cp -- "$repo/bin/vgshell-display-guard" "$repo/bin/vgshell-display-guard.good"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/bin/vgshell-display-guard"
chmod 755 "$repo/bin/vgshell-display-guard"
expect_poll "the control display trial starts" ok invoke_displays trialRules "$rules"
expect_poll "the control trial applies scale $trial_scale" "$trial_scale" scale_of "$output"
token="$(token_of)"
sleep 16
expect "control: a guard that never restores leaves the trial's token held and no guard log" "token=held log=none" guard_left "$token"
# A shipped guard would have claimed it; left, the shell counts it as a
# guard at work for 30 listings.
rm -f -- "${token:?}"
mv -f -- "$repo/bin/vgshell-display-guard.good" "$repo/bin/vgshell-display-guard"
release_mode "display modes control restores $output" "$output" "$base" 1

# The row turns $output off and on within one Quickshell j/monitors round
# trip. Quickshell 0.3.1 HyprlandIpc::refreshMonitors in
# src/wayland/hyprland/ipc/connection.cpp can apply a monitors answer
# older than the events, drop $output from its list, and warn at the row's
# next removal of it. Nothing else is lost; the next refresh lists it
# again. When the main output is off and no other is left, Hyprland lists
# FALLBACK, and Quickshell warns when FALLBACK goes because it never
# tracked it.
# An output that goes off before the shell has bound it ends the shell.
# Hyprland 0.56.2 over libwayland 1.26.0 answers the late wl_registry bind
# with `global wl_output (N) is unavailable`, a protocol error, and Qt
# 6.11.2 exits the process on one: the runner logs `The Wayland connection
# experienced a fatal error: Protocol error` and `shell=exited status=255`,
# and Quickshell writes no crash report (this row's off control in a loop
# with no wait, after the hyprland, clipboard and monitor-outputs rows,
# ended the shell at its repeat 17 on 2026-10-11, host cachy; with the
# waits it ran 40). The shell builds a bar only on an output it has
# bound, so the row waits for that bar to go after each rule that turns
# $output off and for it to come back before the next one.
display_modes_output_regex_safe() { [[ $output =~ ^[A-Za-z0-9_-]+$ ]] && echo yes || echo no; }
expect "the output name is regex-safe for the warning excuse" yes display_modes_output_regex_safe
expected_errors+=("WARN quickshell\\.hyprland\\.ipc: Got removal for monitor \"(FALLBACK|$output)\" which was not previously tracked\\.")
display_modes_warning_filter_control() {
  local log="$sandbox/display-modes-warning-control.log" output_line extra_line got
  output_line="2026-01-01 00:00:00.000  WARN quickshell.hyprland.ipc: Got removal for monitor \"$output\" which was not previously tracked."
  extra_line="2026-01-01 00:00:00.000  WARN quickshell.hyprland.ipc: Got removal for monitor \"$extra_output\" which was not previously tracked."
  printf '%s\n%s\n' "$output_line" "$extra_line" >"$log"
  got="$(unexpected_log_errors "$log")" || return
  if [[ $got == "$extra_line" ]]; then echo only-other; elif [[ -z $got ]]; then echo none; else printf '%s\n' "$got"; fi
}
expect "control: the same warning for another monitor still fails the log check" only-other display_modes_warning_filter_control
off_rules="$(off_rule_json "$output" "$trial_mode")"
expect_poll "the off trial starts" ok invoke_displays trialRules "$off_rules"
expect_poll "the off trial turns $output off" true disabled_of "$output"
expect_poll "the shell drops its bar on $output once it is off" no shell_bar_on "$output"
token="$(token_of)"
expect "Keep saves the off rule" ok invoke_displays keepTrial "{\"token\":\"$token\",\"rules\":$off_rules}"
expect_poll "the layer turns $output off inside its check" yes layer_turns_off "$output"
expect "reload with the second output on" ok hypr reload config-only
expect_poll "the kept off rule holds while the second output is on" true disabled_of "$output"

# Undock with $output off. The guard's oneshot timer runs once the
# removal's pass returns and sends the scoped relight. Re-dock may turn
# $output off again only once the shell has bound it.
display_modes_remove_output
expect_poll "the guard relights $output once the second output goes" "$output" lit_outputs
expect_poll "FALLBACK goes once the guard relights $output" no fallback_listed
expect_poll "the shell holds a bar on the relit $output before re-dock turns it off" yes shell_bar_on "$output"
expect "Hyprland reports no configuration error" '[]' config_errors
expect "Hyprland keeps answering after the guard's timer" ok hypr_answers
# Re-dock: the guard turns $output off again.
display_modes_redock "the nested compositor adds the second output back"
expect_poll "FALLBACK goes once the second output is back" no fallback_listed
expect_poll "the shell builds its bar on the second output once it is back" yes shell_bar_on "$extra_output"
expect "the guard keeps $output off once the second output is back" true disabled_of "$output"
expect "the row turns $output on while the second output is on" ok hypr eval "hl.monitor({ output = \"$output\", disabled = false })"
expect_poll "$output is on before the second output goes again" false disabled_of "$output"
expect_poll "the shell holds a bar on $output before the second output goes again" yes shell_bar_on "$output"
display_modes_remove_output
rules="$(rule_json "$output" "$trial_mode" "$trial_scale")"
expect "reload with $output alone" ok hypr reload config-only
expect_poll "$output stays on after a reload with no other output" false disabled_of "$output"

# Control: the same rule with no check, sent while $output is the only
# output, leaves it off, which the layer's check prevents. The row recovers
# with no reload, since only FALLBACK is lit.
expect "control: the unchecked off rule is sent" ok hypr eval "hl.monitor({ output = \"$output\", disabled = true })"
expect_poll "control: an unchecked off rule leaves the only output off" true disabled_of "$output"
expect_poll "the shell drops its bar on $output after the control" no shell_bar_on "$output"
expect "Hyprland keeps answering with only FALLBACK lit after the control" ok hypr_answers
display_modes_redock "the nested compositor adds the second output after the control"
expect "the row turns $output on after the control" ok hypr eval "hl.monitor({ output = \"$output\", disabled = false })"
expect_poll "$output is on after the control" false disabled_of "$output"
expect_poll "the shell holds a bar on $output again after the control" yes shell_bar_on "$output"
display_modes_remove_output
expect_poll "FALLBACK is gone before the off rule is cleared" no fallback_listed
expect "clearing the off rule is allowed" ok invoke_displays clearRules ""
expect_poll "the layer drops the off rule" no layer_has_rule
expect "reload drops the off rule" ok hypr reload config-only
release_mode "display modes restores $output after the off rule" "$output" "$base" 1
expect_poll "Quickshell's focused monitor is $output again after the off steps" "\"$output\"" ipc smoke readInstance service vgs.displays focusedOutput

# Colour: the nested panel has no EDID, so sRGB is the one colour mode it
# offers. An sRGB rule goes through trial, Keep and reload with no error
# from Hyprland for its colour fields. The rule takes the advertised
# mode at the whole scale whole_scale_mode picks for it. The service holds no panel reading, so a first HDR trial finds the panels
# unread and asks for them, and the judge then refuses HDR before it
# reaches Hyprland.
colour_mode_scale="$(whole_scale_mode "$trial_mode")"
colour_mode="${colour_mode_scale% *}"
colour_scale="${colour_mode_scale#* }"
colour_rules="$(colour_rule_json "$output" "$colour_mode" "$colour_scale" srgb)"
expect "the sRGB trial starts" ok invoke_displays trialRules "$colour_rules"
expect_poll "the shell reads the sRGB trial's scale back after Hyprland answers it" "$colour_scale" service_scale_of "$output"
expect "Hyprland answers the sRGB trial with no error" none trial_failure
token="$(token_of)"
expect "Keep saves the sRGB rule" ok invoke_displays keepTrial "{\"token\":\"$token\",\"rules\":$colour_rules}"
expect_poll "the layer sets $output to sRGB" yes layer_sets_colour srgb
expect "Hyprland reloads the sRGB rule with no configuration error" '[]' hypr_reload_errors
expect_poll "the kept sRGB rule's scale survives the reload" "$colour_scale" scale_of "$output"
expect "$output shows sRGB after the reload" srgb preset_of "$output"
# Control: a colour value Hyprland rejects, put in the layer by hand, is
# what the configuration errors read after a reload name.
cp -- "$hypr_layer" "$sandbox/layer-before-colour-control.lua"
display_modes_layer_dirty=true
printf 'hl.monitor({ output = "%s", cm = "rec709" })\n' "$output" >>"$hypr_layer"
expect "control: a colour value Hyprland rejects is named in the configuration errors" yes reload_names_cm
display_modes_restore_layer
expect "the layer reloads with no configuration error after the control" '[]' hypr_reload_errors
expect "a first HDR trial finds the panels unread" "refused: monitors.$output support=unread" invoke_displays trialRules "{\"$output\":{\"cm\":\"hdr\"}}"
expect_poll "the judge refuses an HDR trial on a panel without HDR" "refused: monitors.$output.cm=unsupported cm=hdr" invoke_displays trialRules "{\"$output\":{\"cm\":\"hdr\"}}"
expect "the refused HDR trial leaves the trial idle" idle trial_phase
expect "clearing the sRGB rule is allowed" ok invoke_displays clearRules ""
expect_poll "the layer drops the sRGB rule" no layer_has_rule
expect "reload drops the sRGB rule" ok hypr reload config-only
release_mode "display modes restores $output after the colour rule" "$output" "$base" 1

# A trial over a saved rule holds past the layer's reload point, and Keep
# writes it into the layer.
expect "the trial for a saved rule starts" ok invoke_displays trialRules "$rules"
expect_poll "the trial for a saved rule applies scale $trial_scale" "$trial_scale" scale_of "$output"
token="$(token_of)"
expect "Keep saves the rule a later trial runs over" ok invoke_displays keepTrial "{\"token\":\"$token\",\"rules\":$rules}"
expect_poll "the layer holds the saved rule at scale $trial_scale" "$trial_scale" layer_scale_of "$output"
expect_poll "the saved rule's scale survives its reload" "$trial_scale" scale_of "$output"
over_rules="$(rule_json "$output" "$trial_mode" 1)"
expect "the trial over the saved rule starts" ok invoke_displays trialRules "$over_rules"
expect_poll "the trial over the saved rule applies scale 1" 1 scale_of "$output"
sleep 2
expect "the trial over the saved rule holds past the layer's reload point" "1 holding" scale_and_phase "$output"
expect "the layer keeps the saved rule while the trial runs" "$trial_scale" layer_scale_of "$output"
token="$(token_of)"
expect "Keep saves the trial over the saved rule" ok invoke_displays keepTrial "{\"token\":\"$token\",\"rules\":$over_rules}"
expect_poll "the layer writes the kept rule once the trial ends" 1 layer_scale_of "$output"
expect "reload keeps the rule kept over the saved one" ok hypr reload config-only
expect_poll "the rule kept over the saved one survives reload" 1 scale_of "$output"

# A trial under the user's own later monitor line holds past the layer's
# reload point too. After Keep the user's line wins at the layer's reload,
# and the pane shows that the Hyprland file sets the display.
hypr_lua_save displays-modes-user-line
monitor_rule "$output" "$base" 1 >>"$home/.config/hypr/hyprland.lua"
expect "a reload loads the user's later monitor line" ok hypr reload config-only
expect "the deep link opens System → Displays for the user's line" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
expect_poll "the System window mounts the displays pane for the user's line" '["vgs.displays"]' window_panes
expect "the trial under the user's line starts" ok invoke_displays trialRules "$rules"
expect_poll "the trial under the user's line applies scale $trial_scale" "$trial_scale" scale_of "$output"
sleep 2
expect "the trial under the user's line holds past the layer's reload point" "$trial_scale holding" scale_and_phase "$output"
token="$(token_of)"
expect "Keep saves the trial under the user's line" ok invoke_displays keepTrial "{\"token\":\"$token\",\"rules\":$rules}"
expect_poll "the layer writes the rule kept under the user's line" "$trial_scale" layer_scale_of "$output"
expect_poll "the user's later monitor line wins at the reload after Keep" 1 scale_of "$output"
expect_poll "the pane says the Hyprland file sets the display" yes pane_says_file
expect "hiding the System window after the user's line is allowed" ok ipc shell hide window vgs.system
hypr_lua_restore displays-modes-user-line || fail "display modes puts the sandbox's hyprland.lua back after the user's line"
expect "clearing the rule kept under the user's line is allowed" ok invoke_displays clearRules ""
expect_poll "the layer drops the rule kept under the user's line" no layer_has_rule
expect "reload drops the user's monitor line" ok hypr reload config-only
release_mode "display modes restores $output after the user's line" "$output" "$base" 1
resume_run_base "display modes"

smoke_row_abandon=(display_modes_restore_early)
display_modes_restore_config
expect "disabling vgs.displays after display modes is allowed" ok ipc shell setPluginEnabled vgs.displays false
display_observer_stop="$(ipc smoke displayEventStop displays-modes-end)" || display_observer_stop=unavailable
display_observer_state="$(ipc smoke displayEventState)" || display_observer_state=unavailable
display_record_call mark displays-row-end "$display_observer_stop" "$display_observer_state" >/dev/null || true
smoke_row_abandon=()
