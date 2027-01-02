# The user's Appearance values over the theme (D104): capability
# `appearance`, the one writer of shell.json `appearance`, Theme's one
# resolution of it, the Hyprland layer that writes it, and the Motion,
# Windows, Corners and Fonts sections of the System window that set it.
#
# Through the acme.appearance fixture the row writes a corner radius of 12
# and reads it in the file, in the capability, in the window radius token,
# in a flyout's token left at the theme's 0, in the nested Hyprland's
# rounding and in its group tab rounding at half the radius times the
# layer's highest monitor scale; it reads that the capability refuses Use my
# Hyprland value for the control radius and a card shape outside Rounded and
# Square and writes nothing, that a Square card shape is written beside the
# corner radius with Rounded read while none is stored, that a motion style
# reaches the Hyprland preset, and that an
# unset puts the theme's values back. An interface font of the bundled
# JetBrains Mono reaches the reading text, and one of the bundled Inter
# Variable the capitals of the bar and of labels while code keeps the
# fixed-width family; a terminal font sets no token and ends with a theme
# follow, which the runner logs, and a family that holds a line break is
# refused. Only the fixture holds the capability.
#
# In the Windows section it reads the corner radius Set by theme, clicks the
# slider to about 24, adds a user line `rounding = 10` after the VGS loading line,
# reads that the section's value holds over it and that the row names the
# user's 10, clicks the line's Use Hyprland value link and reads the setting, the layer's
# radius group and VGS's rounding gone, Hyprland's 10 shown and the keys on
# the slider, then Use theme value. A section a click on the sidebar opens
# shows no focus ring. In the Motion
# section Space turns Motion off and every duration goes still, Use theme
# value moves them again, and Window animations writes Hyprland's
# animations until switched back to the user's config.
# In the Corners section End sets the control radius to 16, which
# rounds buttons and text fields 16, a 16 px checkbox
# to a circle, 8, and a card 16 * 3^0.25 = 21.1. In the Fonts section the
# keys start on the interface font's select, Down chooses the next family
# the list offers, which the reading text and the bar then draw in, and Use theme
# value puts the theme's back. The row takes three names from fontconfig in
# the shell's environment, each the first one Qt lists too: a proportional
# name, one fontconfig lists for no fixed-width font; an icon name, the
# first name of a fixed-width font that misses a printable ASCII character,
# such as an icon or emoji font, that no fixed-width font covering them
# shares; and a style name, one fontconfig lists for a font that no font has
# as its first name. The terminal font's list holds a family and neither the
# proportional nor the icon name, and the interface font's list holds a
# family and not the style name. A click opens the terminal font's list,
# Down and Enter choose its first family, and the choice ends with a follow.
# A sandbox with no such name leaves that check not measured.
#
# Control run on 2026-10-08, host cachy, through this row after
# hyprland-consent, on a source_tree copy of the shell whose
# ThemeLogic.APPEARANCE_RATIOS gives flyouts the full radius: "a flyout
# takes three quarters of it, 12 * 0.75" and "a menu entry follows its
# menu" failed, each reading 12.
# Control run on 2026-10-09, host cachy, through this row after
# hyprland-consent, on a source_tree copy of the shell whose shell.qml asks
# for no follow when the terminal font changes: the four checks that a
# terminal font "ends with a theme follow" failed, and no other check did.
# Control runs on 2026-10-09, host cachy, through this row after
# hyprland-consent, each on a source_tree copy of the shell with one rule
# of vgs.fonts's FontsLogic.js removed, and on each only the named check
# failed, reading listed: a terminal font that need not draw printable
# ASCII, "the terminal font's list leaves out fixed-width fonts that draw
# no text"; an interface list that keeps style names, "the interface font's
# list holds no style name"; and a terminal font that need not be
# fixed-width, its Fonts section printing every font's charset, "the
# terminal font's list holds fixed-width families alone".
#
# No latency is budgeted: each reading polls through expect_poll every
# 0.2 s for up to the harness's poll bound. The row leaves the user file,
# hyprland.lua, the plugins directory and every enablement as it found
# them.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/Core/HyprlandLayer.qml shell/Hosts/PaneHost.qml shell/shell.qml shell/Core/ThemeRunner.qml -- a startup file the row observes
set -euo pipefail

app_file="$home/.config/vgshell/shell.json"
app_layer="$home/.local/state/vgshell/hypr/vgs.lua"
app_fixture="$home/.config/vgshell/plugins/acme.appearance"
app_config_saved=false
app_fixture_owned=false
app_font_fixture=false
app_restore_config() { cp -- "$sandbox/shell-before-appearance-row.json" "$app_file.next" && mv -T -- "$app_file.next" "$app_file"; }
app_remove_fixture() {
  [[ $app_fixture_owned == true ]] || return 0
  rm -rf -- "${app_fixture:?}" || return
  app_fixture_owned=false
}
app_abandon() {
  local status=0
  if [[ $app_font_fixture == true ]]; then rm -f -- "$shim/fc-list" || status=1; fi
  app_remove_fixture || status=1
  if [[ $app_config_saved == true ]]; then app_restore_config || status=1; fi
  return "$status"
}
smoke_row_abandon=(app_abandon)
cp -- "$app_file" "$sandbox/shell-before-appearance-row.json"
app_config_saved=true
hypr_lua_save appearance
app_system_was="$(plugin_enabled vgs.system)" || fail "vgs.system's enabled state is unreadable"

app_read() { ipc smoke readInstance service acme.appearance "$1"; }
app_source() { app_read sources | py_reply 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }
app_set() { ipc smoke invokeInstance service acme.appearance set "$1"; }
app_unset() { ipc smoke invokeInstance service acme.appearance unset "$1"; }
app_refused() { app_set "$1" | py_reply 'import sys; print("refused" if sys.stdin.read().startswith("refused: ") else "accepted")'; }
app_key_path() { app_read keys | py_reply 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]]["hyprland"])' "$1"; }
# Whether the file's corner radius is a whole number within 2 of WANT.
app_saved_radius() { python3 -c 'import json,sys; v=(json.load(open(sys.argv[1])).get("appearance") or {}).get("windowRadius"); print("near" if isinstance(v, int) and abs(v - int(sys.argv[2])) <= 2 else json.dumps(v))' "$app_file" "$1"; }
app_holders() { ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["holders"].get("appearance", [])))'; }
# The user file's `appearance`, `null` for none.
app_saved() { python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1])).get("appearance"), sort_keys=True))' "$app_file"; }
hypr_int() { hypr -j getoption "$1" | py_reply 'import json,sys; print(json.load(sys.stdin)["int"])'; }
hypr_bool() { hypr -j getoption "$1" | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v.get("bool", v.get("int"))))'; }
hypr_float() { hypr -j getoption "$1" | py_reply 'import json,sys; print("%g" % json.load(sys.stdin)["float"])'; }
app_layer_has() { if grep -qE -- "$1" "$app_layer"; then echo yes; else echo no; fi; }
# Group tabs against the layer: half the radius, 6, times the highest
# monitor scale the layer names, rounded and bounded to 20, as
# HyprlandLayer.radiusLines writes it.
app_groupbar() {
  local scale got
  scale="$(sed -n 's/.*group tab radius (6) times the highest monitor scale (\([0-9.]*\)).*/\1/p' "$app_layer" | head -n 1)"
  [[ -n $scale ]] || { echo "layer=unwritten"; return; }
  got="$(hypr_int group:groupbar:rounding)" || return
  python3 -c 'import sys; want = min(20, int(6 * float(sys.argv[1]) + 0.5)); print("ok" if int(sys.argv[2]) == want else "want=%d got=%s" % (want, sys.argv[2]))' "$scale" "$got"
}
# A section's row labelled LABEL, its PROPERTY as JSON.
app_row() { ipc smoke readMatchingDescendant window "$1" ValueSourceRow label "$2" "$3"; }
# One click on the way back of the row labelled LABEL in section ID that
# the row names by WORDS, `hyprlandWords` or `themeWords`: a link of the
# row's message.
app_click_action() { # ID LABEL WORDS
  local message words
  message="$(app_row "$1" "$2" warning | py_reply 'import json,sys; print(json.load(sys.stdin))')" || { fail "the $2 row of $1 has no message"; return; }
  words="$(app_row "$1" "$2" "$3" | py_reply 'import json,sys; print(json.load(sys.stdin))')" || { fail "the $2 row of $1 names no $3"; return; }
  click_link "System Settings" "$1" "$message" "$words" || fail "clicking $words in the $2 row of $1 failed"
}
# The screen point FRACTION along the first shown slider of section ID.
app_slider_point() { # ID FRACTION
  local rect x y
  rect="$(ipc smoke descendantGeometry window "$1" | py_reply 'import json,sys; r=[i["box"] for i in json.load(sys.stdin) if i["type"] == "Slider" and i["visible"]]; print(json.dumps(r[0]) if r else "absent")')" || return 1
  [[ $rect == \[* ]] || { echo "app_slider_point: no slider: $rect" >&2; return 1; }
  read -r x y < <(at_centre "window:System Settings" "$rect") || return 1
  python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(int(int(sys.argv[2]) - r[2] / 2 + r[2] * float(sys.argv[4])), sys.argv[3])' "$rect" "$x" "$y" "$2"
}
# The screen centre of the shown select number N, from 0, of section ID.
app_select_point() { # ID N
  local rect
  rect="$(ipc smoke descendantGeometry window "$1" | py_reply 'import json,sys; r=[i["box"] for i in json.load(sys.stdin) if i["type"] == "Select" and i["visible"]]; n=int(sys.argv[1]); print(json.dumps(r[n]) if len(r) > n else "absent")' "$2")" || return 1
  [[ $rect == \[* ]] || { echo "app_select_point: no select $2: $rect" >&2; return 1; }
  at_centre "window:System Settings" "$rect"
}
app_focus() { ipc smoke activeFocusItem window "$1"; }
app_visual_focus() { ipc smoke readShownDescendant window "$1" Slider visualFocus; }
# The user file's Appearance member NAME as JSON, `null` for none.
app_member() { python3 -c 'import json,sys; print(json.dumps((json.load(open(sys.argv[1])).get("appearance") or {}).get(sys.argv[2])))' "$app_file" "$1"; }
# fontconfig's family names under PATTERN, every font's without one, one a
# line, in the shell's own environment, sorted and unique: every name of a
# font, or with `first` its first name alone, the font's family.
app_fc() {
  local format='%{[]family{%{family}\n}}'
  [[ $1 == first ]] && format='%{family[0]}\n'
  shift
  "${shell_env[@]}" "${shell_start_words[@]}" fc-list --format "$format" "$@" | LC_ALL=C sort -u
}
# The first name in sorted file A and not in sorted file B that Qt lists
# too, nothing when there is none.
app_qt_first() {
  local name
  while IFS= read -r name; do
    if [[ $(ipc smoke fontAvailable "$name") == true ]]; then printf '%s\n' "$name"; return 0; fi
  done < <(LC_ALL=C comm -23 -- "$1" "$2")
}
# A name fontconfig lists for no fixed-width font: a family the terminal
# font's list holds only when its filter lets a proportional font through.
app_proportional() {
  local all="$sandbox/appearance-fc-all" mono="$sandbox/appearance-fc-mono"
  app_fc names >"$all" && [[ -s $all ]] || return 1
  app_fc names :spacing=mono >"$mono" || return 1
  app_qt_first "$all" "$mono"
}
# The first name of a fixed-width font that misses a printable ASCII
# character and that no fixed-width font covering them shares: a family the
# terminal font's list holds only when its filter lets an icon or emoji
# font through.
app_textless() {
  local mono="$sandbox/appearance-fc-mono-first" text="$sandbox/appearance-fc-mono-text"
  app_fc first :spacing=mono >"$mono" || return 1
  app_fc first :spacing=mono:charset=20-7e >"$text" || return 1
  app_qt_first "$mono" "$text"
}
# A name fontconfig lists for a font that no font has as its first name, a
# style name such as a family's Light: a name the interface font's list
# holds only when its filter lets a style name through.
app_style() {
  local all="$sandbox/appearance-fc-all" first="$sandbox/appearance-fc-first"
  app_fc names >"$all" && [[ -s $all ]] || return 1
  app_fc first >"$first" || return 1
  app_qt_first "$all" "$first"
}
# Whether the Fonts section's select whose placeholder is PLACEHOLDER, the
# interface font's has none, offers NAME: `held-out` for a family and not
# NAME, else `empty` or `listed`. The pass word is one no probe reply is: a
# select the probe cannot find reads `absent`.
app_font_list() { ipc smoke readMatchingDescendant window vgs.fonts Select placeholderText "$1" model | py_reply 'import json,sys; m=json.load(sys.stdin); print("empty" if not m else "listed" if sys.argv[1] in m else "held-out")' "$2"; }
app_font_state() { ipc smoke readInstance window vgs.fonts fonts | py_reply 'import json,sys; print(json.load(sys.stdin)["state"])'; }
# The lines the runner logged for a follow that ended.
app_follows() { log_lines 'INFO qml: theme: follow='; }

# The capability, through the fixture.
mkdir -- "$app_fixture"
app_fixture_owned=true
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.appearance/." "$app_fixture/"
rescan "rescan discovers the appearance fixture"
expect_poll "the appearance fixture is known" True plugin_known acme.appearance
expect "enabling the appearance fixture is allowed" ok ipc shell setPluginEnabled acme.appearance true
expect_poll "the appearance fixture builds" True record_exists acme.appearance
expect_poll "the fixture reads back the exact appearance members it was given" '"chooseLayerGlass,keys,rebuildLayerGlass,set,sources,theme,unset,values"' app_read members
expect "only the fixture holds the appearance capability" '["acme.appearance"]' app_holders
expect "the fixture reads no value before one is set" '{}' app_read values
expect "the corner radius reads Set by theme" theme app_source windowRadius
expect "the corner radius maps to Hyprland's rounding" decoration.rounding app_key_path windowRadius
expect "a corner radius of 12 is written" ok app_set '{"key":"windowRadius","value":12}'
expect "the user file holds the corner radius" '{"windowRadius": 12}' app_saved
expect_poll "the fixture reads the corner radius back" '{"windowRadius":12}' app_read values
expect "the corner radius reads as the user's" user app_source windowRadius
expect_poll "the window radius token is the user's 12" 12 ipc smoke themeValue hyprland.window.radius
expect_poll "the window corner leaves a flyout to the UI corner" 0 ipc smoke themeValue popover.radius
expect_poll "group tabs take half of it" 6 ipc smoke themeValue hyprland.window.groupRadius
expect_poll "Hyprland's window rounding is the user's 12" 12 hypr_int decoration:rounding
expect_poll "Hyprland's group tabs take half the radius times the highest scale" ok app_groupbar
expect "Use Hyprland value is refused for the control radius" refused app_refused '{"key":"controlRadius","value":"hyprland"}'
expect "a refused value leaves the user file as it was" '{"windowRadius": 12}' app_saved
expect "the card shape reads Rounded with nothing stored" rounded app_source cardShape
expect "a card shape outside Rounded and Square is refused" refused app_refused '{"key":"cardShape","value":"round"}'
expect "a Square card shape is written" ok app_set '{"key":"cardShape","value":"square"}'
expect "the user file holds the card shape beside the corner radius" '{"cardShape": "square", "windowRadius": 12}' app_saved
expect "the card shape reads as the user's" user app_source cardShape
expect "the card shape is unset" ok app_unset cardShape
expect "the user file drops the card shape" '{"windowRadius": 12}' app_saved
expect "the Snappy style is written" ok app_set '{"key":"motionStyle","value":"snappy"}'
expect_poll "the Snappy style reaches the Hyprland preset token" '"snappy"' ipc smoke themeValue hyprland.motion.preset
expect "the style is unset" ok app_unset motionStyle
expect "an interface font of JetBrains Mono is written" ok app_set '{"key":"interfaceFont","value":"JetBrains Mono"}'
expect_poll "the reading text takes the interface font" '"JetBrains Mono"' ipc smoke themeValue text.body.family
expect "an interface font of Inter Variable is written" ok app_set '{"key":"interfaceFont","value":"Inter Variable"}'
expect_poll "the bar's capitals take the interface font" '"Inter Variable"' ipc smoke themeValue text.bar.family
expect "a label takes it too" '"Inter Variable"' ipc smoke themeValue text.label.family
expect "code keeps the fixed-width family" '"JetBrains Mono"' ipc smoke themeValue text.code.family
expect "the interface font reads as the user's" user app_source interfaceFont
expect "a family that holds a line break is refused" refused app_refused '{"key":"terminalFont","value":"Inter Variable\nmap ctrl+a launch sh"}'
expect "the interface font is unset" ok app_unset interfaceFont
expect_poll "the bar's capitals are the theme's again" '"JetBrains Mono"' ipc smoke themeValue text.bar.family
app_followed="$(app_follows)" || fail "the instance log is unreadable before the terminal font"
expect "a terminal font is written" ok app_set '{"key":"terminalFont","value":"Inter Variable"}'
expect_log "a terminal font ends with a theme follow" "$((app_followed + 1))" 'INFO qml: theme: follow='
expect "the theme runner is idle after the follow" idle theme_idle
expect "a terminal font sets no token" '"JetBrains Mono"' ipc smoke themeValue text.code.family
expect "the terminal font is unset" ok app_unset terminalFont
expect_log "an unset terminal font ends with a theme follow" "$((app_followed + 2))" 'INFO qml: theme: follow='
expect "the theme runner is idle after the second follow" idle theme_idle
expect "the corner radius is unset" ok app_unset windowRadius
expect "the user file holds no Appearance value" null app_saved
expect_poll "the flyout radius is the theme's again" 0 ipc smoke themeValue popover.radius
expect_poll "Hyprland's window rounding is the theme's again" 0 hypr_int decoration:rounding
# Window glass: the Glass page's windows row writes Hyprland's opacity,
# blur and shadow from Glass.js; the main switch off leaves them to the
# user's config whatever the row says; a shared surface on, such as menus,
# blurs toplevel popups, the shell's own layers and their popups, and the
# bar's popups too, each below a pixel alpha of 0.7.
# Hyprland's own opacities and popup blur read each state back. Hyprland
# 0.56.2 reads no layer rule back (`hyprctl layers` lists a layer's
# namespace, geometry and alpha alone), so the layer file's rule lines are
# what is read for the shell's layers and the bar's popups.
app_glass_line='^[[:space:]]*-- Theme appearance: window glass\.$'
app_surface_rule_name='^[[:space:]]*hl\.layer_rule\(\{ name = "vgs:glass", '
app_bar_rule_name='^[[:space:]]*hl\.layer_rule\(\{ name = "vgs:glass-bar", '
app_surface_rule='^[[:space:]]*hl\.layer_rule\(\{ name = "vgs:glass", match = \{ namespace = "[^"]+" \}, blur = true, blur_popups = true, ignore_alpha = 0\.7 \}\)$'
app_bar_rule='^[[:space:]]*hl\.layer_rule\(\{ name = "vgs:glass-bar", match = \{ namespace = "\^vgs:bar\$" \}, blur_popups = true, ignore_alpha = 0\.7 \}\)$'
app_popups_was="$(hypr_bool decoration:blur:popups)" || fail "Hyprland's popup blur is unreadable"
app_opacity_was="$(hypr_float decoration:active_opacity)" || fail "Hyprland's active opacity is unreadable"
app_inactive_was="$(hypr_float decoration:inactive_opacity)" || fail "Hyprland's inactive opacity is unreadable"
expect "the layer writes no window glass before a choice" no app_layer_has "$app_glass_line"
expect "window glass maps to Hyprland's active opacity" decoration.active_opacity app_key_path glassSurfaces
expect "window glass is written" ok app_set '{"key":"glassSurfaces","value":{"windows":"on"}}'
expect "the user file holds window glass" '{"glassSurfaces": {"windows": "on"}}' app_saved
expect_poll "the layer writes window glass" yes app_layer_has "$app_glass_line"
expect_poll "Hyprland's active opacity is the glass 0.92" 0.92 hypr_float decoration:active_opacity
expect_poll "Hyprland's inactive opacity is the glass 0.86" 0.86 hypr_float decoration:inactive_opacity
expect "the windows' own glass blurs no shell layer" no app_layer_has "$app_surface_rule_name"
expect "the windows' own glass blurs no bar popup" no app_layer_has "$app_bar_rule_name"
expect "the windows' own glass leaves Hyprland's popup blur" "$app_popups_was" hypr_bool decoration:blur:popups
expect "the main glass switch off is written" ok app_set '{"key":"glassEnabled","value":false}'
expect_poll "the main switch off leaves window glass unwritten" no app_layer_has "$app_glass_line"
expect_poll "Hyprland's active opacity is as before" "$app_opacity_was" hypr_float decoration:active_opacity
expect_poll "Hyprland's inactive opacity is as before" "$app_inactive_was" hypr_float decoration:inactive_opacity
expect "the main glass switch is unset" ok app_unset glassEnabled
expect "window glass is unset" ok app_unset glassSurfaces
expect "the user file holds no Appearance value after window glass" null app_saved
expect "glass on windows and menus is written" ok app_set '{"key":"glassSurfaces","value":{"windows":"on","menus":"on"}}'
expect_poll "the windows row writes window glass" yes app_layer_has "$app_glass_line"
expect_poll "Hyprland's active opacity is the glass 0.92 again" 0.92 hypr_float decoration:active_opacity
expect_poll "menus on blurs the shell's own layers and their popups" yes app_layer_has "$app_surface_rule"
expect_poll "menus on blurs the bar's popups and not the bar" yes app_layer_has "$app_bar_rule"
expect_poll "menus on blurs popups in Hyprland" true hypr_bool decoration:blur:popups
expect_poll "Hyprland's popup blur ignores pixels at or under 0.7" 0.7 hypr_float decoration:blur:popups_ignorealpha
expect "Hyprland takes the layers' popup blur with no configuration error" '[]' hypr_reload_errors
expect "the surface choices are unset again" ok app_unset glassSurfaces
expect "the user file holds no Appearance value after the surface choices" null app_saved
expect_poll "the layer writes no window glass again" no app_layer_has "$app_glass_line"
expect_poll "the layer blurs no shell layer again" no app_layer_has "$app_surface_rule_name"
expect_poll "the layer blurs no bar popup again" no app_layer_has "$app_bar_rule_name"
expect_poll "Hyprland's active opacity is as before again" "$app_opacity_was" hypr_float decoration:active_opacity
expect_poll "Hyprland's popup blur is as before" "$app_popups_was" hypr_bool decoration:blur:popups
# Window glow: while window glass is written, the windows' glow choice
# writes Hyprland's glow from the hyprland.glow tokens; unset, the layer
# writes no glow and Hyprland's own switch is back.
app_glow_line='^[[:space:]]*-- Theme appearance: window glow\.$'
expect "window glass is written for the glow" ok app_set '{"key":"glassSurfaces","value":{"windows":"on"}}'
expect_poll "the layer writes window glass for the glow" yes app_layer_has "$app_glass_line"
app_glow_was="$(hypr_bool decoration:glow:enabled)" || fail "Hyprland's glow switch is unreadable"
expect "window glow maps to Hyprland's glow switch" decoration.glow.enabled app_key_path windowGlow
expect "the layer writes no window glow before a choice" no app_layer_has "$app_glow_line"
expect "window glow is written" ok app_set '{"key":"windowGlow","value":true}'
expect "the user file holds window glass and glow" '{"glassSurfaces": {"windows": "on"}, "windowGlow": true}' app_saved
expect_poll "the layer writes window glow" yes app_layer_has "$app_glow_line"
expect_poll "Hyprland's glow is on" true hypr_bool decoration:glow:enabled
expect_poll "Hyprland's glow range is the token's 40" 40 hypr_int decoration:glow:range
expect "window glow is unset" ok app_unset windowGlow
expect_poll "the layer writes no window glow again" no app_layer_has "$app_glow_line"
expect_poll "Hyprland's glow switch is as before" "$app_glow_was" hypr_bool decoration:glow:enabled
expect "window glass is unset after the glow" ok app_unset glassSurfaces
expect "the user file holds no Appearance value after the glow" null app_saved
expect "disabling the appearance fixture is allowed" ok ipc shell setPluginEnabled acme.appearance false
expect_poll "the appearance fixture is disabled" False plugin_enabled acme.appearance
app_remove_fixture
rescan "rescan removes the appearance fixture"

# The Windows section.
expect "enabling the System window is allowed" ok ipc shell setPluginEnabled vgs.system true
for id in vgs.motion vgs.windows vgs.ui vgs.fonts; do
  expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
done
expect "the Windows section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.windows"}'
expect_poll "the Windows section is mounted" '["vgs.windows"]' window_panes
expect_poll "the corner radius row names no source for the theme's value" '""' app_row vgs.windows "Corner radius" messageKind
expect "the border width row names no source for the theme's value" '""' app_row vgs.windows "Border width" messageKind
app_before_error="$sandbox/appearance-before-error.json"
cp -- "$app_file" "$app_before_error"
expected_errors+=('config: .*shell[.]json malformed:' 'windows: appearance refused: user-config=malformed path=')
user_config_write python3 - "$app_before_error" <<'PY_APP_FILE'
import json, sys
with open(sys.argv[1]) as source:
    config = json.load(source)
config["plugins"] = 42
print(json.dumps(config))
PY_APP_FILE
expect_poll "the malformed file takes the notice keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "the settings notice did not dismiss"
expect_poll "the notice releases the keyboard" absent ipc smoke noticeKeyboardMode
read -r sx sy < <(app_slider_point vgs.windows 0.75) || fail "the corner radius slider has no box"
hover "$sx" "$sy" && click "$sx" "$sy" || fail "the corner radius slider did not try the change"
expect_poll "the refusal belongs to the corner radius" '"Not saved. Your settings file has an error, so VGS keeps the last working settings. Open settings file"' app_row vgs.windows "Corner radius" warning
expect "border width stays clear" '""' app_row vgs.windows "Border width" warning
user_config_restore "$app_before_error"
app_file_state() { ipc shell listPlugins | py_reply 'import json,sys; print(json.load(sys.stdin)["config"]["user"])'; }
expect_poll "the settings file is readable again" loaded app_file_state
read -r sx sy < <(app_slider_point vgs.windows 0.75) || fail "the corner radius slider has no box"
hover "$sx" "$sy" || fail "hovering the corner radius slider failed"
click "$sx" "$sy" || fail "clicking the corner radius slider failed"
# Three quarters along the slider is about 24, as the click lands.
expect_poll "the slider writes a corner radius of about 24" near app_saved_radius 24
app_radius="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["appearance"]["windowRadius"])' "$app_file")" || app_radius=unread
expect_poll "the row reads the user's value" '"user"' app_row vgs.windows "Corner radius" messageKind
expect_poll "the retry clears only the refusal" '""' app_row vgs.windows "Corner radius" refusalMessage
expect_poll "Hyprland's rounding is the section's $app_radius" "$app_radius" hypr_int decoration:rounding
printf '%s\n' 'hl.config({ decoration = { rounding = 10 } })' >>"$home/.config/hypr/hyprland.lua"
expect "the nested instance reloads with the user's rounding" ok hypr reload config-only
expect_poll "the section's radius holds over the user's later line" "$app_radius" hypr_int decoration:rounding
expect_poll "the row names the user's own rounding" 10 app_row vgs.windows "Corner radius" hyprlandConfigValue
expect_poll "the row warns of the user's own line" '"config"' app_row vgs.windows "Corner radius" messageKind
app_click_action vgs.windows "Corner radius" hyprlandWords
expect_poll "Use Hyprland value keeps the user's own radius in the file" '{"windowRadius": "hyprland"}' app_saved
expect_poll "the layer writes no radius group" no app_layer_has '^[[:space:]]*rounding ='
expect_poll "Hyprland's rounding is the user's 10" 10 hypr_int decoration:rounding
expect_poll "the row reads Set by your Hyprland config" '"hyprland"' app_row vgs.windows "Corner radius" messageKind
expect_poll "the row shows Hyprland's own 10" 10 app_row vgs.windows "Corner radius" shownValue
expect_poll "the action leaves the keys on the row's slider" '["Slider",null]' app_focus vgs.windows
app_click_action vgs.windows "Corner radius" themeWords
expect_poll "Use theme value removes the corner radius from the file" null app_saved
expect_poll "the theme's radius holds over the user's line again" 0 hypr_int decoration:rounding
expect_poll "over the theme's value the row names the user's line" '"config"' app_row vgs.windows "Corner radius" messageKind
hypr_lua_restore appearance || fail "hyprland.lua is put back after the user's rounding"
expect "the nested instance reloads without the user's rounding" ok hypr reload config-only
expect_poll "the row names no source for the theme's value once the user's line is gone" '""' app_row vgs.windows "Corner radius" messageKind

# A section a click on the sidebar opens takes the keys with no focus ring.
expect "the Motion section summons before the click" ok ipc shell summon window vgs.system '{"pane":"vgs.motion"}'
expect_poll "the Motion section is mounted before the click" '["vgs.motion"]' window_panes
app_entry="$(ipc smoke windowGeometry window vgs.system NavigationRow "Windows")" || app_entry=""
if read -r ex ey < <(at_centre "window:System Settings" "$app_entry"); then
  hover "$ex" "$ey" || fail "hovering the Windows entry failed"
  click "$ex" "$ey" || fail "clicking the Windows entry failed"
  expect_poll "a click on the Windows entry mounts its section" '["vgs.windows"]' window_panes
  expect_poll "the clicked section's slider holds the keys" '["Slider",null]' app_focus vgs.windows
  expect "a section a click opens shows no focus ring" false app_visual_focus vgs.windows
else
  fail "the Windows entry of the sidebar has no box: $app_entry"
fi

# The Motion section.
expect "the Motion section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.motion"}'
expect_poll "the Motion section is mounted" '["vgs.motion"]' window_panes
expect_poll "Style draws its Select" 0 ipc smoke readMatchingDescendant window vgs.motion Select model Smooth,Snappy currentIndex
expect_poll "the Animations row names no source for the theme's value" '""' app_row vgs.motion Animations messageKind
expect_poll "the keyboard starts on the Animations switch" '["Switch",""]' app_focus vgs.motion
type_keys -k space || fail "Space on the Animations switch failed"
expect_poll "Space turns Motion off in the file" '{"motion": false}' app_saved
expect_poll "every duration goes still" 0 ipc smoke themeValue motion.duration.normal
expect_poll "the Animations row reads the user's value" '"user"' app_row vgs.motion Animations messageKind
app_click_action vgs.motion Animations themeWords
expect_poll "Use theme value removes Motion from the file" null app_saved
expect_poll "the durations move again" 150 ipc smoke themeValue motion.duration.normal
app_animations_was="$(hypr_bool animations:enabled)" || fail "Hyprland's own animations setting is unreadable"
expect "Window animations starts from Hyprland" '"hyprland"' app_row vgs.motion "Window animations" source
click_scoped_in "window:System Settings" window vgs.motion ValueSourceRow "Window animations" Switch "" ||
  fail "switching Window animations to VGS failed"
expect_poll "Window animations moves the windows with the shell's motion" '{"windowAnimations": true}' app_saved
app_windows_animation='^[[:space:]]*hl\.animation\(\{ leaf = "windows"'
expect_poll "the layer writes the windows animation" yes app_layer_has "$app_windows_animation"
expect_poll "Hyprland's animations are on" true hypr_bool animations:enabled
expect_poll "the Window animations row reads the user's value" '"user"' app_row vgs.motion "Window animations" source
click_scoped_in "window:System Settings" window vgs.motion ValueSourceRow "Window animations" Switch "" ||
  fail "switching Window animations back to Hyprland failed"
expect_poll "switching back removes Window animations from the file" null app_saved
expect_poll "the layer no longer writes the windows animation" no app_layer_has "$app_windows_animation"
expect_poll "Hyprland's own animation setting returns" "$app_animations_was" hypr_bool animations:enabled
expect_poll "the Window animations row reads Hyprland again" '"hyprland"' app_row vgs.motion "Window animations" source

# The Corners section.
expect "the Corners section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.ui"}'
expect_poll "the Corners section is mounted" '["vgs.ui"]' window_panes
expect_poll "the keyboard starts on the control radius slider" '["Slider",null]' app_focus vgs.ui
type_keys -k End || fail "End on the control radius slider failed"
expect_poll "End writes a control radius of 16" '{"controlRadius": 16}' app_saved
expect_poll "buttons take the control radius" 16 ipc smoke themeValue button.radius
expect_poll "text fields take the control radius" 16 ipc smoke themeValue textField.radius
expect "a 16 px checkbox is a circle at the full corner" 8 ipc smoke themeValue checkbox.radius
expect "a card takes the corner at its own side" 21 ipc smoke themeValue card.radius

# The Fonts section. The families are the host's, so the row reads the one
# each key chose from the user file.
[[ $shim == "$sandbox/shim" && ! -e $shim/fc-list && ! -L $shim/fc-list ]] || { fail "the font list fixture path is occupied"; return 1; }
app_font_fixture=true
printf '%s\n' '#!/bin/bash -p' 'exit 1' >"$shim/fc-list"
chmod 755 "$shim/fc-list"
expected_errors+=('fonts: fc-list=unread ')
expect "Fonts opens while its list is unavailable" ok ipc shell summon window vgs.system '{"pane":"vgs.fonts"}'
expect_poll "the failed read explains how to retry" true ipc smoke readMatchingDescendant window vgs.fonts Label text "VGS could not read the system's fonts. Open another section, then return to Fonts to try again." visible
rm -f -- "$shim/fc-list"
app_font_fixture=false
expect "another section opens before the retry" ok ipc smoke invokeInstance window vgs.system enterPane vgs.windows
expect_poll "the other section replaces Fonts" '["vgs.windows"]' window_panes
expect "the Fonts section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.fonts"}'
expect_poll "the Fonts section is mounted" '["vgs.fonts"]' window_panes
expect_poll "returning to Fonts reads the list again" read app_font_state
expect_poll "the keyboard starts on the interface font's select" '["Select",""]' app_focus vgs.fonts
expect_poll "the interface font row names no source for the theme's value" '""' app_row vgs.fonts Interface messageKind
expect "the interface font row shows the theme's family" '"Inter Variable"' app_row vgs.fonts Interface shownValue
expect "the terminal font row names no source for the theme's value" '""' app_row vgs.fonts Terminal messageKind
type_keys -k Down || fail "Down on the interface font's select failed"
expect_poll "Down writes an interface font" string python3 -c 'import json,sys; v=(json.load(open(sys.argv[1])).get("appearance") or {}).get("interfaceFont"); print("string" if isinstance(v, str) and v not in ("", "Inter Variable") else json.dumps(v))' "$app_file"
app_font="$(app_member interfaceFont)" || app_font=unread
expect_poll "the interface font row reads the user's value" '"user"' app_row vgs.fonts Interface messageKind
expect_poll "the reading text draws in the chosen family" "$app_font" ipc smoke themeValue text.body.family
expect "the bar draws in the chosen family" "$app_font" ipc smoke themeValue text.bar.family
app_click_action vgs.fonts Interface themeWords
expect_poll "Use theme value removes the interface font from the file" null app_member interfaceFont
expect_poll "the reading text is the theme's again" '"Inter Variable"' ipc smoke themeValue text.body.family
expect_poll "the action leaves the keys on the row's select" '["Select",""]' app_focus vgs.fonts
# The lists take their families when the section's one fontconfig read ends.
if ! app_plain="$(app_proportional)"; then
  fail "fontconfig's family names are unreadable"
elif [[ -n $app_plain ]]; then
  expect_poll "the terminal font's list holds fixed-width families alone" held-out app_font_list "Your terminal's font" "$app_plain"
else
  not_measured appearance missing=proportional-family
fi
if ! app_icon="$(app_textless)"; then
  fail "fontconfig's fixed-width family names are unreadable"
elif [[ -n $app_icon ]]; then
  expect_poll "the terminal font's list leaves out fixed-width fonts that draw no text" held-out app_font_list "Your terminal's font" "$app_icon"
else
  not_measured appearance missing=textless-fixed-width-family
fi
if ! app_style_name="$(app_style)"; then
  fail "fontconfig's first family names are unreadable"
elif [[ -n $app_style_name ]]; then
  expect_poll "the interface font's list holds no style name" held-out app_font_list "" "$app_style_name"
else
  not_measured appearance missing=style-name
fi
app_followed="$(app_follows)" || fail "the instance log is unreadable before the section's terminal font"
if read -r fx fy < <(app_select_point vgs.fonts 1); then
  hover "$fx" "$fy" || fail "hovering the terminal font's select failed"
  click "$fx" "$fy" || fail "clicking the terminal font's select failed"
  expect_poll "the terminal font's list opens" true ipc smoke readMatchingDescendant window vgs.fonts Select placeholderText "Your terminal's font" listOpen
  type_keys -k Down || fail "Down in the terminal font's list failed"
  type_keys -k Return || fail "Enter in the terminal font's list failed"
else
  fail "the terminal font's select has no box"
fi
expect_poll "Down writes a terminal font" string python3 -c 'import json,sys; v=(json.load(open(sys.argv[1])).get("appearance") or {}).get("terminalFont"); print("string" if isinstance(v, str) and v != "" else json.dumps(v))' "$app_file"
expect_poll "the terminal font row reads the user's value" '"user"' app_row vgs.fonts Terminal messageKind
expect_log "the section's terminal font ends with a theme follow" "$((app_followed + 1))" 'INFO qml: theme: follow='
expect "the theme runner is idle after the section's follow" idle theme_idle
expect "the terminal font leaves the reading text" '"Inter Variable"' ipc smoke themeValue text.body.family

expect "the System window hides after the Appearance sections" ok ipc shell hide window vgs.system
app_restore_config
expect "the configuration reloads as the row found it" ok ipc shell reloadConfig
expect_poll "the control radius is the theme's again" 0 ipc smoke themeValue button.radius
expect_log "the terminal font the row put back ends with a theme follow" "$((app_followed + 2))" 'INFO qml: theme: follow='
expect "the theme runner is idle as the row found it" idle theme_idle
expect_poll "Hyprland's animations are the user's own again" no app_layer_has '^[[:space:]]*hl\.animation\(\{ leaf = "windows"'
expect_poll "vgs.system's enablement is as the row found it" "$app_system_was" plugin_enabled vgs.system
smoke_row_abandon=()
